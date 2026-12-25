--- _shared/tests/lua/menu_renderer/renderer_mut_a_fixture.lua

--- ==============================================================================
--- MODULE: Renderer Contract Fixture
--- DESCRIPTION:
--- Binds the real shared menu renderer to a manifest written as a Lua table, a
--- small word catalogue and a logger that keeps every line it receives, for the
--- renderer_mut_a_* contracts.
---
--- FEATURES & RATIONALE:
--- 1. The decoder answers the table itself, so a contract can hand the renderer
---    a manifest no JSON text can spell (a metatable, a sparse array) and can
---    change it between two calls.
--- 2. The manifest path is this very file: the renderer opens and reads a real
---    file, and no scratch file needs cleaning.
--- 3. A log line is kept as « level|message », with the arguments formatted, so
---    a contract states the exact text. A line under another tag than the
---    renderer's own says so.
--- ==============================================================================

local M = {}

-- The tag every line of the renderer carries.
local TAG = "menu.engine.renderer"

-- This file, a path that always opens.
M.SOURCE = debug.getinfo(1, "S").source:gsub("^@", "")

--- Builds a logger double that keeps each line in order.
--- @param lines table Receives « level|message ».
--- @return table logger
function M.logger(lines)
	local function keep(level)
		return function(tag, message, ...)
			local prefix = tag == TAG and level or (level .. "@" .. tostring(tag))
			lines[#lines + 1] = prefix .. "|" .. string.format(message, ...)
		end
	end
	return { warn = keep("warn"), error = keep("error") }
end

--- Builds an i18n double: a listed key answers its text, any other the key,
--- and no key at all raises, as the real lookup does.
--- @param texts table|nil Key to text.
--- @return table i18n
function M.i18n(texts)
	texts = texts or {}
	return {
		get = function(key)
			if key == nil then error("i18n.get() needs a key", 2) end
			local text = texts[key]
			if text == nil then return key end
			return text
		end,
		section = function(key) return "[" .. tostring(texts[key] or key) .. "]" end,
	}
end

--- Binds a renderer to one manifest table.
--- @param root any What the decoder answers.
--- @param options table|nil { platform, texts, command_unavailable, i18n }.
--- @return table renderer
--- @return table lines Every logged line.
--- @return table i18n The catalogue in use.
function M.bind(root, options)
	options = options or {}
	local lines = {}
	local i18n = options.i18n or M.i18n(options.texts)
	local renderer = assert(require("menu.engine.renderer").new({
		platform = options.platform or "linux",
		manifest_path = function() return M.SOURCE end,
		json_decode = function() return root end,
		i18n = i18n,
		logger = M.logger(lines),
		command_unavailable = options.command_unavailable,
	}))
	return renderer, lines, i18n
end

--- A getter answering one fixed value.
--- @param value any
--- @return function
function M.answers(value)
	return function() return value end
end

--- A copy of a record with some fields replaced; M.NONE removes a field.
--- @param record table
--- @param changes table|nil
--- @return table
function M.with(record, changes)
	local copy = {}
	for key, value in pairs(record) do copy[key] = value end
	for key, value in pairs(changes or {}) do
		if value == M.NONE then copy[key] = nil else copy[key] = value end
	end
	return copy
end

-- Marks a field M.with removes.
M.NONE = {}

return M
