--- tests/support/diagnostics/script_scope_world.lua

--- Doubles of everything the native Script-scope proof touches: the settings
--- SDK, the private files, the seven runtime owners and the participant.
local helpers = require("tests.helpers")

local M = {}
M.KEY = "__ergopti_native_script_scope_probe"
M.FIELDS = { "locale", "log_level", "error_dialog", "reading_font", "reading_spacing", "confirm_quit",
	"dock_icon_with_windows" }

local FIXTURE = helpers.driver_root() .. require("core.text.engine.repo_root").id_from_tree("tools", "diagnostics/macos/hammerspoon/hs_script_scope_native.lua")
local BEFORE = { locale = "en", log_level = 2, error_dialog = false, reading_font = "system",
	reading_spacing = "normal", confirm_quit = false, dock_icon_with_windows = false }
local RECOMMENDED = { locale = "de", log_level = "debug", error_dialog = true, reading_font = "atkinson",
	reading_spacing = "wide", confirm_quit = true, dock_icon_with_windows = true }
local LEVELS = { debug = 1, info = 2 }

local MODULES = {
	locale = "core.i18n.engine.i18n", log_level = "core.logger.engine.logger",
	error_dialog = "diagnostics.ui.error_dialog", reading_font = "core.ui.engine.webview.reading_font",
	reading_spacing = "core.ui.engine.webview.reading_spacing",
	confirm_quit = "core.lifecycle.engine.shutdown.quit_confirmation", dock_icon_with_windows = "core.ui.engine.dock_icon",
}
local OTHER_MODULES = { "core.fs.adapters.file_system", "core.text.engine.toml_codec.writer",
	"settings.engine.scope.script_scope", "settings.engine.scope.script_scope_runtime", "menu.engine.manifest_reader",
	"core.i18n.engine.locale", "settings.engine.preferences.preferences", "settings.ui.menu.preferences_transaction",
	"core.fs.adapters.storage", "hotstrings.engine.expander", "menu.ui" }

local function copy(source)
	local result = {}
	for key, value in pairs(source) do result[key] = value end
	return result
end

local function bad_or(world, getter, value)
	if world.options.getters_fail_once_released and world.released > 0 then error("independent getter exception") end
	local bad = world.options.bad or {}
	if bad[getter] ~= nil then return bad[getter] end
	return value
end

local function providers(world)
	local views, levels = world.views, copy(LEVELS)
	if world.options.levels then levels.extreme = world.options.levels end
	local i18n = {
		set_locale_injector = function(inject) world.inject = inject end,
		init = function() world.inject("en") end,
		get_locale = function() return bad_or(world, "get_locale", views.locale) end,
		detect_system_locale = function() return "fr" end,
	}
	local logger = setmetatable({ LEVELS = levels }, { __index = function(_, key)
		if key == "current_level" then return bad_or(world, "log_level", views.log_level) end
	end })
	local function getter(name, field, key)
		return { [name] = function() return bad_or(world, key or field, views[field]) end }
	end
	return {
		locale = i18n, log_level = logger,
		error_dialog = getter("is_enabled", "error_dialog", "is_enabled"),
		reading_font = getter("get", "reading_font"), reading_spacing = getter("get", "reading_spacing"),
		confirm_quit = getter("get", "confirm_quit"),
		dock_icon_with_windows = getter("get", "dock_icon_with_windows", "dock_icon"),
	}
end

local function settings_sdk(world)
	local sdk = {}
	local fault = world.options.sdk
	function sdk.set(key, value)
		if not world.files["/private/source.toml.settings-claim.json"] then
			world.effects_before_claim = world.effects_before_claim + 1
		end
		if fault == "foreign_successor" then world.settings[key] = "foreign" return end
		if fault ~= "set_loses" then world.settings[key] = value end
		if fault == "set_returns" then return true end
	end
	function sdk.get(key) return world.settings[key] end
	function sdk.clear(key)
		if world.options.provider_changes_on_clear and world.published_any then
			hs.settings.get = function(name) return world.settings[name] end
		end
		if fault ~= "clear_keeps" then world.settings[key] = nil end
		if fault == "clear_answers_nil" or (world.options.clear_unconfirmed and world.published_any) then return nil end
		return true
	end
	return sdk
end

local function after_claim(world)
	if world.options.successor_at_claim then world.settings[world.primitive] = "successor" end
	if world.options.replaced_after_claim then
		local get = hs.settings.get
		hs.settings.get = function(key) return get(key) end
	end
end

local function file_modules(world)
	local function faulted(path) return world.options.fault_path == path and world.options.fault end
	package.loaded["core.fs.adapters.file_system"] = {
		read_with_status = function(path)
			if path == world.destination and world.options.source_read_raises_twice then
				world.source_reads = (world.source_reads or 0) + 1
				if world.source_reads > 1 then error("independent read exception") end
			end
			if faulted(path) == "readback" then return "other bytes", "ok" end
			if faulted(path) == "readback_status" then return world.files[path], "error" end
			if world.files[path] == nil then return nil, "absent" end
			return world.files[path], "ok"
		end,
	}
	package.loaded["core.text.engine.toml_codec.writer"] = {
		publish_if_unchanged = function(path, bytes, _, expected)
			assert(expected.status == "absent", "a receipt may only be created")
			if faulted(path) == "publish_refused" then return false, "independent refusal" end
			world.files[path] = bytes
			if path:find("settings-claim", 1, true) then after_claim(world) end
			return true, nil, path
		end,
		retry_publication_cleanup = function(effect)
			return faulted(effect.publication_cleanup) ~= "cleanup_pending"
		end,
	}
end

local function restore(world, left)
	for field, value in pairs(world.before) do
		if left.view_left ~= true and left.view_left ~= field then world.views[field] = value end
	end
	for key in pairs(world.published) do
		if not left.alias_left then world.settings[key] = nil end
	end
	if not left.source_left then world.files[world.destination] = nil end
end

local function participant(world, deps)
	local plan = world.options.participant or {}
	local pending, reverts = false, 0
	local self = {}
	assert(deps.storage == package.loaded["core.fs.adapters.storage"], "storage owner missing")
	assert(deps.capture_preferences().marker == true)
	assert(deps.admission(nil, function() return true end) == true)
	assert(deps.admission(nil, function() return false end) == false)
	assert(deps.paused() == false)
	assert(deps.backup_path() == world.destination .. ".config-backup")
	assert(deps.storage_backup_path() == world.destination .. ".settings-backup")
	if plan.admission_dirty then
		world.settings["ergopti." .. deps.aliases[world.paths[1]].alias] = "dirty"
	end
	function self.pending() return pending end
	function self.apply(preset)
		assert(preset == "recommended" and deps.path == world.destination)
		if plan.apply == false then return false end
		world.files[deps.path] = "applied"
		for _, path in ipairs(world.paths) do
			local alias = deps.aliases[path]
			local key, value = "ergopti." .. alias.alias, world.values[path]
			world.settings[key] = world.options.alias_mismatch and "other" or value
			world.published[key] = true
			local field = path:match("%.(.+)$")
			if world.views[field] ~= nil and world.options.ignores ~= field then
				if field == "log_level" then value = LEVELS[value] end
				if field == "locale" and value == "" then value = "fr" end
				world.views[field] = value
			end
		end
		pending = plan.pending_after_apply == true
		world.published_any = true
		if plan.primitive_returns then world.settings[world.primitive] = plan.primitive_returns end
		if plan.replaces_provider then
			local get = hs.settings.get
			hs.settings.get = function(name) return get(name) end
		end
		return true
	end
	function self.revert()
		reverts = reverts + 1
		world.reverts = reverts
		if plan.revert_raises_first and reverts == 1 then
			restore(world, plan)
			error("independent revert exception")
		end
		if plan.revert == false then return false end
		restore(world, plan)
		pending = plan.pending_after_revert == true
		return true
	end
	function self.retry_restore()
		world.retried = world.retried + 1
		if plan.retry == false then return false end
		restore(world, plan)
		pending = false
		return true
	end
	function self.release()
		if plan.release == false then return false end
		world.released = world.released + 1
		pending = plan.pending_after_release == true
		return true
	end
	return self
end

local function manifest_modules(world)
	local operations, aliases = {}, {}
	local owners = world.owners
	for _, field in ipairs(world.options.only and { world.options.only } or M.FIELDS) do
		local path = "script." .. field
		local value = world.recommended[field]
		local row = { section = "script", key = field, value = value }
		if world.options.deleted_field == field then row.value, row.delete = nil, true end
		operations[#operations + 1] = row
		aliases[path] = { native = owners[field] }
		world.paths[#world.paths + 1], world.values[path] = path, value
	end
	if world.options.unknown_provider then
		operations[#operations + 1] = { section = "script", key = "extra", value = true }
		aliases["script.extra"] = { native = {} }
		world.paths[#world.paths + 1], world.values["script.extra"] = "script.extra", true
	end
	if world.options.no_paths then world.paths = {} end
	package.loaded["menu.engine.manifest_reader"] = {
		default_for = function(path)
			assert(path == "script." .. tostring(world.options.deleted_field), "no default was asked for")
			return world.values[path]
		end,
	}
	package.loaded["settings.engine.scope.script_scope_runtime"] = {
		plan = function(_, driver, given, preset)
			assert(driver == "hs" and given == aliases and preset == "recommended")
			return { operations = operations }, world.paths
		end,
	}
	package.loaded["settings.engine.scope.script_scope"] = {
		native_aliases = function() return aliases end,
		new = function(deps) return participant(world, deps) end,
	}
end

local function install(world)
	local destination = world.destination
	world.owners = providers(world)
	for field, name in pairs(MODULES) do package.loaded[name] = world.owners[field] end
	package.loaded["core.i18n.engine.locale"] = {
		current_locale = function() return bad_or(world, "current_locale", world.views.locale) end,
		set_locale = function(code) world.injected = code end,
	}
	package.loaded["settings.engine.preferences.preferences"] = {
		load = function(path)
			assert(path == destination)
			if world.options.long_error then error(string.rep("x", 5000)) end
			return {}, world.options.loaded or "absent"
		end,
		snapshot = function() return { marker = true } end,
	}
	package.loaded["settings.ui.menu.preferences_transaction"] = { bind = function() return nil, {} end }
	package.loaded["core.fs.adapters.storage"] = {}
	file_modules(world)
	manifest_modules(world)
	if world.options.managed then package.loaded[world.options.managed] = {} end
end

--- Runs a callback over a fresh world and the real probe.
--- @param options table Faults and values of this case.
--- @param callback function Receives the world and the probe module.
function M.scope(options, callback)
	local names = copy(OTHER_MODULES)
	for _, name in pairs(MODULES) do names[#names + 1] = name end
	helpers.with_stub_scope(names, function()
		local world = { options = options, settings = {}, files = {}, published = {}, paths = {}, values = {},
			effects_before_claim = 0, released = 0, retried = 0, reverts = 0, destination = "/private/source.toml",
			primitive = "ergopti.scope_probe.0123456789abcdef0123456789abcdef.sdk_primitive" }
		world.recommended = copy(RECOMMENDED)
		if options.locale_value then world.recommended.locale = options.locale_value end
		world.views = copy(BEFORE)
		if options.keep then
			for field, value in pairs(options.bad) do world.views[field], world.recommended[field] = value, value end
			options.bad = nil
		end
		world.before = copy(world.views)
		for _, key in ipairs(options.preset or {}) do world.settings[key] = "foreign" end
		if options.source_exists then world.files[world.destination] = "foreign" end
		local previous_hs = rawget(_G, "hs")
		_G.hs = { processInfo = { processID = 7001, executablePath = "/private/Hammerspoon",
			bundleID = "org.hammerspoon.Hammerspoon", version = "1.1.1" }, settings = settings_sdk(world) }
		_G[M.KEY] = nil
		local ok, failure = xpcall(function()
			install(world)
			if options.replaced_provider then
				local name = MODULES.dock_icon_with_windows
				local double = package.loaded[name]
				package.loaded[name] = nil
				package.preload[name] = function()
					hs.settings.set = function() end
					return double
				end
			end
			callback(world, assert(loadfile(FIXTURE))())
		end, debug.traceback)
		package.preload[MODULES.dock_icon_with_windows] = nil
		_G.hs, _G[M.KEY] = previous_hs, nil
		assert(ok, failure)
	end)
end

return M
