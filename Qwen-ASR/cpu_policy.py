"""按 Windows 物理核心拓扑配置字幕识别作业。"""
import ctypes as ct
from ctypes import wintypes as wt
import struct


class GroupAffinity(ct.Structure):
    _fields_ = [('mask', ct.c_size_t), ('group', wt.WORD), ('reserved', wt.WORD * 3)]


def physical_cores():
    kernel = ct.WinDLL('kernel32', use_last_error=True)
    size = wt.DWORD()
    kernel.GetLogicalProcessorInformationEx(0, None, ct.byref(size))
    data = ct.create_string_buffer(size.value)
    if not kernel.GetLogicalProcessorInformationEx(0, data, ct.byref(size)):
        raise ct.WinError(ct.get_last_error())
    cores = []
    offset = 0
    while offset < size.value:
        relation, length = struct.unpack_from('<II', data, offset)
        if relation != 0 or length < 32 + ct.sizeof(GroupAffinity):
            raise ValueError('无法读取 Windows 物理核心拓扑')
        # RelationProcessorCore 的每条记录代表一个物理核，组掩码包含同核的 SMT 线程。
        affinity = GroupAffinity.from_buffer(data, offset + 32)
        cores.append((data.raw[offset + 9], affinity.group, affinity.mask))
        offset += length
    return cores


def performance_masks(cores):
    highest = max(level for level, _, _ in cores)
    groups = {}
    for level, group, mask in cores:
        if level == highest:
            groups[group] = groups.get(group, 0) | mask
    return groups


def configure_threads(setting, job):
    if setting in ('2', '4', '6'):
        return int(setting)
    cores = physical_cores()
    if setting == 'auto':
        return min(6, len(cores))
    if setting not in ('8', '12'):
        raise ValueError('请选择自动、2、4、6、8 或 12 线程')
    groups = performance_masks(cores)
    limits = (GroupAffinity * len(groups))(*(GroupAffinity(mask, group) for group, mask in groups.items()))
    kernel = ct.WinDLL('kernel32', use_last_error=True)
    if not kernel.SetInformationJobObject(job, 14, ct.byref(limits), ct.sizeof(limits)):
        raise ct.WinError(ct.get_last_error())
    return int(setting)
