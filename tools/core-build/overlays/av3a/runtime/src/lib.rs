//! AV3A 独立运行库的 C ABI 封装。
//!
//! 解码核心来自 MIT 许可的 `avs3a-rust`。本层只负责增量帧解析、策略切换、
//! 内容筛选、JSON 元数据发布以及跨 FFI 边界的错误隔离。

mod scene;

use std::collections::{HashSet, VecDeque};
use std::ffi::c_char;
use std::fmt::Write as _;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::ptr;
use std::slice;

use avs3a::decode::FLOAT_FULL_SCALE;
use avs3a::header::{CodecProfile, FrameHeader};
use avs3a::metadata::{FrameMetadata, StaticMetadata};
use avs3a::{BuiltinDecoder, EncodedFrame, FrameStream, StreamEvent};
use omniphony_renderer::binaural::{
    BinauralFrameParams, BinauralRenderer, ChannelGain, HeadPose,
};
use omniphony_renderer::live_params::{
    BinauralReflections, BinauralReverb, HrirUpdateLattice,
};

pub const AV3A_RUNTIME_ABI_VERSION: u32 = 0x0001_0000;
pub const AV3A_RENDER_NATIVE: u32 = 0;
pub const AV3A_RENDER_BINAURAL: u32 = 1;
pub const AV3A_RENDER_SPEAKERS: u32 = 2;

#[repr(C)]
#[derive(Debug, Clone, Copy, Default)]
pub struct Av3aRuntimeLayout {
    pub channels: u32,
    pub bed_channels: u32,
    pub sample_rate: u32,
    pub bitrate: u32,
    pub profile: u32,
    pub channel_config: u32,
    pub objects: u32,
    pub has_lfe: u32,
}

#[derive(Debug)]
struct DecodedFrame {
    channels: u32,
    samples_per_channel: u32,
    samples: Vec<f32>,
}

pub struct Av3aRuntime {
    stream: FrameStream,
    decoder: Option<BuiltinDecoder>,
    queue: VecDeque<DecodedFrame>,
    scratch: Vec<f32>,
    layout: Option<Av3aRuntimeLayout>,
    static_metadata: Option<StaticMetadata>,
    content_id: i32,
    render_mode: u32,
    filter_applied: bool,
    last_error: String,
    binaural: Option<BinauralRenderer>,
    binaural_rate: u32,
    scene: Option<scene::Scene>,
}

impl Default for Av3aRuntime {
    fn default() -> Self {
        Self::new()
    }
}

impl Av3aRuntime {
    pub fn new() -> Self {
        Self {
            stream: FrameStream::new(),
            decoder: None,
            queue: VecDeque::new(),
            scratch: Vec::new(),
            layout: None,
            static_metadata: None,
            content_id: -1,
            render_mode: AV3A_RENDER_NATIVE,
            filter_applied: false,
            last_error: String::new(),
            binaural: None,
            binaural_rate: 0,
            scene: None,
        }
    }

    pub fn set_policy(&mut self, content_id: i32, render_mode: u32) -> Result<(), String> {
        if !(-1..=255).contains(&content_id) {
            return Err("内容预选 ID 必须在 -1 到 255 之间".to_owned());
        }
        if render_mode > AV3A_RENDER_SPEAKERS {
            return Err("未知的 AV3A 输出模式".to_owned());
        }
        self.content_id = content_id;
        self.render_mode = render_mode;
        self.filter_applied = false;
        Ok(())
    }

    pub fn feed(&mut self, data: &[u8]) -> Result<(), String> {
        if data.is_empty() {
            return Ok(());
        }
        let events = self.stream.push(data).map_err(|err| format!("AV3A 分帧失败：{err}"))?;
        for event in events {
            if let StreamEvent::Frame(frame) = event {
                self.decode_frame(&frame)?;
            }
        }
        Ok(())
    }

    pub fn pop(&mut self, output: &mut [f32]) -> Result<Option<(u32, u32)>, String> {
        let Some(front) = self.queue.front() else {
            return Ok(None);
        };
        if output.len() < front.samples.len() {
            return Err(format!(
                "PCM 输出缓冲区不足：需要 {} 个样本，实际 {} 个",
                front.samples.len(),
                output.len()
            ));
        }
        let frame = self.queue.pop_front().expect("队列头已确认存在");
        output[..frame.samples.len()].copy_from_slice(&frame.samples);
        Ok(Some((frame.channels, frame.samples_per_channel)))
    }

    pub fn reset(&mut self) -> Result<(), String> {
        self.stream.clear();
        self.queue.clear();
        self.scratch.clear();
        self.filter_applied = false;
        self.last_error.clear();
        // 重建双耳卷积状态，避免 seek 或换片后残留上一段的延迟线和混响尾音。
        self.binaural = None;
        self.scene = None;
        if let Some(decoder) = self.decoder.as_mut() {
            decoder.reset().map_err(|err| format!("AV3A 解码器复位失败：{err}"))?;
        }
        Ok(())
    }

    pub fn flush(&mut self) -> Result<(), String> {
        match self.stream.finish() {
            Ok(events) => {
                for event in events {
                    if let StreamEvent::Frame(frame) = event {
                        self.decode_frame(&frame)?;
                    }
                }
                Ok(())
            }
            Err(err) => {
                self.stream.clear();
                Err(format!("AV3A 流结尾存在不完整帧：{err}"))
            }
        }
    }

    pub fn layout(&self) -> Option<Av3aRuntimeLayout> {
        self.layout
    }

    pub fn content_info_json(&self) -> String {
        let effective = self.effective_render_mode();
        let status = if self.render_mode != effective {
            "unsupported"
        } else {
            self.metadata_status()
        };
        let selected = self.content_id;
        let applied = status == "ok" && selected >= 0 && self.filter_applied;
        let render_modes = self.render_modes();
        let modes = render_modes
            .iter()
            .map(|mode| format!("\"{}\"", render_mode_name(*mode)))
            .collect::<Vec<_>>()
            .join(",");
        let speaker_layout = self
            .layout
            .and_then(|l| match effective {
                AV3A_RENDER_SPEAKERS => Some("7.1.4"),
                AV3A_RENDER_BINAURAL => Some("stereo"),
                _ => speaker_layout_name(l),
            })
            .map_or_else(|| "null".to_owned(), |name| format!("\"{name}\""));
        let mut json = String::new();
        let _ = write!(
            json,
            "{{\"version\":1,\"status\":\"{status}\",\"render\":\"{}\",\
             \"render_modes\":[{modes}],\"speaker_layout\":{speaker_layout},\
             \"content_in_native\":{},\"selected\":{selected},\"applied\":{applied},\
             \"contents\":[",
            render_mode_name(effective),
            effective == AV3A_RENDER_NATIVE,
        );
        let mut wrote_content = false;
        if let Some(static_metadata) = self.static_metadata.as_ref() {
            for content in static_metadata.basic.contents.iter() {
                if wrote_content {
                    json.push(',');
                }
                wrote_content = true;
                let _ = write!(json, "{{\"id\":{},\"objects\":[", content.index);
                let mut objects = Vec::new();
                for id in content.object_references.iter().copied() {
                    if !objects.contains(&id) {
                        objects.push(id);
                    }
                }
                for group in content.complementary_object_groups.iter() {
                    for id in group.object_references.iter().copied() {
                        if !objects.contains(&id) {
                            objects.push(id);
                        }
                    }
                }
                for (index, id) in objects.iter().enumerate() {
                    if index > 0 {
                        json.push(',');
                    }
                    let _ = write!(json, "{id}");
                }
                json.push_str("]}");
            }
        }
        json.push_str("],\"objects\":[");
        let mut wrote_object = false;
        if let Some(static_metadata) = self.static_metadata.as_ref() {
            for object in static_metadata.basic.objects.iter() {
                if wrote_object {
                    json.push(',');
                }
                wrote_object = true;
                let _ = write!(json, "{{\"id\":{}", object.index);
                if let Some(name) = object_name(object.name) {
                    let _ = write!(json, ",\"name\":\"{}\"", json_escape(&name));
                }
                json.push('}');
            }
        }
        json.push_str("]}");
        json
    }

    fn metadata_status(&self) -> &'static str {
        let Some(static_metadata) = self.static_metadata.as_ref() else {
            return "no-metadata";
        };
        if static_metadata.basic.contents.is_empty() {
            return "unsupported";
        }
        "ok"
    }

    fn render_modes(&self) -> Vec<u32> {
        let Some(layout) = self.layout else {
            return vec![AV3A_RENDER_NATIVE];
        };
        let mut modes = vec![AV3A_RENDER_NATIVE];
        if binaural_supported(&layout) {
            modes.push(AV3A_RENDER_BINAURAL);
        }
        if speakers_supported(&layout) {
            modes.push(AV3A_RENDER_SPEAKERS);
        }
        modes
    }

    fn effective_render_mode(&self) -> u32 {
        let Some(layout) = self.layout else {
            return AV3A_RENDER_NATIVE;
        };
        let supported = match self.render_mode {
            AV3A_RENDER_NATIVE => true,
            AV3A_RENDER_BINAURAL => binaural_supported(&layout),
            AV3A_RENDER_SPEAKERS => speakers_supported(&layout),
            _ => false,
        };
        if supported {
            self.render_mode
        } else {
            AV3A_RENDER_NATIVE
        }
    }

    fn decode_frame(&mut self, frame: &EncodedFrame) -> Result<(), String> {
        if self.decoder.is_none() {
            let decoder = BuiltinDecoder::configure(frame.header())
                .map_err(|err| format!("AV3A 解码器初始化失败：{err}"))?;
            self.layout = Some(layout_from_header(frame.header()));
            self.decoder = Some(decoder);
        }

        let decoder = self.decoder.as_mut().expect("解码器已初始化");
        let sample_count = decoder
            .sample_count()
            .map_err(|err| format!("AV3A 输出样本数无效：{err}"))?;
        self.scratch.resize(sample_count, 0.0);
        decoder
            .decode_into_f32(frame, &mut self.scratch)
            .map_err(|err| format!("AV3A 解码失败：{err}"))?;
        let metadata = decoder.last_metadata_values().cloned();

        if let Some(metadata) = metadata.as_ref() {
            if let Some(static_metadata) = metadata.static_metadata() {
                self.static_metadata = Some(static_metadata.clone());
            }
        }

        let layout = self.layout.expect("首个成功帧已写入布局");
        let total_channels = layout.channels as usize;
        if total_channels == 0 || sample_count % total_channels != 0 {
            return Err("AV3A 输出通道数与样本数不一致".to_owned());
        }
        let samples_per_channel = sample_count / total_channels;

        self.filter_applied = false;
        if self.content_id >= 0 {
            if let Some(static_metadata) = self.static_metadata.as_ref() {
                if let Some(allowed) = allowed_channels(
                    metadata.as_ref(),
                    static_metadata,
                    layout,
                    self.content_id as u8,
                ) {
                    zero_disallowed_channels(
                        &mut self.scratch,
                        total_channels,
                        samples_per_channel,
                        &allowed,
                    );
                    self.filter_applied = true;
                }
            }
        }

        let scale = 1.0 / FLOAT_FULL_SCALE;
        for value in self.scratch.iter_mut() {
            *value *= scale;
        }
        let mode = self.effective_render_mode();
        let decoded = if mode != AV3A_RENDER_NATIVE && scene::supported(&layout) {
            if self.scene.is_none() {
                self.scene = Some(scene::Scene::new(layout)?);
            }
            let scene = self.scene.as_mut().unwrap();
            if layout.profile == 1 {
                scene.update(layout, metadata.as_ref(), self.static_metadata.as_ref());
            }
            if mode == AV3A_RENDER_BINAURAL && layout.profile == 1 {
                let (feeds, gains) = scene.objects();
                render_binaural(&mut self.binaural, &mut self.binaural_rate, &layout,
                    &self.scratch, total_channels, samples_per_channel, Some((feeds, gains)))?
            } else {
                let pcm = scene.mix(&self.scratch);
                if mode == AV3A_RENDER_BINAURAL {
                    render_binaural(&mut self.binaural, &mut self.binaural_rate,
                        &scene::output(layout.sample_rate), &pcm, 12, samples_per_channel, None)?
                } else {
                    DecodedFrame { channels: 12, samples_per_channel: samples_per_channel as u32, samples: pcm }
                }
            }
        } else if mode == AV3A_RENDER_BINAURAL {
            render_binaural(&mut self.binaural, &mut self.binaural_rate, &layout,
                &self.scratch, total_channels, samples_per_channel, None)?
        } else {
            DecodedFrame {
                channels: layout.channels,
                samples_per_channel: samples_per_channel as u32,
                samples: self.scratch.clone(),
            }
        };
        self.queue.push_back(decoded);
        Ok(())
    }
}

fn render_mode_name(mode: u32) -> &'static str {
    match mode {
        AV3A_RENDER_BINAURAL => "binaural",
        AV3A_RENDER_SPEAKERS => "speakers",
        _ => "native",
    }
}

fn speaker_layout_name(layout: Av3aRuntimeLayout) -> Option<&'static str> {
    if layout.profile != 0 {
        return None;
    }
    match layout.channel_config {
        0 => Some("mono"),
        1 => Some("stereo"),
        2 => Some("5.1"),
        3 => Some("7.1"),
        6 => Some("4.0"),
        7 => Some("5.1.2"),
        8 => Some("5.1.4"),
        9 => Some("7.1.2"),
        10 => Some("7.1.4"),
        _ => None,
    }
}

fn binaural_supported(layout: &Av3aRuntimeLayout) -> bool {
    scene::supported(layout) || (layout.profile == 0 && channel_positions(layout).is_some())
}

fn speakers_supported(layout: &Av3aRuntimeLayout) -> bool {
    scene::supported(layout) || (layout.profile == 0 && layout.channels == 12 && layout.channel_config == 10)
}

/// 返回每个输入声道的 ADM 笛卡尔坐标与是否直通双耳。
fn channel_positions(layout: &Av3aRuntimeLayout) -> Option<Vec<([f64; 3], bool)>> {
    if layout.profile != 0 {
        return None;
    }
    let positions: &[([f64; 3], bool)] = match layout.channel_config {
        0 => &[([0.0, 1.0, 0.0], false)],
        1 => &[
            ([-1.0, 1.0, 0.0], false),
            ([1.0, 1.0, 0.0], false),
        ],
        2 => &[
            ([-1.0, 1.0, 0.0], false),
            ([1.0, 1.0, 0.0], false),
            ([0.0, 1.0, 0.0], false),
            ([0.0, 0.0, 0.0], true),
            ([-1.0, -1.0, 0.0], false),
            ([1.0, -1.0, 0.0], false),
        ],
        3 => &[
            ([-1.0, 1.0, 0.0], false),
            ([1.0, 1.0, 0.0], false),
            ([0.0, 1.0, 0.0], false),
            ([0.0, 0.0, 0.0], true),
            ([-1.0, -1.0, 0.0], false),
            ([1.0, -1.0, 0.0], false),
            ([-1.0, 0.0, 0.0], false),
            ([1.0, 0.0, 0.0], false),
        ],
        6 => &[
            ([-1.0, 1.0, 0.0], false),
            ([1.0, 1.0, 0.0], false),
            ([0.0, 1.0, 0.0], false),
            ([0.0, -1.0, 0.0], false),
        ],
        7 => &[
            ([-1.0, 1.0, 0.0], false),
            ([1.0, 1.0, 0.0], false),
            ([0.0, 1.0, 0.0], false),
            ([0.0, 0.0, 0.0], true),
            ([-1.0, -1.0, 0.0], false),
            ([1.0, -1.0, 0.0], false),
            ([-1.0, 0.0, 1.0], false),
            ([1.0, 0.0, 1.0], false),
        ],
        8 => &[
            ([-1.0, 1.0, 0.0], false),
            ([1.0, 1.0, 0.0], false),
            ([0.0, 1.0, 0.0], false),
            ([0.0, 0.0, 0.0], true),
            ([-1.0, -1.0, 0.0], false),
            ([1.0, -1.0, 0.0], false),
            ([-1.0, 1.0, 1.0], false),
            ([1.0, 1.0, 1.0], false),
            ([-1.0, -1.0, 1.0], false),
            ([1.0, -1.0, 1.0], false),
        ],
        9 => &[
            ([-1.0, 1.0, 0.0], false),
            ([1.0, 1.0, 0.0], false),
            ([0.0, 1.0, 0.0], false),
            ([0.0, 0.0, 0.0], true),
            ([-1.0, -1.0, 0.0], false),
            ([1.0, -1.0, 0.0], false),
            ([-1.0, 0.0, 0.0], false),
            ([1.0, 0.0, 0.0], false),
            ([-1.0, 0.0, 1.0], false),
            ([1.0, 0.0, 1.0], false),
        ],
        10 => &[
            ([-1.0, 1.0, 0.0], false),
            ([1.0, 1.0, 0.0], false),
            ([0.0, 1.0, 0.0], false),
            ([0.0, 0.0, 0.0], true),
            ([-1.0, -1.0, 0.0], false),
            ([1.0, -1.0, 0.0], false),
            ([-1.0, 0.0, 0.0], false),
            ([1.0, 0.0, 0.0], false),
            ([-1.0, 1.0, 1.0], false),
            ([1.0, 1.0, 1.0], false),
            ([-1.0, -1.0, 1.0], false),
            ([1.0, -1.0, 1.0], false),
        ],
        _ => return None,
    };
    (positions.len() == layout.channels as usize).then(|| positions.to_vec())
}

fn render_binaural(
    renderer: &mut Option<BinauralRenderer>,
    renderer_rate: &mut u32,
    layout: &Av3aRuntimeLayout,
    pcm: &[f32],
    channels: usize,
    samples_per_channel: usize,
    objects: Option<(&[([f64; 3], bool)], &[f32])>,
) -> Result<DecodedFrame, String> {
    let feeds = match objects { Some((feeds,_)) => Some(feeds.to_vec()), None => channel_positions(layout) }
        .ok_or_else(|| "当前 AV3A 声道布局不支持双耳渲染".to_owned())?;
    if renderer.is_none() || *renderer_rate != layout.sample_rate {
        *renderer = Some(BinauralRenderer::new(layout.sample_rate));
        *renderer_rate = layout.sample_rate;
    }
    let positions: Vec<[f64; 3]> = feeds.iter().map(|feed| feed.0).collect();
    let direct: Vec<bool> = feeds.iter().map(|feed| feed.1).collect();
    let gains: Vec<_> = (0..channels).map(|i| ChannelGain::flat(objects.map_or(1.0, |(_, gains)| gains[i]))).collect();
    let params = BinauralFrameParams {
        head_pose: HeadPose::identity(),
        unit_scale_m: 1.0,
        head_radius_m: 0.0875,
        reflections: BinauralReflections::default(),
        reverb: BinauralReverb::default(),
        air_absorption: true,
        hrir_update_lattice: HrirUpdateLattice::Exact,
    };
    let mut output = vec![0.0_f32; samples_per_channel * 2];
    renderer
        .as_mut()
        .expect("双耳渲染器已初始化")
        .render_frame(
            pcm,
            channels,
            samples_per_channel,
            &params,
            &positions,
            &gains,
            &direct,
            None,
            &mut output,
        );
    Ok(DecodedFrame {
        channels: 2,
        samples_per_channel: samples_per_channel as u32,
        samples: output,
    })
}

fn layout_from_header(header: &FrameHeader) -> Av3aRuntimeLayout {
    Av3aRuntimeLayout {
        channels: u32::from(header.channels),
        bed_channels: u32::from(header.bed_channels),
        sample_rate: header.sample_rate,
        bitrate: header.bitrate,
        profile: match header.profile {
            CodecProfile::ChannelBased => 0,
            CodecProfile::Mixed => 1,
            CodecProfile::Hoa => 2,
        },
        channel_config: header
            .channel_config
            .map_or(u32::MAX, |config| u32::from(config.index())),
        objects: u32::from(header.objects),
        has_lfe: u32::from(header.has_lfe),
    }
}

fn allowed_channels(
    metadata: Option<&FrameMetadata>,
    static_metadata: &StaticMetadata,
    layout: Av3aRuntimeLayout,
    content_id: u8,
) -> Option<Vec<bool>> {
    if layout.profile != 1 {
        return None;
    }
    let content = static_metadata
        .basic
        .contents
        .iter()
        .find(|content| content.index == content_id)?;
    let mut allowed_objects = HashSet::new();
    for id in content.object_references.iter().copied() {
        allowed_objects.insert(id);
    }
    for group in content.complementary_object_groups.iter() {
        for id in group.object_references.iter().copied() {
            allowed_objects.insert(id);
        }
    }
    if allowed_objects.is_empty() {
        return None;
    }

    let total_channels = layout.channels as usize;
    let bed_channels = (layout.bed_channels as usize).min(total_channels);
    let mut allowed = vec![false; total_channels];
    for channel in 0..bed_channels {
        allowed[channel] = true;
    }

    // 动态列表可以重排。对象归属取自静态包的声道引用。
    let mut mapped = false;
    for object in static_metadata.basic.objects.iter() {
        for pack in static_metadata.basic.packs.iter().filter(|p| {
            object.pack_references.iter().any(|id| *id == p.index)
        }) {
            for channel in pack.channels.iter() {
                let i = usize::from(channel.transformed_channel_reference.unwrap_or(channel.channel_index));
                if i >= bed_channels && i < total_channels {
                    mapped = true;
                    allowed[i] |= allowed_objects.contains(&object.index) && !object.muted;
                }
            }
        }
    }
    if let Some(dynamic) = metadata.and_then(FrameMetadata::dynamic_metadata) {
        for obj in dynamic.objects.iter() {
            let i = usize::from(obj.transport_channel_reference);
            if obj.muted && i >= bed_channels && i < total_channels {
                allowed[i] = false;
            }
        }
    }
    mapped.then_some(allowed)
}

fn zero_disallowed_channels(
    samples: &mut [f32],
    channels: usize,
    samples_per_channel: usize,
    allowed: &[bool],
) {
    for sample in 0..samples_per_channel {
        let base = sample * channels;
        for channel in 0..channels {
            if !allowed[channel] {
                samples[base + channel] = 0.0;
            }
        }
    }
}

fn object_name(bytes: Option<[u8; 24]>) -> Option<String> {
    let bytes = bytes?;
    let end = bytes.iter().position(|byte| *byte == 0).unwrap_or(bytes.len());
    if end == 0 {
        return None;
    }
    let text = String::from_utf8_lossy(&bytes[..end]).into_owned();
    (!text.is_empty()).then_some(text)
}

fn json_escape(value: &str) -> String {
    let mut out = String::with_capacity(value.len());
    for character in value.chars() {
        match character {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            character if character.is_control() => {
                let _ = write!(out, "\\u{:04x}", character as u32);
            }
            character => out.push(character),
        }
    }
    out
}

fn copy_error(message: &str, buffer: *mut c_char, buffer_size: usize) {
    if buffer.is_null() || buffer_size == 0 {
        return;
    }
    let bytes = message.as_bytes();
    let mut length = bytes.len().min(buffer_size - 1);
    while length > 0 && !message.is_char_boundary(length) {
        length -= 1;
    }
    unsafe {
        ptr::copy_nonoverlapping(bytes.as_ptr(), buffer.cast::<u8>(), length);
        *buffer.add(length) = 0;
    }
}

fn report_error(
    runtime: *mut Av3aRuntime,
    message: String,
    buffer: *mut c_char,
    buffer_size: usize,
) -> i32 {
    if let Some(runtime) = unsafe { runtime.as_mut() } {
        runtime.last_error = message.clone();
    }
    copy_error(&message, buffer, buffer_size);
    -1
}

#[unsafe(no_mangle)]
pub extern "C" fn av3a_runtime_abi_version() -> u32 {
    AV3A_RUNTIME_ABI_VERSION
}

#[unsafe(no_mangle)]
pub extern "C" fn av3a_runtime_create() -> *mut Av3aRuntime {
    Box::into_raw(Box::new(Av3aRuntime::new()))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn av3a_runtime_destroy(runtime: *mut Av3aRuntime) {
    if !runtime.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| unsafe {
            drop(Box::from_raw(runtime));
        }));
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn av3a_runtime_set_policy(
    runtime: *mut Av3aRuntime,
    content_id: i32,
    render_mode: u32,
) -> i32 {
    let Some(runtime) = (unsafe { runtime.as_mut() }) else {
        return -1;
    };
    match runtime.set_policy(content_id, render_mode) {
        Ok(()) => 0,
        Err(message) => {
            runtime.last_error = message;
            -1
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn av3a_runtime_feed(
    runtime: *mut Av3aRuntime,
    data: *const u8,
    length: usize,
    error_buffer: *mut c_char,
    error_buffer_size: usize,
) -> i32 {
    if runtime.is_null() || (data.is_null() && length != 0) {
        return report_error(runtime, "AV3A 输入参数无效".to_owned(), error_buffer, error_buffer_size);
    }
    let input = if length == 0 {
        &[][..]
    } else {
        unsafe { slice::from_raw_parts(data, length) }
    };
    let result = catch_unwind(AssertUnwindSafe(|| {
        let runtime = unsafe { runtime.as_mut().expect("空指针已拒绝") };
        runtime.feed(input)
    }));
    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => report_error(runtime, message, error_buffer, error_buffer_size),
        Err(_) => report_error(
            runtime,
            "AV3A 解码线程发生内部异常".to_owned(),
            error_buffer,
            error_buffer_size,
        ),
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn av3a_runtime_pop(
    runtime: *mut Av3aRuntime,
    output: *mut f32,
    capacity_samples: usize,
    out_channels: *mut u32,
    out_samples_per_channel: *mut u32,
    error_buffer: *mut c_char,
    error_buffer_size: usize,
) -> i32 {
    if runtime.is_null() || output.is_null() || out_channels.is_null() || out_samples_per_channel.is_null() {
        return report_error(runtime, "AV3A 输出指针无效".to_owned(), error_buffer, error_buffer_size);
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let runtime = unsafe { runtime.as_mut().expect("空指针已拒绝") };
        let output = unsafe { slice::from_raw_parts_mut(output, capacity_samples) };
        runtime.pop(output)
    }));
    match result {
        Ok(Ok(Some((channels, samples_per_channel)))) => {
            unsafe {
                *out_channels = channels;
                *out_samples_per_channel = samples_per_channel;
            }
            1
        }
        Ok(Ok(None)) => 0,
        Ok(Err(message)) => report_error(runtime, message, error_buffer, error_buffer_size),
        Err(_) => report_error(
            runtime,
            "AV3A 输出线程发生内部异常".to_owned(),
            error_buffer,
            error_buffer_size,
        ),
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn av3a_runtime_get_layout(
    runtime: *mut Av3aRuntime,
    output: *mut Av3aRuntimeLayout,
) -> i32 {
    if runtime.is_null() || output.is_null() {
        return -1;
    }
    let Some(runtime) = (unsafe { runtime.as_ref() }) else {
        return 0;
    };
    let Some(mut layout) = runtime.layout() else {
        return 0;
    };
    // C 侧按输出声卡布局建立 mp_chmap。双耳模式对外报告立体声输出。
    if runtime.effective_render_mode() == AV3A_RENDER_BINAURAL {
        layout.channels = 2;
        layout.bed_channels = 2;
        layout.profile = 0;
        layout.channel_config = 1;
        layout.objects = 0;
        layout.has_lfe = 0;
    } else if runtime.effective_render_mode() == AV3A_RENDER_SPEAKERS {
        layout = Av3aRuntimeLayout { bitrate: layout.bitrate, ..scene::output(layout.sample_rate) };
    }
    unsafe {
        *output = layout;
    }
    1
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn av3a_runtime_reset(
    runtime: *mut Av3aRuntime,
    error_buffer: *mut c_char,
    error_buffer_size: usize,
) -> i32 {
    if runtime.is_null() {
        return report_error(runtime, "AV3A 运行库为空".to_owned(), error_buffer, error_buffer_size);
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let runtime = unsafe { runtime.as_mut().expect("空指针已拒绝") };
        runtime.reset()
    }));
    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => report_error(runtime, message, error_buffer, error_buffer_size),
        Err(_) => report_error(
            runtime,
            "AV3A 复位发生内部异常".to_owned(),
            error_buffer,
            error_buffer_size,
        ),
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn av3a_runtime_flush(
    runtime: *mut Av3aRuntime,
    error_buffer: *mut c_char,
    error_buffer_size: usize,
) -> i32 {
    if runtime.is_null() {
        return -1;
    }
    let result = catch_unwind(AssertUnwindSafe(|| {
        let runtime = unsafe { runtime.as_mut().expect("空指针已拒绝") };
        runtime.flush()
    }));
    match result {
        Ok(Ok(())) => 0,
        Ok(Err(message)) => report_error(runtime, message, error_buffer, error_buffer_size),
        Err(_) => report_error(
            runtime,
            "AV3A 刷新发生内部异常".to_owned(),
            error_buffer,
            error_buffer_size,
        ),
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn av3a_runtime_content_info(
    runtime: *mut Av3aRuntime,
    buffer: *mut c_char,
    buffer_size: usize,
) -> i32 {
    let Some(runtime) = (unsafe { runtime.as_ref() }) else {
        return -1;
    };
    let json = match catch_unwind(AssertUnwindSafe(|| runtime.content_info_json())) {
        Ok(json) => json,
        Err(_) => return -1,
    };
    let required = json.len() + 1;
    if buffer.is_null() || buffer_size == 0 {
        return i32::try_from(required).unwrap_or(i32::MAX);
    }
    if buffer_size < required {
        return i32::try_from(required).unwrap_or(i32::MAX);
    }
    unsafe {
        ptr::copy_nonoverlapping(json.as_ptr(), buffer.cast::<u8>(), json.len());
        *buffer.add(json.len()) = 0;
    }
    i32::try_from(required).unwrap_or(i32::MAX)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::path::PathBuf;

    fn overlay_root() -> PathBuf {
        PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("..")
    }

    fn read_wav_s16(bytes: &[u8]) -> (u16, u32, Vec<i16>) {
        assert_eq!(&bytes[0..4], b"RIFF");
        assert_eq!(&bytes[8..12], b"WAVE");
        let mut offset = 12;
        let mut channels = 0_u16;
        let mut sample_rate = 0_u32;
        let mut payload = Vec::new();
        while offset + 8 <= bytes.len() {
            let kind = &bytes[offset..offset + 4];
            let size = u32::from_le_bytes(bytes[offset + 4..offset + 8].try_into().unwrap()) as usize;
            let body = &bytes[offset + 8..offset + 8 + size];
            if kind == b"fmt " {
                channels = u16::from_le_bytes(body[2..4].try_into().unwrap());
                sample_rate = u32::from_le_bytes(body[4..8].try_into().unwrap());
            } else if kind == b"data" {
                payload = body
                    .chunks_exact(2)
                    .map(|chunk| i16::from_le_bytes([chunk[0], chunk[1]]))
                    .collect();
            }
            offset += 8 + size + (size & 1);
        }
        (channels, sample_rate, payload)
    }

    #[test]
    fn runtime_api_rejects_invalid_policy() {
        let mut runtime = Av3aRuntime::new();
        assert!(runtime.set_policy(-2, AV3A_RENDER_NATIVE).is_err());
        assert!(runtime.set_policy(-1, 99).is_err());
        assert!(runtime.set_policy(3, AV3A_RENDER_NATIVE).is_ok());
        let parsed = runtime.content_info_json();
        assert!(parsed.contains("\"selected\":3"));
        assert!(parsed.contains("\"status\":\"no-metadata\""));
    }

    #[test]
    fn fixed_sample_matches_c_reference_within_two_lsbs() {
        let root = overlay_root();
        let input = fs::read(root.join("fate/samples/av3a-ref8.av3a")).expect("固定 AV3A 样例存在");
        let reference =
            fs::read(root.join("fate/ref/av3a-ref8-yaoplayer.wav")).expect("参考 WAV 存在");
        let (reference_channels, reference_rate, reference_pcm) = read_wav_s16(&reference);

        let mut runtime = Av3aRuntime::new();
        for chunk in input.chunks(97) {
            runtime.feed(chunk).expect("增量输入应可解码");
        }
        runtime.flush().expect("完整流应无尾随半帧");

        assert_eq!(reference_channels, 12);
        assert_eq!(reference_rate, 44_100);
        let mut decoded = Vec::new();
        let mut scratch = vec![0.0_f32; 16 * 2048];
        while let Some((channels, samples_per_channel)) = runtime.pop(&mut scratch).unwrap() {
            assert_eq!(channels, 12);
            assert_eq!(samples_per_channel, 1024);
            let length = (channels * samples_per_channel) as usize;
            decoded.extend_from_slice(&scratch[..length]);
        }
        assert_eq!(decoded.len(), reference_pcm.len());

        let mut max_delta = 0_i32;
        for (index, (actual, expected)) in decoded.iter().zip(reference_pcm.iter()).enumerate() {
            let converted = (actual * FLOAT_FULL_SCALE)
                .round()
                .clamp(i16::MIN as f32, i16::MAX as f32) as i32;
            let delta = (converted - i32::from(*expected)).abs();
            max_delta = max_delta.max(delta);
            assert!(
                delta <= 2,
                "PCM 偏差超过 2 LSB：样本 {index}，实际 {converted}，参考 {expected}"
            );
        }
        assert!(max_delta <= 2);
    }

    fn decode_with_mode(input: &[u8], mode: u32) -> Vec<DecodedFrame> {
        let mut runtime = Av3aRuntime::new();
        runtime.set_policy(-1, mode).unwrap();
        for chunk in input.chunks(97) {
            runtime.feed(chunk).unwrap();
        }
        runtime.flush().unwrap();
        let mut frames = Vec::new();
        let mut scratch = vec![0.0_f32; 16 * 2048];
        while let Some((channels, samples_per_channel)) =
            runtime.pop(&mut scratch).unwrap()
        {
            frames.push(DecodedFrame {
                channels,
                samples_per_channel,
                samples: scratch[..(channels * samples_per_channel) as usize].to_vec(),
            });
        }
        frames
    }

    fn pcm16_bytes(frames: &[DecodedFrame]) -> Vec<u8> {
        let mut bytes = Vec::new();
        for frame in frames {
            for sample in &frame.samples {
                let value = (sample * 32768.0)
                    .round()
                    .clamp(i16::MIN as f32, i16::MAX as f32) as i16;
                bytes.extend_from_slice(&value.to_le_bytes());
            }
        }
        bytes
    }

    #[test]
    fn speakers_mode_preserves_714_channel_bed() {
        let root = overlay_root();
        let input = fs::read(root.join("fate/samples/av3a-ref8.av3a")).unwrap();
        let reference =
            fs::read(root.join("fate/ref/av3a-ref8-yaoplayer.wav")).unwrap();
        let (_, _, pcm) = read_wav_s16(&reference);
        let frames = decode_with_mode(&input, AV3A_RENDER_SPEAKERS);
        assert_eq!(frames.len(), 8);
        assert!(frames.iter().all(|frame| frame.channels == 12));
        let actual: Vec<i16> = pcm16_bytes(&frames)
            .chunks_exact(2)
            .map(|bytes| i16::from_le_bytes([bytes[0], bytes[1]]))
            .collect();
        let max_delta = actual
            .iter()
            .zip(pcm.iter())
            .map(|(a, b)| (*a as i32 - *b as i32).abs())
            .max()
            .unwrap();
        assert!(max_delta <= 2);
    }

    #[test]
    fn binaural_mode_matches_upstream_measured_hrtf_reference() {
        let root = overlay_root();
        let input = fs::read(root.join("fate/samples/av3a-ref8.av3a")).unwrap();
        let reference =
            fs::read(root.join("fate/ref/av3a-ref8-binaural-hrtf.pcm")).unwrap();
        let frames = decode_with_mode(&input, AV3A_RENDER_BINAURAL);
        assert_eq!(frames.len(), 8);
        assert!(frames
            .iter()
            .all(|frame| frame.channels == 2 && frame.samples_per_channel == 1024));
        let actual = pcm16_bytes(&frames);
        assert_eq!(actual, reference);
        let left: Vec<i16> = frames
            .iter()
            .flat_map(|frame| frame.samples.chunks_exact(2).map(|pair| pair[0]))
            .map(|sample| (sample * 32768.0).round() as i16)
            .collect();
        let right: Vec<i16> = frames
            .iter()
            .flat_map(|frame| frame.samples.chunks_exact(2).map(|pair| pair[1]))
            .map(|sample| (sample * 32768.0).round() as i16)
            .collect();
        assert!(left.iter().any(|sample| *sample != 0));
        assert!(left != right, "双耳输出必须保留耳间差异");
    }
}
