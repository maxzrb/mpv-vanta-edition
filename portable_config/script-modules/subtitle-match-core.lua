--[[
  * 本地字幕文件名推演、角色分类和互补语言配对的纯函数模块。
  * 外部字幕目录扫描与 sub-add 由调用脚本负责。
]]

local M = {}

M.THRESHOLD = 0.5

local function set(list)
    local result = {}
    for _, value in ipairs(list) do result[value] = true end
    return result
end

local SUB_EXTS = set({
    'ass', 'ssa', 'srt', 'vtt', 'sub', 'idx', 'sup', 'smi', 'mks',
    'pgs', 'rt', 'sbv', 'scc', 'srv3', 'utf', 'utf8', 'utf-8', 'ytt',
})
local VIDEO_EXTS = set({
    'mkv', 'mp4', 'm4v', 'avi', 'ts', 'm2ts', 'mts', 'm2t', 'tp', 'trp',
    'mov', 'wmv', 'asf', 'flv', 'f4v', 'webm', 'rmvb', 'rm', 'mpg', 'mpeg',
    'vob', 'iso', 'ogv', '3gp', 'divx', 'strm',
})
local SUB_DIRS = set({'sub', 'subs', 'subtitle', 'subtitles', '字幕'})
local BITMAP_CODECS = set({
    'hdmv_pgs_subtitle', 'pgssub', 'dvd_subtitle', 'dvdsub',
    'dvb_subtitle', 'dvbsub', 'xsub', 'dvb_teletext',
})

local function lower(value)
    return tostring(value or ''):lower()
end

local function trim(value)
    return tostring(value or ''):match('^%s*(.-)%s*$')
end

function M.split_extension(name)
    name = tostring(name or '')
    local stem, ext = name:match('^(.+)%.([^%./\\]+)$')
    if not stem then return name, '' end
    return stem, ext:lower()
end

function M.is_subtitle(name)
    local _, ext = M.split_extension(name)
    return SUB_EXTS[ext] == true
end

function M.is_video(name)
    local _, ext = M.split_extension(name)
    return VIDEO_EXTS[ext] == true
end

function M.is_subtitle_dir(name)
    return SUB_DIRS[lower(trim(name))] == true
end

function M.normalize_path(path)
    return lower(trim(path)):gsub('\\', '/'):gsub('/+', '/'):gsub('^%./', '')
end

function M.same_name(video_stem, subtitle_stem)
    local video, subtitle = lower(video_stem), lower(subtitle_stem)
    if video == '' or #subtitle < #video or subtitle:sub(1, #video) ~= video then
        return false
    end
    local suffix = subtitle:sub(#video + 1, #video + 1)
    return suffix == '' or not suffix:match('%w')
end

-- 中文数字、季号、集号识别，避免分辨率、编码和声道数字误当集号。
local ZH_DIGITS = {
    ['零'] = 0, ['〇'] = 0, ['一'] = 1, ['二'] = 2, ['两'] = 2,
    ['兩'] = 2, ['三'] = 3, ['四'] = 4, ['五'] = 5, ['六'] = 6,
    ['七'] = 7, ['八'] = 8, ['九'] = 9,
}

local function zh_number(value)
    if value:match('^%d+$') then return tonumber(value) end
    local total, current, seen = 0, 0, false
    for char in value:gmatch('[%z\1-\127\194-\244][\128-\191]*') do
        if ZH_DIGITS[char] then
            current = ZH_DIGITS[char]
        elseif char == '十' then
            total = total + (current == 0 and 1 or current) * 10
            current = 0
        elseif char == '百' then
            total = total + (current == 0 and 1 or current) * 100
            current = 0
        else
            return nil
        end
        seen = true
    end
    return seen and total + current or nil
end

local function zh_marker(value, units)
    local position = 1
    while true do
        local _, finish = value:find('第', position, true)
        if not finish then return nil end
        local rest = value:sub(finish + 1)
        for _, unit in ipairs(units) do
            local number = rest:match('^%s*(.-)%s*' .. unit)
            if number and number ~= '' and #number <= 15 then
                local parsed = zh_number(number)
                if parsed then return parsed end
            end
        end
        position = finish + 1
    end
end

local EPISODE_UNITS = {'集', '话', '話', '回', '期'}
local NOT_EPISODES = set({360, 480, 540, 576, 720})

local function number_or_nil(value)
    return value and tonumber(value) or nil
end

function M.episode(stem)
    local value = ' ' .. lower(stem) .. ' '
    value = value:gsub('[xh]%.?26[45]', ' ')
        :gsub('%d%d%d%d?[pi]', ' ')
        :gsub('%f[%d]%d%.%d%f[%D]', ' ')
    local season_text, episode_text =
        value:match('%f[%w]s(%d%d?%d?)[%s%._%-]*ep?[%s%._%-]?(%d%d?%d?%d?)%f[%D]')
    if not season_text then
        season_text, episode_text = value:match('%f[%w](%d%d?)x(%d%d%d?)%f[%D]')
    end
    local season, episode = number_or_nil(season_text), number_or_nil(episode_text)
    if not season then
        season = number_or_nil(value:match('%f[%w]s(%d%d?)%f[%W]'))
            or number_or_nil(value:match('%f[%w]season[%s%._%-]*(%d%d?)%f[%D]'))
            or zh_marker(value, {'季'})
    end
    if not episode then
        episode = zh_marker(value, EPISODE_UNITS)
            or number_or_nil(value:match('%f[%w]episode[%s%._%-]*(%d%d?%d?)%f[%D]'))
            or number_or_nil(value:match('%f[%w]ep[%s%._%-]?(%d%d?%d?)%f[%D]'))
            or number_or_nil(value:match('%f[%w]e(%d%d?%d?)%f[%D]'))
    end
    if not episode then
        local bracket = number_or_nil(value:match('%[(%d%d?%d?)%]'))
            or number_or_nil(value:match('%[(%d%d?%d?)v%d%]'))
            or number_or_nil(value:match('【(%d%d?%d?)】'))
        if bracket and not NOT_EPISODES[bracket] then episode = bracket end
    end
    if not episode then
        episode = number_or_nil(value:match('%s%-%s*(%d%d%d?)%f[%D]'))
            or number_or_nil(value:match('^%s(%d%d?%d?)%s$'))
            or number_or_nil(value:match('^%s(%d%d?%d?)%.'))
    end
    return season, episode
end

local NOISE = set({
    '2160p', '1080p', '1080i', '720p', '576p', '480p', '4k', '8k', 'uhd',
    'fhd', 'hd', 'sd', 'bluray', 'blu', 'ray', 'bd', 'bdrip', 'brrip',
    'bdremux', 'remux', 'web', 'webdl', 'dl', 'webrip', 'hdtv', 'dvdrip',
    'dvd', 'hdrip', 'hdr', 'hdr10', 'hdr10plus', 'dv', 'dovi', 'sdr',
    '10bit', '8bit', '12bit', 'hevc', 'avc', 'aac', 'ac3', 'eac3', 'ddp',
    'dd', 'dts', 'ma', 'truehd', 'atmos', 'flac', 'opus', 'mp3', 'lpcm',
    'pcm', 'proper', 'repack', 'internal', 'limited', 'multi', 'subs', 'sub',
    'subtitle', 'subtitles', 'chs', 'cht', 'sc', 'tc', 'gb', 'big5', 'eng',
    'en', 'english', 'chi', 'chn', 'zh', 'zho', 'cn', 'tw', 'hk', 'hans',
    'hant', 'chinese', 'simplified', 'traditional', 'jpn', 'japanese', 'kor',
    'korean', 'sdh', 'forced', 'rarbg', 'yts', 'yify', 'ettv', 'eztv',
    'www', 'the', 'a', 'an', 'of', 'and',
})

local HAN_NOISE = {
    '中英双语', '简英双语', '繁英双语', '中英字幕', '简体中文', '繁体中文',
    '繁體中文', '字幕组', '字幕版', '电影天堂', '阳光电影', '人人影视',
    '未删减', '无删减', '简繁', '简英', '简中', '繁中', '中英', '双语',
    '雙語', '双字', '中字', '字幕', '国语', '國語', '粤语', '粵語', '韩语',
    '英语', '日语', '法语', '德语', '俄语', '泰语', '国粤', '台配', '国配',
    '高清', '超清', '蓝光', '原盘', '繁英', '英繁', '繁体', '繁體', '简体',
    '簡體', '配音', '内嵌', '内封', '外挂', '特效', '官方', '人工', '精校',
    '精译', '中文', '英文',
}

local function clean(value)
    value = ' ' .. lower(value) .. ' '
    value = value:gsub('www%.[%w%-]+%.%a+', ' ')
    for _, tld in ipairs({'com', 'net', 'org'}) do
        value = value:gsub('[%w%-]+%.' .. tld .. '%f[%W]', ' ')
    end
    value = value:gsub('[xh]%.?26[45]', ' '):gsub('%f[%d]%d%.%d%f[%D]', ' ')
    value = value:gsub('\227\128[\128-\191]', ' ')
        :gsub('\239\188[\128-\191]', ' ')
        :gsub('\239\189[\128-\191]', ' ')
        :gsub('\226\128[\128-\191]', ' ')
        :gsub('\194\183', ' ')
    for _, word in ipairs(HAN_NOISE) do value = value:gsub(word, ' ') end
    return value
end

local function tokenize(value)
    local result = {set = {}, count = 0, numbers = {}, has_number = false}
    local function add(word)
        if word == '' or NOISE[word] then return end
        if word:match('^%d+$') then
            if #word == 4 and word:match('^[12][09]') then
                result.year = result.year or word
            elseif #word <= 3 then
                word = tostring(tonumber(word))
                result.numbers[word] = true
                result.has_number = true
            end
        elseif #word == 1 then
            return
        elseif word:match('^s%d+e%d+$') or word:match('^s%d+$')
            or word:match('^ep?%d+$') or word:match('^%d+x%d+$') then
            return
        end
        if not result.set[word] then
            result.set[word] = true
            result.count = result.count + 1
        end
    end
    for run in value:gmatch('[%w\128-\255]+') do
        for ascii, other in run:gmatch('(%w*)([\128-\255]*)') do
            add(ascii)
            if other ~= '' then
                local chars = {}
                for char in other:gmatch('[\194-\244][\128-\191]*') do
                    chars[#chars + 1] = char
                end
                if #chars == 1 then add(chars[1]) end
                for index = 1, #chars - 1 do
                    add(chars[index] .. chars[index + 1])
                end
            end
        end
    end
    return result
end

local function variants(stem, memo)
    local cached = memo and memo[stem]
    if cached then return cached end
    local original = tokenize(clean(stem))
    local rest, count = lower(stem), 0
    repeat
        local before = rest
        rest = rest:gsub('^%s*%b[]', ''):gsub('^%s*【.-】', '')
            :gsub('^[%s%._%-]+', '')
        count = count + 1
    until rest == before or count > 4
    local stripped = original
    if rest ~= lower(stem) and rest:match('%S') then stripped = tokenize(clean(rest)) end
    local result = {original, stripped}
    if memo then memo[stem] = result end
    return result
end

local function dice(first, second)
    if first.count == 0 or second.count == 0 then return 0 end
    local common = 0
    for key in pairs(first.set) do
        if second.set[key] then common = common + 1 end
    end
    local score = 2 * common / (first.count + second.count)
    if first.year and second.year and first.year ~= second.year then score = score * .5 end
    if first.has_number and second.has_number then
        local shared = false
        for key in pairs(first.numbers) do
            if second.numbers[key] then shared = true; break end
        end
        if not shared then score = score * .6 end
    end
    return score
end

function M.score(video_stem, subtitle_stem, memo)
    local best = 0
    for _, left in ipairs(variants(video_stem, memo)) do
        for _, right in ipairs(variants(subtitle_stem, memo)) do
            local current = dice(left, right)
            if current > best then best = current end
        end
    end
    return best
end

local function token_map(value)
    local result = {}
    for word in lower(value):gmatch('[^%s%._%-%[%]%(%)&,+/]+') do
        result[word] = true
    end
    return result
end

local function has_any(value, phrases)
    for _, phrase in ipairs(phrases) do
        if value:find(phrase, 1, true) then return true end
    end
    return false
end

local function has_word(words, values)
    for _, word in ipairs(values) do
        if words[word] then return true end
    end
    return false
end

local function base_name(path)
    return lower(tostring(path or ''):match('([^/\\]+)$') or '')
end

function M.is_bitmap(track)
    return type(track) == 'table'
        and BITMAP_CODECS[lower(track.codec)] == true
end

function M.classify(track, video_stem)
    track = type(track) == 'table' and track or {}
    local filename = base_name(track['external-filename'])
    local file_stem = M.split_extension(filename)
    local video = lower(video_stem)
    if video ~= '' then
        if file_stem:sub(1, #video) == video then
            file_stem = file_stem:sub(#video + 1)
        end
    end
    local title = lower(track.title)
    if video ~= '' and title:sub(1, #video) == video then
        title = title:sub(#video + 1)
    end
    local lang = lower(track.lang)
    local hints = (title .. ' ' .. file_stem .. ' ' .. filename .. ' ' .. lang)
        :gsub('_', '-')
    local words = token_map(hints)

    local role = 'plain'
    if track.forced == true or has_word(words, {'forced', 'force'})
        or has_any(hints, {'强制', '強制'}) then
        role = 'forced'
    elseif has_word(words, {'commentary', 'comment', 'comments'})
        or has_any(hints, {'评论', '評論', '评论音轨', '評論音軌', '导评', '導評', '解说', '解說'}) then
        role = 'commentary'
    elseif has_word(words, {'sign', 'signs', 'song', 'songs', 'karaoke', 'oped', 'lyric', 'lyrics'})
        or has_any(hints, {'特效', '歌词', '歌詞', '卡拉ok'})
        or (' ' .. lower(hints):gsub('[^%w]+', ' ') .. ' '):find(' op ed ', 1, true) then
        role = 'signs'
    elseif has_word(words, {'sdh', 'cc', 'hearing'})
        or has_any(hints, {'听障', '聽障', '失聪', '失聰'}) then
        role = 'sdh'
    end

    local hans = has_any(hints, {
        '简', '簡', 'zh-hans', 'zh-cn', 'zh-sg', 'simplified',
    }) or has_word(words, {'chs', 'hans', 'gb', 'sc', 'zhs'})
    local hant = has_any(hints, {
        '繁', 'zh-hant', 'zh-tw', 'zh-hk', 'zh-mo', 'traditional',
    }) or has_word(words, {'cht', 'hant', 'big5', 'tc', 'zht'})
    local bilingual = has_word(words, {'bi', 'bilingual'})
        or has_any(hints, {
            '双语', '雙語', '中英', '简英', '簡英', '繁英', '英繁', '中日',
            '日中', '中韩', '中韓', 'chs&eng', 'cht&eng', 'chs-eng', 'cht-eng',
            'zh+en', 'zh-en', 'en-zh',
        })
    local chinese = hans or hant or bilingual
        or lang == 'chi' or lang == 'zho' or lang == 'zh' or lang == 'chn'
        or has_word(words, {'chinese'})
        or has_any(hints, {'中文', '中字', '国配', '國語', '粤', '粵'})
    local english = lang == 'eng' or lang == 'en' or has_word(words, {'eng', 'en'})
        or has_any(hints, {'english'})
    if not chinese and has_any(hints, {'英文', '英语', '英語'}) then english = true end
    local both = bilingual or (chinese and english and (hans or hant)
        and not (lang == 'eng' or lang == 'en'))
    local kind
    if chinese then
        if hans and not hant then
            kind = both and 'bilingual_hans' or 'hans'
        elseif hant and not hans then
            kind = both and 'bilingual_hant' or 'hant'
        else
            kind = both and 'bilingual' or 'zh'
        end
    elseif english then
        kind = 'eng'
    else
        kind = 'other'
    end
    return {
        kind = kind,
        role = role,
        bilingual = kind == 'bilingual' or kind == 'bilingual_hans'
            or kind == 'bilingual_hant',
        bitmap = M.is_bitmap(track),
        external = track.external == true,
        codec = lower(track.codec),
        lang = lang,
    }
end

local COMPLEMENT = {
    hans = {'eng', 'other', 'hant'},
    hant = {'eng', 'other', 'hans'},
    zh = {'eng', 'other', 'hans', 'hant'},
    eng = {'hans', 'zh', 'hant', 'bilingual_hans', 'bilingual_hant', 'other'},
    other = {'hans', 'zh', 'hant', 'eng'},
}

local function key_better(left, right)
    if not right then return true end
    for index = 1, #left do
        if left[index] ~= right[index] then return left[index] < right[index] end
    end
    return false
end

function M.pick_complement(tracks, primary, video_stem)
    if type(primary) ~= 'table' then return nil end
    local primary_info = M.classify(primary, video_stem)
    if primary_info.bilingual then return nil end
    local preference = COMPLEMENT[primary_info.kind] or COMPLEMENT.other
    local rank = {}
    for index, kind in ipairs(preference) do rank[kind] = index end
    local best, best_key, best_info
    for _, track in ipairs(tracks or {}) do
        if type(track) == 'table' and track.type == 'sub'
            and tostring(track.id) ~= tostring(primary.id) then
            local info = M.classify(track, video_stem)
            local position = rank[info.kind]
            if position and info.role == 'plain' then
                local key = {
                    position,
                    info.bitmap and 1 or 0,
                    info.external and 0 or 1,
                    (info.codec == 'ass' or info.codec == 'ssa') and 0 or 1,
                    tonumber(track.id) or 0,
                }
                if key_better(key, best_key) then
                    best, best_key, best_info = track, key, info
                end
            end
        end
    end
    return best, best_info
end

local function extra_video(stem)
    local value = lower(stem)
    return value:match('%f[%a]sample%f[%A]') ~= nil
        or value:match('%f[%a]trailer%f[%A]') ~= nil
        or value:find('预告', 1, true) ~= nil
end

local function cap(list, limit)
    local result = {}
    for index = 1, math.min(#list, limit) do result[index] = list[index] end
    return result
end

local function by_name(first, second)
    return lower(first.path) < lower(second.path)
end

-- opts.video 为当前视频文件名；opts.videos 为同目录视频名；opts.subs 为候选字幕；
-- opts.loaded 是已挂载外部字幕的规范路径集合；opts.has_external 表示已有外挂轨；
-- opts.smart 为智能匹配开关。返回同名字幕与猜测字幕两组计划。
function M.plan(opts)
    local video_stem = M.split_extension(opts.video or '')
    local loaded = opts.loaded or {}
    local all = {}
    for _, candidate in ipairs(opts.subs or {}) do
        all[M.normalize_path(candidate.path)] = true
    end
    local same, rest = {}, {}
    for _, candidate in ipairs(opts.subs or {}) do
        local stem, ext = M.split_extension(candidate.name)
        local key = M.normalize_path(candidate.path)
        local paired_idx = ext == 'sub' and all[key:sub(1, -4) .. 'idx']
        if SUB_EXTS[ext] and not paired_idx and not loaded[key] then
            local item = {
                path = candidate.path,
                name = candidate.name,
                stem = stem,
                where = candidate.where or 'main',
            }
            if item.where == 'episode' or M.same_name(video_stem, stem) then
                same[#same + 1] = item
            else
                rest[#rest + 1] = item
            end
        end
    end
    table.sort(same, by_name)
    local result = {same = cap(same, 16), guess = {}, reason = nil}
    if #same > 0 or opts.has_external or not opts.smart or #rest == 0 then
        return result
    end

    local memo = {}
    local video_season, video_episode = M.episode(video_stem)
    local others = {}
    for _, video in ipairs(opts.videos or {}) do
        local stem = M.split_extension(video)
        if not extra_video(stem) and lower(stem) ~= lower(video_stem) then
            local season, episode = M.episode(stem)
            others[#others + 1] = {stem = stem, season = season, episode = episode}
        end
    end

    local pool = {}
    for _, candidate in ipairs(rest) do
        local season, episode = M.episode(candidate.stem)
        candidate.season, candidate.episode = season, episode
        local belongs = not (video_episode and episode
            and (episode ~= video_episode
                or (video_season and season and season ~= video_season)))
        if belongs then candidate.score = M.score(video_stem, candidate.stem, memo) end
        for _, other in ipairs(others) do
            if not belongs then break end
            if M.same_name(other.stem, candidate.stem) then
                belongs = false
            elseif episode and other.episode == episode and video_episode ~= episode
                and (not season or not other.season or season == other.season) then
                belongs = false
            elseif M.score(other.stem, candidate.stem, memo) > candidate.score + 1e-9 then
                belongs = false
            end
        end
        if belongs then pool[#pool + 1] = candidate end
    end
    if #pool == 0 then return result end
    table.sort(pool, function(first, second)
        if math.abs(first.score - second.score) > 1e-9 then
            return first.score > second.score
        end
        if (first.where == 'main') ~= (second.where == 'main') then
            return first.where == 'main'
        end
        return by_name(first, second)
    end)
    if video_episode then
        local episodes = {}
        for _, candidate in ipairs(pool) do
            if candidate.episode == video_episode then episodes[#episodes + 1] = candidate end
        end
        if #episodes > 0 then
            result.guess, result.reason = cap(episodes, 8), 'episode'
            return result
        end
    end
    if #others == 0 then
        result.guess, result.reason = cap(pool, 8), 'single'
        return result
    end
    local best = pool[1].score
    local group = {}
    for _, candidate in ipairs(pool) do
        if candidate.score >= best - 1e-9 then group[#group + 1] = candidate end
    end
    if best >= M.THRESHOLD then
        result.guess, result.reason = cap(group, 8), 'title'
    else
        result.guess, result.reason = cap(group, 4), 'loose'
    end
    return result
end

return M
