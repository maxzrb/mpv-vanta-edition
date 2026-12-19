#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif

#include <windows.h>
#include <objbase.h>

#include <algorithm>
#include <cmath>
#include <cstdarg>
#include <cstdio>
#include <cstring>
#include <map>
#include <string>
#include <vector>

#include "pluginterfaces/base/funknown.h"
#include "pluginterfaces/base/ibstream.h"
#include "pluginterfaces/base/ipluginbase.h"
#include "pluginterfaces/gui/iplugview.h"
#include "pluginterfaces/gui/iplugviewcontentscalesupport.h"
#include "pluginterfaces/vst/ivstaudioprocessor.h"
#include "pluginterfaces/vst/ivstcomponent.h"
#include "pluginterfaces/vst/ivsteditcontroller.h"
#include "pluginterfaces/vst/ivsthostapplication.h"
#include "pluginterfaces/vst/ivstmessage.h"
#include "pluginterfaces/vst/ivstparameterchanges.h"
#include "pluginterfaces/vst/ivstprocesscontext.h"
#include "pluginterfaces/vst/vstspeaker.h"

#include "vst3_host.h"

using namespace Steinberg;
using namespace Steinberg::Vst;

namespace {

constexpr uint32_t kMaxStateBytes = 64u * 1024u * 1024u;
constexpr uint32_t kMaxBlockLimit = 65536u;
constexpr uint32_t kMaxChannels = 64u;
constexpr uint32_t kStateVersion = 2u;
constexpr char kStateMagic[4] = {'V', '3', 'S', 'T'};
constexpr UINT kEditorResizeMessage = WM_APP + 0x51;
const wchar_t kEditorWindowClass[] = L"VantaVst3NativeEditor";

struct StateHeader {
    char magic[4];
    uint32_t version;
    uint8_t uid[16];
    uint32_t component_size;
    uint32_t controller_size;
};

static_assert(sizeof(StateHeader) == 32, "VST3 state header must be 32 bytes");

class CriticalLock {
public:
    explicit CriticalLock(CRITICAL_SECTION *section) : section_(section) {
        EnterCriticalSection(section_);
    }
    ~CriticalLock() {
        LeaveCriticalSection(section_);
    }
    CriticalLock(const CriticalLock &) = delete;
    CriticalLock &operator=(const CriticalLock &) = delete;

private:
    CRITICAL_SECTION *section_;
};

void SetError(char *err, size_t err_size, const std::string &message)
{
    if (!err || !err_size)
        return;
    const size_t n = std::min(err_size - 1, message.size());
    if (n)
        memcpy(err, message.data(), n);
    err[n] = '\0';
}

std::string FormatError(const char *prefix, DWORD code)
{
    char buffer[512];
    snprintf(buffer, sizeof(buffer), "%s (Windows error %lu)", prefix,
             static_cast<unsigned long>(code));
    return buffer;
}

void CopyText(char *dst, size_t dst_size, const std::string &src)
{
    if (!dst || !dst_size)
        return;
    const size_t n = std::min(dst_size - 1, src.size());
    if (n)
        memcpy(dst, src.data(), n);
    dst[n] = '\0';
}

std::string BoundedAscii(const char *src, size_t max_len)
{
    if (!src)
        return {};
    size_t n = 0;
    while (n < max_len && src[n])
        ++n;
    return std::string(src, n);
}

std::wstring Utf8ToWide(const char *src, std::string &err)
{
    err.clear();
    if (!src || !*src) {
        err = "路径为空";
        return {};
    }
    const int needed = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, src, -1,
                                           nullptr, 0);
    if (needed <= 0) {
        err = FormatError("UTF-8 转 UTF-16 失败", GetLastError());
        return {};
    }
    std::wstring out(static_cast<size_t>(needed - 1), L'\0');
    if (needed > 1) {
        if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, src, -1,
                                out.data(), needed) <= 0) {
            err = FormatError("UTF-8 转 UTF-16 失败", GetLastError());
            return {};
        }
    }
    return out;
}

std::string WideToUtf8(const wchar_t *src, size_t max_len = static_cast<size_t>(-1))
{
    if (!src)
        return {};
    int length = static_cast<int>(max_len);
    if (max_len == static_cast<size_t>(-1)) {
        length = -1;
    } else {
        size_t n = 0;
        while (n < max_len && src[n])
            ++n;
        length = static_cast<int>(n);
    }
    if (length == 0)
        return {};
    const int needed = WideCharToMultiByte(CP_UTF8, 0, src, length, nullptr, 0,
                                           nullptr, nullptr);
    if (needed <= 0)
        return {};
    std::string out(static_cast<size_t>(needed), '\0');
    WideCharToMultiByte(CP_UTF8, 0, src, length, out.data(), needed,
                        nullptr, nullptr);
    return out;
}

std::string Utf16ToUtf8(const char16_t *src, size_t max_len)
{
    if (!src)
        return {};
    size_t n = 0;
    while (n < max_len && src[n])
        ++n;
    if (!n)
        return {};
    return WideToUtf8(reinterpret_cast<const wchar_t *>(src), n);
}

bool IsAbsoluteWindowsPath(const std::wstring &path)
{
    if (path.size() >= 3 &&
        ((path[0] >= L'A' && path[0] <= L'Z') ||
         (path[0] >= L'a' && path[0] <= L'z')) &&
        path[1] == L':' && (path[2] == L'\\' || path[2] == L'/'))
        return true;
    if (path.size() >= 2 &&
        ((path[0] == L'\\' && path[1] == L'\\') ||
         (path[0] == L'/' && path[1] == L'/')))
        return true;
    return false;
}

bool FileExists(const std::wstring &path)
{
    const DWORD attrs = GetFileAttributesW(path.c_str());
    return attrs != INVALID_FILE_ATTRIBUTES && !(attrs & FILE_ATTRIBUTE_DIRECTORY);
}

bool DirectoryExists(const std::wstring &path)
{
    const DWORD attrs = GetFileAttributesW(path.c_str());
    return attrs != INVALID_FILE_ATTRIBUTES && (attrs & FILE_ATTRIBUTE_DIRECTORY);
}

std::wstring JoinPath(const std::wstring &a, const std::wstring &b)
{
    if (a.empty())
        return b;
    if (a.back() == L'\\' || a.back() == L'/')
        return a + b;
    return a + L"\\" + b;
}

std::wstring BaseNameNoExtension(const std::wstring &path)
{
    const size_t slash = path.find_last_of(L"\\/");
    const size_t begin = slash == std::wstring::npos ? 0 : slash + 1;
    std::wstring name = path.substr(begin);
    const size_t dot = name.find_last_of(L'.');
    if (dot != std::wstring::npos)
        name.resize(dot);
    return name;
}

bool HasExtensionInsensitive(const std::wstring &name, const wchar_t *ext)
{
    const size_t ext_len = wcslen(ext);
    if (name.size() < ext_len)
        return false;
    return _wcsicmp(name.c_str() + name.size() - ext_len, ext) == 0;
}

bool ResolvePluginBinary(const std::wstring &input, std::wstring &binary,
                         std::string &err)
{
    binary.clear();
    if (FileExists(input)) {
        binary = input;
        return true;
    }
    if (!DirectoryExists(input)) {
        err = "VST3 路径不存在或不是可读取的文件/目录";
        return false;
    }

    const std::wstring base = BaseNameNoExtension(input);
    std::vector<std::wstring> candidates;
    if (!base.empty()) {
        candidates.push_back(JoinPath(JoinPath(JoinPath(input, L"Contents"),
                                               L"x86_64-win"), base + L".vst3"));
        candidates.push_back(JoinPath(JoinPath(JoinPath(input, L"Contents"),
                                               L"x86_64-win"), base + L".dll"));
        candidates.push_back(JoinPath(JoinPath(JoinPath(input, L"Contents"),
                                               L"x64"), base + L".vst3"));
        candidates.push_back(JoinPath(JoinPath(JoinPath(input, L"Contents"),
                                               L"x64"), base + L".dll"));
    }
    for (const std::wstring &candidate : candidates) {
        if (FileExists(candidate)) {
            binary = candidate;
            return true;
        }
    }

    const wchar_t *dirs[] = {L"Contents\\x86_64-win", L"Contents\\x64"};
    for (const wchar_t *rel : dirs) {
        const std::wstring dir = JoinPath(input, rel);
        if (!DirectoryExists(dir))
            continue;
        WIN32_FIND_DATAW data{};
        const std::wstring pattern = JoinPath(dir, L"*");
        HANDLE find = FindFirstFileW(pattern.c_str(), &data);
        if (find == INVALID_HANDLE_VALUE)
            continue;
        std::wstring dll_fallback;
        do {
            if (data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)
                continue;
            const std::wstring name = data.cFileName;
            if (HasExtensionInsensitive(name, L".vst3")) {
                FindClose(find);
                binary = JoinPath(dir, name);
                return true;
            }
            if (dll_fallback.empty() && HasExtensionInsensitive(name, L".dll"))
                dll_fallback = JoinPath(dir, name);
        } while (FindNextFileW(find, &data));
        FindClose(find);
        if (!dll_fallback.empty()) {
            binary = dll_fallback;
            return true;
        }
    }
    err = "未在 VST3 包中找到 x86_64 Windows 组件二进制";
    return false;
}

bool ReadAllBytes(const std::wstring &path, std::vector<uint8_t> &bytes,
                  bool &exists, std::string &err)
{
    bytes.clear();
    exists = false;
    const DWORD attrs = GetFileAttributesW(path.c_str());
    if (attrs == INVALID_FILE_ATTRIBUTES) {
        const DWORD code = GetLastError();
        if (code == ERROR_FILE_NOT_FOUND || code == ERROR_PATH_NOT_FOUND)
            return true;
        err = FormatError("无法查询状态文件", code);
        return false;
    }
    if (attrs & FILE_ATTRIBUTE_DIRECTORY) {
        err = "状态路径是目录";
        return false;
    }
    HANDLE file = CreateFileW(path.c_str(), GENERIC_READ,
                              FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                              nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file == INVALID_HANDLE_VALUE) {
        err = FormatError("无法打开状态文件", GetLastError());
        return false;
    }
    exists = true;
    LARGE_INTEGER size{};
    if (!GetFileSizeEx(file, &size) || size.QuadPart < 0 ||
        static_cast<uint64_t>(size.QuadPart) > kMaxStateBytes) {
        CloseHandle(file);
        err = "状态文件大小无效或超过 64 MiB 限制";
        return false;
    }
    bytes.resize(static_cast<size_t>(size.QuadPart));
    size_t done = 0;
    while (done < bytes.size()) {
        DWORD chunk = static_cast<DWORD>(
            std::min<size_t>(bytes.size() - done, 1024u * 1024u));
        DWORD read = 0;
        if (!ReadFile(file, bytes.data() + done, chunk, &read, nullptr) ||
            read == 0) {
            const DWORD code = GetLastError();
            CloseHandle(file);
            err = FormatError("读取状态文件失败", code);
            return false;
        }
        done += read;
    }
    CloseHandle(file);
    return true;
}

bool WriteAllBytesAtomic(const std::wstring &path,
                         const std::vector<uint8_t> &bytes, std::string &err)
{
    wchar_t temp_suffix[64];
    swprintf(temp_suffix, 64, L".tmp.%lu",
             static_cast<unsigned long>(GetCurrentProcessId()));
    const std::wstring temp = path + temp_suffix;
    HANDLE file = CreateFileW(temp.c_str(), GENERIC_WRITE, 0, nullptr,
                              CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file == INVALID_HANDLE_VALUE) {
        err = FormatError("无法创建状态临时文件", GetLastError());
        return false;
    }
    size_t done = 0;
    while (done < bytes.size()) {
        DWORD chunk = static_cast<DWORD>(
            std::min<size_t>(bytes.size() - done, 1024u * 1024u));
        DWORD written = 0;
        if (!WriteFile(file, bytes.data() + done, chunk, &written, nullptr) ||
            written == 0) {
            const DWORD code = GetLastError();
            CloseHandle(file);
            DeleteFileW(temp.c_str());
            err = FormatError("写入状态文件失败", code);
            return false;
        }
        done += written;
    }
    if (!FlushFileBuffers(file)) {
        const DWORD code = GetLastError();
        CloseHandle(file);
        DeleteFileW(temp.c_str());
        err = FormatError("刷新状态文件失败", code);
        return false;
    }
    CloseHandle(file);
    if (!MoveFileExW(temp.c_str(), path.c_str(),
                     MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {
        const DWORD code = GetLastError();
        DeleteFileW(temp.c_str());
        err = FormatError("替换状态文件失败", code);
        return false;
    }
    return true;
}

bool IsSuccessOrAdapted(tresult result)
{
    return result == kResultOk || result == kResultTrue ||
           result == kResultFalse;
}

template <typename T>
T GetProcAddressTyped(HMODULE module, const char *name)
{
    const FARPROC proc = GetProcAddress(module, name);
    T typed = nullptr;
    static_assert(sizeof(typed) == sizeof(proc), "函数指针宽度不一致");
    memcpy(&typed, &proc, sizeof(typed));
    return typed;
}

SpeakerArrangement DefaultArrangementForChannels(uint32_t channels)
{
    switch (channels) {
    case 1: return SpeakerArr::kMono;
    case 2: return SpeakerArr::kStereo;
    case 3: return SpeakerArr::k30Cine;
    case 4: return SpeakerArr::k40Music;
    case 5: return SpeakerArr::k50;
    case 6: return SpeakerArr::k51;
    case 7: return SpeakerArr::k70Cine;
    case 8: return SpeakerArr::k71Cine;
    default: break;
    }
    if (channels >= 19 && channels < 64)
        return (static_cast<SpeakerArrangement>(1) << channels) - 1;
    if (channels == 64)
        return static_cast<SpeakerArrangement>(~static_cast<uint64_t>(0));
    const Speaker order[] = {
        kSpeakerL, kSpeakerR, kSpeakerC, kSpeakerLfe, kSpeakerLs, kSpeakerRs,
        kSpeakerLc, kSpeakerRc, kSpeakerCs, kSpeakerSl, kSpeakerSr, kSpeakerTc,
        kSpeakerTfl, kSpeakerTfc, kSpeakerTfr, kSpeakerTrl, kSpeakerTrc,
        kSpeakerTrr,
    };
    SpeakerArrangement arrangement = SpeakerArr::kEmpty;
    const size_t count = std::min<uint32_t>(
        channels, static_cast<uint32_t>(sizeof(order) / sizeof(order[0])));
    for (size_t i = 0; i < count; ++i)
        arrangement |= order[i];
    return arrangement;
}

std::string ArrangementName(SpeakerArrangement arrangement)
{
    const Steinberg::Vst::CString name =
        SpeakerArr::getSpeakerArrangementString(arrangement, true);
    if (name && *name)
        return name;
    char buffer[64];
    snprintf(buffer, sizeof(buffer), "0x%016llx",
             static_cast<unsigned long long>(arrangement));
    return buffer;
}

bool ParseClassUid(const char *text, TUID out, std::string &err)
{
    memset(out, 0, sizeof(TUID));
    if (!text || !*text)
        return true;
    std::string clean;
    for (const char *p = text; *p; ++p) {
        const char c = *p;
        if ((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') ||
            (c >= 'A' && c <= 'F'))
            clean.push_back(c);
    }
    if (clean.size() != 32) {
        err = "VST3 类 UID 必须是 32 个十六进制字符";
        return false;
    }
    auto hex_value = [](char c) -> int {
        if (c >= '0' && c <= '9')
            return c - '0';
        if (c >= 'a' && c <= 'f')
            return c - 'a' + 10;
        return c - 'A' + 10;
    };
    for (size_t i = 0; i < sizeof(TUID); ++i) {
        const int high = hex_value(clean[i * 2]);
        const int low = hex_value(clean[i * 2 + 1]);
        out[i] = static_cast<char>((high << 4) | low);
    }
    return true;
}

std::string FormatClassUid(const TUID uid)
{
    static const char kHex[] = "0123456789abcdef";
    std::string out;
    out.reserve(32);
    for (size_t i = 0; i < sizeof(TUID); ++i) {
        const unsigned char byte = static_cast<unsigned char>(uid[i]);
        out.push_back(kHex[byte >> 4]);
        out.push_back(kHex[byte & 0x0f]);
    }
    return out;
}

void AppendJsonString(std::string &out, const std::string &value)
{
    out.push_back('"');
    for (unsigned char c : value) {
        switch (c) {
        case '"': out += "\\\""; break;
        case '\\': out += "\\\\"; break;
        case '\b': out += "\\b"; break;
        case '\f': out += "\\f"; break;
        case '\n': out += "\\n"; break;
        case '\r': out += "\\r"; break;
        case '\t': out += "\\t"; break;
        default:
            if (c < 0x20) {
                char escaped[8];
                snprintf(escaped, sizeof(escaped), "\\u%04x", c);
                out += escaped;
            } else {
                out.push_back(static_cast<char>(c));
            }
            break;
        }
    }
    out.push_back('"');
}

std::string JsonNumber(double value)
{
    if (!std::isfinite(value))
        return "0";
    char buffer[64];
    snprintf(buffer, sizeof(buffer), "%.12g", value);
    return buffer;
}

struct HostAttribute {
    enum Type { kInt, kFloat, kString, kBinary } type = kInt;
    int64 int_value = 0;
    double float_value = 0.0;
    std::u16string string_value;
    std::vector<uint8_t> binary_value;
};

class HostAttributeList final : public IAttributeList {
public:
    HostAttributeList() : refs_(1) {}

    tresult PLUGIN_API queryInterface(const TUID iid, void **obj) override
    {
        if (!obj)
            return kInvalidArgument;
        if (FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(FUnknown)) ||
            FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(IAttributeList))) {
            addRef();
            *obj = static_cast<IAttributeList *>(this);
            return kResultOk;
        }
        *obj = nullptr;
        return kNoInterface;
    }

    uint32 PLUGIN_API addRef() override
    {
        return static_cast<uint32>(InterlockedIncrement(&refs_));
    }

    uint32 PLUGIN_API release() override
    {
        const LONG count = InterlockedDecrement(&refs_);
        if (count == 0) {
            delete this;
            return 0;
        }
        return static_cast<uint32>(count);
    }

    tresult PLUGIN_API setInt(AttrID id, int64 value) override
    {
        if (!id)
            return kInvalidArgument;
        HostAttribute &attr = values_[id];
        attr.type = HostAttribute::kInt;
        attr.int_value = value;
        return kResultOk;
    }

    tresult PLUGIN_API getInt(AttrID id, int64 &value) override
    {
        auto it = values_.find(id ? id : "");
        if (it == values_.end() || it->second.type != HostAttribute::kInt)
            return kResultFalse;
        value = it->second.int_value;
        return kResultOk;
    }

    tresult PLUGIN_API setFloat(AttrID id, double value) override
    {
        if (!id)
            return kInvalidArgument;
        HostAttribute &attr = values_[id];
        attr.type = HostAttribute::kFloat;
        attr.float_value = value;
        return kResultOk;
    }

    tresult PLUGIN_API getFloat(AttrID id, double &value) override
    {
        auto it = values_.find(id ? id : "");
        if (it == values_.end() || it->second.type != HostAttribute::kFloat)
            return kResultFalse;
        value = it->second.float_value;
        return kResultOk;
    }

    tresult PLUGIN_API setString(AttrID id, const TChar *string) override
    {
        if (!id || !string)
            return kInvalidArgument;
        size_t length = 0;
        while (string[length])
            ++length;
        HostAttribute &attr = values_[id];
        attr.type = HostAttribute::kString;
        attr.string_value.assign(string, length);
        return kResultOk;
    }

    tresult PLUGIN_API getString(AttrID id, TChar *string,
                                 uint32 size_in_bytes) override
    {
        if (!string || size_in_bytes < sizeof(TChar))
            return kInvalidArgument;
        auto it = values_.find(id ? id : "");
        if (it == values_.end() || it->second.type != HostAttribute::kString)
            return kResultFalse;
        const size_t capacity = size_in_bytes / sizeof(TChar);
        const size_t count =
            std::min<size_t>(it->second.string_value.size(), capacity - 1);
        memcpy(string, it->second.string_value.data(),
               count * sizeof(TChar));
        string[count] = 0;
        return kResultOk;
    }

    tresult PLUGIN_API setBinary(AttrID id, const void *data,
                                 uint32 size_in_bytes) override
    {
        if (!id || (size_in_bytes && !data))
            return kInvalidArgument;
        HostAttribute &attr = values_[id];
        attr.type = HostAttribute::kBinary;
        attr.binary_value.resize(size_in_bytes);
        if (size_in_bytes)
            memcpy(attr.binary_value.data(), data, size_in_bytes);
        return kResultOk;
    }

    tresult PLUGIN_API getBinary(AttrID id, const void *&data,
                                 uint32 &size_in_bytes) override
    {
        auto it = values_.find(id ? id : "");
        if (it == values_.end() || it->second.type != HostAttribute::kBinary)
            return kResultFalse;
        data = it->second.binary_value.empty()
                   ? nullptr
                   : it->second.binary_value.data();
        size_in_bytes =
            static_cast<uint32>(it->second.binary_value.size());
        return kResultOk;
    }

private:
    std::map<std::string, HostAttribute> values_;
    volatile LONG refs_;
};

class HostMessage final : public IMessage {
public:
    HostMessage() : attributes_(new HostAttributeList()), refs_(1) {}
    ~HostMessage()
    {
        if (attributes_)
            attributes_->release();
    }

    tresult PLUGIN_API queryInterface(const TUID iid, void **obj) override
    {
        if (!obj)
            return kInvalidArgument;
        if (FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(FUnknown)) ||
            FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(IMessage))) {
            addRef();
            *obj = static_cast<IMessage *>(this);
            return kResultOk;
        }
        *obj = nullptr;
        return kNoInterface;
    }

    uint32 PLUGIN_API addRef() override
    {
        return static_cast<uint32>(InterlockedIncrement(&refs_));
    }

    uint32 PLUGIN_API release() override
    {
        const LONG count = InterlockedDecrement(&refs_);
        if (count == 0) {
            delete this;
            return 0;
        }
        return static_cast<uint32>(count);
    }

    FIDString PLUGIN_API getMessageID() override { return message_id_.c_str(); }

    void PLUGIN_API setMessageID(FIDString id) override
    {
        message_id_ = id ? id : "";
    }

    IAttributeList *PLUGIN_API getAttributes() override { return attributes_; }

private:
    std::string message_id_;
    HostAttributeList *attributes_;
    volatile LONG refs_;
};

class HostApplication final : public IHostApplication {
public:
    HostApplication() : refs_(1) {}

    tresult PLUGIN_API queryInterface(const TUID iid, void **obj) override
    {
        if (!obj)
            return kInvalidArgument;
        if (FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(FUnknown)) ||
            FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(IHostApplication))) {
            addRef();
            *obj = static_cast<IHostApplication *>(this);
            return kResultOk;
        }
        *obj = nullptr;
        return kNoInterface;
    }

    uint32 PLUGIN_API addRef() override
    {
        return static_cast<uint32>(InterlockedIncrement(&refs_));
    }

    uint32 PLUGIN_API release() override
    {
        const LONG count = InterlockedDecrement(&refs_);
        if (count == 0) {
            delete this;
            return 0;
        }
        return static_cast<uint32>(count);
    }

    tresult PLUGIN_API getName(String128 name) override
    {
        if (!name)
            return kInvalidArgument;
        static const char16_t kName[] = u"Vanta mpv VST3 Host";
        size_t i = 0;
        for (; i + 1 < 128 && kName[i]; ++i)
            name[i] = kName[i];
        name[i] = 0;
        return kResultOk;
    }

    tresult PLUGIN_API createInstance(TUID cid, TUID iid, void **obj) override
    {
        if (!obj)
            return kInvalidArgument;
        *obj = nullptr;
        if (FUnknownPrivate::iidEqual(cid, INLINE_UID_OF(IMessage)) &&
            FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(IMessage))) {
            *obj = static_cast<IMessage *>(new HostMessage());
            return kResultTrue;
        }
        return kNotImplemented;
    }

private:
    volatile LONG refs_;
};

class MemoryStream final : public IBStream {
public:
    explicit MemoryStream(const std::vector<uint8_t> &bytes = {})
        : data_(bytes), pos_(0), refs_(1)
    {
    }

    tresult PLUGIN_API queryInterface(const TUID iid, void **obj) override
    {
        if (!obj)
            return kInvalidArgument;
        if (FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(FUnknown)) ||
            FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(IBStream))) {
            addRef();
            *obj = static_cast<IBStream *>(this);
            return kResultOk;
        }
        *obj = nullptr;
        return kNoInterface;
    }

    uint32 PLUGIN_API addRef() override
    {
        return static_cast<uint32>(InterlockedIncrement(&refs_));
    }

    uint32 PLUGIN_API release() override
    {
        const LONG count = InterlockedDecrement(&refs_);
        if (count == 0) {
            delete this;
            return 0;
        }
        return static_cast<uint32>(count);
    }

    tresult PLUGIN_API read(void *buffer, int32 numBytes,
                            int32 *numBytesRead) override
    {
        if (numBytesRead)
            *numBytesRead = 0;
        if (!buffer || numBytes < 0)
            return kInvalidArgument;
        if (pos_ >= data_.size() || numBytes == 0)
            return kResultOk;
        const size_t available = data_.size() - pos_;
        const size_t count = std::min<size_t>(available,
                                              static_cast<size_t>(numBytes));
        memcpy(buffer, data_.data() + pos_, count);
        pos_ += count;
        if (numBytesRead)
            *numBytesRead = static_cast<int32>(count);
        return kResultOk;
    }

    tresult PLUGIN_API write(void *buffer, int32 numBytes,
                             int32 *numBytesWritten) override
    {
        if (numBytesWritten)
            *numBytesWritten = 0;
        if (!buffer || numBytes < 0)
            return kInvalidArgument;
        if (numBytes == 0)
            return kResultOk;
        const size_t count = static_cast<size_t>(numBytes);
        if (pos_ + count > kMaxStateBytes)
            return kOutOfMemory;
        if (pos_ + count > data_.size())
            data_.resize(pos_ + count);
        memcpy(data_.data() + pos_, buffer, count);
        pos_ += count;
        if (numBytesWritten)
            *numBytesWritten = numBytes;
        return kResultOk;
    }

    tresult PLUGIN_API seek(int64 pos, int32 mode, int64 *result) override
    {
        int64 base = 0;
        if (mode == kIBSeekSet) {
            base = 0;
        } else if (mode == kIBSeekCur) {
            base = static_cast<int64>(pos_);
        } else if (mode == kIBSeekEnd) {
            base = static_cast<int64>(data_.size());
        } else {
            return kInvalidArgument;
        }
        const int64 next = base + pos;
        if (next < 0 || next > static_cast<int64>(kMaxStateBytes))
            return kInvalidArgument;
        pos_ = static_cast<size_t>(next);
        if (result)
            *result = next;
        return kResultOk;
    }

    tresult PLUGIN_API tell(int64 *pos) override
    {
        if (!pos)
            return kInvalidArgument;
        *pos = static_cast<int64>(pos_);
        return kResultOk;
    }

    const std::vector<uint8_t> &bytes() const { return data_; }
    void rewind() { pos_ = 0; }

private:
    std::vector<uint8_t> data_;
    size_t pos_;
    volatile LONG refs_;
};

struct ParamPoint {
    int32 sample_offset;
    ParamValue value;
};

class ParamValueQueue final : public IParamValueQueue {
public:
    explicit ParamValueQueue(ParamID id) : id_(id), refs_(1) {}

    tresult PLUGIN_API queryInterface(const TUID iid, void **obj) override
    {
        if (!obj)
            return kInvalidArgument;
        if (FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(FUnknown)) ||
            FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(IParamValueQueue))) {
            addRef();
            *obj = static_cast<IParamValueQueue *>(this);
            return kResultOk;
        }
        *obj = nullptr;
        return kNoInterface;
    }

    uint32 PLUGIN_API addRef() override
    {
        return static_cast<uint32>(InterlockedIncrement(&refs_));
    }

    uint32 PLUGIN_API release() override
    {
        const LONG count = InterlockedDecrement(&refs_);
        if (count == 0) {
            delete this;
            return 0;
        }
        return static_cast<uint32>(count);
    }

    ParamID PLUGIN_API getParameterId() override { return id_; }
    int32 PLUGIN_API getPointCount() override
    {
        return static_cast<int32>(points_.size());
    }

    tresult PLUGIN_API getPoint(int32 index, int32 &sample_offset,
                                ParamValue &value) override
    {
        if (index < 0 || static_cast<size_t>(index) >= points_.size())
            return kInvalidArgument;
        sample_offset = points_[static_cast<size_t>(index)].sample_offset;
        value = points_[static_cast<size_t>(index)].value;
        return kResultOk;
    }

    tresult PLUGIN_API addPoint(int32 sample_offset, ParamValue value,
                                int32 &index) override
    {
        points_.push_back({sample_offset, value});
        index = static_cast<int32>(points_.size() - 1);
        return kResultOk;
    }

    void Reset(ParamValue value)
    {
        points_.clear();
        points_.push_back({0, value});
    }

    void Clear() { points_.clear(); }

private:
    ParamID id_;
    std::vector<ParamPoint> points_;
    volatile LONG refs_;
};

class ParameterChanges final : public IParameterChanges {
public:
    ParameterChanges() : refs_(1) {}
    ~ParameterChanges() { Clear(); }

    tresult PLUGIN_API queryInterface(const TUID iid, void **obj) override
    {
        if (!obj)
            return kInvalidArgument;
        if (FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(FUnknown)) ||
            FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(IParameterChanges))) {
            addRef();
            *obj = static_cast<IParameterChanges *>(this);
            return kResultOk;
        }
        *obj = nullptr;
        return kNoInterface;
    }

    uint32 PLUGIN_API addRef() override
    {
        return static_cast<uint32>(InterlockedIncrement(&refs_));
    }

    uint32 PLUGIN_API release() override
    {
        const LONG count = InterlockedDecrement(&refs_);
        if (count == 0) {
            delete this;
            return 0;
        }
        return static_cast<uint32>(count);
    }

    int32 PLUGIN_API getParameterCount() override
    {
        return static_cast<int32>(queues_.size());
    }

    IParamValueQueue *PLUGIN_API getParameterData(int32 index) override
    {
        if (index < 0 || static_cast<size_t>(index) >= queues_.size())
            return nullptr;
        return queues_[static_cast<size_t>(index)];
    }

    IParamValueQueue *PLUGIN_API addParameterData(const ParamID &id,
                                                  int32 &index) override
    {
        ParamValueQueue *queue = Find(id);
        if (!queue) {
            queue = new ParamValueQueue(id);
            queues_.push_back(queue);
        }
        index = static_cast<int32>(FindIndex(id));
        return queue;
    }

    void SetParam(ParamID id, ParamValue value)
    {
        ParamValueQueue *queue = Find(id);
        if (!queue) {
            queue = new ParamValueQueue(id);
            queues_.push_back(queue);
        }
        queue->Reset(value);
    }

    void Clear()
    {
        for (ParamValueQueue *queue : queues_) {
            if (queue)
                queue->release();
        }
        queues_.clear();
    }

    bool Empty() const { return queues_.empty(); }

private:
    ParamValueQueue *Find(ParamID id) const
    {
        for (ParamValueQueue *queue : queues_) {
            if (queue && queue->getParameterId() == id)
                return queue;
        }
        return nullptr;
    }

    size_t FindIndex(ParamID id) const
    {
        for (size_t i = 0; i < queues_.size(); ++i) {
            if (queues_[i] && queues_[i]->getParameterId() == id)
                return i;
        }
        return 0;
    }

    std::vector<ParamValueQueue *> queues_;
    volatile LONG refs_;
};

class Vst3Host;

class ComponentHandler final : public IComponentHandler,
                               public IComponentHandler2 {
public:
    explicit ComponentHandler(Vst3Host *host);

    tresult PLUGIN_API queryInterface(const TUID iid, void **obj) override;
    uint32 PLUGIN_API addRef() override;
    uint32 PLUGIN_API release() override;

    tresult PLUGIN_API beginEdit(ParamID id) override;
    tresult PLUGIN_API performEdit(ParamID id, ParamValue value) override;
    tresult PLUGIN_API endEdit(ParamID id) override;
    tresult PLUGIN_API restartComponent(int32 flags) override;

    tresult PLUGIN_API setDirty(TBool state) override;
    tresult PLUGIN_API requestOpenEditor(FIDString) override;
    tresult PLUGIN_API startGroupEdit() override;
    tresult PLUGIN_API finishGroupEdit() override;

private:
    Vst3Host *host_;
    volatile LONG refs_;
};

class Vst3Host {
public:
    Vst3Host();
    ~Vst3Host();

    bool Init(const vst3_host_desc &desc, std::string &err);
    void Destroy();

    bool Reset(std::string &err);
    bool Process(const float *const *inputs, float *const *outputs,
                 uint32_t frames, std::string &err);
    void SetBypass(bool bypass);
    void GetStatus(vst3_host_status *status);

    int ParamCount();
    bool ParamInfo(int index, vst3_host_param_info *info);
    bool ParamGet(ParamID id, double *normalized);
    bool ParamSet(ParamID id, double normalized);
    bool ParamGetPlain(ParamID id, double *plain);
    bool ParamSetPlain(ParamID id, double plain);

    bool SaveState(const char *path, std::string &err);
    bool LoadState(const char *path, std::string &err);
    bool WriteStatusJson(const char *path, std::string &err);

    bool HasEditor();
    bool EditorIsOpen();
    bool OpenEditor(const char *title, uint64_t parent_hwnd, std::string &err);
    bool CloseEditor(std::string &err);
    void EditorThreadStarted(HWND hwnd, DWORD thread_id,
                             const std::string &error);
    void EditorThreadStopped();

    void OnPerformEdit(ParamID id, ParamValue value);
    void OnRestartComponent(int32 flags);
    void OnSetDirty(bool dirty);

private:
    bool ChoosePluginClass(const char *requested_uid, std::string &err);
    bool InitializePluginObjects(std::string &err);
    bool LoadInitialState(std::string &err);
    bool ConfigureAudio(std::string &err);
    bool ActivateAudio(std::string &err);
    bool ResetLocked(std::string &err);
    bool SaveStateLocked(const std::string &path, std::string &err);
    bool LoadStateLocked(const std::string &path, std::string &err);
    bool SaveStateToWide(const std::wstring &path, std::string &err);
    bool LoadStateFromWide(const std::wstring &path, std::string &err);
    bool HasParamId(ParamID id) const;
    bool FindParamInfo(ParamID id, ParameterInfo &info) const;
    void ProbeEditor();
    void RefreshLatency();
    void SetFault(const std::string &stage, const std::string &message);
    void ClearFault();
    std::string StatusJsonLocked();
    std::string ParamInfoJsonLocked(int index);

    CRITICAL_SECTION cs_;
    HMODULE module_;
    IPluginFactory *factory_;
    IComponent *component_;
    IAudioProcessor *processor_;
    IEditController *controller_;
    IConnectionPoint *component_connection_;
    IConnectionPoint *controller_connection_;
    HostApplication *host_app_;
    ComponentHandler *handler_;
    ParameterChanges *pending_changes_;
    ParameterChanges *output_changes_;

    bool component_initialized_;
    bool module_initialized_;
    bool controller_initialized_;
    bool component_active_;
    bool processing_;
    bool buses_activated_;
    bool connections_made_;
    bool same_component_controller_;
    bool bypassed_;
    bool faulted_;
    bool state_dirty_;
    bool initialized_ok_;
    bool editor_probed_;
    bool editor_available_;
    bool editor_open_;
    bool editor_starting_;

    uint32_t sample_rate_;
    uint32_t max_block_;
    uint32_t channels_;
    uint64_t requested_arrangement_;
    SpeakerArrangement input_arrangement_;
    SpeakerArrangement output_arrangement_;
    int32_t input_bus_index_;
    int32_t output_bus_index_;
    int32_t input_bus_count_;
    int32_t output_bus_count_;
    uint32_t latency_samples_;
    uint32_t tail_samples_;
    int32_t restart_flags_;
    int64_t position_samples_;

    TUID class_uid_;
    std::string class_uid_text_;
    std::string plugin_name_;
    std::string plugin_vendor_;
    std::string arrangement_name_;
    std::string state_path_;
    std::wstring state_path_wide_;
    std::string last_error_;
    std::string fault_stage_;
    std::string fault_msg_;
    std::string editor_error_;

    HANDLE editor_thread_ = nullptr;
    DWORD editor_thread_id_ = 0;
    HWND editor_hwnd_ = nullptr;

    std::vector<uint32_t> input_channel_counts_;
    std::vector<uint32_t> output_channel_counts_;
    std::vector<std::vector<float *>> null_input_ptrs_;
    std::vector<std::vector<float *>> null_output_ptrs_;
    std::vector<AudioBusBuffers> input_buses_;
    std::vector<AudioBusBuffers> output_buses_;
    std::vector<float> scratch_in_;
    std::vector<float> scratch_out_;
    std::vector<float *> scratch_in_ptrs_;
    std::vector<float *> scratch_out_ptrs_;
};

struct EditorWindow {
    Vst3Host *host = nullptr;
    IPlugView *view = nullptr;
    HWND hwnd = nullptr;
    bool can_resize = false;
    bool attached = false;
    bool resizing = false;
};

class EditorFrame final : public IPlugFrame {
public:
    explicit EditorFrame(EditorWindow *window) : window_(window), refs_(1) {}

    tresult PLUGIN_API queryInterface(const TUID iid, void **obj) override
    {
        if (!obj)
            return kInvalidArgument;
        if (FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(FUnknown)) ||
            FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(IPlugFrame))) {
            addRef();
            *obj = static_cast<IPlugFrame *>(this);
            return kResultOk;
        }
        *obj = nullptr;
        return kNoInterface;
    }

    uint32 PLUGIN_API addRef() override
    {
        return static_cast<uint32>(InterlockedIncrement(&refs_));
    }

    uint32 PLUGIN_API release() override
    {
        const LONG count = InterlockedDecrement(&refs_);
        if (count == 0) {
            delete this;
            return 0;
        }
        return static_cast<uint32>(count);
    }

    tresult PLUGIN_API resizeView(IPlugView *view, ViewRect *new_size) override
    {
        if (!window_ || !window_->hwnd || !view || !new_size ||
            window_->view != view)
            return kInvalidArgument;
        const int32 width = std::max<int32>(1, new_size->getWidth());
        const int32 height = std::max<int32>(1, new_size->getHeight());
        if (!PostMessageW(window_->hwnd, kEditorResizeMessage,
                          static_cast<WPARAM>(width),
                          static_cast<LPARAM>(height)))
            return kResultFalse;
        return kResultOk;
    }

private:
    EditorWindow *window_;
    volatile LONG refs_;
};

struct EditorThreadArgs {
    Vst3Host *host = nullptr;
    IEditController *controller = nullptr;
    std::string title;
    uint64_t parent_hwnd = 0;
    HANDLE started_event = nullptr;
};

void ResizeEditorWindow(EditorWindow *window, int32 width, int32 height)
{
    if (!window || !window->hwnd || !window->view || window->resizing)
        return;
    ViewRect rect(0, 0, std::max<int32>(1, width), std::max<int32>(1, height));
    if (window->can_resize &&
        window->view->checkSizeConstraint(&rect) != kResultTrue) {
        rect = ViewRect(0, 0, std::max<int32>(1, width),
                        std::max<int32>(1, height));
    }
    RECT frame{0, 0, rect.getWidth(), rect.getHeight()};
    DWORD style = static_cast<DWORD>(GetWindowLongPtrW(window->hwnd, GWL_STYLE));
    DWORD ex_style =
        static_cast<DWORD>(GetWindowLongPtrW(window->hwnd, GWL_EXSTYLE));
    if (!(style & WS_CHILD))
        AdjustWindowRectEx(&frame, style, FALSE, ex_style);
    window->resizing = true;
    SetWindowPos(window->hwnd, nullptr, 0, 0, frame.right - frame.left,
                 frame.bottom - frame.top, SWP_NOMOVE | SWP_NOZORDER |
                                                SWP_NOACTIVATE);
    window->view->onSize(&rect);
    window->resizing = false;
}

void ApplyEditorScale(EditorWindow *window)
{
    if (!window || !window->view || !window->hwnd)
        return;
    IPlugViewContentScaleSupport *scale = nullptr;
    if (window->view->queryInterface(
            INLINE_UID_OF(IPlugViewContentScaleSupport),
            reinterpret_cast<void **>(&scale)) == kResultOk &&
        scale) {
        HDC dc = GetDC(window->hwnd);
        int dpi = 96;
        if (dc) {
            dpi = GetDeviceCaps(dc, LOGPIXELSY);
            ReleaseDC(window->hwnd, dc);
        }
        if (dpi <= 0)
            dpi = 96;
        scale->setContentScaleFactor(static_cast<float>(dpi) / 96.0f);
        scale->release();
    }
}

LRESULT CALLBACK EditorWndProc(HWND hwnd, UINT message, WPARAM wparam,
                               LPARAM lparam)
{
    if (message == WM_NCCREATE) {
        auto *create = reinterpret_cast<CREATESTRUCTW *>(lparam);
        SetWindowLongPtrW(hwnd, GWLP_USERDATA,
                          reinterpret_cast<LONG_PTR>(create->lpCreateParams));
    }
    auto *window = reinterpret_cast<EditorWindow *>(
        GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    switch (message) {
    case WM_ERASEBKGND:
        return 1;
    case WM_SIZE:
        if (window && window->view && window->can_resize &&
            wparam != SIZE_MINIMIZED && !window->resizing) {
            RECT client{};
            if (GetClientRect(hwnd, &client))
                ResizeEditorWindow(window, client.right - client.left,
                                   client.bottom - client.top);
        }
        return 0;
    case WM_DPICHANGED:
        if (window)
            ApplyEditorScale(window);
        return 0;
    case kEditorResizeMessage:
        if (window) {
            RECT client{};
            if (GetClientRect(hwnd, &client) &&
                client.right - client.left == static_cast<int32>(wparam) &&
                client.bottom - client.top == static_cast<int32>(lparam)) {
                return 0;
            }
            ResizeEditorWindow(window, static_cast<int32>(wparam),
                               static_cast<int32>(lparam));
        }
        return 0;
    case WM_CLOSE:
        // 先退出消息泵，让插件在自己的窗口仍有效时收到 removed()。
        PostQuitMessage(0);
        return 0;
    case WM_DESTROY:
        if (window)
            window->hwnd = nullptr;
        PostQuitMessage(0);
        return 0;
    default:
        break;
    }
    return DefWindowProcW(hwnd, message, wparam, lparam);
}

bool EnsureEditorWindowClass(std::string &err)
{
    static bool registered = false;
    if (registered)
        return true;
    WNDCLASSEXW wc{};
    wc.cbSize = sizeof(wc);
    wc.style = CS_DBLCLKS;
    wc.lpfnWndProc = EditorWndProc;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.hCursor = LoadCursorW(nullptr, reinterpret_cast<LPCWSTR>(IDC_ARROW));
    wc.hbrBackground = reinterpret_cast<HBRUSH>(COLOR_WINDOW + 1);
    wc.lpszClassName = kEditorWindowClass;
    if (!RegisterClassExW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
        err = FormatError("注册 VST3 编辑器窗口类失败", GetLastError());
        return false;
    }
    registered = true;
    return true;
}

DWORD WINAPI EditorThreadProc(void *opaque)
{
    auto *args = static_cast<EditorThreadArgs *>(opaque);
    Vst3Host *host = args->host;
    IEditController *controller = args->controller;
    EditorWindow window{};
    window.host = host;
    std::string error;
    bool com_initialized = false;
    const HRESULT com = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    if (SUCCEEDED(com))
        com_initialized = true;

    IPlugView *view = nullptr;
    if (controller) {
        view = controller->createView(ViewType::kEditor);
    }
    window.view = view;
    if (!view) {
        error = "插件未创建 IPlugView 编辑器";
    } else if (view->isPlatformTypeSupported(kPlatformTypeHWND) != kResultTrue) {
        error = "插件编辑器不支持 HWND 平台";
    }

    ViewRect size{};
    if (error.empty() && view->getSize(&size) != kResultOk)
        error = "插件编辑器未返回有效尺寸";
    if (error.empty() &&
        (size.getWidth() <= 0 || size.getHeight() <= 0 ||
         size.getWidth() > 16384 || size.getHeight() > 16384)) {
        error = "插件编辑器尺寸无效";
    }
    if (error.empty() && !EnsureEditorWindowClass(error)) {
        // EnsureEditorWindowClass 已写入具体错误。
    }

    if (error.empty()) {
        window.can_resize = view->canResize() == kResultTrue;
        std::string title_err;
        std::wstring title = Utf8ToWide(args->title.c_str(), title_err);
        if (title.empty())
            title = L"VST3 插件";
        const HWND parent = args->parent_hwnd
                                ? reinterpret_cast<HWND>(
                                      static_cast<uintptr_t>(args->parent_hwnd))
                                : nullptr;
        const bool has_parent = parent && IsWindow(parent);
        DWORD style = 0;
        DWORD ex_style = WS_EX_APPWINDOW;
        if (has_parent) {
            style = WS_CHILD | WS_VISIBLE;
            ex_style = 0;
        } else if (window.can_resize) {
            style = WS_OVERLAPPEDWINDOW;
        } else {
            style = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX;
        }
        RECT frame{0, 0, size.getWidth(), size.getHeight()};
        if (!has_parent)
            AdjustWindowRectEx(&frame, style, FALSE, ex_style);
        const int width = frame.right - frame.left;
        const int height = frame.bottom - frame.top;
        int x = CW_USEDEFAULT;
        int y = CW_USEDEFAULT;
        if (!has_parent) {
            POINT center{};
            if (!GetCursorPos(&center)) {
                center.x = GetSystemMetrics(SM_CXSCREEN) / 2;
                center.y = GetSystemMetrics(SM_CYSCREEN) / 2;
            }
            HMONITOR monitor = MonitorFromPoint(center, MONITOR_DEFAULTTONEAREST);
            MONITORINFO info{};
            info.cbSize = sizeof(info);
            if (GetMonitorInfoW(monitor, &info)) {
                x = info.rcWork.left +
                    (info.rcWork.right - info.rcWork.left - width) / 2;
                y = info.rcWork.top +
                    (info.rcWork.bottom - info.rcWork.top - height) / 2;
            }
        }
        window.hwnd = CreateWindowExW(
            ex_style, kEditorWindowClass, title.c_str(), style, x, y, width,
            height, has_parent ? parent : nullptr, nullptr,
            GetModuleHandleW(nullptr), &window);
        if (!window.hwnd) {
            error = FormatError("创建 VST3 编辑器父窗口失败", GetLastError());
        } else {
            EditorFrame *frame_object = new EditorFrame(&window);
            view->setFrame(frame_object);
            const tresult attach_result =
                view->attached(window.hwnd, kPlatformTypeHWND);
            if (attach_result != kResultOk) {
                view->setFrame(nullptr);
                frame_object->release();
                DestroyWindow(window.hwnd);
                window.hwnd = nullptr;
                error = "插件 IPlugView::attached 失败";
            } else {
                window.attached = true;
                ApplyEditorScale(&window);
                if (!has_parent) {
                    ShowWindow(window.hwnd, SW_SHOWNORMAL);
                    UpdateWindow(window.hwnd);
                    SetForegroundWindow(window.hwnd);
                }
            }
        }
    }

    host->EditorThreadStarted(window.hwnd, GetCurrentThreadId(), error);
    SetEvent(args->started_event);

    if (window.attached && window.hwnd) {
        MSG msg{};
        while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }

    if (window.view) {
        window.view->setFrame(nullptr);
        if (window.attached)
            window.view->removed();
        window.view->release();
        window.view = nullptr;
    }
    if (window.hwnd && IsWindow(window.hwnd))
        DestroyWindow(window.hwnd);
    host->EditorThreadStopped();
    if (controller)
        controller->release();
    if (com_initialized)
        CoUninitialize();
    delete args;
    return 0;
}

ComponentHandler::ComponentHandler(Vst3Host *host)
    : host_(host), refs_(1)
{
}

tresult PLUGIN_API ComponentHandler::queryInterface(const TUID iid, void **obj)
{
    if (!obj)
        return kInvalidArgument;
    if (FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(FUnknown)) ||
        FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(IComponentHandler))) {
        addRef();
        *obj = static_cast<IComponentHandler *>(this);
        return kResultOk;
    }
    if (FUnknownPrivate::iidEqual(iid, INLINE_UID_OF(IComponentHandler2))) {
        addRef();
        *obj = static_cast<IComponentHandler2 *>(this);
        return kResultOk;
    }
    *obj = nullptr;
    return kNoInterface;
}

uint32 PLUGIN_API ComponentHandler::addRef()
{
    return static_cast<uint32>(InterlockedIncrement(&refs_));
}

uint32 PLUGIN_API ComponentHandler::release()
{
    const LONG count = InterlockedDecrement(&refs_);
    if (count == 0) {
        delete this;
        return 0;
    }
    return static_cast<uint32>(count);
}

tresult PLUGIN_API ComponentHandler::beginEdit(ParamID)
{
    return kResultOk;
}

tresult PLUGIN_API ComponentHandler::performEdit(ParamID id, ParamValue value)
{
    if (host_)
        host_->OnPerformEdit(id, value);
    return kResultOk;
}

tresult PLUGIN_API ComponentHandler::endEdit(ParamID)
{
    return kResultOk;
}

tresult PLUGIN_API ComponentHandler::restartComponent(int32 flags)
{
    if (host_)
        host_->OnRestartComponent(flags);
    return kResultOk;
}

tresult PLUGIN_API ComponentHandler::setDirty(TBool state)
{
    if (host_)
        host_->OnSetDirty(state != 0);
    return kResultOk;
}

tresult PLUGIN_API ComponentHandler::requestOpenEditor(FIDString)
{
    return kResultFalse;
}

tresult PLUGIN_API ComponentHandler::startGroupEdit()
{
    return kResultOk;
}

tresult PLUGIN_API ComponentHandler::finishGroupEdit()
{
    return kResultOk;
}

Vst3Host::Vst3Host()
    : module_(nullptr),
      factory_(nullptr),
      component_(nullptr),
      processor_(nullptr),
      controller_(nullptr),
      component_connection_(nullptr),
      controller_connection_(nullptr),
      host_app_(nullptr),
      handler_(nullptr),
      pending_changes_(nullptr),
      output_changes_(nullptr),
      component_initialized_(false),
      module_initialized_(false),
      controller_initialized_(false),
      component_active_(false),
      processing_(false),
      buses_activated_(false),
      connections_made_(false),
      same_component_controller_(false),
      bypassed_(false),
      faulted_(false),
      state_dirty_(false),
      initialized_ok_(false),
      editor_probed_(false),
      editor_available_(false),
      editor_open_(false),
      editor_starting_(false),
      sample_rate_(0),
      max_block_(0),
      channels_(0),
      requested_arrangement_(0),
      input_arrangement_(SpeakerArr::kEmpty),
      output_arrangement_(SpeakerArr::kEmpty),
      input_bus_index_(-1),
      output_bus_index_(-1),
      input_bus_count_(0),
      output_bus_count_(0),
      latency_samples_(0),
      tail_samples_(0),
      restart_flags_(0),
      position_samples_(0)
{
    memset(class_uid_, 0, sizeof(class_uid_));
    InitializeCriticalSection(&cs_);
}

Vst3Host::~Vst3Host()
{
    Destroy();
    DeleteCriticalSection(&cs_);
}

void Vst3Host::SetFault(const std::string &stage, const std::string &message)
{
    faulted_ = true;
    fault_stage_ = stage;
    fault_msg_ = message;
    last_error_ = message;
}

void Vst3Host::ClearFault()
{
    faulted_ = false;
    fault_stage_.clear();
    fault_msg_.clear();
}

bool Vst3Host::ChoosePluginClass(const char *requested_uid, std::string &err)
{
    if (!factory_) {
        err = "插件工厂为空";
        return false;
    }
    TUID requested{};
    const bool has_requested = requested_uid && *requested_uid;
    if (has_requested && !ParseClassUid(requested_uid, requested, err))
        return false;

    const int32 count = factory_->countClasses();
    int32 selected = -1;
    PClassInfo selected_info{};
    for (int32 i = 0; i < count; ++i) {
        PClassInfo info{};
        if (factory_->getClassInfo(i, &info) != kResultOk)
            continue;
        if (strncmp(info.category, kVstAudioEffectClass,
                    sizeof(kVstAudioEffectClass)) != 0)
            continue;
        if (has_requested && !FUnknownPrivate::iidEqual(info.cid, requested))
            continue;
        selected = i;
        selected_info = info;
        break;
    }
    if (selected < 0) {
        err = has_requested ? "未找到指定 UID 的 VST3 音频效果类"
                            : "VST3 模块中没有音频效果类";
        return false;
    }
    memcpy(class_uid_, selected_info.cid, sizeof(class_uid_));
    class_uid_text_ = FormatClassUid(class_uid_);
    plugin_name_ = BoundedAscii(selected_info.name, sizeof(selected_info.name));

    PFactoryInfo factory_info{};
    if (factory_->getFactoryInfo(&factory_info) == kResultOk)
        plugin_vendor_ = BoundedAscii(factory_info.vendor,
                                      sizeof(factory_info.vendor));

    IPluginFactory2 *factory2 = nullptr;
    if (factory_->queryInterface(INLINE_UID_OF(IPluginFactory2),
                                 reinterpret_cast<void **>(&factory2)) ==
        kResultOk && factory2) {
        PClassInfo2 info2{};
        if (factory2->getClassInfo2(selected, &info2) == kResultOk) {
            const std::string name =
                BoundedAscii(info2.name, sizeof(info2.name));
            const std::string vendor =
                BoundedAscii(info2.vendor, sizeof(info2.vendor));
            if (!name.empty())
                plugin_name_ = name;
            if (!vendor.empty())
                plugin_vendor_ = vendor;
        }
        factory2->release();
    }

    IPluginFactory3 *factory3 = nullptr;
    if (factory_->queryInterface(INLINE_UID_OF(IPluginFactory3),
                                 reinterpret_cast<void **>(&factory3)) ==
        kResultOk && factory3) {
        PClassInfoW info_w{};
        if (factory3->getClassInfoUnicode(selected, &info_w) == kResultOk) {
            const std::string name =
                Utf16ToUtf8(info_w.name, sizeof(info_w.name) / sizeof(info_w.name[0]));
            const std::string vendor =
                Utf16ToUtf8(info_w.vendor,
                            sizeof(info_w.vendor) / sizeof(info_w.vendor[0]));
            if (!name.empty())
                plugin_name_ = name;
            if (!vendor.empty())
                plugin_vendor_ = vendor;
        }
        factory3->release();
    }
    if (plugin_name_.empty())
        plugin_name_ = "VST3 Audio Effect";
    return true;
}

bool Vst3Host::InitializePluginObjects(std::string &err)
{
    host_app_ = new HostApplication();
    handler_ = new ComponentHandler(this);
    pending_changes_ = new ParameterChanges();
    output_changes_ = new ParameterChanges();

    IPluginFactory3 *factory3 = nullptr;
    if (factory_->queryInterface(INLINE_UID_OF(IPluginFactory3),
                                 reinterpret_cast<void **>(&factory3)) ==
        kResultOk && factory3) {
        factory3->setHostContext(host_app_);
        factory3->release();
    }

    if (factory_->createInstance(class_uid_, INLINE_UID_OF(IComponent),
                                 reinterpret_cast<void **>(&component_)) !=
            kResultOk ||
        !component_) {
        err = "创建 VST3 IComponent 实例失败";
        return false;
    }

    TUID controller_cid{};
    const bool has_controller_cid =
        component_->getControllerClassId(controller_cid) == kResultOk;
    if (component_->queryInterface(INLINE_UID_OF(IEditController),
                                   reinterpret_cast<void **>(&controller_)) ==
            kResultOk &&
        controller_) {
        same_component_controller_ = true;
    } else if (has_controller_cid) {
        controller_ = nullptr;
        if (factory_->createInstance(controller_cid,
                                     INLINE_UID_OF(IEditController),
                                     reinterpret_cast<void **>(&controller_)) !=
                kResultOk ||
            !controller_) {
            err = "创建 VST3 IEditController 实例失败";
            return false;
        }
        same_component_controller_ = false;
    } else {
        controller_ = nullptr;
        same_component_controller_ = false;
    }

    if (component_->initialize(host_app_) != kResultOk) {
        err = "VST3 IComponent::initialize 失败";
        return false;
    }
    component_initialized_ = true;

    if (controller_ && !same_component_controller_) {
        if (controller_->initialize(host_app_) != kResultOk) {
            err = "VST3 IEditController::initialize 失败";
            return false;
        }
        controller_initialized_ = true;
    }

    if (controller_) {
        if (controller_->setComponentHandler(handler_) != kResultOk) {
            err = "VST3 IEditController::setComponentHandler 失败";
            return false;
        }
    }

    if (component_->queryInterface(INLINE_UID_OF(IAudioProcessor),
                                   reinterpret_cast<void **>(&processor_)) !=
            kResultOk ||
        !processor_) {
        err = "组件不支持 VST3 IAudioProcessor";
        return false;
    }

    if (controller_ && !same_component_controller_) {
        component_->queryInterface(INLINE_UID_OF(IConnectionPoint),
                                   reinterpret_cast<void **>(&component_connection_));
        controller_->queryInterface(INLINE_UID_OF(IConnectionPoint),
                                    reinterpret_cast<void **>(&controller_connection_));
        if (component_connection_ && controller_connection_) {
            component_connection_->connect(controller_connection_);
            controller_connection_->connect(component_connection_);
            connections_made_ = true;
        }
    }
    return true;
}

bool Vst3Host::LoadInitialState(std::string &err)
{
    if (state_path_.empty())
        return true;
    const std::wstring &wide = state_path_wide_;
    if (!FileExists(wide))
        return true;
    WIN32_FILE_ATTRIBUTE_DATA attrs{};
    if (!GetFileAttributesExW(wide.c_str(), GetFileExInfoStandard, &attrs)) {
        err = FormatError("无法读取 VST3 状态文件属性", GetLastError());
        return false;
    }
    if (attrs.nFileSizeHigh == 0 && attrs.nFileSizeLow == 0)
        return true;
    return LoadStateFromWide(wide, err);
}

bool Vst3Host::ConfigureAudio(std::string &err)
{
    if (processor_->canProcessSampleSize(kSample32) != kResultTrue) {
        err = "VST3 插件不支持 32 位浮点处理";
        return false;
    }
    input_bus_count_ = component_->getBusCount(kAudio, kInput);
    output_bus_count_ = component_->getBusCount(kAudio, kOutput);
    if (input_bus_count_ <= 0 || output_bus_count_ <= 0) {
        err = "VST3 音频效果缺少输入或输出总线";
        return false;
    }

    input_bus_index_ = -1;
    output_bus_index_ = -1;
    for (int32 i = 0; i < input_bus_count_; ++i) {
        BusInfo info{};
        if (component_->getBusInfo(kAudio, kInput, i, info) == kResultOk &&
            info.busType == kMain) {
            input_bus_index_ = i;
            break;
        }
    }
    for (int32 i = 0; i < output_bus_count_; ++i) {
        BusInfo info{};
        if (component_->getBusInfo(kAudio, kOutput, i, info) == kResultOk &&
            info.busType == kMain) {
            output_bus_index_ = i;
            break;
        }
    }
    if (input_bus_index_ < 0 || output_bus_index_ < 0) {
        err = "VST3 插件缺少主音频输入或输出总线";
        return false;
    }

    SpeakerArrangement requested = static_cast<SpeakerArrangement>(
        requested_arrangement_);
    if (requested == SpeakerArr::kEmpty ||
        static_cast<uint32_t>(SpeakerArr::getChannelCount(requested)) != channels_)
        requested = DefaultArrangementForChannels(channels_);
    if (static_cast<uint32_t>(SpeakerArr::getChannelCount(requested)) != channels_) {
        err = "无法为当前声道数构造 VST3 扬声器布局";
        return false;
    }

    std::vector<SpeakerArrangement> inputs(
        static_cast<size_t>(input_bus_count_), SpeakerArr::kEmpty);
    std::vector<SpeakerArrangement> outputs(
        static_cast<size_t>(output_bus_count_), SpeakerArr::kEmpty);
    inputs[static_cast<size_t>(input_bus_index_)] = requested;
    outputs[static_cast<size_t>(output_bus_index_)] = requested;
    const tresult bus_result =
        processor_->setBusArrangements(inputs.data(), input_bus_count_,
                                       outputs.data(), output_bus_count_);
    if (!IsSuccessOrAdapted(bus_result)) {
        err = "VST3 IAudioProcessor::setBusArrangements 失败";
        return false;
    }

    input_channel_counts_.assign(static_cast<size_t>(input_bus_count_), 0);
    output_channel_counts_.assign(static_cast<size_t>(output_bus_count_), 0);
    for (int32 i = 0; i < input_bus_count_; ++i) {
        SpeakerArrangement arrangement = SpeakerArr::kEmpty;
        processor_->getBusArrangement(kInput, i, arrangement);
        uint32_t count = static_cast<uint32_t>(
            SpeakerArr::getChannelCount(arrangement));
        if (!count) {
            BusInfo info{};
            if (component_->getBusInfo(kAudio, kInput, i, info) == kResultOk)
                count = static_cast<uint32_t>(std::max<int32>(0, info.channelCount));
        }
        input_channel_counts_[static_cast<size_t>(i)] = count;
    }
    for (int32 i = 0; i < output_bus_count_; ++i) {
        SpeakerArrangement arrangement = SpeakerArr::kEmpty;
        processor_->getBusArrangement(kOutput, i, arrangement);
        uint32_t count = static_cast<uint32_t>(
            SpeakerArr::getChannelCount(arrangement));
        if (!count) {
            BusInfo info{};
            if (component_->getBusInfo(kAudio, kOutput, i, info) == kResultOk)
                count = static_cast<uint32_t>(std::max<int32>(0, info.channelCount));
        }
        output_channel_counts_[static_cast<size_t>(i)] = count;
    }

    const uint32_t actual_in =
        input_channel_counts_[static_cast<size_t>(input_bus_index_)];
    const uint32_t actual_out =
        output_channel_counts_[static_cast<size_t>(output_bus_index_)];
    if (actual_in != channels_ || actual_out != channels_) {
        char buffer[256];
        snprintf(buffer, sizeof(buffer),
                 "VST3 声道数不匹配：输入 %u，输出 %u，当前音频 %u",
                 actual_in, actual_out, channels_);
        err = buffer;
        return false;
    }

    input_arrangement_ = SpeakerArr::kEmpty;
    output_arrangement_ = SpeakerArr::kEmpty;
    processor_->getBusArrangement(kInput, input_bus_index_, input_arrangement_);
    processor_->getBusArrangement(kOutput, output_bus_index_, output_arrangement_);
    if (input_arrangement_ == SpeakerArr::kEmpty)
        input_arrangement_ = requested;
    if (output_arrangement_ == SpeakerArr::kEmpty)
        output_arrangement_ = requested;
    arrangement_name_ = ArrangementName(input_arrangement_);

    const size_t total_in =
        static_cast<size_t>(max_block_) * static_cast<size_t>(channels_);
    if (total_in == 0 || total_in > 16u * 1024u * 1024u) {
        err = "VST3 处理缓冲区大小无效";
        return false;
    }
    scratch_in_.assign(total_in, 0.0f);
    scratch_out_.assign(total_in, 0.0f);
    scratch_in_ptrs_.assign(channels_, nullptr);
    scratch_out_ptrs_.assign(channels_, nullptr);

    input_buses_.assign(static_cast<size_t>(input_bus_count_), AudioBusBuffers{});
    output_buses_.assign(static_cast<size_t>(output_bus_count_), AudioBusBuffers{});
    null_input_ptrs_.assign(static_cast<size_t>(input_bus_count_), {});
    null_output_ptrs_.assign(static_cast<size_t>(output_bus_count_), {});
    for (int32 i = 0; i < input_bus_count_; ++i) {
        const size_t idx = static_cast<size_t>(i);
        const uint32_t count = input_channel_counts_[idx];
        input_buses_[idx].numChannels = static_cast<int32>(count);
        input_buses_[idx].silenceFlags = 0;
        if (i == input_bus_index_) {
            input_buses_[idx].channelBuffers32 = scratch_in_ptrs_.data();
        } else {
            null_input_ptrs_[idx].assign(count, nullptr);
            input_buses_[idx].channelBuffers32 =
                null_input_ptrs_[idx].empty() ? nullptr
                                              : null_input_ptrs_[idx].data();
        }
    }
    for (int32 i = 0; i < output_bus_count_; ++i) {
        const size_t idx = static_cast<size_t>(i);
        const uint32_t count = output_channel_counts_[idx];
        output_buses_[idx].numChannels = static_cast<int32>(count);
        output_buses_[idx].silenceFlags = 0;
        if (i == output_bus_index_) {
            output_buses_[idx].channelBuffers32 = scratch_out_ptrs_.data();
        } else {
            null_output_ptrs_[idx].assign(count, nullptr);
            output_buses_[idx].channelBuffers32 =
                null_output_ptrs_[idx].empty() ? nullptr
                                               : null_output_ptrs_[idx].data();
        }
    }

    ProcessSetup setup{};
    setup.processMode = kRealtime;
    setup.symbolicSampleSize = kSample32;
    setup.maxSamplesPerBlock = static_cast<int32>(max_block_);
    setup.sampleRate = static_cast<SampleRate>(sample_rate_);
    if (processor_->setupProcessing(setup) != kResultOk) {
        err = "VST3 IAudioProcessor::setupProcessing 失败";
        return false;
    }
    return true;
}

bool Vst3Host::ActivateAudio(std::string &err)
{
    for (int32 i = 0; i < input_bus_count_; ++i) {
        const tresult result =
            component_->activateBus(kAudio, kInput, i, i == input_bus_index_);
        if (i == input_bus_index_ && result != kResultOk) {
            err = "激活 VST3 主输入总线失败";
            return false;
        }
    }
    for (int32 i = 0; i < output_bus_count_; ++i) {
        const tresult result =
            component_->activateBus(kAudio, kOutput, i, i == output_bus_index_);
        if (i == output_bus_index_ && result != kResultOk) {
            err = "激活 VST3 主输出总线失败";
            return false;
        }
    }
    buses_activated_ = true;
    if (component_->setActive(1) != kResultOk) {
        err = "VST3 IComponent::setActive(true) 失败";
        return false;
    }
    component_active_ = true;
    if (processor_->setProcessing(1) != kResultOk) {
        err = "VST3 IAudioProcessor::setProcessing(true) 失败";
        return false;
    }
    processing_ = true;
    RefreshLatency();
    return true;
}

bool Vst3Host::Init(const vst3_host_desc &desc, std::string &err)
{
    CriticalLock lock(&cs_);
    err.clear();
    if (desc.struct_size < sizeof(vst3_host_desc)) {
        err = "vst3_host_desc 结构大小不兼容";
        return false;
    }
    if (!desc.module_path || !*desc.module_path) {
        err = "未指定 VST3 插件路径";
        return false;
    }
    if (desc.sample_rate < 1000 || desc.sample_rate > 768000) {
        err = "采样率超出支持范围";
        return false;
    }
    if (desc.channels == 0 || desc.channels > kMaxChannels) {
        err = "声道数超出支持范围";
        return false;
    }
    const uint32_t max_block = desc.max_block_size ? desc.max_block_size : 1024u;
    if (max_block > kMaxBlockLimit) {
        err = "block-size 超过 65536 限制";
        return false;
    }
    sample_rate_ = desc.sample_rate;
    max_block_ = max_block;
    channels_ = desc.channels;
    requested_arrangement_ = desc.speaker_arrangement;
    state_path_ = desc.state_path ? desc.state_path : "";

    std::string path_err;
    const std::wstring module_input =
        Utf8ToWide(desc.module_path, path_err);
    if (module_input.empty()) {
        err = path_err;
        return false;
    }
    if (!IsAbsoluteWindowsPath(module_input)) {
        err = "VST3 插件路径必须是绝对路径";
        return false;
    }
    std::wstring module_binary;
    if (!ResolvePluginBinary(module_input, module_binary, err))
        return false;
    if (!state_path_.empty()) {
        const std::wstring state_wide = Utf8ToWide(state_path_.c_str(), path_err);
        if (state_wide.empty()) {
            err = path_err;
            return false;
        }
        if (!IsAbsoluteWindowsPath(state_wide)) {
            err = "VST3 状态文件必须是绝对路径";
            return false;
        }
        if (DirectoryExists(state_wide)) {
            err = "VST3 状态路径是目录";
            return false;
        }
        state_path_wide_ = state_wide;
    }

    module_ = LoadLibraryExW(module_binary.c_str(), nullptr,
                             LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR |
                                 LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!module_) {
        err = FormatError("加载 VST3 插件二进制失败", GetLastError());
        return false;
    }
    using InitModuleProc = bool(PLUGIN_API *)();
    const auto init_module =
        GetProcAddressTyped<InitModuleProc>(module_, "InitDll");
    if (init_module) {
        if (!init_module()) {
            err = "VST3 InitDll 初始化失败";
            return false;
        }
        module_initialized_ = true;
    }
    using GetFactoryProc = IPluginFactory *(PLUGIN_API *)();
    const auto get_factory =
        GetProcAddressTyped<GetFactoryProc>(module_, "GetPluginFactory");
    if (!get_factory) {
        err = "VST3 模块缺少 GetPluginFactory 导出";
        return false;
    }
    factory_ = get_factory();
    if (!factory_) {
        err = "VST3 GetPluginFactory 返回空指针";
        return false;
    }
    if (!ChoosePluginClass(desc.class_uid, err))
        return false;
    if (!InitializePluginObjects(err))
        return false;
    if (!LoadInitialState(err))
        return false;
    ProbeEditor();
    if (!ConfigureAudio(err))
        return false;
    if (!ActivateAudio(err))
        return false;
    initialized_ok_ = true;
    return true;
}

void Vst3Host::Destroy()
{
    // 先关闭独立 UI 线程，再释放控制器和插件模块。
    std::string editor_error;
    CloseEditor(editor_error);
    CriticalLock lock(&cs_);
    if (initialized_ok_ && component_ && !state_path_.empty() &&
        (state_dirty_ || !FileExists(state_path_wide_))) {
        std::string ignored;
        SaveStateLocked(state_path_, ignored);
    }
    if (processor_ && processing_) {
        processor_->setProcessing(0);
        processing_ = false;
    }
    if (component_ && component_active_) {
        component_->setActive(0);
        component_active_ = false;
    }
    if (component_ && buses_activated_) {
        for (int32 i = 0; i < input_bus_count_; ++i)
            component_->activateBus(kAudio, kInput, i, 0);
        for (int32 i = 0; i < output_bus_count_; ++i)
            component_->activateBus(kAudio, kOutput, i, 0);
        buses_activated_ = false;
    }
    if (connections_made_) {
        if (controller_connection_ && component_connection_)
            controller_connection_->disconnect(component_connection_);
        if (component_connection_ && controller_connection_)
            component_connection_->disconnect(controller_connection_);
        connections_made_ = false;
    }
    if (controller_connection_) {
        controller_connection_->release();
        controller_connection_ = nullptr;
    }
    if (component_connection_) {
        component_connection_->release();
        component_connection_ = nullptr;
    }
    if (controller_ && !same_component_controller_ && controller_initialized_) {
        controller_->terminate();
        controller_initialized_ = false;
    }
    if (component_ && component_initialized_) {
        component_->terminate();
        component_initialized_ = false;
    }
    if (controller_) {
        controller_->release();
        controller_ = nullptr;
    }
    if (processor_) {
        processor_->release();
        processor_ = nullptr;
    }
    if (component_) {
        component_->release();
        component_ = nullptr;
    }
    if (pending_changes_) {
        pending_changes_->release();
        pending_changes_ = nullptr;
    }
    if (output_changes_) {
        output_changes_->release();
        output_changes_ = nullptr;
    }
    if (handler_) {
        handler_->release();
        handler_ = nullptr;
    }
    if (host_app_) {
        host_app_->release();
        host_app_ = nullptr;
    }
    if (factory_) {
        factory_->release();
        factory_ = nullptr;
    }
    if (module_) {
        if (module_initialized_) {
            using ExitModuleProc = bool(PLUGIN_API *)();
            const auto exit_module =
                GetProcAddressTyped<ExitModuleProc>(module_, "ExitDll");
            if (exit_module)
                exit_module();
            module_initialized_ = false;
        }
        FreeLibrary(module_);
        module_ = nullptr;
    }
    initialized_ok_ = false;
    component_active_ = false;
    processing_ = false;
    buses_activated_ = false;
    same_component_controller_ = false;
}

void Vst3Host::ProbeEditor()
{
    // 不在这里创建视图，避免要求音频线程具备窗口消息环境。
    // 只要存在编辑控制器就允许用户尝试打开，真实可用性由 UI 线程创建 IPlugView 决定。
    editor_probed_ = true;
    editor_available_ = controller_ != nullptr;
}

bool Vst3Host::HasEditor()
{
    CriticalLock lock(&cs_);
    return editor_available_;
}

bool Vst3Host::EditorIsOpen()
{
    CriticalLock lock(&cs_);
    return editor_open_;
}

void Vst3Host::EditorThreadStarted(HWND hwnd, DWORD thread_id,
                                   const std::string &error)
{
    CriticalLock lock(&cs_);
    editor_starting_ = false;
    editor_thread_id_ = thread_id;
    if (hwnd) {
        editor_hwnd_ = hwnd;
        editor_open_ = true;
        editor_error_.clear();
    } else {
        editor_hwnd_ = nullptr;
        editor_open_ = false;
        editor_error_ = error.empty() ? "无法创建插件编辑器窗口" : error;
    }
}

void Vst3Host::EditorThreadStopped()
{
    CriticalLock lock(&cs_);
    editor_open_ = false;
    editor_hwnd_ = nullptr;
    editor_thread_id_ = 0;
}

bool Vst3Host::OpenEditor(const char *title, uint64_t parent_hwnd,
                          std::string &err)
{
    err.clear();
    {
        CriticalLock lock(&cs_);
        if (!initialized_ok_ || !controller_) {
            err = "VST3 插件尚未初始化，无法打开原生界面";
            return false;
        }
        if (editor_open_)
            return true;
        if (editor_starting_) {
            err = "VST3 插件界面正在打开";
            return false;
        }
    }

    // 用户点关闭按钮后线程已退出，但句柄可能还没回收；再次打开前先清理。
    {
        bool stale_thread = false;
        {
            CriticalLock lock(&cs_);
            stale_thread = editor_thread_ && !editor_open_ && !editor_starting_;
        }
        if (stale_thread) {
            std::string ignored;
            CloseEditor(ignored);
        }
    }

    HANDLE started = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    if (!started) {
        err = FormatError("创建 VST3 编辑器启动事件失败", GetLastError());
        return false;
    }

    IEditController *controller = nullptr;
    std::string title_copy = title && *title ? title : "VST3 插件";
    {
        CriticalLock lock(&cs_);
        if (!initialized_ok_ || !controller_) {
            CloseHandle(started);
            err = "VST3 插件尚未初始化，无法打开原生界面";
            return false;
        }
        if (!editor_available_) {
            CloseHandle(started);
            err = "该插件未提供原生图形界面";
            return false;
        }
        if (editor_open_) {
            CloseHandle(started);
            return true;
        }
        if (editor_starting_) {
            CloseHandle(started);
            err = "VST3 插件界面正在打开";
            return false;
        }
        controller_->addRef();
        controller = controller_;
        editor_starting_ = true;
        editor_error_.clear();
    }

    auto *args = new EditorThreadArgs();
    args->host = this;
    args->controller = controller;
    args->title = title_copy;
    args->parent_hwnd = parent_hwnd;
    args->started_event = started;
    HANDLE thread = CreateThread(nullptr, 0, EditorThreadProc, args, 0, nullptr);
    if (!thread) {
        const DWORD code = GetLastError();
        controller->release();
        {
            CriticalLock lock(&cs_);
            editor_starting_ = false;
        }
        CloseHandle(started);
        delete args;
        err = FormatError("创建 VST3 编辑器线程失败", code);
        return false;
    }
    {
        CriticalLock lock(&cs_);
        editor_thread_ = thread;
    }

    const DWORD wait = WaitForSingleObject(started, 15000);
    if (wait != WAIT_OBJECT_0) {
        {
            CriticalLock lock(&cs_);
            editor_starting_ = false;
        }
        err = "打开 VST3 插件界面超时";
        return false;
    }

    bool opened = false;
    std::string thread_error;
    HWND hwnd = nullptr;
    {
        CriticalLock lock(&cs_);
        opened = editor_open_;
        hwnd = editor_hwnd_;
        thread_error = editor_error_;
        editor_starting_ = false;
    }
    CloseHandle(started);
    if (!opened) {
        err = thread_error.empty() ? "无法打开 VST3 插件界面" : thread_error;
        std::string ignored;
        CloseEditor(ignored);
        return false;
    }
    (void)hwnd;
    return true;
}

bool Vst3Host::CloseEditor(std::string &err)
{
    err.clear();
    HANDLE thread = nullptr;
    DWORD thread_id = 0;
    HWND hwnd = nullptr;
    {
        CriticalLock lock(&cs_);
        if (!editor_thread_ && !editor_open_)
            return true;
        thread = editor_thread_;
        thread_id = editor_thread_id_;
        hwnd = editor_hwnd_;
    }

    if (hwnd && IsWindow(hwnd))
        PostMessageW(hwnd, WM_CLOSE, 0, 0);
    else if (thread_id)
        PostThreadMessageW(thread_id, WM_QUIT, 0, 0);

    if (thread) {
        DWORD wait = WaitForSingleObject(thread, 10000);
        if (wait == WAIT_TIMEOUT) {
            if (thread_id)
                PostThreadMessageW(thread_id, WM_QUIT, 0, 0);
            wait = WaitForSingleObject(thread, 5000);
        }
        if (wait != WAIT_OBJECT_0) {
            err = "关闭 VST3 插件界面超时";
            return false;
        }
    }

    {
        CriticalLock lock(&cs_);
        if (editor_thread_) {
            CloseHandle(editor_thread_);
            editor_thread_ = nullptr;
        }
        editor_thread_id_ = 0;
        editor_hwnd_ = nullptr;
        editor_open_ = false;
        if (initialized_ok_ && !state_path_.empty() && state_dirty_) {
            std::string save_error;
            if (!SaveStateLocked(state_path_, save_error) && save_error.size())
                editor_error_ = save_error;
        }
    }
    return true;
}

void Vst3Host::RefreshLatency()
{
    if (!processor_)
        return;
    latency_samples_ = processor_->getLatencySamples();
    tail_samples_ = processor_->getTailSamples();
    restart_flags_ = 0;
}

bool Vst3Host::ResetLocked(std::string &err)
{
    if (!processor_ || !component_ || !component_active_ || !processing_) {
        err = "VST3 插件尚未初始化";
        return false;
    }
    if (processor_->setProcessing(0) != kResultOk) {
        err = "VST3 停止处理失败";
        return false;
    }
    processing_ = false;
    if (component_->setActive(0) != kResultOk) {
        err = "VST3 停用组件失败";
        return false;
    }
    component_active_ = false;
    ProcessSetup setup{};
    setup.processMode = kRealtime;
    setup.symbolicSampleSize = kSample32;
    setup.maxSamplesPerBlock = static_cast<int32>(max_block_);
    setup.sampleRate = static_cast<SampleRate>(sample_rate_);
    if (processor_->setupProcessing(setup) != kResultOk) {
        err = "VST3 重置 setupProcessing 失败";
        return false;
    }
    for (int32 i = 0; i < input_bus_count_; ++i)
        component_->activateBus(kAudio, kInput, i, i == input_bus_index_);
    for (int32 i = 0; i < output_bus_count_; ++i)
        component_->activateBus(kAudio, kOutput, i, i == output_bus_index_);
    if (component_->setActive(1) != kResultOk) {
        err = "VST3 重新激活组件失败";
        return false;
    }
    component_active_ = true;
    if (processor_->setProcessing(1) != kResultOk) {
        err = "VST3 重新开始处理失败";
        return false;
    }
    processing_ = true;
    position_samples_ = 0;
    RefreshLatency();
    ClearFault();
    return true;
}

bool Vst3Host::Reset(std::string &err)
{
    CriticalLock lock(&cs_);
    return ResetLocked(err);
}

bool Vst3Host::Process(const float *const *inputs, float *const *outputs,
                       uint32_t frames, std::string &err)
{
    CriticalLock lock(&cs_);
    if (faulted_) {
        err = fault_msg_.empty() ? "VST3 插件已进入故障直通状态" : fault_msg_;
        return false;
    }
    if (!initialized_ok_ || !processor_ || !processing_) {
        err = "VST3 插件尚未初始化";
        return false;
    }
    if (frames == 0)
        return true;
    if (!inputs || !outputs) {
        err = "VST3 输入或输出缓冲区为空";
        return false;
    }
    if (bypassed_) {
        for (uint32_t c = 0; c < channels_; ++c) {
            if (!inputs[c] || !outputs[c]) {
                err = "VST3 旁通缓冲区为空";
                return false;
            }
            if (inputs[c] != outputs[c])
                memmove(outputs[c], inputs[c],
                        static_cast<size_t>(frames) * sizeof(float));
        }
        return true;
    }
    if (restart_flags_ & kLatencyChanged)
        RefreshLatency();

    uint32_t offset = 0;
    bool first_chunk = true;
    while (offset < frames) {
        const uint32_t chunk =
            std::min<uint32_t>(max_block_, frames - offset);
        for (uint32_t c = 0; c < channels_; ++c) {
            if (!inputs[c] || !outputs[c]) {
                err = "VST3 音频平面指针为空";
                return false;
            }
            memcpy(scratch_in_.data() +
                       static_cast<size_t>(c) * max_block_,
                   inputs[c] + offset,
                   static_cast<size_t>(chunk) * sizeof(float));
            scratch_in_ptrs_[c] =
                scratch_in_.data() + static_cast<size_t>(c) * max_block_;
            memset(scratch_out_.data() +
                       static_cast<size_t>(c) * max_block_,
                   0, static_cast<size_t>(chunk) * sizeof(float));
            scratch_out_ptrs_[c] =
                scratch_out_.data() + static_cast<size_t>(c) * max_block_;
        }

        ProcessContext context{};
        context.state = ProcessContext::kPlaying |
                        ProcessContext::kContTimeValid;
        context.sampleRate = static_cast<double>(sample_rate_);
        context.projectTimeSamples = position_samples_;
        context.continousTimeSamples = position_samples_;

        ProcessData data{};
        data.processMode = kRealtime;
        data.symbolicSampleSize = kSample32;
        data.numSamples = static_cast<int32>(chunk);
        data.numInputs = input_bus_count_;
        data.numOutputs = output_bus_count_;
        data.inputs = input_buses_.data();
        data.outputs = output_buses_.data();
        data.inputParameterChanges =
            first_chunk && pending_changes_ && !pending_changes_->Empty()
                ? pending_changes_
                : nullptr;
        output_changes_->Clear();
        data.outputParameterChanges = output_changes_;
        data.inputEvents = nullptr;
        data.outputEvents = nullptr;
        data.processContext = &context;

        const tresult result = processor_->process(data);
        output_changes_->Clear();
        if (result != kResultOk) {
            char buffer[128];
            snprintf(buffer, sizeof(buffer),
                     "VST3 IAudioProcessor::process 返回 0x%08x",
                     static_cast<unsigned>(result));
            err = buffer;
            SetFault("process", err);
            return false;
        }
        if (first_chunk)
            pending_changes_->Clear();
        first_chunk = false;
        position_samples_ += chunk;

        for (uint32_t c = 0; c < channels_; ++c) {
            memcpy(outputs[c] + offset,
                   scratch_out_.data() +
                       static_cast<size_t>(c) * max_block_,
                   static_cast<size_t>(chunk) * sizeof(float));
        }
        offset += chunk;
    }
    if (restart_flags_ & kLatencyChanged)
        RefreshLatency();
    return true;
}

void Vst3Host::SetBypass(bool bypass)
{
    CriticalLock lock(&cs_);
    bypassed_ = bypass;
}

int Vst3Host::ParamCount()
{
    CriticalLock lock(&cs_);
    if (!controller_)
        return 0;
    return std::max<int32>(0, controller_->getParameterCount());
}

bool Vst3Host::HasParamId(ParamID id) const
{
    ParameterInfo info{};
    return FindParamInfo(id, info);
}

bool Vst3Host::FindParamInfo(ParamID id, ParameterInfo &out) const
{
    if (!controller_)
        return false;
    const int32 count = controller_->getParameterCount();
    for (int32 i = 0; i < count; ++i) {
        ParameterInfo info{};
        if (controller_->getParameterInfo(i, info) == kResultOk &&
            info.id == id) {
            out = info;
            return true;
        }
    }
    return false;
}

bool Vst3Host::ParamInfo(int index, vst3_host_param_info *out)
{
    CriticalLock lock(&cs_);
    if (!out || !controller_)
        return false;
    const int32 count = controller_->getParameterCount();
    if (index < 0 || index >= count)
        return false;
    ParameterInfo info{};
    if (controller_->getParameterInfo(index, info) != kResultOk)
        return false;
    memset(out, 0, sizeof(*out));
    out->struct_size = sizeof(*out);
    out->id = static_cast<uint32_t>(info.id);
    out->index = index;
    out->step_count = info.stepCount;
    out->flags = info.flags;
    out->default_normalized = info.defaultNormalizedValue;
    out->min_plain = controller_->normalizedParamToPlain(info.id, 0.0);
    out->max_plain = controller_->normalizedParamToPlain(info.id, 1.0);
    CopyText(out->title, sizeof(out->title),
             Utf16ToUtf8(info.title, 128));
    CopyText(out->short_title, sizeof(out->short_title),
             Utf16ToUtf8(info.shortTitle, 128));
    CopyText(out->units, sizeof(out->units),
             Utf16ToUtf8(info.units, 128));
    return true;
}

bool Vst3Host::ParamGet(ParamID id, double *normalized)
{
    CriticalLock lock(&cs_);
    if (!controller_ || !normalized || !HasParamId(id))
        return false;
    *normalized = controller_->getParamNormalized(id);
    return std::isfinite(*normalized);
}

bool Vst3Host::ParamSet(ParamID id, double normalized)
{
    CriticalLock lock(&cs_);
    if (!controller_)
        return false;
    ParameterInfo info{};
    if (!FindParamInfo(id, info))
        return false;
    if (info.flags & (ParameterInfo::kIsReadOnly | ParameterInfo::kIsHidden))
        return false;
    const double value = std::clamp(normalized, 0.0, 1.0);
    if (controller_->setParamNormalized(id, value) != kResultOk)
        return false;
    if (pending_changes_)
        pending_changes_->SetParam(id, value);
    state_dirty_ = true;
    return true;
}

bool Vst3Host::ParamGetPlain(ParamID id, double *plain)
{
    CriticalLock lock(&cs_);
    if (!controller_ || !plain || !HasParamId(id))
        return false;
    const double normalized = controller_->getParamNormalized(id);
    *plain = controller_->normalizedParamToPlain(id, normalized);
    return std::isfinite(*plain);
}

bool Vst3Host::ParamSetPlain(ParamID id, double plain)
{
    CriticalLock lock(&cs_);
    if (!controller_ || !HasParamId(id) || !std::isfinite(plain))
        return false;
    const double normalized = controller_->plainParamToNormalized(id, plain);
    if (!std::isfinite(normalized))
        return false;
    return ParamSet(id, normalized);
}

void Vst3Host::OnPerformEdit(ParamID id, ParamValue value)
{
    CriticalLock lock(&cs_);
    if (!pending_changes_)
        return;
    const double clamped = std::isfinite(value)
                               ? std::clamp(static_cast<double>(value), 0.0, 1.0)
                               : 0.0;
    if (controller_ && HasParamId(id))
        controller_->setParamNormalized(id, clamped);
    pending_changes_->SetParam(id, clamped);
    state_dirty_ = true;
}

void Vst3Host::OnRestartComponent(int32 flags)
{
    CriticalLock lock(&cs_);
    restart_flags_ |= flags;
    if (flags & kParamValuesChanged)
        state_dirty_ = true;
}

void Vst3Host::OnSetDirty(bool dirty)
{
    CriticalLock lock(&cs_);
    if (dirty)
        state_dirty_ = true;
}

bool Vst3Host::SaveStateToWide(const std::wstring &path, std::string &err)
{
    if (!component_) {
        err = "VST3 组件未初始化";
        return false;
    }
    // 暂停或音频已预读时，插件组件还没消费控制器的变更。保存未提交队列，重载后交给首块音频。
    std::vector<uint8_t> changes;
    for (int32 i = 0; pending_changes_ && i < pending_changes_->getParameterCount(); ++i) {
        auto *queue = pending_changes_->getParameterData(i);
        int32 offset = 0;
        double value = 0;
        if (!queue || queue->getPoint(queue->getPointCount() - 1, offset, value) != kResultOk)
            continue;
        const ParamID id = queue->getParameterId();
        const size_t pos = changes.size();
        changes.resize(pos + sizeof(id) + sizeof(value));
        memcpy(changes.data() + pos, &id, sizeof(id));
        memcpy(changes.data() + pos + sizeof(id), &value, sizeof(value));
    }
    auto *component_stream = new MemoryStream();
    tresult result = component_->getState(component_stream);
    if (result != kResultOk) {
        component_stream->release();
        err = "VST3 IComponent::getState 失败";
        return false;
    }
    std::vector<uint8_t> controller_bytes;
    if (controller_ && !same_component_controller_) {
        auto *controller_stream = new MemoryStream();
        result = controller_->getState(controller_stream);
        if (result != kResultOk && result != kResultFalse &&
            result != kNotImplemented) {
            controller_stream->release();
            component_stream->release();
            char buffer[128];
            snprintf(buffer, sizeof(buffer),
                     "VST3 IEditController::getState 失败：0x%08x",
                     static_cast<unsigned>(result));
            err = buffer;
            return false;
        }
        if (result == kResultOk)
            controller_bytes = controller_stream->bytes();
        controller_stream->release();
    }
    const std::vector<uint8_t> component_bytes = component_stream->bytes();
    component_stream->release();
    if (component_bytes.size() > kMaxStateBytes ||
        controller_bytes.size() > kMaxStateBytes ||
        component_bytes.size() + controller_bytes.size() + changes.size() + sizeof(StateHeader) >
            kMaxStateBytes) {
        err = "VST3 状态数据超过 64 MiB 限制";
        return false;
    }

    StateHeader header{};
    memcpy(header.magic, kStateMagic, sizeof(header.magic));
    header.version = kStateVersion;
    memcpy(header.uid, class_uid_, sizeof(header.uid));
    header.component_size = static_cast<uint32_t>(component_bytes.size());
    header.controller_size = static_cast<uint32_t>(controller_bytes.size());

    std::vector<uint8_t> file(sizeof(header) + component_bytes.size() +
                              controller_bytes.size());
    memcpy(file.data(), &header, sizeof(header));
    if (!component_bytes.empty())
        memcpy(file.data() + sizeof(header), component_bytes.data(),
               component_bytes.size());
    if (!controller_bytes.empty())
        memcpy(file.data() + sizeof(header) + component_bytes.size(),
               controller_bytes.data(), controller_bytes.size());
    file.insert(file.end(), changes.begin(), changes.end());
    return WriteAllBytesAtomic(path, file, err);
}

bool Vst3Host::LoadStateFromWide(const std::wstring &path, std::string &err)
{
    if (!component_) {
        err = "VST3 组件未初始化";
        return false;
    }
    std::vector<uint8_t> file;
    bool exists = false;
    if (!ReadAllBytes(path, file, exists, err))
        return false;
    if (!exists) {
        err = "VST3 状态文件不存在";
        return false;
    }
    if (file.size() < sizeof(StateHeader)) {
        err = "VST3 状态文件头不完整";
        return false;
    }
    StateHeader header{};
    memcpy(&header, file.data(), sizeof(header));
    if (memcmp(header.magic, kStateMagic, sizeof(header.magic)) != 0 ||
        (header.version != 1 && header.version != kStateVersion)) {
        err = "VST3 状态文件格式或版本不受支持";
        return false;
    }
    if (memcmp(header.uid, class_uid_, sizeof(header.uid)) != 0) {
        err = "VST3 状态文件属于其他插件类";
        return false;
    }
    const uint64_t total = static_cast<uint64_t>(sizeof(header)) +
                           header.component_size + header.controller_size;
    constexpr size_t stride = sizeof(ParamID) + sizeof(double);
    if (total > file.size() || (header.version == 1 && total != file.size()) ||
        (file.size() - total) % stride || (file.size() - total) / stride > 65536) {
        err = "VST3 状态文件长度不匹配";
        return false;
    }
    std::vector<uint8_t> component_bytes(
        file.begin() + sizeof(header),
        file.begin() + sizeof(header) + header.component_size);
    std::vector<uint8_t> controller_bytes(
        file.begin() + sizeof(header) + header.component_size, file.begin() + total);

    auto *component_stream = new MemoryStream(component_bytes);
    tresult result = component_->setState(component_stream);
    component_stream->release();
    if (result != kResultOk) {
        err = "VST3 IComponent::setState 失败";
        return false;
    }
    if (controller_ && !same_component_controller_) {
        auto *component_copy = new MemoryStream(component_bytes);
        result = controller_->setComponentState(component_copy);
        component_copy->release();
        if (result != kResultOk) {
            err = "VST3 IEditController::setComponentState 失败";
            return false;
        }
        if (!controller_bytes.empty()) {
            auto *controller_stream = new MemoryStream(controller_bytes);
            result = controller_->setState(controller_stream);
            controller_stream->release();
            if (result != kResultOk) {
                err = "VST3 IEditController::setState 失败";
                return false;
            }
        }
    }
    if (pending_changes_)
        pending_changes_->Clear();
    for (size_t pos = total; pos < file.size(); pos += stride) {
        ParamID id;
        double value;
        memcpy(&id, file.data() + pos, sizeof(id));
        memcpy(&value, file.data() + pos + sizeof(id), sizeof(value));
        if (!std::isfinite(value) || value < 0 || value > 1 || !ParamSet(id, value)) {
            err = "VST3 待提交参数无效";
            return false;
        }
    }
    state_dirty_ = false;
    return true;
}

bool Vst3Host::SaveStateLocked(const std::string &path, std::string &err)
{
    if (path.empty()) {
        err = "未指定 VST3 状态文件路径";
        return false;
    }
    std::string path_err;
    const std::wstring wide = Utf8ToWide(path.c_str(), path_err);
    if (wide.empty()) {
        err = path_err;
        return false;
    }
    if (!IsAbsoluteWindowsPath(wide)) {
        err = "VST3 状态文件必须是绝对路径";
        return false;
    }
    if (!SaveStateToWide(wide, err))
        return false;
    if (path == state_path_)
        state_dirty_ = false;
    return true;
}

bool Vst3Host::LoadStateLocked(const std::string &path, std::string &err)
{
    if (path.empty()) {
        err = "未指定 VST3 状态文件路径";
        return false;
    }
    std::string path_err;
    const std::wstring wide = Utf8ToWide(path.c_str(), path_err);
    if (wide.empty()) {
        err = path_err;
        return false;
    }
    if (!IsAbsoluteWindowsPath(wide)) {
        err = "VST3 状态文件必须是绝对路径";
        return false;
    }
    return LoadStateFromWide(wide, err);
}

bool Vst3Host::SaveState(const char *path, std::string &err)
{
    CriticalLock lock(&cs_);
    err.clear();
    const bool ok = SaveStateLocked(path ? path : "", err);
    if (!ok)
        last_error_ = err;
    return ok;
}

bool Vst3Host::LoadState(const char *path, std::string &err)
{
    CriticalLock lock(&cs_);
    err.clear();
    const bool ok = LoadStateLocked(path ? path : "", err);
    if (!ok)
        last_error_ = err;
    return ok;
}

void Vst3Host::GetStatus(vst3_host_status *out)
{
    CriticalLock lock(&cs_);
    if (!out)
        return;
    if (processor_ && (restart_flags_ & kLatencyChanged))
        RefreshLatency();
    vst3_host_status status{};
    status.struct_size = sizeof(status);
    status.active = (processing_ && !faulted_) ? 1 : 0;
    status.bypassed = bypassed_ ? 1 : 0;
    status.faulted = faulted_ ? 1 : 0;
    status.sample_rate = static_cast<int32_t>(sample_rate_);
    status.channels = static_cast<int32_t>(channels_);
    status.input_channels = static_cast<int32_t>(channels_);
    status.output_channels = static_cast<int32_t>(channels_);
    status.latency_samples = latency_samples_;
    status.tail_samples = tail_samples_;
    status.has_editor = editor_available_ ? 1 : 0;
    status.editor_open = editor_open_ ? 1 : 0;
    status.editor_hwnd =
        editor_hwnd_ ? static_cast<uint64_t>(
                           reinterpret_cast<uintptr_t>(editor_hwnd_))
                     : 0;
    status.state_dirty = state_dirty_ ? 1 : 0;
    status.latency_ms = sample_rate_
                            ? static_cast<double>(latency_samples_) * 1000.0 /
                                  static_cast<double>(sample_rate_)
                            : 0.0;
    CopyText(status.plugin_name, sizeof(status.plugin_name), plugin_name_);
    CopyText(status.plugin_vendor, sizeof(status.plugin_vendor),
             plugin_vendor_);
    CopyText(status.plugin_uid, sizeof(status.plugin_uid), class_uid_text_);
    CopyText(status.arrangement, sizeof(status.arrangement), arrangement_name_);
    CopyText(status.fault_stage, sizeof(status.fault_stage), fault_stage_);
    CopyText(status.fault_msg, sizeof(status.fault_msg), fault_msg_);
    CopyText(status.state_path, sizeof(status.state_path), state_path_);
    CopyText(status.last_error, sizeof(status.last_error), last_error_);
    CopyText(status.editor_error, sizeof(status.editor_error), editor_error_);
    size_t copy_size = out->struct_size
                           ? std::min<size_t>(out->struct_size, sizeof(status))
                           : sizeof(status);
    if (copy_size < sizeof(uint32_t))
        return;
    memcpy(out, &status, copy_size);
    out->struct_size = static_cast<uint32_t>(copy_size);
}

std::string Vst3Host::ParamInfoJsonLocked(int index)
{
    vst3_host_param_info info{};
    if (!ParamInfo(index, &info))
        return "null";
    std::string out = "{";
    out += "\"id\":" + std::to_string(info.id);
    out += ",\"title\":";
    AppendJsonString(out, info.title);
    out += ",\"short_title\":";
    AppendJsonString(out, info.short_title);
    out += ",\"units\":";
    AppendJsonString(out, info.units);
    out += ",\"step_count\":" + std::to_string(info.step_count);
    out += ",\"flags\":" + std::to_string(info.flags);
    out += ",\"default_normalized\":" +
           JsonNumber(info.default_normalized);
    out += ",\"min_plain\":" + JsonNumber(info.min_plain);
    out += ",\"max_plain\":" + JsonNumber(info.max_plain);
    double normalized = 0.0;
    if (controller_)
        normalized = controller_->getParamNormalized(info.id);
    out += ",\"normalized\":" + JsonNumber(normalized);
    out += ",\"plain\":" +
           JsonNumber(controller_
                          ? controller_->normalizedParamToPlain(
                                info.id, controller_->getParamNormalized(info.id))
                          : 0.0);
    out += "}";
    return out;
}

std::string Vst3Host::StatusJsonLocked()
{
    vst3_host_status status{};
    GetStatus(&status);
    std::string out = "{";
    out += "\"active\":" + std::string(status.active ? "true" : "false");
    out += ",\"bypassed\":" + std::string(status.bypassed ? "true" : "false");
    out += ",\"faulted\":" + std::string(status.faulted ? "true" : "false");
    out += ",\"fault_stage\":";
    AppendJsonString(out, status.fault_stage);
    out += ",\"fault_msg\":";
    AppendJsonString(out, status.fault_msg);
    out += ",\"sample_rate\":" + std::to_string(status.sample_rate);
    out += ",\"channels\":" + std::to_string(status.channels);
    out += ",\"input_channels\":" + std::to_string(status.input_channels);
    out += ",\"output_channels\":" + std::to_string(status.output_channels);
    out += ",\"arrangement\":";
    AppendJsonString(out, status.arrangement);
    out += ",\"latency_samples\":" + std::to_string(status.latency_samples);
    out += ",\"latency_ms\":" + JsonNumber(status.latency_ms);
    out += ",\"tail_samples\":" + std::to_string(status.tail_samples);
    out += ",\"has_editor\":";
    out += status.has_editor ? "true" : "false";
    out += ",\"editor_open\":";
    out += status.editor_open ? "true" : "false";
    out += ",\"editor_hwnd\":";
    out += std::to_string(static_cast<unsigned long long>(status.editor_hwnd));
    out += ",\"editor_error\":";
    AppendJsonString(out, status.editor_error);
    out += ",\"state_dirty\":" +
           std::string(status.state_dirty ? "true" : "false");
    out += ",\"state_file\":";
    AppendJsonString(out, status.state_path);
    out += ",\"plugin_name\":";
    AppendJsonString(out, status.plugin_name);
    out += ",\"plugin_vendor\":";
    AppendJsonString(out, status.plugin_vendor);
    out += ",\"plugin_uid\":";
    AppendJsonString(out, status.plugin_uid);
    out += ",\"last_error\":";
    AppendJsonString(out, status.last_error);
    out += ",\"params\":{";
    const int count = ParamCount();
    bool first = true;
    for (int i = 0; i < count; ++i) {
        vst3_host_param_info info{};
        if (!ParamInfo(i, &info))
            continue;
        if (!first)
            out.push_back(',');
        first = false;
        out += "\"" + std::to_string(info.id) + "\":";
        double normalized = 0.0;
        if (controller_)
            normalized = controller_->getParamNormalized(info.id);
        out += JsonNumber(normalized);
    }
    out += "},\"parameter_info\":[";
    for (int i = 0; i < count; ++i) {
        if (i)
            out.push_back(',');
        out += ParamInfoJsonLocked(i);
    }
    out += "]}";
    return out;
}

bool Vst3Host::WriteStatusJson(const char *path, std::string &err)
{
    CriticalLock lock(&cs_);
    err.clear();
    if (!path || !*path) {
        err = "未指定 VST3 状态 JSON 路径";
        return false;
    }
    std::string path_err;
    const std::wstring wide = Utf8ToWide(path, path_err);
    if (wide.empty()) {
        err = path_err;
        return false;
    }
    if (!IsAbsoluteWindowsPath(wide)) {
        err = "VST3 状态 JSON 路径必须是绝对路径";
        return false;
    }
    const std::string json = StatusJsonLocked() + "\n";
    std::vector<uint8_t> bytes(json.begin(), json.end());
    if (!WriteAllBytesAtomic(wide, bytes, err)) {
        last_error_ = err;
        return false;
    }
    return true;
}

} // 匿名命名空间

extern "C" __declspec(dllexport) uint32_t vst3_host_abi_version(void)
{
    return VST3_HOST_ABI_VERSION;
}

extern "C" __declspec(dllexport) vst3_host *vst3_host_create(
    const vst3_host_desc *desc, char *err, size_t err_size)
{
    if (!desc) {
        SetError(err, err_size, "VST3 描述结构为空");
        return nullptr;
    }
    auto *host = new Vst3Host();
    std::string message;
    if (!host->Init(*desc, message)) {
        SetError(err, err_size, message);
        host->Destroy();
        delete host;
        return nullptr;
    }
    return reinterpret_cast<vst3_host *>(host);
}

extern "C" __declspec(dllexport) void vst3_host_destroy(vst3_host *handle)
{
    if (!handle)
        return;
    auto *host = reinterpret_cast<Vst3Host *>(handle);
    host->Destroy();
    delete host;
}

extern "C" __declspec(dllexport) int vst3_host_reset(
    vst3_host *handle, char *err, size_t err_size)
{
    if (!handle) {
        SetError(err, err_size, "VST3 宿主句柄为空");
        return 0;
    }
    std::string message;
    if (!reinterpret_cast<Vst3Host *>(handle)->Reset(message)) {
        SetError(err, err_size, message);
        return 0;
    }
    return 1;
}

extern "C" __declspec(dllexport) int vst3_host_process(
    vst3_host *handle, const float *const *inputs, float *const *outputs,
    uint32_t frames, char *err, size_t err_size)
{
    if (!handle) {
        SetError(err, err_size, "VST3 宿主句柄为空");
        return 0;
    }
    std::string message;
    if (!reinterpret_cast<Vst3Host *>(handle)->Process(
            inputs, outputs, frames, message)) {
        SetError(err, err_size, message);
        return 0;
    }
    return 1;
}

extern "C" __declspec(dllexport) int vst3_host_set_bypass(
    vst3_host *handle, int bypass)
{
    if (!handle)
        return 0;
    reinterpret_cast<Vst3Host *>(handle)->SetBypass(bypass != 0);
    return 1;
}

extern "C" __declspec(dllexport) int vst3_host_get_status(
    vst3_host *handle, vst3_host_status *status)
{
    if (!handle || !status || status->struct_size < sizeof(uint32_t))
        return 0;
    reinterpret_cast<Vst3Host *>(handle)->GetStatus(status);
    return 1;
}

extern "C" __declspec(dllexport) int vst3_host_param_count(vst3_host *handle)
{
    if (!handle)
        return 0;
    return reinterpret_cast<Vst3Host *>(handle)->ParamCount();
}

extern "C" __declspec(dllexport) int vst3_host_get_param_info(
    vst3_host *handle, int index, vst3_host_param_info *info)
{
    if (!handle || !info || info->struct_size < sizeof(*info))
        return 0;
    return reinterpret_cast<Vst3Host *>(handle)->ParamInfo(index, info) ? 1 : 0;
}

extern "C" __declspec(dllexport) int vst3_host_param_get(
    vst3_host *handle, uint32_t id, double *normalized)
{
    if (!handle)
        return 0;
    return reinterpret_cast<Vst3Host *>(handle)->ParamGet(id, normalized) ? 1 : 0;
}

extern "C" __declspec(dllexport) int vst3_host_param_set(
    vst3_host *handle, uint32_t id, double normalized)
{
    if (!handle)
        return 0;
    return reinterpret_cast<Vst3Host *>(handle)->ParamSet(id, normalized) ? 1 : 0;
}

extern "C" __declspec(dllexport) int vst3_host_param_get_plain(
    vst3_host *handle, uint32_t id, double *plain)
{
    if (!handle)
        return 0;
    return reinterpret_cast<Vst3Host *>(handle)->ParamGetPlain(id, plain) ? 1 : 0;
}

extern "C" __declspec(dllexport) int vst3_host_param_set_plain(
    vst3_host *handle, uint32_t id, double plain)
{
    if (!handle)
        return 0;
    return reinterpret_cast<Vst3Host *>(handle)->ParamSetPlain(id, plain) ? 1 : 0;
}

extern "C" __declspec(dllexport) int vst3_host_save_state(
    vst3_host *handle, const char *path, char *err, size_t err_size)
{
    if (!handle) {
        SetError(err, err_size, "VST3 宿主句柄为空");
        return 0;
    }
    std::string message;
    if (!reinterpret_cast<Vst3Host *>(handle)->SaveState(path, message)) {
        SetError(err, err_size, message);
        return 0;
    }
    return 1;
}

extern "C" __declspec(dllexport) int vst3_host_load_state(
    vst3_host *handle, const char *path, char *err, size_t err_size)
{
    if (!handle) {
        SetError(err, err_size, "VST3 宿主句柄为空");
        return 0;
    }
    std::string message;
    if (!reinterpret_cast<Vst3Host *>(handle)->LoadState(path, message)) {
        SetError(err, err_size, message);
        return 0;
    }
    return 1;
}

extern "C" __declspec(dllexport) int vst3_host_write_status_json(
    vst3_host *handle, const char *path, char *err, size_t err_size)
{
    if (!handle) {
        SetError(err, err_size, "VST3 宿主句柄为空");
        return 0;
    }
    std::string message;
    if (!reinterpret_cast<Vst3Host *>(handle)->WriteStatusJson(path, message)) {
        SetError(err, err_size, message);
        return 0;
    }
    return 1;
}

extern "C" __declspec(dllexport) int vst3_host_has_editor(vst3_host *handle)
{
    if (!handle)
        return 0;
    return reinterpret_cast<Vst3Host *>(handle)->HasEditor() ? 1 : 0;
}

extern "C" __declspec(dllexport) int vst3_host_open_editor(
    vst3_host *handle, const char *title, uint64_t parent_hwnd, char *err,
    size_t err_size)
{
    if (!handle) {
        SetError(err, err_size, "VST3 宿主句柄为空");
        return 0;
    }
    std::string message;
    if (!reinterpret_cast<Vst3Host *>(handle)->OpenEditor(title, parent_hwnd,
                                                          message)) {
        SetError(err, err_size, message);
        return 0;
    }
    return 1;
}

extern "C" __declspec(dllexport) int vst3_host_close_editor(
    vst3_host *handle, char *err, size_t err_size)
{
    if (!handle) {
        SetError(err, err_size, "VST3 宿主句柄为空");
        return 0;
    }
    std::string message;
    if (!reinterpret_cast<Vst3Host *>(handle)->CloseEditor(message)) {
        SetError(err, err_size, message);
        return 0;
    }
    return 1;
}

extern "C" __declspec(dllexport) int vst3_host_editor_is_open(vst3_host *handle)
{
    if (!handle)
        return 0;
    return reinterpret_cast<Vst3Host *>(handle)->EditorIsOpen() ? 1 : 0;
}
