--- tests/unit/keyboard/tap_hold/writer/session.lua

--- ==============================================================================
--- MODULE: A Tap-Hold Writer On A Private Folder (Linux tests)
--- DESCRIPTION:
--- Starts the writer on files of its own, as the daemon binds it, and keeps
--- every line it logs, so a test can compare the whole report of a change.
--- ==============================================================================

local helpers = require("tests.helpers")

local Loader = require("tap_hold.engine.loader")
local Logger = require("core.logger.engine.shim")

local DEFAULTS = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml")

local LOG = "tap_hold.engine.writer"

local function canonical_hold(kind, id)
	return require("tap_hold.engine.hold_options").canonical(kind, id, Loader.load(DEFAULTS, nil).hold_picker)
end

--- A writer on a private folder, with everything it logs kept as "level message".
local function session(body, over)
	local dir = os.tmpname()
	os.remove(dir)
	assert(os.execute('mkdir "' .. dir .. '"'))
	local state = { log = {}, reloads = 0, reload = true, dir = dir, config = dir .. "/config.toml" }
	local writer = helpers.load_module("tap_hold.engine.writer")
	local options = { path = dir .. "/tap_hold.toml", config_path = state.config,
		reload = function() state.reloads = state.reloads + 1 return state.reload end,
		is_tap_action = function(id) return id == "copy" or id == "cut" end, canonical_hold = canonical_hold }
	for name, value in pairs(over and over(dir) or {}) do options[name] = value end
	writer.init(options)
	local kept = {}
	for _, level in ipairs({ "error", "info", "start", "success" }) do
		kept[level] = Logger[level]
		Logger[level] = function(tag, fmt, ...)
			if tag == LOG then state.log[#state.log + 1] = level .. " " .. string.format(fmt, ...) end
		end
	end
	local ok, err = pcall(body, writer, options.path, state)
	for level, method in pairs(kept) do Logger[level] = method end
	os.execute('rm -rf "' .. dir .. '"')
	if not ok then error(err, 0) end
end

--- What was logged since the last call.
local function logged(state)
	local seen = state.log
	state.log = {}
	return seen
end

--- Runs `body` with `field` of `target` replaced.
local function replaced(target, field, value, body)
	local kept = target[field]
	target[field] = value
	local ok, err = pcall(body)
	target[field] = kept
	if not ok then error(err, 0) end
end

return { canonical_hold = canonical_hold, session = session, logged = logged, replaced = replaced }
