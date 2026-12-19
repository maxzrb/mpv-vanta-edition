#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成 TV-led 覆盖层的 FATE 输入样例与独立参考输出。

参考值由本脚本按 ETSI GS CCM 001 元数据布局、MPEG-2 CRC-32 和
HLSL 着色器的整数公式独立推导，不调用待测 DLL。
"""

from __future__ import annotations

import ctypes
import hashlib
import math
import struct
from pathlib import Path


class AVRational(ctypes.Structure):
    _fields_ = [("num", ctypes.c_int), ("den", ctypes.c_int)]


class AVCIExy(ctypes.Structure):
    _fields_ = [("x", AVRational), ("y", AVRational)]


class AVPrimaryCoefficients(ctypes.Structure):
    _fields_ = [("r", AVCIExy), ("g", AVCIExy), ("b", AVCIExy)]


class AVColorPrimariesDesc(ctypes.Structure):
    _fields_ = [
        ("wp", AVCIExy),
        ("prim", AVPrimaryCoefficients),
    ]


class AVDOVIRpuDataHeader(ctypes.Structure):
    _fields_ = [
        ("rpu_type", ctypes.c_uint8),
        ("rpu_format", ctypes.c_uint16),
        ("vdr_rpu_profile", ctypes.c_uint8),
        ("vdr_rpu_level", ctypes.c_uint8),
        ("chroma_resampling_explicit_filter_flag", ctypes.c_uint8),
        ("coef_data_type", ctypes.c_uint8),
        ("coef_log2_denom", ctypes.c_uint8),
        ("vdr_rpu_normalized_idc", ctypes.c_uint8),
        ("bl_video_full_range_flag", ctypes.c_uint8),
        ("bl_bit_depth", ctypes.c_uint8),
        ("el_bit_depth", ctypes.c_uint8),
        ("vdr_bit_depth", ctypes.c_uint8),
        ("spatial_resampling_filter_flag", ctypes.c_uint8),
        ("el_spatial_resampling_filter_flag", ctypes.c_uint8),
        ("disable_residual_flag", ctypes.c_uint8),
        ("ext_mapping_idc_0_4", ctypes.c_uint8),
        ("ext_mapping_idc_5_7", ctypes.c_uint8),
    ]


class AVDOVIReshapingCurve(ctypes.Structure):
    _fields_ = [
        ("num_pivots", ctypes.c_uint8),
        ("pivots", ctypes.c_uint16 * 9),
        ("mapping_idc", ctypes.c_int * 8),
        ("poly_order", ctypes.c_uint8 * 8),
        ("poly_coef", (ctypes.c_int64 * 3) * 8),
        ("mmr_order", ctypes.c_uint8 * 8),
        ("mmr_constant", ctypes.c_int64 * 8),
        ("mmr_coef", ((ctypes.c_int64 * 7) * 3) * 8),
    ]


class AVDOVINLQParams(ctypes.Structure):
    _fields_ = [
        ("nlq_offset", ctypes.c_uint16),
        ("vdr_in_max", ctypes.c_uint64),
        ("linear_deadzone_slope", ctypes.c_uint64),
        ("linear_deadzone_threshold", ctypes.c_uint64),
    ]


class AVDOVIDataMapping(ctypes.Structure):
    _fields_ = [
        ("vdr_rpu_id", ctypes.c_uint8),
        ("mapping_color_space", ctypes.c_uint8),
        ("mapping_chroma_format_idc", ctypes.c_uint8),
        ("curves", AVDOVIReshapingCurve * 3),
        ("nlq_method_idc", ctypes.c_int),
        ("num_x_partitions", ctypes.c_uint32),
        ("num_y_partitions", ctypes.c_uint32),
        ("nlq", AVDOVINLQParams * 3),
        ("nlq_pivots", ctypes.c_uint16 * 2),
    ]


class AVDOVIColorMetadata(ctypes.Structure):
    _fields_ = [
        ("dm_metadata_id", ctypes.c_uint8),
        ("scene_refresh_flag", ctypes.c_uint8),
        ("ycc_to_rgb_matrix", AVRational * 9),
        ("ycc_to_rgb_offset", AVRational * 3),
        ("rgb_to_lms_matrix", AVRational * 9),
        ("signal_eotf", ctypes.c_uint16),
        ("signal_eotf_param0", ctypes.c_uint16),
        ("signal_eotf_param1", ctypes.c_uint16),
        ("signal_eotf_param2", ctypes.c_uint32),
        ("signal_bit_depth", ctypes.c_uint8),
        ("signal_color_space", ctypes.c_uint8),
        ("signal_chroma_format", ctypes.c_uint8),
        ("signal_full_range_flag", ctypes.c_uint8),
        ("source_min_pq", ctypes.c_uint16),
        ("source_max_pq", ctypes.c_uint16),
        ("source_diagonal", ctypes.c_uint16),
    ]


class AVDOVIDmLevel1(ctypes.Structure):
    _fields_ = [
        ("min_pq", ctypes.c_uint16),
        ("max_pq", ctypes.c_uint16),
        ("avg_pq", ctypes.c_uint16),
    ]


class AVDOVIDmLevel2(ctypes.Structure):
    _fields_ = [
        ("target_max_pq", ctypes.c_uint16),
        ("trim_slope", ctypes.c_uint16),
        ("trim_offset", ctypes.c_uint16),
        ("trim_power", ctypes.c_uint16),
        ("trim_chroma_weight", ctypes.c_uint16),
        ("trim_saturation_gain", ctypes.c_uint16),
        ("ms_weight", ctypes.c_int16),
    ]


class AVDOVIDmLevel3(ctypes.Structure):
    _fields_ = [
        ("min_pq_offset", ctypes.c_uint16),
        ("max_pq_offset", ctypes.c_uint16),
        ("avg_pq_offset", ctypes.c_uint16),
    ]


class AVDOVIDmLevel4(ctypes.Structure):
    _fields_ = [("anchor_pq", ctypes.c_uint16), ("anchor_power", ctypes.c_uint16)]


class AVDOVIDmLevel5(ctypes.Structure):
    _fields_ = [
        ("left_offset", ctypes.c_uint16),
        ("right_offset", ctypes.c_uint16),
        ("top_offset", ctypes.c_uint16),
        ("bottom_offset", ctypes.c_uint16),
    ]


class AVDOVIDmLevel6(ctypes.Structure):
    _fields_ = [
        ("max_luminance", ctypes.c_uint16),
        ("min_luminance", ctypes.c_uint16),
        ("max_cll", ctypes.c_uint16),
        ("max_fall", ctypes.c_uint16),
    ]


class AVDOVIDmLevel8(ctypes.Structure):
    _fields_ = [
        ("target_display_index", ctypes.c_uint8),
        ("trim_slope", ctypes.c_uint16),
        ("trim_offset", ctypes.c_uint16),
        ("trim_power", ctypes.c_uint16),
        ("trim_chroma_weight", ctypes.c_uint16),
        ("trim_saturation_gain", ctypes.c_uint16),
        ("ms_weight", ctypes.c_uint16),
        ("target_mid_contrast", ctypes.c_uint16),
        ("clip_trim", ctypes.c_uint16),
        ("saturation_vector_field", ctypes.c_uint8 * 6),
        ("hue_vector_field", ctypes.c_uint8 * 6),
    ]


class AVDOVIDmLevel9(ctypes.Structure):
    _fields_ = [
        ("source_primary_index", ctypes.c_uint8),
        ("source_display_primaries", AVColorPrimariesDesc),
    ]


class AVDOVIDmLevel10(ctypes.Structure):
    _fields_ = [
        ("target_display_index", ctypes.c_uint8),
        ("target_max_pq", ctypes.c_uint16),
        ("target_min_pq", ctypes.c_uint16),
        ("target_primary_index", ctypes.c_uint8),
        ("target_display_primaries", AVColorPrimariesDesc),
    ]


class AVDOVIDmLevel11(ctypes.Structure):
    _fields_ = [
        ("content_type", ctypes.c_uint8),
        ("whitepoint", ctypes.c_uint8),
        ("reference_mode_flag", ctypes.c_uint8),
        ("sharpness", ctypes.c_uint8),
        ("noise_reduction", ctypes.c_uint8),
        ("mpeg_noise_reduction", ctypes.c_uint8),
        ("frame_rate_conversion", ctypes.c_uint8),
        ("brightness", ctypes.c_uint8),
        ("color", ctypes.c_uint8),
    ]


class Dm254(ctypes.Structure):
    _fields_ = [("dm_mode", ctypes.c_uint8), ("dm_version_index", ctypes.c_uint8)]


class Dm255(ctypes.Structure):
    _fields_ = [
        ("dm_run_mode", ctypes.c_uint8),
        ("dm_run_version", ctypes.c_uint8),
        ("dm_debug", ctypes.c_uint8 * 4),
    ]


class AVDOVIDmUnion(ctypes.Union):
    _fields_ = [
        ("l1", AVDOVIDmLevel1),
        ("l2", AVDOVIDmLevel2),
        ("l3", AVDOVIDmLevel3),
        ("l4", AVDOVIDmLevel4),
        ("l5", AVDOVIDmLevel5),
        ("l6", AVDOVIDmLevel6),
        ("l8", AVDOVIDmLevel8),
        ("l9", AVDOVIDmLevel9),
        ("l10", AVDOVIDmLevel10),
        ("l11", AVDOVIDmLevel11),
        ("l254", Dm254),
        ("l255", Dm255),
    ]


class AVDOVIDmData(ctypes.Structure):
    _fields_ = [("level", ctypes.c_uint8), ("u", AVDOVIDmUnion)]


class AVDOVIMetadata(ctypes.Structure):
    _fields_ = [
        ("header_offset", ctypes.c_size_t),
        ("mapping_offset", ctypes.c_size_t),
        ("color_offset", ctypes.c_size_t),
        ("ext_block_offset", ctypes.c_size_t),
        ("ext_block_size", ctypes.c_size_t),
        ("num_ext_blocks", ctypes.c_int),
    ]


def align8(value: int) -> int:
    return (value + 7) & ~7


def make_blob(blocks: list[AVDOVIDmData],
              residual: bool = False,
              profile5: bool = False) -> bytes:
    header = AVDOVIRpuDataHeader()
    header.vdr_rpu_profile = 0 if profile5 else 1
    header.coef_log2_denom = 23
    header.bl_bit_depth = 10
    header.el_bit_depth = 10
    header.vdr_bit_depth = 12
    header.disable_residual_flag = 0 if residual else 1
    header.el_spatial_resampling_filter_flag = 1 if residual else 0
    header.bl_video_full_range_flag = 1 if profile5 else 0

    mapping = AVDOVIDataMapping()
    for curve in mapping.curves:
        curve.num_pivots = 2
        curve.pivots[0] = 0
        curve.pivots[1] = 1023
        curve.mapping_idc[0] = 0
        curve.poly_order[0] = 1
        curve.poly_coef[0][1] = 1 << header.coef_log2_denom
    mapping.nlq_method_idc = 0
    if residual:
        for nlq in mapping.nlq:
            nlq.nlq_offset = 512
            nlq.linear_deadzone_slope = 2048
            nlq.linear_deadzone_threshold = 0
            nlq.vdr_in_max = 1 << 20

    color = AVDOVIColorMetadata()
    ycc = [9574, 0, 13802, 9574, -1540, -5348, 9574, 17610, 0]
    lms = ([13000, 2500, 884, 1500, 13800, 1084, 700, 2000, 13684]
           if profile5 else
           [7222, 8771, 390, 2654, 12430, 1300, 0, 422, 15962])
    for index in range(9):
        color.ycc_to_rgb_matrix[index] = AVRational(ycc[index], 8192)
        color.rgb_to_lms_matrix[index] = AVRational(lms[index], 16384)
    color.ycc_to_rgb_offset[0] = AVRational(0, 1)
    color.ycc_to_rgb_offset[1] = AVRational(1, 2)
    color.ycc_to_rgb_offset[2] = AVRational(1, 2)
    color.scene_refresh_flag = 1
    color.signal_eotf = 65535
    color.signal_bit_depth = 12
    color.signal_color_space = 2 if profile5 else 0
    color.signal_full_range_flag = 1
    color.source_min_pq = 62
    color.source_max_pq = 3696
    color.source_diagonal = 42

    blob = bytearray(ctypes.sizeof(AVDOVIMetadata))
    root = AVDOVIMetadata()

    def append(value: ctypes.Structure) -> int:
        offset = align8(len(blob))
        blob.extend(b"\0" * (offset - len(blob)))
        raw = bytes(value)
        blob.extend(raw)
        return offset

    root.header_offset = append(header)
    root.mapping_offset = append(mapping)
    root.color_offset = append(color)
    root.ext_block_size = ctypes.sizeof(AVDOVIDmData)
    root.num_ext_blocks = len(blocks)
    root.ext_block_offset = align8(len(blob))
    blob.extend(b"\0" * (root.ext_block_offset - len(blob)))
    for block in blocks:
        blob.extend(bytes(block))
    blob[: ctypes.sizeof(AVDOVIMetadata)] = bytes(root)
    return bytes(blob)


def block(level: int) -> AVDOVIDmData:
    value = AVDOVIDmData()
    value.level = level
    return value


def make_l1() -> AVDOVIDmData:
    value = block(1)
    value.u.l1 = AVDOVIDmLevel1(12, 3079, 1024)
    return value


def make_l5(left: int, right: int, top: int, bottom: int) -> AVDOVIDmData:
    value = block(5)
    value.u.l5 = AVDOVIDmLevel5(left, right, top, bottom)
    return value


def parse_blob(data: bytes) -> tuple[AVDOVIMetadata, AVDOVIRpuDataHeader, AVDOVIDataMapping, AVDOVIColorMetadata, list[AVDOVIDmData]]:
    root = AVDOVIMetadata.from_buffer_copy(data)
    header = AVDOVIRpuDataHeader.from_buffer_copy(data[ root.header_offset : root.header_offset + ctypes.sizeof(AVDOVIRpuDataHeader) ])
    mapping = AVDOVIDataMapping.from_buffer_copy(data[ root.mapping_offset : root.mapping_offset + ctypes.sizeof(AVDOVIDataMapping) ])
    color = AVDOVIColorMetadata.from_buffer_copy(data[ root.color_offset : root.color_offset + ctypes.sizeof(AVDOVIColorMetadata) ])
    blocks: list[AVDOVIDmData] = []
    for index in range(root.num_ext_blocks):
        offset = root.ext_block_offset + index * root.ext_block_size
        blocks.append(AVDOVIDmData.from_buffer_copy(data[offset : offset + ctypes.sizeof(AVDOVIDmData)]))
    return root, header, mapping, color, blocks


def fixed(r: AVRational, bits: int, lo: int, hi: int) -> int:
    if r.den <= 0:
        raise ValueError("invalid rational")
    scaled = r.num * (1 << bits)
    if scaled % r.den:
        raise ValueError("inexact fixed point")
    value = scaled // r.den
    if not (lo <= value <= hi):
        raise ValueError("fixed point out of range")
    return value


def build_payload(dm: AVDOVIDmData) -> bytes:
    level = dm.level
    if level == 1:
        l1 = dm.u.l1
        return struct.pack(">HHH", l1.min_pq, l1.max_pq, l1.avg_pq)
    if level == 2:
        l2 = dm.u.l2
        return struct.pack(
            ">HHHHHHh",
            l2.target_max_pq,
            l2.trim_slope,
            l2.trim_offset,
            l2.trim_power,
            l2.trim_chroma_weight,
            l2.trim_saturation_gain,
            l2.ms_weight,
        )
    if level == 3:
        l3 = dm.u.l3
        return struct.pack(">HHH", l3.min_pq_offset, l3.max_pq_offset, l3.avg_pq_offset)
    if level == 4:
        l4 = dm.u.l4
        return struct.pack(">HH", l4.anchor_pq, l4.anchor_power)
    if level == 5:
        l5 = dm.u.l5
        return struct.pack(">HHHH", l5.left_offset, l5.right_offset, l5.top_offset, l5.bottom_offset)
    if level == 11:
        l11 = dm.u.l11
        return bytes([
            l11.content_type,
            ((l11.whitepoint & 0xF) << 4) | (0x08 if l11.reference_mode_flag else 0),
            0,
            0,
        ])
    if level == 254:
        l254 = dm.u.l254
        return bytes([l254.dm_mode, l254.dm_version_index])
    if level == 255:
        l255 = dm.u.l255
        return bytes([l255.dm_run_mode, l255.dm_run_version, *list(l255.dm_debug)])
    if level == 9:
        return bytes([dm.u.l9.source_primary_index])
    if level == 10:
        l10 = dm.u.l10
        return struct.pack(">BHHB", l10.target_display_index, l10.target_max_pq, l10.target_min_pq, l10.target_primary_index)
    raise ValueError(f"unsupported level {level}")


def serialize_display(data: bytes, cmv40_policy: int = 0, max_source_pq: int = 0) -> bytes:
    _, header, _, color, blocks = parse_blob(data)
    out = bytearray()
    out += bytes([0, color.scene_refresh_flag])
    for index in range(9):
        out += struct.pack(">h", fixed(color.ycc_to_rgb_matrix[index], 13, -32768, 32767))
    for index in range(3):
        out += struct.pack(">I", fixed(color.ycc_to_rgb_offset[index], 28, 0, 0xFFFFFFFF))
    for index in range(9):
        out += struct.pack(">h", fixed(color.rgb_to_lms_matrix[index], 14, -32768, 32767))
    out += struct.pack(
        ">HHHI",
        color.signal_eotf,
        color.signal_eotf_param0,
        color.signal_eotf_param1,
        color.signal_eotf_param2,
    )
    out += bytes([
        color.signal_bit_depth,
        color.signal_color_space,
        1,
        color.signal_full_range_flag,
    ])
    out += struct.pack(
        ">HHH",
        color.source_min_pq,
        color.source_max_pq,
        color.source_diagonal,
    )
    out += b"\0"

    kept = [dm for dm in blocks if dm.level != 6]
    has_level = lambda level: any(dm.level == level for dm in kept)
    has_l2 = has_level(2)
    has_l254 = has_level(254)
    append = (
        cmv40_policy == 2
        or (cmv40_policy in (1, 3) and not has_l2)
        or (cmv40_policy == 3 and max_source_pq > 0 and color.source_max_pq <= max_source_pq)
    )
    if not has_l254 and append:
        l3 = block(3)
        l3.u.l3 = AVDOVIDmLevel3(2048, 2048, 2048)
        l9 = block(9)
        l9.u.l9.source_primary_index = 0
        l11 = block(11)
        l11.u.l11.content_type = 1
        l254 = block(254)
        l254.u.l254.dm_version_index = 2
        kept.extend([l3, l9, l11, l254])

    def rank(dm: AVDOVIDmData) -> int:
        cm40 = dm.level == 3 or (8 <= dm.level <= 11) or dm.level == 254
        return dm.level + (256 if cm40 else 0)

    kept.sort(key=rank)
    written = 0
    for dm in kept:
        payload = build_payload(dm)
        out += struct.pack(">I", len(payload))
        out += bytes([dm.level])
        out += payload
        written += 1
    out[70] = written
    assert len(out) <= 512
    return bytes(out)


def crc32_mpeg2(data: bytes) -> int:
    crc = 0xFFFFFFFF
    for value in data:
        crc ^= value << 24
        for _ in range(8):
            crc = ((crc << 1) ^ 0x04C11DB7) & 0xFFFFFFFF if (crc & 0x80000000) else (crc << 1) & 0xFFFFFFFF
    return crc


def add_level5_zero(metadata: bytes) -> bytes:
    out = bytearray(metadata)
    count = out[70]
    pos = 71
    has_l5 = False
    for _ in range(count):
        length = struct.unpack(">I", out[pos : pos + 4])[0]
        if out[pos + 4] == 5:
            has_l5 = True
        pos += 5 + length
    if not has_l5:
        out += struct.pack(">IBHHHH", 8, 5, 0, 0, 0, 0)
        out[70] = count + 1
    return bytes(out)


def packetize(metadata: bytes, metadata_id: int = 0) -> list[bytes]:
    count = 1 if len(metadata) <= 119 else 1 + (len(metadata) - 119 + 120) // 121
    packets: list[bytes] = []
    pos = 0
    for index in range(count):
        packet = bytearray(128)
        if count == 1:
            packet[0] = 0x00
        elif index == 0:
            packet[0] = 0x40
        elif index == count - 1:
            packet[0] = 0xC0
        else:
            packet[0] = 0x80
        packet[1] = (metadata_id << 4) | metadata_id
        start = 3
        if index == 0:
            packet[3] = (len(metadata) >> 8) & 0xFF
            packet[4] = len(metadata) & 0xFF
            start = 5
        take = min(len(metadata) - pos, 124 - start)
        packet[start : start + take] = metadata[pos : pos + take]
        pos += take
        crc = crc32_mpeg2(bytes(packet[:124]))
        packet[124:128] = struct.pack(">I", crc)
        packets.append(bytes(packet))
    assert pos == len(metadata)
    return packets


def bits_payload(packets: list[bytes], bit_count: int) -> list[int]:
    bits: list[int] = []
    for p in range(bit_count):
        block_index = p // 3072
        b = p % 1024
        byte_index = block_index * 128 + b // 8
        bits.append((packets[byte_index // 128][byte_index % 128] >> (7 - b % 8)) & 1)
    return bits


def chroma_vertical(cb: list[list[int]], cr: list[list[int]], x: int, y: int, top_left: bool) -> int:
    rows = len(cb)

    def tap(row: int) -> int:
        clamped = max(0, min(rows - 1, row))
        return cr[clamped][x // 2] if (x & 1) else cb[clamped][x // 2]

    r = y // 2
    if top_left:
        if (y & 1) == 0:
            return tap(r)
        value = (
            22 * (tap(r - 3) + tap(r + 4))
            + 94 * (tap(r - 2) + tap(r + 3))
            - 524 * (tap(r - 1) + tap(r + 2))
            + 2456 * (tap(r) + tap(r + 1))
            + 2048
        ) >> 12
    elif (y & 1) == 0:
        value = (
            2 * tap(r - 3)
            - 12 * tap(r - 2)
            + 65 * tap(r - 1)
            + 222 * tap(r)
            - 25 * tap(r + 1)
            + 4 * tap(r + 2)
            + 128
        ) >> 8
    else:
        value = (
            4 * tap(r - 2)
            - 25 * tap(r - 1)
            + 222 * tap(r)
            + 65 * tap(r + 1)
            - 12 * tap(r + 2)
            + 2 * tap(r + 3)
            + 128
        ) >> 8
    return max(0, min(4095, value))


def pack_planes(y_plane: list[list[int]], cb_plane: list[list[int]], cr_plane: list[list[int]], metadata: bytes, top_left: bool = False) -> bytes:
    height = len(y_plane)
    width = len(y_plane[0])
    packets = packetize(metadata)
    bit_count = len(packets) * 3 * 128 * 8
    payload = bits_payload(packets, bit_count)
    output = bytearray()
    for y in range(height):
        for x in range(width):
            luma = y_plane[y][x]
            chroma = chroma_vertical(cb_plane, cr_plane, x, y, top_left)
            p = y * width + x
            if p < bit_count:
                chroma &= ~1
                parity = (luma.bit_count() + chroma.bit_count()) & 1
                chroma |= payload[p] ^ parity
            red = (chroma >> 4) & 0xFF
            green = (luma >> 4) & 0xFF
            blue = ((chroma & 0x0F) << 4) | (luma & 0x0F)
            output += bytes([red, green, blue, 0xFF])
    return bytes(output)


def residual_q16(code: int) -> int:
    d = code - 512
    if d == 0:
        return 0
    magnitude = abs(d)
    m = min((2 * magnitude - 1) * 2048, 2 * (1 << 20))
    q = 1 << (23 - 15)
    return m // q if d > 0 else -((m + q - 1) // q)


def el_vertical(plane: list[list[int]], luma: bool) -> list[list[int]]:
    in_h = len(plane)
    in_w = len(plane[0])
    out_h = in_h * 2
    result = [[0] * in_w for _ in range(out_h)]

    def row(x: int, r: int) -> int:
        return plane[max(0, min(in_h - 1, r))][x]

    for y in range(out_h):
        r = y >> 1
        odd = (y & 1) != 0
        for x in range(in_w):
            if luma:
                if odd:
                    value = -9 * row(x, r - 1) + 111 * row(x, r) + 29 * row(x, r + 1) - 3 * row(x, r + 2)
                else:
                    value = -3 * row(x, r - 2) + 29 * row(x, r - 1) + 111 * row(x, r) - 9 * row(x, r + 1)
                value = (value + 64) >> 7
            else:
                value = (192 * row(x, r) + 64 * row(x, r + (1 if odd else -1)) + 128) >> 8
            result[y][x] = max(0, min(65535, value))
    return result


def el_horizontal(plane: list[list[int]], x: int, y: int) -> int:
    width = len(plane[0])

    def tap(c: int) -> int:
        return plane[y][max(0, min(width - 1, c))]

    c = x >> 1
    value = tap(c)
    if x & 1:
        value = (
            22 * (tap(c - 3) + tap(c + 4))
            + 94 * (tap(c - 2) + tap(c + 3))
            - 524 * (tap(c - 1) + tap(c + 2))
            + 2456 * (value + tap(c + 1))
            + 2048
        ) >> 12
    return max(0, min(1023, value))


def compose_planes(bl_y, bl_cb, bl_cr, el_y, el_cb, el_cr):
    el_y_v = el_vertical(el_y, True)
    el_cb_v = el_vertical(el_cb, False)
    el_cr_v = el_vertical(el_cr, False)
    height = len(bl_y)
    width = len(bl_y[0])
    y_out = [[0] * width for _ in range(height)]
    for y in range(height):
        for x in range(width):
            el_code = el_horizontal(el_y_v, x, y)
            q16 = 64 * bl_y[y][x] + residual_q16(el_code)
            y_out[y][x] = max(0, min(4095, (q16 + 8) >> 4))
    cw = len(bl_cb[0])
    ch = len(bl_cb)
    cb_out = [[0] * cw for _ in range(ch)]
    cr_out = [[0] * cw for _ in range(ch)]
    for y in range(ch):
        for x in range(cw):
            cb_code = el_horizontal(el_cb_v, x, y)
            cr_code = el_horizontal(el_cr_v, x, y)
            cb_q16 = 64 * bl_cb[y][x] + residual_q16(cb_code)
            cr_q16 = 64 * bl_cr[y][x] + residual_q16(cr_code)
            cb_out[y][x] = max(0, min(4095, (cb_q16 + 8) >> 4))
            cr_out[y][x] = max(0, min(4095, (cr_q16 + 8) >> 4))
    return y_out, cb_out, cr_out


BT709_TO_BT2020 = (
    (0.6274038959346987, 0.3292830383778837, 0.043313065687417163),
    (0.069097289358232103, 0.91954039507545871, 0.011362315566309183),
    (0.016391438875150231, 0.088013307877225805, 0.89559525324762401),
)
RGB_TO_LMS = (
    (7222 / 16384.0, 8771 / 16384.0, 390 / 16384.0),
    (2654 / 16384.0, 12430 / 16384.0, 1300 / 16384.0),
    (0.0, 422 / 16384.0, 15962 / 16384.0),
)


def mat_mul(a, b):
    return tuple(
        tuple(sum(a[r][k] * b[k][c] for k in range(3)) for c in range(3))
        for r in range(3)
    )


def mat_invert(m):
    det = (
        m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1])
        - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0])
        + m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0])
    )
    if det == 0.0:
        raise ValueError("singular matrix")
    out = []
    for r in range(3):
        row = []
        for c in range(3):
            r0, r1 = (c + 1) % 3, (c + 2) % 3
            c0, c1 = (r + 1) % 3, (r + 2) % 3
            row.append((m[r0][c0] * m[r1][c1] - m[r0][c1] * m[r1][c0]) / det)
        out.append(tuple(row))
    return tuple(out)


def mat_apply(m, v):
    return tuple(sum(m[r][c] * v[c] for c in range(3)) for r in range(3))


def make_gui_transform(color: AVDOVIColorMetadata):
    ycc = tuple(
        tuple(color.ycc_to_rgb_matrix[r * 3 + c].num / color.ycc_to_rgb_matrix[r * 3 + c].den
              for c in range(3))
        for r in range(3)
    )
    to_codes = mat_invert(ycc)
    to_source = BT709_TO_BT2020
    if color.signal_color_space == 2:
        lms = tuple(
            tuple(color.rgb_to_lms_matrix[r * 3 + c].num /
                  color.rgb_to_lms_matrix[r * 3 + c].den for c in range(3))
            for r in range(3)
        )
        to_source = mat_mul(mat_mul(mat_invert(lms), RGB_TO_LMS), to_source)
    elif color.signal_color_space != 0:
        raise ValueError("unsupported GUI colour space")
    offset = tuple(entry.num / entry.den for entry in color.ycc_to_rgb_offset)
    return to_source, to_codes, offset


def srgb_to_linear(c: float) -> float:
    return c / 12.92 if c <= 0.04045 else math.pow((c + 0.055) / 1.055, 2.4)


def linear_to_pq(value: float) -> float:
    p = math.pow(max(value, 0.0), 0.1593017578125)
    return math.pow((0.8359375 + 18.8515625 * p) / (1.0 + 18.6875 * p), 78.84375)


def make_gui_sample() -> bytes:
    pixels = [[(0, 0, 0, 0) for _ in range(8)] for _ in range(8)]

    def put(x: int, y: int, r: int, g: int, b: int, a: int, raw: bool = False) -> None:
        if raw or a == 255:
            pixels[y][x] = (r, g, b, a)
        else:
            pixels[y][x] = ((r * a + 127) // 255, (g * a + 127) // 255,
                            (b * a + 127) // 255, a)

    put(1, 1, 255, 255, 255, 255)
    put(2, 1, 255, 255, 255, 160)
    put(3, 1, 255, 255, 255, 64)
    put(1, 2, 255, 0, 0, 255)
    put(2, 2, 255, 0, 0, 128)
    put(3, 2, 0, 255, 0, 255)
    put(4, 2, 0, 0, 255, 200)
    put(5, 2, 0, 0, 255, 255)
    put(0, 3, 255, 255, 255, 255)
    put(3, 3, 40, 80, 120, 96)
    put(4, 3, 210, 140, 70, 160)
    put(7, 3, 255, 255, 0, 255)
    put(2, 4, 128, 128, 128, 255)
    put(3, 4, 128, 64, 32, 128)
    put(4, 4, 32, 64, 128, 96)
    put(5, 4, 200, 100, 50, 255)
    put(1, 5, 0, 0, 0, 255)
    put(2, 5, 0, 0, 0, 128)
    put(6, 5, 255, 255, 255, 32)
    put(7, 0, 255, 255, 255, 0, raw=True)
    put(1, 6, 255, 128, 0, 96)
    put(6, 6, 0, 128, 255, 192)
    for index, color in enumerate(((255, 255, 255), (255, 64, 32), (32, 192, 255),
                                   (240, 240, 240))):
        put(2 + index, 7, *color, 255 - index * 48)
    return b"".join(bytes(pixel) for row in pixels for pixel in row)


def composite_gui(carrier: bytes,
                  gui: bytes,
                  width: int,
                  height: int,
                  packet_count: int,
                  color: AVDOVIColorMetadata,
                  peak_nits: float) -> bytes:
    to_source, to_codes, offset = make_gui_transform(color)
    peak = max(0.0, min(10000.0, peak_nits)) / 10000.0
    cache = {}

    def gui_sample(x: int, y: int):
        x = max(0, min(width - 1, x))
        y = max(0, min(height - 1, y))
        key = (x, y)
        if key in cache:
            return cache[key]
        index = (y * width + x) * 4
        s = tuple(gui[index + channel] / 255.0 for channel in range(4))
        if s[3] <= 0.0:
            result = (0.0, 0.0, 0.0, 0.0)
        else:
            linear = tuple(srgb_to_linear(max(0.0, min(1.0, s[channel] / s[3])))
                           for channel in range(3))
            source = mat_apply(to_source, linear)
            pq = tuple(linear_to_pq(component * peak) for component in source)
            codes = mat_apply(to_codes, pq)
            result = (
                max(0.0, min(4095.0, 4096.0 * (codes[0] + offset[0]))),
                max(0.0, min(4095.0, 4096.0 * (codes[1] + offset[1]))),
                max(0.0, min(4095.0, 4096.0 * (codes[2] + offset[2]))),
                s[3],
            )
        cache[key] = result
        return result

    bit_count = packet_count * 3 * 128 * 8
    output = bytearray()
    for y in range(height):
        for x in range(width):
            index = (y * width + x) * 4
            red, green, blue, _alpha = carrier[index:index + 4]
            luma = green * 16 + (blue & 15)
            chroma = red * 16 + (blue >> 4)
            bit = (luma.bit_count() + chroma.bit_count()) & 1

            cx = x & ~1
            left = gui_sample(cx - 1, y)
            middle = gui_sample(cx, y)
            right = gui_sample(cx + 1, y)
            current = right if (x & 1) else middle
            coverage = 0.25 * left[3] + 0.5 * middle[3] + 0.25 * right[3]
            if current[3] == 0.0 and coverage == 0.0:
                output += bytes((red, green, blue, 255))
                continue

            new_luma = math.floor(luma + current[3] * (current[0] - luma) + 0.5)
            left_c = left[2] if (x & 1) else left[1]
            middle_c = middle[2] if (x & 1) else middle[1]
            right_c = right[2] if (x & 1) else right[1]
            new_chroma = math.floor(
                chroma * (1.0 - coverage)
                + 0.25 * left_c * left[3]
                + 0.5 * middle_c * middle[3]
                + 0.25 * right_c * right[3]
                + 0.5
            )
            luma_code = max(0, min(4095, new_luma))
            chroma_code = max(0, min(4095, new_chroma))
            if y * width + x < bit_count:
                clear = chroma_code & ~1
                parity = (luma_code.bit_count() + clear.bit_count()) & 1
                chroma_code = clear | (bit ^ parity)

            red_out = chroma_code >> 4
            green_out = luma_code >> 4
            blue_out = ((chroma_code & 15) << 4) | (luma_code & 15)
            output += bytes((red_out, green_out, blue_out, 255))
    return bytes(output)


def write_hex(path: Path, data: bytes) -> None:
    path.write_text(data.hex() + "\n", encoding="utf-8", newline="\n")


def gui_reference(carrier: bytes,
                  gui: bytes,
                  color: AVDOVIColorMetadata,
                  peak_nits: float,
                  flags: int,
                  packet_count: int = 1) -> str:
    result = composite_gui(carrier, gui, 8, 8, packet_count, color, peak_nits)
    mapping = 0 if (flags & 1) else 1
    return (
        "status=0\n"
        f"pack=flags:{flags},packets:{packet_count},id:0,mapping:{mapping},"
        "active:0,0,0,0\n"
        "gui_status=0\n"
        f"sha256={hashlib.sha256(result).hexdigest()}\n"
        f"pixels={result.hex()}\n"
    )


def main() -> None:
    overlay = Path(__file__).resolve().parent.parent
    samples = overlay / "fate" / "samples"
    refs = overlay / "fate" / "ref"
    samples.mkdir(parents=True, exist_ok=True)
    refs.mkdir(parents=True, exist_ok=True)

    profile81 = make_blob([make_l1()])
    profile81_l5 = make_blob([make_l1(), make_l5(2, 4, 140, 140)])
    profile7_fel = make_blob([make_l1()], residual=True)
    profile5 = make_blob([make_l1()], profile5=True)

    write_hex(samples / "profile81.hex", profile81)
    write_hex(samples / "profile81_l5.hex", profile81_l5)
    write_hex(samples / "profile7_fel.hex", profile7_fel)
    write_hex(samples / "profile5.hex", profile5)
    gui_sample = make_gui_sample()
    write_hex(samples / "gui_8x8.hex", gui_sample)

    y = [[(x * 37 + yy * 53 + 64) % 1024 for x in range(8)] for yy in range(8)]
    cb = [[(x * 71 + yy * 29 + 128) % 1024 for x in range(4)] for yy in range(4)]
    cr = [[(x * 19 + yy * 83 + 256) % 1024 for x in range(4)] for yy in range(4)]
    p010 = b"".join(struct.pack("<H", value << 6) for row in y for value in row)
    for row in range(4):
        for col in range(4):
            p010 += struct.pack("<H", cb[row][col] << 6)
            p010 += struct.pack("<H", cr[row][col] << 6)
    write_hex(samples / "p010_8x8.hex", p010)

    el_y = [[480 + (x * 13 + yy * 7) for x in range(4)] for yy in range(4)]
    el_cb = [[500 + (x * 11 + yy * 5) for x in range(2)] for yy in range(2)]
    el_cr = [[520 + (x * 9 + yy * 3) for x in range(2)] for yy in range(2)]
    el_p010 = b"".join(struct.pack("<H", value << 6) for row in el_y for value in row)
    for row in range(2):
        for col in range(2):
            el_p010 += struct.pack("<H", el_cb[row][col] << 6)
            el_p010 += struct.pack("<H", el_cr[row][col] << 6)
    write_hex(samples / "p010_el_4x4.hex", el_p010)

    meta81 = serialize_display(profile81)
    packets81 = packetize(meta81)
    assert len(meta81) == 82
    assert struct.unpack(">H", meta81[2:4])[0] == 9574
    assert struct.unpack(">H", meta81[32:34])[0] == 7222
    assert meta81[60] == 12
    assert struct.unpack(">H", meta81[64:66])[0] == 62
    assert struct.unpack(">H", meta81[66:68])[0] == 3696

    (refs / "metadata_profile81.txt").write_text(
        "verdict=0 mapping=0 residual=0 mmr=0 profile=8 compat=1\n"
        f"serialized={meta81.hex()}\n"
        f"packets={packets81[0].hex()}\n",
        encoding="utf-8",
        newline="\n",
    )

    meta40 = serialize_display(profile81, 2)
    packets40 = packetize(meta40)
    (refs / "metadata_cmv40.txt").write_text(
        "verdict=0 mapping=0 residual=0 mmr=0 profile=8 compat=1\n"
        f"serialized={meta40.hex()}\n"
        f"packets={packets40[0].hex()}\n",
        encoding="utf-8",
        newline="\n",
    )

    l5_meta = serialize_display(profile81_l5)
    assert l5_meta[87:95] == struct.pack(">HHHH", 2, 4, 140, 140)
    (refs / "metadata_l5.txt").write_text(
        "offsets=2,4,140,140\n"
        "scaled=4,8,280,280\n",
        encoding="utf-8",
        newline="\n",
    )

    (refs / "metadata_scene.txt").write_text(
        "refresh=1,0,0,1,1,0,1,0,0,1\n",
        encoding="utf-8",
        newline="\n",
    )

    identity_y = [[value << 2 for value in row] for row in y]
    identity_cb = [[value << 2 for value in row] for row in cb]
    identity_cr = [[value << 2 for value in row] for row in cr]
    meta81_effective = add_level5_zero(meta81)
    rgba = pack_planes(identity_y, identity_cb, identity_cr, meta81_effective)
    digest = hashlib.sha256(rgba).hexdigest()
    info = (
        "status=0\n"
        "info=flags:1,packets:1,id:0,mapping:0,master:4000,w:8,h:8,profile:8,compat:1,"
        "active:0,0,0,0\n"
        f"sha256={digest}\n"
        f"pixels={rgba.hex()}\n"
    )
    (refs / "gpu_reshape_rgba8.txt").write_text(info, encoding="utf-8", newline="\n")
    (refs / "gpu_reshape_bgra8.txt").write_text(info, encoding="utf-8", newline="\n")

    rgba_topleft = pack_planes(identity_y, identity_cb, identity_cr, meta81_effective,
                               top_left=True)
    digest_topleft = hashlib.sha256(rgba_topleft).hexdigest()
    topleft_info = (
        "status=0\n"
        "info=flags:1,packets:1,id:0,mapping:0,master:4000,w:8,h:8,profile:8,compat:1,"
        "active:0,0,0,0\n"
        f"sha256={digest_topleft}\n"
        f"pixels={rgba_topleft.hex()}\n"
    )
    (refs / "gpu_reshape_topleft.txt").write_text(topleft_info, encoding="utf-8", newline="\n")

    meta7 = serialize_display(profile7_fel)
    meta7_effective = add_level5_zero(meta7)
    composed_y, composed_cb, composed_cr = compose_planes(y, cb, cr, el_y, el_cb, el_cr)
    rgba_fel = pack_planes(composed_y, composed_cb, composed_cr, meta7_effective)
    digest_fel = hashlib.sha256(rgba_fel).hexdigest()
    fel_info = (
        "status=0\n"
        "info=flags:10,packets:1,id:0,mapping:1,master:4000,w:8,h:8,profile:7,compat:6,"
        "active:0,0,0,0\n"
        f"sha256={digest_fel}\n"
        f"pixels={rgba_fel.hex()}\n"
    )
    (refs / "gpu_compose_fel.txt").write_text(fel_info, encoding="utf-8", newline="\n")
    (refs / "gpu_reject_profile.txt").write_text("status=2\n", encoding="utf-8", newline="\n")

    meta5 = serialize_display(profile5)
    assert meta5[61] == 2
    color81 = parse_blob(profile81)[3]
    color7 = parse_blob(profile7_fel)[3]
    color5 = parse_blob(profile5)[3]

    # GUI 可见时 L5 为零，无原 Block 的元数据保持原样。
    gui_carrier81 = pack_planes(identity_y, identity_cb, identity_cr, meta81)
    gui_carrier7 = pack_planes(composed_y, composed_cb, composed_cr, meta7)
    gui_carrier5 = pack_planes(identity_y, identity_cb, identity_cr, meta5)

    gui81 = gui_reference(gui_carrier81, gui_sample, color81, 200.0, 1)
    (refs / "gpu_gui_profile81_rgba.txt").write_text(
        gui81, encoding="utf-8", newline="\n")
    (refs / "gpu_gui_profile81_bgra.txt").write_text(
        gui81, encoding="utf-8", newline="\n")
    (refs / "gpu_gui_profile7_fel_peak300.txt").write_text(
        gui_reference(gui_carrier7, gui_sample, color7, 300.0, 10),
        encoding="utf-8", newline="\n")
    (refs / "gpu_gui_profile5.txt").write_text(
        gui_reference(gui_carrier5, gui_sample, color5, 200.0, 1),
        encoding="utf-8", newline="\n")
    (refs / "gpu_gui_reject_inplace.txt").write_text(
        "status=1\n", encoding="utf-8", newline="\n")
    (refs / "gpu_gui_reject_packet_count.txt").write_text(
        "status=1\n", encoding="utf-8", newline="\n")

    print("已生成 FATE 样例与参考输出。")


if __name__ == "__main__":
    main()
