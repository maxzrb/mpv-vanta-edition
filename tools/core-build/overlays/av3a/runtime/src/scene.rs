use super::{channel_positions, Av3aRuntimeLayout};
use avs3a::metadata::{
    DynamicObjectExtent, DynamicObjectPosition, FrameMetadata, MetadataGainUnit, StaticMetadata,
};
use omniphony_renderer::spatial_vbap::{VbapPanner, VbapScratch};

type Feed = ([f64; 3], bool);
type Gains = [f32; 12];

pub(super) fn output(rate: u32) -> Av3aRuntimeLayout {
    Av3aRuntimeLayout {
        channels: 12,
        bed_channels: 12,
        sample_rate: rate,
        channel_config: 10,
        has_lfe: 1,
        ..Default::default()
    }
}

pub(super) fn supported(layout: &Av3aRuntimeLayout) -> bool {
    match layout.profile {
        1 => {
            layout.objects > 0
                && layout.channels == layout.objects + layout.bed_channels
                && (layout.bed_channels == 0 || channel_positions(&bed(*layout)).is_some())
        }
        2 => matches!(layout.channels, 4 | 9 | 16),
        _ => false,
    }
}
fn bed(mut l: Av3aRuntimeLayout) -> Av3aRuntimeLayout {
    l.profile = 0;
    l.channels = l.bed_channels;
    l
}

// ADM 正方位角指左侧，渲染坐标的正 X 指右侧。
fn cartesian(p: DynamicObjectPosition) -> [f32; 3] {
    match p {
        DynamicObjectPosition::Cartesian { x, y, z } => [x, y, z],
        DynamicObjectPosition::Polar {
            azimuth,
            elevation,
            distance,
        } => {
            let (sa, ca) = azimuth.to_radians().sin_cos();
            let (se, ce) = elevation.to_radians().sin_cos();
            [-sa * ce * distance, ca * ce * distance, se * distance]
        }
    }
}

// 实球谐函数的排列和相位对应 AVS3-P3 的 third_order_basis。
// 基函数统一除以零阶系数，阶间能量比例保持不变。
fn basis([right, x, z]: [f32; 3]) -> [f32; 16] {
    let y = -right;
    let k = 3f32.sqrt();
    let b = 15f32.sqrt();
    let c = (35f32 / 8.).sqrt();
    let d = (21f32 / 8.).sqrt();
    [
        1.,
        k * y,
        k * z,
        k * x,
        b * x * y,
        b * y * z,
        5f32.sqrt() * (3. * z * z - 1.) / 2.,
        b * x * z,
        b * (x * x - y * y) / 2.,
        c * y * (3. * x * x - y * y),
        105f32.sqrt() * x * y * z,
        d * y * (5. * z * z - 1.),
        7f32.sqrt() * z * (5. * z * z - 3.) / 2.,
        d * x * (5. * z * z - 1.),
        105f32.sqrt() * (x * x - y * y) * z / 2.,
        c * x * (x * x - 3. * y * y),
    ]
}

pub(super) struct Scene {
    panner: VbapPanner,
    scratch: VbapScratch,
    feeds: Vec<Feed>,
    matrix: Vec<Gains>,
    previous: Vec<Gains>,
    positions: Vec<Feed>,
    volumes: Vec<f32>,
}
impl Scene {
    pub fn new(layout: Av3aRuntimeLayout) -> Result<Self, String> {
        let feeds = channel_positions(&output(layout.sample_rate)).unwrap();
        let angles: Vec<_> = feeds
            .iter()
            .filter(|f| !f.1)
            .map(|([x, y, z], _)| {
                [
                    x.atan2(*y).to_degrees() as f32,
                    z.atan2(x.hypot(*y)).to_degrees() as f32,
                ]
            })
            .collect();
        let panner = VbapPanner::new(&angles, 1, 1, 0., Default::default())?;
        let scratch = panner.new_scratch();
        let n = layout.channels as usize;
        let mut scene = Self {
            panner,
            scratch,
            feeds,
            matrix: vec![[0.; 12]; n],
            previous: vec![],
            positions: vec![([0., 1., 0.], false); n],
            volumes: vec![1.; n],
        };
        if layout.profile == 2 {
            scene.hoa_matrix();
        } else {
            for (i, feed) in channel_positions(&bed(layout))
                .unwrap_or_default()
                .into_iter()
                .enumerate()
            {
                scene.positions[i] = feed;
                if let Some(j) = scene.feeds.iter().position(|f| *f == feed) {
                    scene.matrix[i][j] = 1.;
                } else {
                    scene.matrix[i] = scene.pan(feed.0.map(|v| v as f32), 0.);
                }
            }
            // 无坐标的对象保留为居中声源，收到对象事件后按轨道引用独立更新。
            for row in &mut scene.matrix[layout.bed_channels as usize..] {
                row[2] = 1.;
            }
        }
        Ok(scene)
    }
    fn pan(&mut self, [x, y, z]: [f32; 3], spread: f32) -> Gains {
        let mut out = [0.; 12];
        let mut g = [0.; 11];
        self.panner
            .gains_cartesian_into(x, y, z, spread, &mut self.scratch, &mut g);
        out[..3].copy_from_slice(&g[..3]);
        out[4..].copy_from_slice(&g[3..]);
        out
    }
    fn hoa_matrix(&mut self) {
        // AllRAD 球面积分。四点 Gauss-Legendre 和八个方位覆盖三阶球谐，
        // 每帧的声场运动由输入系数本身决定，重用固定扬声器解码矩阵。
        for (z, w) in [
            (-0.8611363f32, 0.34785485),
            (-0.33998105, 0.65214515),
            (0.33998105, 0.65214515),
            (0.8611363, 0.34785485),
        ] {
            let r = (1. - z * z).sqrt();
            for i in 0..8 {
                let (sa, ca) = (i as f32 * std::f32::consts::FRAC_PI_4).sin_cos();
                let dir = [-sa * r, ca * r, z];
                let gain = self.pan(dir, 0.);
                for (row, k) in self.matrix.iter_mut().zip(basis(dir)) {
                    for (v, g) in row.iter_mut().zip(gain) {
                        *v += k * g * w / 16.;
                    }
                }
            }
        }
    }
    pub fn update(
        &mut self,
        l: Av3aRuntimeLayout,
        meta: Option<&FrameMetadata>,
        st: Option<&StaticMetadata>,
    ) {
        let Some(dynamic) = meta.and_then(FrameMetadata::dynamic_metadata) else {
            return;
        };
        for obj in dynamic.objects.iter() {
            let i = obj.transport_channel_reference as usize;
            if i < l.bed_channels as usize || i >= self.matrix.len() {
                continue;
            }
            let owner = st.and_then(|m| {
                m.basic.objects.iter().find(|v| {
                    v.pack_references.iter().any(|id| {
                        m.basic.packs.iter().any(|p| {
                            p.index == *id
                                && p.channels.iter().any(|c| {
                                    c.transformed_channel_reference.unwrap_or(c.channel_index)
                                        as usize
                                        == i
                                })
                        })
                    })
                })
            });
            let mut volume = owner.and_then(|v| v.gain).map_or(1., |g| match g.unit {
                MetadataGainUnit::Linear => g.value,
                MetadataGainUnit::Decibels => 10f32.powf(g.value / 20.),
            });
            if obj.muted || owner.is_some_and(|v| v.muted) {
                volume = 0.;
            }
            if let Some(v) = obj.level1 {
                let p = cartesian(v.position);
                self.positions[i].0 = p.map(f64::from);
                volume *= v.gain.unwrap_or(1.);
                let spread = match v.extent {
                    Some(DynamicObjectExtent::Polar { width, height, .. }) => {
                        width.max(height) / 360.
                    }
                    Some(DynamicObjectExtent::Cartesian {
                        width_x,
                        height_y,
                        depth_z,
                    }) => width_x.max(height_y).max(depth_z),
                    None => 0.,
                }
                .max(v.diffuse.unwrap_or(0.))
                .clamp(0., 1.);
                self.matrix[i] = self.pan(p, spread).map(|g| g * volume);
                if v.jump_position && !self.previous.is_empty() {
                    self.previous[i] = self.matrix[i];
                }
            } else if volume == 0. {
                self.matrix[i] = [0.; 12];
            }
            self.volumes[i] = volume;
        }
    }
    pub fn mix(&mut self, pcm: &[f32]) -> Vec<f32> {
        let n = self.matrix.len();
        let count = pcm.len() / n;
        if self.previous.is_empty() {
            self.previous.clone_from(&self.matrix);
        }
        let mut out = vec![0.; count * 12];
        for (i, (row, old)) in self.matrix.iter().zip(&self.previous).enumerate() {
            for j in 0..12 {
                if row[j] == 0. && old[j] == 0. {
                    continue;
                }
                let step = (row[j] - old[j]) / count as f32;
                for (k, frame) in out.chunks_exact_mut(12).enumerate() {
                    frame[j] += pcm[k * n + i] * (old[j] + (k + 1) as f32 * step);
                }
            }
        }
        self.previous.clone_from(&self.matrix);
        out
    }
    pub fn objects(&self) -> (&[Feed], &[f32]) {
        (&self.positions, &self.volumes)
    }
}
