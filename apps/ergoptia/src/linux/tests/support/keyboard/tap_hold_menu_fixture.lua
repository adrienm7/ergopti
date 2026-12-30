--- tests/support/keyboard/tap_hold_menu_fixture.lua

--- ==============================================================================
--- MODULE: Tap-Hold Submenu (test support)
--- DESCRIPTION:
--- Builds the Linux Tap-Holds submenu through the real renderer and catalogue,
--- over a manager, a writer, a picker and dialogs that record what they are
--- asked, so a test clicks a row and reads what the person would get.
--- ==============================================================================

local M = {}

local REPLACED = { "core.logger.engine.shim", "tap_hold.engine.writer", "tap_hold.engine.scope",
	"shortcuts.ui.action_picker.bridge", "menu.ui.builder.dialogs", "settings.ui.reload_refusal",
	"core.ui.ui.webview_manager", "layouts.ui.layout_manager.bridge", "tap_hold.ui.menu_tap_holds",
	"tap_hold.ui.delay_prompts", "tap_hold.ui.dance_rows", "menu.engine.manifest_menu", "tap_hold.engine.loader" }

local SETTERS = { "set_tap", "set_hold", "set_native", "set_threshold", "set_lone_tap_max_ms",
	"set_global_threshold", "set_one_shot_timeout_ms", "set_dance_slot", "set_enabled" }

--- Runs body with the modules named in `doubles` replaced (false: left to load
--- afresh), every one of them restored after.
--- @param doubles table Module name → double.
--- @param body function
function M.replacing(doubles, body)
	local saved, preload = {}, {}
	for _, name in ipairs(REPLACED) do
		saved[name], preload[name] = package.loaded[name], package.preload[name]
		package.loaded[name] = nil
	end
	for name, double in pairs(doubles) do package.loaded[name] = double end
	local previous = rawget(_G, "i18n_safe")
	rawset(_G, "i18n_safe", require("core.i18n.engine.i18n").get)
	local ok, err = xpcall(body, debug.traceback)
	rawset(_G, "i18n_safe", previous)
	for _, name in ipairs(REPLACED) do package.loaded[name], package.preload[name] = saved[name], preload[name] end
	if not ok then error(err, 0) end
end

--- The localized text of a key, its arguments filled.
function M.text(key, ...)
	local text = require("core.i18n.engine.i18n").get(key)
	if select("#", ...) > 0 then return string.format(text, ...) end
	return text
end

--- A logger that keeps every line with its level and tag.
--- @return table logger, table lines
function M.logger()
	local lines = {}
	local logger = setmetatable({}, { __index = function(_, level)
		return function(tag, message, ...)
			local ok, text = pcall(string.format, tostring(message), ...)
			lines[#lines + 1] = { level = level, tag = tag, text = ok and text or tostring(message) }
		end
	end })
	return logger, lines
end

--- The dialogs: every prompt and error box is kept, nothing is shown.
function M.dialogs()
	local double = { prompts = {}, errors = {}, opened = true }
	double.prompt_text_async = function(title, message, default, answer)
		double.prompts[#double.prompts + 1] = { title = title, message = message, default = default, answer = answer }
		return double.opened
	end
	double.show_error = function(message, title) double.errors[#double.errors + 1] = { message = message, title = title } end
	double.plain_markup = function(message) return message end
	return double
end

--- The action picker: keeps what each row opened.
function M.picker()
	local double = { opens = {}, opened = true }
	double.open = function(spec, on_pick)
		double.opens[#double.opens + 1] = { spec = spec, pick = on_pick }
		return double.opened
	end
	return double
end

--- A writer that records each call and answers `result` (true: saved).
function M.writer()
	local double = { calls = {}, result = true }
	for _, name in ipairs(SETTERS) do
		double[name] = function(...)
			double.calls[#double.calls + 1] = { name, ... }
			if double.raises then error("disk full") end
			return double.result
		end
	end
	return double
end

--- A manager over the real catalogue and hold options.
--- @param spec table keys, own_delay (key → true), global_seconds, one_shot_ms,
---   lone_tap_ms, feature (false: off), risky (key → true).
function M.manager(spec)
	spec = spec or {}
	local FileSystem = require("core.fs.adapters.file_system")
	local Paths = require("core.fs.engine.paths")
	local defaults = require("core.text.engine.toml_codec").decode(
		assert(FileSystem.read(Paths.shared("tap_hold/data/defaults.toml"))))
	local options = require("tap_hold.engine.hold_options").build(defaults.tap_hold.hold_picker)
	local catalog = require("tap_hold.engine.key_catalog").load(Paths.shared("tap_hold/data/defaults.toml"), "linux",
		require("core.fs.engine.file_head").read)
	local manager = { live = true, enabled_calls = {}, set_enabled_answer = true }
	manager.feature_enabled = function() return spec.feature ~= false end
	manager.set_enabled = function(want)
		manager.enabled_calls[#manager.enabled_calls + 1] = want
		return manager.set_enabled_answer
	end
	manager.keys = function() return spec.keys or {} end
	manager.hold_options = function() return options end
	manager.tap_actions = function() return spec.actions or { "paste", "copy" } end
	manager.key_catalog = function() return catalog end
	manager.global_seconds = function() return spec.global_seconds or 0.2 end
	manager.one_shot_timeout_ms = function() return spec.one_shot_ms or 1000 end
	manager.lone_tap_max_ms = function() return spec.lone_tap_ms or 1000 end
	manager.has_own_delay = function(key) return (spec.own_delay or {})[key] == true end
	manager.tap_dance_fields = function()
		return { max_count = 3, taps = { [2] = "tap_action_2", [3] = "tap_action_3" },
			holds = { [2] = "hold_after_taps_1", [3] = "hold_after_taps_2" }, risky = spec.risky or {} }
	end
	manager.capture_configuration_edit = function() return function() return manager.live end end
	return manager
end

--- Builds the submenu and runs body(world) while its rows can still be clicked.
--- world: rows, manager, writer, picker, dialogs, lines, refreshes, ctx, entry.
--- @param spec table See M.manager; plus ctx (fields added to the menu context),
---   remap (false: the capture cannot remap), doubles (module replacements).
function M.with_menu(spec, body)
	spec = spec or {}
	local logger, lines = M.logger()
	local world = { lines = lines, writer = M.writer(), picker = M.picker(), dialogs = M.dialogs(),
		manager = M.manager(spec), refreshes = 0 }
	local doubles = { ["core.logger.engine.shim"] = logger, ["tap_hold.engine.writer"] = world.writer,
		["shortcuts.ui.action_picker.bridge"] = world.picker, ["menu.ui.builder.dialogs"] = world.dialogs }
	for name, double in pairs(spec.doubles or {}) do doubles[name] = double end
	M.replacing(doubles, function()
		local Capabilities = require("menu.engine.capabilities")
		Capabilities._reset_for_test()
		Capabilities.register("remap_runtime", "tap_hold_menu_fixture", function() return spec.remap ~= false end)
		local ok, err = xpcall(function()
			local ctx = { tap_holds = world.manager, on_menu_changed = function() world.refreshes = world.refreshes + 1 end }
			for key, value in pairs(spec.ctx or {}) do ctx[key] = value end
			world.ctx = ctx
			world.entry = require("tap_hold.ui.menu_tap_holds").build(ctx)
			world.rows = world.entry and world.entry.submenu
			body(world)
		end, debug.traceback)
		Capabilities._reset_for_test()
		if not ok then error(err, 0) end
	end)
end

--- The first row whose title starts with `prefix`, or nil.
function M.find(rows, prefix)
	for _, row in ipairs(rows) do
		if type(row.title) == "string" and row.title:sub(1, #prefix) == prefix then return row end
	end
	return nil
end

--- The submenu row of one key, by its catalogue id.
function M.key_row(world, key_id)
	local name = require("platform.input.keycodes.key_names").label(key_id, "linux", require("core.i18n.engine.i18n").get)
	return assert(M.find(world.rows, name .. "  :  "), "no row for " .. key_id)
end

return M
