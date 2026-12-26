--- tests/unit/menu/shortcuts/key_combinations_menu_fixture.lua

--- ==============================================================================
--- MODULE: Fixture of the « Key combinations » Submenu (Linux)
--- DESCRIPTION:
--- Draws the real submenu over the real pair settings of a controlled
--- config.toml with three keys. The dialogs, the action catalogue and the
--- writer are recorded, and each of them can be made to refuse.
--- ==============================================================================

local Owner = require("tests.unit.keyboard.key_combinations_owner_fixture")

local M = {}

M.PAIR, M.REVERSE, M.TEXT = Owner.PAIR, Owner.REVERSE, Owner.TEXT

-- Two keys of the left hand and one of the right: each hand has its rows.
M.KEYS = {
	{ id = "caps_lock", key = "caps_lock", hand = "left", name = "Caps" },
	{ id = "tab", key = "tab", hand = "left", name = "Tab" },
	{ id = "space", key = "space", hand = "right", name = "Space" },
	{ id = "menu", key = "menu", hand = "right", name = "Menu", combinations = false },
}

local TEXTS = {
	["menu.shortcuts.key_combinations_hold_tap"] = "Tap = %s",
	["menu.shortcuts.key_combinations_hold_hold"] = "Hold = %s",
	["menu.shortcuts.key_combinations_chord"] = "Together = %s",
	["menu.tapholds.simultaneous_title"] = "Delay = %s",
	["dialog.action_picker.disabled"] = "Nothing",
	["tap_hold.hold.none"] = "No hold",
	["common.label_value"] = "{1}: {2}",
}

local function translate(key) return TEXTS[key] or key end

--- The recorded action catalogue: `open_url` needs a parameter.
local function action_catalogue(world)
	return {
		get_picker_items = function()
			return { { type = "header", label = "Group" }, { type = "action", id = "copy" }, { type = "action", id = "open_url" },
				{ type = "action", id = "one_shot_shift" }, { type = "action", id = "mission_control" } }
		end,
		get_action_parameter_spec = function(action) return action == "open_url" and { kind = "url" } or nil end,
		validate_action_parameter = function(action, value) return action == "open_url" and value == "https://x" end,
		action_parameter_update = function(binding, action, value)
			if world.no_update then return nil end
			return { section = "gesture_parameters", key = binding .. "__" .. action, value = value }
		end,
		capture_parameter_source_guard = function(document, admitted)
			world.document, world.parameters_admitted = document, admitted()
			if world.no_parameter_guard then return nil end
			return function() return world.parameters_current end
		end,
	}
end

--- The recorded writer: each operation notes its call and answers world.accepts.
local function writer(world)
	local function record(name)
		return function(...)
			world.writes[#world.writes + 1] = { name, ... }
			return world.accepts
		end
	end
	return {
		retry_restore = function() return world.settled() end,
		edit = function(rows, source)
			world.edited_source = source
			world.writes[#world.writes + 1] = { "edit", rows }
			return world.accepts
		end,
		set_enabled = record("set_enabled"), apply = record("apply"),
		set_chord_settings = record("set_chord_settings"), copy_taps_to_chords = record("copy_taps_to_chords"),
	}
end

--- The recorded dialogs of the menu.
local function dialogs(world)
	return {
		get = translate, manifest = require("menu.engine.manifest_menu"),
		key_label = function(key) return key.name end,
		action_label = function(action, actions)
			assert(actions == world.ctx.gestures, "a label comes from the action catalogue")
			return "<" .. action .. ">"
		end,
		error = function(message, title) world.errors[#world.errors + 1] = { message, title } end,
		open_picker = function(label, current, binding, confirm, items)
			world.picker = { label = label, current = current, binding = binding, confirm = confirm, items = items }
			return "picker opened"
		end,
		open_hold_picker = function(label, current, items, confirm)
			world.picker = { label = label, current = current, confirm = confirm, items = items }
			return "hold picker opened"
		end,
		parameter = function(ctx, actions, binding, action, spec, complete)
			world.parameter = { ctx, actions, binding, action, spec, complete }
			return "parameter asked"
		end,
		prompt_delay = function(current, default, confirm)
			world.prompt = { current = current, default = default, confirm = confirm }
			return true
		end,
	}
end

--- Runs a body over the drawn submenu.
--- @param options table|nil { text, undeclared, features, prepare } of the case.
--- @param body function Receives the world.
function M.with(options, body)
	options = options or {}
	local world = { writes = {}, errors = {}, notices = {}, redrawn = 0, accepts = true, parameters_current = true,
		settled = function() return true end }
	Owner.with({ text = options.text, undeclared = options.undeclared, features = options.features, overrides = { keys = M.KEYS },
		prepare = function()
			package.loaded["core.i18n.engine.i18n"] = { get = translate, section = translate, get_locale = function() return "en" end }
			package.loaded["keyboard.engine.keys.combinations_scope"] = writer(world)
			package.loaded["menu.ui.builder.feature_notice"] = { feature = function(...) world.notices[#world.notices + 1] = { ... } end }
			for _, name in ipairs({ "menu.engine.manifest_menu", "keyboard.engine.setting_editors", "keyboard.ui.menu_key_combinations" }) do
				package.loaded[name] = nil
			end
		end }, function(state)
		world.state = state
		state.module.set_instance(state.owner)
		local holds = require("tap_hold.engine.hold_options").build({ modifiers = { "ctrl", "shift" }, layers = { "nav" } })
		world.ctx = { tap_holds = { key_catalog = function() return M.KEYS end, hold_options = function() return holds end },
			gestures = action_catalogue(world), on_menu_changed = function() world.redrawn = world.redrawn + 1 end }
		world.menu, world.ui = require("keyboard.ui.menu_key_combinations"), dialogs(world)
		if options.prepare then options.prepare(world) end
		function world.draw() world.rows = world.menu.build(world.ctx, world.ui); return world.rows end
		world.draw()
		body(world)
	end)
end

--- The children of a drawn row, whatever the renderer calls them.
function M.children(row) return row.menu or row.submenu or row.items or {} end

--- The first row whose label starts with a text, in a list of rows.
--- @param rows table Drawn rows.
--- @param label string Start of the label.
--- @return table|nil row
function M.row(rows, label)
	for _, row in ipairs(rows) do
		if tostring(row.title or row.label or ""):sub(1, #label) == label then return row end
	end
	return nil
end

--- One pair's submenu rows, by its label.
--- @param world table Drawn world.
--- @param first string First key's name.
--- @param second string Second key's name.
--- @return table pair_row
function M.pair(world, first, second)
	return assert(M.row(M.children(assert(M.row(world.rows, first), first)), first .. " + " .. second), second)
end

--- Clicks a drawn row.
function M.click(row) return assert(row and (row.fn or row.action), "the row runs something")() end

return M
