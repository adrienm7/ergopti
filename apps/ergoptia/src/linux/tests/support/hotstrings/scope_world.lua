--- tests/support/hotstrings/scope_world.lua

--- ==============================================================================
--- MODULE: Hotstrings Scope World
--- DESCRIPTION:
--- Loads the Linux hotstrings scope module against recording runtime owners, a
--- private configuration folder and a captured log, so a test can refuse any one
--- acknowledgement and read what the scope answered, wrote and reported.
--- ==============================================================================

local M = {}

local SCOPE = "hotstrings.engine.catalogue.scope"

--- The modules M.apply() resolves by name, keyed by the world's owner names.
local NAMED = {
	Config = "hotstrings.engine.catalogue.config",
	Preferences = "hotstrings.engine.matcher.preferences",
	RepeatKey = "hotstrings.engine.repeat_key",
	WordReset = "hotstrings.engine.word_reset",
	MagicKey = "hotstrings.engine.magic_key",
	Terminators = "hotstrings.engine.matcher.terminator_settings",
	PreviewSettings = "hotstrings.engine.preview_settings",
}





-- ===================================
-- ===================================
-- ======= 1/ Files and Ports ========
-- ===================================
-- ===================================

--- Reads a whole file, or nil when there is none.
--- @param path string
--- @return string|nil
function M.read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local content = handle:read("*a")
	handle:close()
	return content
end

--- Writes a whole file.
--- @param path string
--- @param content string
function M.write(path, content)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(content))
	assert(handle:close())
end

--- A files adapter over an in-memory table, for a configuration path that the
--- real filesystem could not hold.
--- @param w table World; `w.disk` holds the bytes by path.
--- @return table adapter
local function memory_files(w)
	return {
		read_with_status = function(path)
			if w.read_error then return nil, "error", w.read_error end
			if w.disk[path] == nil then return nil, "absent" end
			return w.disk[path], "ok"
		end,
		write = function() error("an unconditional publication") end,
		write_if_unchanged = function(path, content)
			if w.refuse["publish:" .. path] then return false, "injected publication refusal" end
			w.disk[path] = content
			return true
		end,
	}
end

--- Records one port call and answers false when the test refuses it.
local function answer(w, name, ...)
	w.calls[#w.calls + 1] = { name = name, args = { ... } }
	if w.on[name] then w.on[name](...) end
	return w.refuse[name] ~= true
end

local function configuration_owners(w)
	local Config = {
		get_categories = function() return w.categories end,
		bundled_categories = function() return w.bundled end,
		override_path = function() return w.override_path end,
		inherited_delay = function(group, section, base)
			answer(w, "Config.inherited_delay", group, section, base)
			return w.inherited
		end,
		configuration_snapshot = function() return w.config_snapshot end,
		acquire = function() return true end,
		release = function() return true end,
	}
	for _, name in ipairs({ "set_magic_key", "apply_configuration", "restore_configuration" }) do
		Config[name] = function(...) return answer(w, "Config." .. name, ...) end
	end
	local Preferences = {
		paths = function() return {} end,
		snapshot = function() return w.preferences_snapshot end,
		acquire = function() return true end,
		release = function() return true end,
		restore = function(...) return answer(w, "Preferences.restore", ...) end,
		adopt = function(owner, document, keys)
			if not answer(w, "Preferences.adopt", owner, document, keys) then return false end
			local hotstrings = document and document.hotstrings or {}
			w.trigger = w.next_trigger or hotstrings.trigger_char or w.trigger
			return true
		end,
	}
	return Config, Preferences
end

local function runtime_owners(w)
	local owners = {
		RepeatKey = { is_enabled = function() return true end },
		WordReset = { snapshot = function() return { idle = 1 } end },
		Terminators = {
			snapshot = function() return { space = true } end,
			builtin_state_leaves = function(document)
				answer(w, "Terminators.builtin_state_leaves", document)
				return {}
			end,
		},
		MagicKey = {
			get = function() return w.trigger end,
			default = function() return "★" end,
			marker = function() return "★" end,
			validate = function(value) return value == "★" or value == "§" or value == "◆" end,
		},
		PreviewSettings = {
			toggles = function() return { "star", "ai" } end,
			apply = function(preview)
				return answer(w, "PreviewSettings.apply", preview) and 2 or 1
			end,
		},
	}
	for _, owner in ipairs({ "RepeatKey", "WordReset", "Terminators" }) do
		for _, method in ipairs({ "adopt_configuration", "restore_configuration" }) do
			owners[owner][method] = function(...) return answer(w, owner .. "." .. method, ...) end
		end
	end
	return owners
end

--- A dynamic engine whose refresh and init acknowledgements the test controls.
--- @param w table World.
--- @return table dynamic
function M.dynamic(w)
	return {
		init = function(options) return answer(w, "Dynamic.init", options.trigger_char) end,
		refresh = function(programmable, inverse)
			if answer(w, "Dynamic.refresh", programmable, inverse) then return true end
			return false, w.refresh_reason
		end,
		get_rules_count = function() return w.rules end,
	}
end





-- =====================================
-- =====================================
-- ======= 2/ World and Queries ========
-- =====================================
-- =====================================

--- How many times a port was called.
--- @param w table World.
--- @param name string "Owner.method".
--- @return number count
--- @return table|nil args Arguments of the last call.
function M.called(w, name)
	local count, args = 0, nil
	for _, call in ipairs(w.calls) do
		if call.name == name then count, args = count + 1, call.args end
	end
	return count, args
end

--- The first logged line of a level, or nil.
--- @param w table World.
--- @param level string Logger method name.
--- @return string|nil message
function M.logged(w, level)
	for _, line in ipairs(w.logs) do
		if line.level == level then return line.message, line.tag end
	end
end

local function recording_logger(w)
	return setmetatable({}, { __index = function(_, level)
		return function(tag, format, ...)
			w.logs[#w.logs + 1] = { level = level, tag = tag, message = string.format(format, ...) }
		end
	end })
end

local function new_world(directory)
	local w = {
		directory = directory, config_path = directory .. "/config.toml",
		override_path = directory .. "/overrides.toml", disk = {}, calls = {}, logs = {}, refuse = {}, on = {},
		categories = { rolls = { sections = { hc = {} } } }, bundled = { rolls = true }, inherited = 9,
		config_snapshot = {}, preferences_snapshot = {}, trigger = "★", rules = 3,
	}
	local Config, Preferences = configuration_owners(w)
	w.owners = runtime_owners(w)
	w.owners.Config, w.owners.Preferences = Config, Preferences
	w.files = memory_files(w)

	--- A scope over the recording owners; `extra` overrides any option, and
	--- the value `false` removes it.
	function w.new(extra)
		local o = w.owners
		local options = { path = w.config_path, backup_suffix = ".bak", files = w.files,
			config = o.Config, preferences = o.Preferences, repeat_key = o.RepeatKey, word_reset = o.WordReset,
			magic_key = o.MagicKey, terminators = o.Terminators, preview_settings = o.PreviewSettings }
		for key, value in pairs(extra or {}) do options[key] = value or nil end
		return w.Scope.new(options)
	end
	return w
end

--- Runs body with a freshly loaded scope module over a private folder.
--- @param body function body(world)
function M.run(body)
	local directory = os.tmpname()
	os.remove(directory)
	assert(os.execute("mkdir -p '" .. directory .. "'"))
	local w = new_world(directory)
	local saved = {}
	local function install(name, value)
		saved[#saved + 1] = { name = name, value = package.loaded[name] }
		package.loaded[name] = value
	end
	for owner, name in pairs(NAMED) do install(name, w.owners[owner]) end
	install("core.logger.engine.shim", recording_logger(w))
	install("settings.engine.scope.registry", { register = function(name, probe) w.probe_name, w.probe = name, probe end })
	local paths = setmetatable({ config = function(name) return name and (directory .. "/" .. name) or directory end },
		{ __index = require("settings.engine.paths") })
	install("settings.engine.paths", paths)
	install(SCOPE, nil)
	local ok, err = xpcall(function()
		w.Scope = require(SCOPE)
		body(w)
	end, debug.traceback)
	for index = #saved, 1, -1 do package.loaded[saved[index].name] = saved[index].value end
	os.execute("rm -rf '" .. directory .. "'")
	if not ok then error(err, 0) end
end

return M
