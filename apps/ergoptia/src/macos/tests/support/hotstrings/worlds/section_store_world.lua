--- tests/support/hotstrings/worlds/section_store_world.lua

--- ==============================================================================
--- MODULE: Section Store World (macOS test support)
--- DESCRIPTION:
--- The real registry over a scripted section settings store: what each owned
--- operation was given, which one a case makes refuse, and every registry line.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.expander_world")

local M = {}

local CONFIG = "/cfg/config.toml"

--- A store recording every owned operation; `s.answer[name]` replaces one.
local function store(s)
	local function step(name, ...)
		s.done[name] = (s.done[name] or 0) + 1
		if s.answer[name] then return true, s.answer[name](...) end
		return false
	end
	local function owned(name, default)
		return function(...)
			local scripted, first, second = step(name, ...)
			if scripted then return first, second end
			return default(...)
		end
	end
	local function yes() return true end
	return {
		read_exact = owned("read_exact", function(key) return true, s.values[key] end),
		get = function(key) return s.values[key] end,
		set = function(key, value) s.values[key] = value return true end,
		delete = function(key) s.values[key] = nil return true end,
		acquire_owned = owned("acquire_owned", function(_, keys) s.keys = keys return true end),
		capture_owned = owned("capture_owned", function()
			local cells = {}
			for _, key in ipairs(s.keys) do
				cells[key] = { present = s.values[key] ~= nil, value = s.values[key] }
			end
			return {}, cells
		end),
		validate_owned_capture = owned("validate_owned_capture", yes),
		publish_owned = owned("publish_owned", function(_, _, updates, backup)
			s.backups[#s.backups + 1] = backup
			s.updates = updates
			for key, cell in pairs(updates) do s.values[key] = cell.value end
			return true
		end),
		restore_owned = owned("restore_owned", yes),
		release_owned = owned("release_owned", yes),
		forget_owned = owned("forget_owned", yes),
	}
end

local function logger(s)
	local out = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "warn", "error" }) do
		out[level] = function(log, message, ...)
			if log == "keymap.registry" then
				s.lines[#s.lines + 1] = level .. " " .. string.format(message, ...)
			end
		end
	end
	return out
end

--- Runs `body(w, s)` over a fresh registry and store.
--- @param options table|nil { modules = { name = double } }
--- @param body function
function M.with(options, body)
	local s = { values = {}, backups = {}, done = {}, answer = {}, lines = {},
		config = function() return CONFIG end }
	s.store = store(s)
	local set = {
		["core.fs.adapters.storage"] = s.store,
		["core.logger.engine.logger"] = logger(s),
		["settings.engine.paths"] = { get = function(key) return s.config(key) end },
	}
	for name, module in pairs(options and options.modules or {}) do set[name] = module end
	World.with({ modules = set }, function(w)
		local previous = hs.timer.absoluteTime
		hs.timer.absoluteTime = function() return 7 end
		--- Counts the registry lines holding `fragment`.
		function s.logged(fragment)
			local count = 0
			for _, line in ipairs(s.lines) do
				if line:find(fragment, 1, true) then count = count + 1 end
			end
			return count
		end
		--- Registers a group whose sections are named.
		function s.group(name, ...)
			local sections = {}
			for _, section in ipairs({ ... }) do sections[#sections + 1] = { name = section } end
			w.registry.register_lua_group(name, name, sections)
		end
		--- The settings key of one section.
		function s.key(group, section) return w.registry.section_setting_key(group, section) end
		s.lines = {}
		local ok, failure = xpcall(body, debug.traceback, w, s)
		hs.timer.absoluteTime = previous
		if not ok then error(failure, 0) end
	end)
end

return M
