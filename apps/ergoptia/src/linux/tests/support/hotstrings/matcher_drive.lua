--- tests/support/hotstrings/matcher_drive.lua

--- ==============================================================================
--- MODULE: Matcher Drive
--- DESCRIPTION:
--- Types into a shared hotstring engine the way a driver does, one character at
--- a time, and reads back what the engine wrote to the log.
--- ==============================================================================

local Engine = require("hotstrings.engine.matcher")
local Logger = require("core.logger.engine.shim")

local M = {}

M.NBSP  = "\194\160"
M.NNBSP = "\226\128\175"

local ENDS = { [" "] = true, [":"] = true, [";"] = true, ["!"] = true }

--- @param mappings table The catalogue.
--- @return table engine
function M.engine(mappings)
	local engine = Engine.new()
	assert(engine:load_mappings(mappings), "the catalogue must load")
	return engine
end

--- An entry that fires on its own last letter.
function M.auto(trigger, replacement, fields)
	local mapping = { trigger = trigger, replacement = replacement, auto_expand = true }
	for key, value in pairs(fields or {}) do mapping[key] = value end
	return mapping
end

--- An entry that waits for an end character.
function M.ending(trigger, replacement, fields)
	local mapping = M.auto(trigger, replacement, fields)
	mapping.auto_expand = false
	return mapping
end

--- One key, its end-character flag set as a driver sets it.
--- @param options table|nil Further on_char options.
--- @return table|nil result
function M.key(engine, ch, options)
	local opts = { is_terminator = ENDS[ch] == true }
	for key, value in pairs(options or {}) do opts[key] = value end
	return engine:on_char(ch, opts)
end

--- Types a text and applies every expansion, as a driver does.
--- @return table|nil result The last key's.
--- @return table results Every expansion, in order.
function M.type(engine, text, options)
	local last, results = nil, {}
	for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
		last = M.key(engine, ch, options)
		if last then
			results[#results + 1] = last
			engine:apply_expansion(last)
		end
	end
	return last, results
end

--- What the log receives while `body` runs.
--- @return table lines { { level, tag, text } }
function M.logged(body)
	local lines, saved = {}, {}
	for _, level in ipairs({ "debug", "start", "success", "warn", "error", "info" }) do
		saved[level] = Logger[level]
		Logger[level] = function(tag, format, ...)
			lines[#lines + 1] = { level = level, tag = tag, text = string.format(format, ...) }
		end
	end
	local ok, err = pcall(body)
	for level, original in pairs(saved) do Logger[level] = original end
	assert(ok, err)
	return lines
end

return M
