--- tests/unit/gestures/test_menu_gesture_rows.lua

--- ==============================================================================
--- MODULE: Gesture Submenu Rows
--- DESCRIPTION:
--- Checks what the Linux Gestures submenu shows: the absent state, the slots
--- grouped by finger count under their headers, each slot's bound action, the
--- swipe mode and step rows, and the touchpad reading row.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAMES = { "gestures.ui.menu.gestures", "menu.ui.builder.dialogs", "gestures.ui.conflicts",
	"shortcuts.ui.action_picker.bridge" }

--- A gesture manager holding slots of three finger counts.
--- @param overrides table|nil Fields replacing the defaults.
--- @return table gestures
--- @return table calls Recorded writes.
local function fake_gestures(overrides)
	local calls = {}
	local state = { reading = false, mode = "single", step = 5 }
	local gestures = {
		DEFAULT_GESTURES = { tap_3 = "none", swipe_3_left = "none", swipe_4_up = "none", tap_5 = "none" },
		DEFAULT_MODES = { swipe_4_up = "single" },
		DEFAULT_SENSITIVITIES = { swipe_4_up = 3 },
		MODE_SINGLE = "single",
		MODE_INCREMENTAL = "incremental",
		is_enabled = function() return true end,
		is_reading = function() return state.reading end,
		start_reading = function() calls[#calls + 1] = "start"; state.reading = true end,
		stop_reading = function() calls[#calls + 1] = "stop"; state.reading = false end,
		get_mode = function() return state.mode end,
		get_sensitivity = function() return state.step end,
		set_mode = function(slot, mode) calls[#calls + 1] = "mode " .. slot .. " " .. mode; state.mode = mode; return true end,
		set_sensitivity = function(slot, value)
			calls[#calls + 1] = "step " .. slot .. " " .. tostring(value)
			state.step = value
			return true
		end,
		slot_label = function(slot) return "slot " .. slot end,
		get_action = function(slot) return slot == "tap_3" and "tab_next" or nil end,
		get_action_label = function(action) return "action " .. action end,
	}
	for key, value in pairs(overrides or {}) do gestures[key] = value end
	return gestures, calls
end

--- Runs a case with the real shared renderer and French catalogue.
--- @param body function Receives the world: build(ctx), tr(key), errors.
local function with_menu(body)
	local saved, errors = {}, {}
	for _, name in ipairs(NAMES) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
	package.loaded["gestures.ui.conflicts"] = { rows = function() return { { label = "overlap status" } } end,
		show = function() end, open_settings = function() return true end }
	local logger = require("core.logger.engine.shim")
	local original_error, original_translator = logger.error, rawget(_G, "i18n_safe")
	logger.error = function(_, format, ...) errors[#errors + 1] = string.format(format, ...) end
	local i18n = require("core.i18n.engine.i18n")
	_G.i18n_safe = i18n.get
	local renderer = require("menu.engine.manifest_menu")
	local template, status = renderer.template_rows, renderer.status_rows
	local ok, err = xpcall(function()
		body({ tr = i18n.get, errors = errors, renderer = renderer,
			build = function(ctx) return require("gestures.ui.menu.gestures").build(ctx) end })
	end, debug.traceback)
	renderer.template_rows, renderer.status_rows = template, status
	logger.error, _G.i18n_safe = original_error, original_translator
	for _, name in ipairs(NAMES) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

--- @param rows table Rendered rows.
--- @param title string Exact title.
--- @return table|nil row The first row carrying the title.
local function find(rows, title)
	for _, row in ipairs(rows or {}) do
		if row.title == title then return row end
	end
end

--- The titles of the slot list: from the first finger header to the separator
--- that precedes the reading row.
--- @param submenu table
--- @param tr function
--- @return table titles
local function slot_list(submenu, tr)
	local titles, collecting = {}, false
	for index, row in ipairs(submenu) do
		if row.title and row.title:find(tr("menu.gestures.header_fingers_3"), 1, true) then collecting = true end
		local next_row = submenu[index + 1]
		if collecting and row.title == "-" and next_row and next_row.title:find("libinput", 1, true) then break end
		if collecting then titles[#titles + 1] = row.title end
	end
	return titles
end

--- @param submenu table
--- @return number count Rows naming a slot.
local function slot_row_count(submenu)
	local count = 0
	for _, row in ipairs(submenu) do
		if row.title and row.title:find("^slot ") then count = count + 1 end
	end
	return count
end

helpers.describe("gestures submenu without a gesture manager", function()
	helpers.it("shows only the unavailable row and no checked switch", function()
		with_menu(function(world)
			local built = world.build({ state_getters = {} })
			helpers.assert_eq(#built.submenu, 1)
			helpers.assert_eq(built.submenu[1].title, world.tr("menu.gestures.unavailable"))
			helpers.assert_true(built.checked ~= true)
		end)
	end)

	helpers.it("shows nothing when the absent rows are withdrawn", function()
		with_menu(function(world)
			world.renderer.template_rows = function() return nil end
			helpers.assert_eq(world.build({ state_getters = {} }), {})
		end)
	end)

	helpers.it("builds no menu when the top level declares no Gestures group", function()
		with_menu(function(world)
			local receiver = world.renderer.group_receiver
			world.renderer.group_receiver = function() return nil end
			local built = world.build({ gestures = fake_gestures(), state_getters = {} })
			world.renderer.group_receiver = receiver
			helpers.assert_eq(built, nil)
		end)
	end)

	helpers.it("builds no menu when the renderer cannot be loaded", function()
		local name = "menu.engine.manifest_menu"
		local saved_module, saved_preload = package.loaded[name], package.preload[name]
		local saved_menu = package.loaded["gestures.ui.menu.gestures"]
		package.loaded[name], package.loaded["gestures.ui.menu.gestures"] = nil, nil
		package.preload[name] = function() error("renderer unavailable", 0) end
		local ok, result = pcall(function()
			return require("gestures.ui.menu.gestures").build({ gestures = fake_gestures(), state_getters = {} })
		end)
		package.loaded[name], package.preload[name] = saved_module, saved_preload
		package.loaded["gestures.ui.menu.gestures"] = saved_menu
		helpers.assert_eq(ok, true)
		helpers.assert_eq(result, nil)
	end)
end)

helpers.describe("gesture slot list", function()
	helpers.it("groups slots by finger count, fewest first, each under its own header", function()
		with_menu(function(world)
			local built = world.build({ gestures = fake_gestures(), state_getters = {} })
			local titles = slot_list(built.submenu, world.tr)
			local header = function(count) return "— " .. world.tr("menu.gestures.header_fingers_" .. count) .. " —" end
			helpers.assert_eq(titles, {
				header(3), "slot swipe_3_left → action none", "slot tap_3 → action tab_next",
				"-", header(4), "slot swipe_4_up → action none",
				"-", header(5), "slot tap_5 → action none",
			})
		end)
	end)

end)

helpers.describe("gesture slot list layout", function()
	helpers.it("sorts the finger groups and separates a group of one slot", function()
		with_menu(function(world)
			local gestures = fake_gestures({ DEFAULT_GESTURES = { swipe_4_up = "none", tap_3 = "none" } })
			local built = world.build({ gestures = gestures, state_getters = {} })
			local header = function(count) return "— " .. world.tr("menu.gestures.header_fingers_" .. count) .. " —" end
			helpers.assert_eq(slot_list(built.submenu, world.tr), {
				header(3), "slot tap_3 → action tab_next", "-", header(4), "slot swipe_4_up → action none",
			})
			helpers.assert_eq(slot_row_count(built.submenu), 2)
		end)
	end)

	helpers.it("draws every slot beyond the touchpad in its place", function()
		with_menu(function(world)
			local gestures = fake_gestures({
				DEFAULT_GESTURES = { tap_3 = "none", swipe_4_up = "none", tap_4 = "none" },
				touchpad = function() return { max_fingers = 3 } end,
			})
			local built = world.build({ gestures = gestures, state_getters = {} })
			local head = world.tr("platform_reason.touchpad_cannot_count_that_many"):match("^([^:：]+)[:：]"):gsub("%s+$", "")
			local header = function(count) return "— " .. world.tr("menu.gestures.header_fingers_" .. count) .. " —" end
			local titles = slot_list(built.submenu, world.tr)
			-- The grayed rows are followed by the inert rows holding their reason.
			local named = {}
			for _, title in ipairs(titles) do
				if title == "-" or title:find("^— ") or title:find("^slot ") then named[#named + 1] = title end
			end
			helpers.assert_eq(named, {
				header(3), "slot tap_3 → action tab_next", "-", header(4),
				"slot swipe_4_up — " .. head, "slot tap_4 — " .. head,
			})
		end)
	end)

end)

helpers.describe("gesture slot rows", function()
	helpers.it("takes no slot away when the touchpad finder cannot be loaded", function()
		with_menu(function(world)
			local name = "gestures.adapters.touchpad_finder"
			local saved_module, saved_preload = package.loaded[name], package.preload[name]
			package.loaded[name] = nil
			package.preload[name] = function() error("no finder", 0) end
			local gestures = fake_gestures({ touchpad = function() return { max_fingers = 3 } end })
			local ok, built = pcall(world.build, { gestures = gestures, state_getters = {} })
			package.loaded[name], package.preload[name] = saved_module, saved_preload
			helpers.assert_eq(ok, true, tostring(built))
			local five = find(built.submenu, "slot tap_5 → action none")
			helpers.assert_true(five ~= nil and five.disabled ~= true)
		end)
	end)

	helpers.it("lets another window open a slot's action picker", function()
		with_menu(function(world)
			local opened = {}
			package.loaded["shortcuts.ui.action_picker.bridge"] = {
				open = function(spec) opened[#opened + 1] = spec.title; return true end }
			local manager_name = "gestures.engine.manager"
			local saved = package.loaded[manager_name]
			package.loaded[manager_name] = { get_picker_items = function() return {} end,
				get_picker_parameter_fields = function() return {} end }
			local Editors = require("keyboard.engine.setting_editors")
			world.build({ gestures = fake_gestures(), state_getters = {} })
			local ok, answered = pcall(Editors.open, { family = "gesture", slot = "tap_5" })
			package.loaded[manager_name] = saved
			helpers.assert_eq(ok, true, tostring(answered))
			helpers.assert_eq(answered, true)
			helpers.assert_eq(opened, { "slot tap_5" })
		end)
	end)

	helpers.it("shows the display label of a slot that has one", function()
		with_menu(function(world)
			local gestures = fake_gestures({ get_action_display_label = function(slot) return "shown " .. slot end })
			local built = world.build({ gestures = gestures, state_getters = {} })
			helpers.assert_true(find(built.submenu, "slot tap_3 → shown tap_3") ~= nil)
		end)
	end)

	for _, status in ipairs({ "fingers_4", "finger_group_boundary" }) do
		helpers.it("offers no partial slot list when " .. status .. " is withdrawn", function()
			with_menu(function(world)
				local original = world.renderer.status_rows
				world.renderer.status_rows = function(menu, id, name)
					if name == status then return nil end
					return original(menu, id, name)
				end
				local built = world.build({ gestures = fake_gestures(), state_getters = {} })
				helpers.assert_eq(slot_row_count(built.submenu), 0)
				helpers.assert_true(#built.submenu > 3, "the rest of the menu stays")
				helpers.assert_eq(world.errors, {})
			end)
		end)
	end

end)

helpers.describe("gesture slot list refusals", function()
	helpers.it("needs no boundary for a single finger group", function()
		with_menu(function(world)
			local original = world.renderer.status_rows
			world.renderer.status_rows = function(menu, id, name)
				if name == "finger_group_boundary" then return nil end
				return original(menu, id, name)
			end
			local gestures = fake_gestures({ DEFAULT_GESTURES = { tap_3 = "none", swipe_3_left = "none" } })
			local built = world.build({ gestures = gestures, state_getters = {} })
			helpers.assert_eq(slot_row_count(built.submenu), 2)
		end)
	end)

	helpers.it("builds without state getters and leaves the caller's context as it was", function()
		with_menu(function(world)
			local bare = world.build({ gestures = fake_gestures() })
			helpers.assert_eq(bare.checked, true)
			local getters = {}
			world.build({ gestures = fake_gestures(), state_getters = getters })
			helpers.assert_eq(getters, {})
		end)
	end)

	helpers.it("offers no slot list for a finger count without a declared header", function()
		with_menu(function(world)
			local gestures = fake_gestures({ DEFAULT_GESTURES = { tap_3 = "none", tap_6 = "none" } })
			local built = world.build({ gestures = gestures, state_getters = {} })
			helpers.assert_eq(slot_row_count(built.submenu), 0)
			helpers.assert_eq(world.errors, {})
		end)
	end)

	helpers.it("reports a slot whose name carries no finger count", function()
		with_menu(function(world)
			local gestures = fake_gestures({ DEFAULT_GESTURES = { pinch = "none" } })
			world.build({ gestures = gestures, state_getters = {} })
			helpers.assert_true(table.concat(world.errors, "\n"):find("gesture slot without a finger count: pinch", 1, true) ~= nil)
		end)
	end)

	helpers.it("offers to clear only a bound slot", function()
		with_menu(function(world)
			local built = world.build({ gestures = fake_gestures(), state_getters = {} })
			local bound = find(built.submenu, "slot tap_3 → action tab_next").menu
			local unbound = find(built.submenu, "slot tap_5 → action none").menu
			helpers.assert_eq(#bound, 2)
			helpers.assert_eq(#unbound, 1)
			helpers.assert_eq(bound[1].title, world.tr("dialog.action_picker.menu_label"))
			helpers.assert_eq(unbound[1].title, bound[1].title)
		end)
	end)
end)

--- The submenu of the swipe slot that has a mode.
--- @param world table
--- @param gestures table
--- @param ctx table|nil
--- @return table rows
local function swipe_rows(world, gestures, ctx)
	ctx = ctx or {}
	ctx.gestures, ctx.state_getters = gestures, {}
	local built = world.build(ctx)
	return find(built.submenu, "slot swipe_4_up → action none").menu
end

--- @param world table
--- @param rows table Slot submenu.
--- @param mode string "single" or "incremental".
--- @return table row The mode row.
local function mode_row(world, rows, mode)
	return find(rows, string.format(world.tr("menu.gestures.mode_current"), world.tr("menu.gestures.mode_" .. mode)))
end

--- @param world table
--- @param rows table
--- @param step string Formatted step.
--- @return table row The step row.
local function step_row(world, rows, step)
	return find(rows, string.format(world.tr("menu.gestures.sensitivity_current"), step))
end

helpers.describe("swipe mode and step rows", function()
	helpers.it("ticks the current mode and grays the step of a single swipe", function()
		with_menu(function(world)
			local rows = swipe_rows(world, fake_gestures())
			local modes = mode_row(world, rows, "single")
			helpers.assert_eq(#modes.menu, 2)
			helpers.assert_eq(modes.menu[1].title, world.tr("menu.gestures.mode_single"))
			helpers.assert_eq(modes.menu[1].checked, true)
			helpers.assert_true(modes.menu[2].checked ~= true)
			helpers.assert_eq(step_row(world, rows, "5.0").disabled, true)
		end)
	end)

	helpers.it("enables the step of an incremental swipe", function()
		with_menu(function(world)
			local rows = swipe_rows(world, fake_gestures({ get_mode = function() return "incremental" end }))
			local modes = mode_row(world, rows, "incremental")
			helpers.assert_eq(modes.menu[2].checked, true)
			helpers.assert_true(modes.menu[1].checked ~= true)
			helpers.assert_true(step_row(world, rows, "5.0").disabled ~= true)
		end)
	end)

	helpers.it("lists every step, marks the default one and ticks the current one", function()
		with_menu(function(world)
			local steps = step_row(world, swipe_rows(world, fake_gestures()), "5.0").menu
			local default = find(steps, "3.0 " .. world.tr("menu.gestures.default_sensitivity"))
			helpers.assert_true(default ~= nil, "the slot's default step is marked")
			helpers.assert_true(default.checked ~= true)
			helpers.assert_eq(find(steps, "5.0").checked, true)
			local numbered = 0
			for _, row in ipairs(steps) do
				if row.title:find("^%d") then numbered = numbered + 1 end
			end
			helpers.assert_eq(numbered, #require("gestures.engine.sensitivity").options())
		end)
	end)

	helpers.it("writes the picked mode and step and redraws after a committed one only", function()
		with_menu(function(world)
			local gestures, calls = fake_gestures()
			local redraws = 0
			local rows = swipe_rows(world, gestures, { on_menu_changed = function() redraws = redraws + 1 end })
			local modes = mode_row(world, rows, "single").menu
			modes[2].fn()
			modes[1].fn()
			find(step_row(world, rows, "5.0").menu, "8.0").fn()
			helpers.assert_eq(calls, { "mode swipe_4_up incremental", "mode swipe_4_up single", "step swipe_4_up 8" })
			helpers.assert_eq(redraws, 3)
			gestures.set_mode = function() return false end
			helpers.assert_eq(modes[2].fn(), false)
			helpers.assert_eq(redraws, 3)
		end)
	end)

	helpers.it("shows no mode rows for a manager without modes", function()
		with_menu(function(world)
			local rows = swipe_rows(world, fake_gestures({ get_mode = false }))
			helpers.assert_eq(#rows, 1)
		end)
	end)

	for _, section in ipairs({ "gesture_slot_mode_commands", "gesture_sensitivity_head" }) do
		helpers.it("shows no mode rows when " .. section .. " is withdrawn", function()
			with_menu(function(world)
				local original = world.renderer.template_rows
				world.renderer.template_rows = function(key, ...)
					if key == section then return nil end
					return original(key, ...)
				end
				helpers.assert_eq(#swipe_rows(world, fake_gestures()), 1)
				helpers.assert_eq(#world.errors, 0)
			end)
		end)
	end
end)

helpers.describe("touchpad reading row", function()
	helpers.it("shows the reader's state and toggles it", function()
		with_menu(function(world)
			local gestures, calls = fake_gestures()
			local redraws = 0
			local ctx = { gestures = gestures, state_getters = {}, on_menu_changed = function() redraws = redraws + 1 end }
			local off = find(world.build(ctx).submenu, world.tr("menu.gestures.reading_off"))
			off.fn()
			local on = find(world.build(ctx).submenu, world.tr("menu.gestures.reading_on"))
			on.fn()
			helpers.assert_eq(calls, { "start", "stop" })
			helpers.assert_eq(redraws, 2)
		end)
	end)

	helpers.it("toggles without a redraw owner", function()
		with_menu(function(world)
			local gestures, calls = fake_gestures()
			find(world.build({ gestures = gestures, state_getters = {} }).submenu, world.tr("menu.gestures.reading_off")).fn()
			helpers.assert_eq(calls, { "start" })
			helpers.assert_eq(#world.errors, 0)
		end)
	end)
end)
