--- _shared/tests/lua/hotstrings/typography/typography_replay.lua

--- Types a text of _shared/tests/corpus/hotstrings/typography_vectors.json into
--- the shared typography rules the way a driver does: one character at a time,
--- a buffer of the last characters, the edits applied to a screen. The corpus
--- `_comment` names the three command characters.
local M = {}

local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"
local PAUSE, MOVED, BACKSPACE = "⏸", "⎋", "⌫"
local DEFAULTS = { language = "fr", apostrophe = true, quotes = true, spaces = true, ellipsis = true, dashes = true }

local function drop_last(text)
	return (text:gsub("[%z\1-\127\194-\244][\128-\191]*$", ""))
end

local function replace_tail(text, tail, by)
	assert(text:sub(-#tail) == tail, "an edit must take away what the screen ends with")
	return text:sub(1, #text - #tail) .. by
end

--- The buffer after an edit. After a pause it holds only what was typed since, so
--- an edit may reach further back than its beginning.
local function edit_buffer(buffer, tail, by)
	if #buffer <= #tail then return by end
	return replace_tail(buffer, tail, by)
end

--- Keeps the last `limit` characters.
--- @return string text, boolean trimmed
local function trim(text, limit)
	local count = 0
	for _ in text:gmatch(CODEPOINT) do count = count + 1 end
	if count <= limit then return text, false end
	local skip = 0
	for char in text:gmatch(CODEPOINT) do
		if count <= limit then break end
		skip, count = skip + #char, count - 1
	end
	return text:sub(skip + 1), true
end

--- @param Typography table The shared module.
--- @param rules table Its compiled data.
--- @param typed string The text and its commands.
--- @param changes table|nil Settings that differ from the defaults.
--- @return string screen, table trace One "kind|erase|insert" per edit.
function M.run(Typography, rules, typed, changes)
	local settings = {}
	for key, value in pairs(DEFAULTS) do settings[key] = value end
	for key, value in pairs(changes or {}) do settings[key] = value end
	local engine = Typography.new(rules, settings)
	local screen, buffer, known, last, trace = "", "", true, nil, {}
	for char in typed:gmatch(CODEPOINT) do
		if char == PAUSE then
			engine:hold(buffer)
			buffer, known = "", true
		elseif char == MOVED then
			buffer, known, last = "", false, nil
		elseif char == BACKSPACE then
			if last then
				screen, buffer = replace_tail(screen, last.insert, last.erase), edit_buffer(buffer, last.insert, last.erase)
				engine:undone(last.erase)
			else
				screen, buffer = drop_last(screen), drop_last(buffer)
			end
			last = nil
		else
			local before = buffer
			local edit = engine:typed(char, function() return before end, before == "", known)
			screen, buffer, last = screen .. char, buffer .. char, nil
			if edit then
				screen, buffer = replace_tail(screen, edit.erase, edit.insert), edit_buffer(buffer, edit.erase, edit.insert)
				trace[#trace + 1] = edit.kind .. "|" .. edit.erase .. "|" .. edit.insert
				last = edit.undoable and edit or nil
			end
			local trimmed
			buffer, trimmed = trim(buffer, rules.data.context_chars)
			if trimmed then known = false end
		end
	end
	return screen, trace
end

return M
