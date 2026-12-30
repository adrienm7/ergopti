--- tests/support/menu/tap_hold_world.lua

--- ==============================================================================
--- MODULE: Tap-Holds Menu World
--- DESCRIPTION:
--- Runs the real macOS Tap-Holds menu through the real shared manifest over a
--- remap double whose values a test sets, and records what the user would see or
--- change: log lines, notifications, alerts, dialogs, pickers, writes,
--- regenerations and menu refreshes.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local FRESH = { "tap_hold.ui.menu_tap_holds", "tap_hold.ui.slot_picker", "tap_hold.ui.dance_rows",
	"tap_hold.ui.tap_holds_status", "menu.ui.title_status", "menu.engine.manifest_menu", "menu.engine.capabilities",
	"core.i18n.engine.i18n", "core.logger.engine.logger", "menu.ui.builder.utils", "shortcuts.ui.action_picker",
	"core.ui.engine.dialog_util", "core.ui.engine.notifications", "settings.engine.paths" }

--- A logger that keeps every line, formatted, under its level and its log name.
local function recorder(logs)
	return setmetatable({}, { __index = function(_, level)
		return function(name, message, ...)
			local ok, text = pcall(string.format, tostring(message), ...)
			logs[#logs + 1] = { level = level, name = name, text = ok and text or tostring(message) }
		end
	end })
end

--- The remap double. `values` holds what the getters answer and may be edited
--- between builds; every setter records its call and answers `receipt`.
local function remap(world)
	local values = world.values
	local native = {
		DEFAULT_TAP_HOLD_TIMEOUT_MS = 200, DEFAULT_STICKY_TIMEOUT_MS = 1000, DEFAULT_SIMULTANEOUS_THRESHOLD_MS = 50,
		AVAILABLE_ACTIONS = {
			{ id = "none", label = "None", holdable = true, tappable = true },
			{ id = "cut", label = "Cut label", short_label = "Cut", category = "Edit", tappable = true },
			{ id = "copy", label = "Copy label", category = "Edit", tappable = true },
			{ id = "shift", label = "Shift label", short_label = "Shift", category = "Modifiers", holdable = true,
				tappable = false },
		},
		TAP_HOLD_KEYS = { { id = "tab" }, { id = "left_shift" }, { id = "right_shift" } },
		MOD_COMBOS = {}, NON_CANONICAL_COMBOS = {},
	}
	local function reader(name, fallback)
		native["get_" .. name] = function(id)
			local value = values[name]
			if type(value) == "table" then value = value[id] end
			if value == nil then return fallback end
			return value
		end
	end
	for _, name in ipairs({ "tap_action", "hold_action", "combo_tap_action", "combo_hold_action", "combo_combo_action" }) do
		reader(name, "none")
	end
	reader("tap_timeout", nil)
	reader("enabled", true)
	reader("tap_holds_enabled", true)
	reader("key_combinations_enabled", true)
	reader("combo_symmetric", false)
	reader("tap_hold_timeout", 200)
	reader("sticky_timeout", 1000)
	reader("lone_modifier_tap_max_ms", 1000)
	reader("simultaneous_threshold", 50)
	for _, name in ipairs({ "set_tap_timeout", "set_tap_hold_timeout", "set_sticky_timeout",
		"set_simultaneous_threshold", "set_lone_modifier_tap_max_ms", "set_combo_symmetric", "set_tap_holds_enabled",
		"set_key_combinations_enabled", "set_close_other_instances", "set_tap_action", "set_hold_action" }) do
		native[name] = function(...)
			world.writes[#world.writes + 1] = { name, ... }
			if world.receipt == "throws" then error("setter refused", 0) end
			return world.receipt
		end
	end
	native.regenerate = function(on_done)
		world.regenerations = world.regenerations + 1
		world.on_regenerated = on_done
		if world.regenerate_result == "throws" then error("regeneration refused", 0) end
		return world.regenerate_result
	end
	return native
end

--- Runs `body` over one menu and one remap double.
--- @param body function Receives the world.
function M.run(body)
	return helpers.with_stub_scope(FRESH, function()
		local world = { logs = {}, writes = {}, regenerations = 0, refreshes = 0, receipt = true,
			regenerate_result = true, values = {}, formats = {}, dialogs = {}, alerts = {}, notices = {}, picked = {},
			dialog_ok = true, answer = "300", notify_result = true }
		package.loaded["core.logger.engine.logger"] = recorder(world.logs)
		package.loaded["core.ui.engine.dialog_util"] = { block_alert = function(title, message, button)
			world.alerts[#world.alerts + 1] = { title = title, message = message, button = button }
		end }
		package.loaded["core.ui.engine.notifications"] = { notify = function(text, subtitle, kind, on_click)
			world.notices[#world.notices + 1] = { text = text, subtitle = subtitle, kind = kind, on_click = on_click }
			if world.notify_result == "throws" then error("no notification center", 0) end
			return world.notify_result
		end }
		package.loaded["shortcuts.ui.action_picker"] = { open = function(options, on_confirm)
			world.picked[#world.picked + 1] = { options = options, confirm = on_confirm }
			return true
		end }
		package.loaded["settings.engine.paths"] = { get = function(key) return "/scratch/" .. key end }
		world.menu = helpers.load_with_stubs("tap_hold.ui.menu_tap_holds", {})
		world.menu._reset_picker_cache()
		local i18n = require("core.i18n.engine.i18n")
		local get = i18n.get
		i18n.get = function(key, ...) return world.formats[key] or get(key, ...) end
		local original_dialog, original_focus = hs.osascript.applescript, hs.focus
		hs.osascript.applescript = function(script)
			world.dialogs[#world.dialogs + 1] = script
			if world.dialog_ok == "throws" then error("no dialog", 0) end
			local answer = world.answer
			if type(answer) == "string" then answer = { ["text returned"] = answer } end
			return world.dialog_ok, answer
		end
		hs.focus = function() world.focused = (world.focused or 0) + 1 end
		world.native = remap(world)
		world.ctx = { karabiner = world.native, updateMenu = function() world.refreshes = world.refreshes + 1 end }
		local ok, err = pcall(body, world)
		hs.osascript.applescript, hs.focus, i18n.get = original_dialog, original_focus, get
		world.menu._status_watch.stop()
		if not ok then error(err, 0) end
	end)
end

--- The first row, at any depth, whose title contains `needle`.
--- @return table|nil
function M.find(rows, needle)
	for _, row in ipairs(rows or {}) do
		if type(row.title) == "string" and row.title:find(needle, 1, true) then return row end
		local nested = M.find(row.menu, needle)
		if nested then return nested end
	end
	return nil
end

--- A freshly built Tap-Holds submenu.
function M.rows(world) return world.menu.build(world.ctx).submenu end

--- A freshly built « Combinaisons de touches » group.
function M.combos(world) return world.menu.build_key_combinations(world.ctx) end

--- Every log line of one level.
--- @return table texts
function M.lines(world, level)
	local texts = {}
	for _, entry in ipairs(world.logs) do
		if entry.level == level then texts[#texts + 1] = entry.text end
	end
	return texts
end

--- Whether a line of that level contains `needle`.
function M.logged(world, level, needle)
	for _, text in ipairs(M.lines(world, level)) do
		if text:find(needle, 1, true) then return true end
	end
	return false
end

--- The log name of the first line of any level that contains `needle`.
--- @return string|nil
function M.log_name(world, needle)
	for _, entry in ipairs(world.logs) do
		if entry.text:find(needle, 1, true) then return entry.name end
	end
	return nil
end

--- The titles of the rows `known` names, in the order they are drawn.
--- @return table titles
function M.known_titles(rows, known)
	local titles = {}
	for _, row in ipairs(rows) do
		if known[row.title] then titles[#titles + 1] = row.title end
	end
	return titles
end

return M
