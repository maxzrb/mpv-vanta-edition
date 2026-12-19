-- 移植自 VisionMPV 1.38.14 的 uosc/lib/menu_depth.lua，保留专家库层级。
local function copy(value)
	local result = {}
	for key, item in pairs(value) do result[key] = item end
	return result
end

return function(data, maximum)
	maximum = maximum or 3
	local result = copy(data)
	local function sections(items, out, prefix)
		for _, item in ipairs(items or {}) do
			if item.items then
				local title = prefix and (prefix .. ' · ' .. (item.title or '')) or item.title
				out[#out + 1] = {title = title, selectable = false, bold = true, muted = true, separator = true}
				sections(item.items, out, title)
			else
				out[#out + 1] = copy(item)
			end
		end
	end
	local function walk(items, level)
		local out = {}
		for _, item in ipairs(items or {}) do
			if level == 1 and (item.title == '着色器' or item.title == '视频滤镜') then
                out[#out + 1] = item
            elseif item.items and level >= maximum then
				sections({item}, out)
			else
				local entry = copy(item)
				if item.items then entry.items = walk(item.items, level + 1) end
				out[#out + 1] = entry
			end
		end
		return out
	end
	result.items = walk(data.items, 1)
	return result
end
