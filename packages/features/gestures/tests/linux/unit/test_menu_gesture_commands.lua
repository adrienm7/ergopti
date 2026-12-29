--- tests/unit/gestures/test_menu_gesture_commands.lua

--- ==============================================================================
--- MODULE: Gesture Submenu Commands
--- DESCRIPTION:
--- Checks what the Linux Gestures submenu does on a click: the master switch,
--- restore and clear, the recommendation notice, the desktop settings, and the
--- assignment of an action with its conflict warning, including an action whose
--- parameter is typed in a dialog that answers later.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAMES = { "gestures.ui.menu.gestures", "menu.ui.builder.dialogs", "menu.ui.builder.feature_notice",
	"gestures.ui.conflicts", "gestures.engine.manager", "shortcuts.ui.action_picker.bridge",
	"core.ui.ui.text_prompt", "shortcuts.ui.user_action_editor",
	"settings.engine.preferences.program_binding_transaction" }

--- A gesture manager that stores what the menu writes.
--- @param seen table Recorded effects.
--- @return table
local function fake_gestures(seen)
	local actions = { tap_3 = "tab_next" }
	local enabled = true
	return {
		DEFAULT_GESTURES = { tap_3 = "none", swipe_3_left = "none" },
		DEFAULT_MODES = {},
		is_enabled = function() return enabled end,
		is_reading = function() return false end,
		toggle = function()
			if not seen.refuse_toggle then enabled = not enabled end
			return enabled
		end,
		apply_scope = function(mode)
			seen.scopes[#seen.scopes + 1] = mode
			return seen.scope_answer
		end,
		slot_label = function(slot) return "slot " .. slot end,
		get_action = function(slot) return actions[slot] or "none" end,
		get_action_label = function(action) return "action " .. action end,
		set_action = function(slot, action)
			if seen.refuse_set then return false end
			actions[slot] = action
			return true
		end,
		get_action_parameter_spec = function(action) return action == "open_url" and "url" or nil end,
		validate_action_parameter = function(_, value) return value ~= "bad" end,
		get_action_parameter_error = function() return "bad address" end,
		get_picker_items = function() return {} end,
		get_picker_parameter_fields = function() return {} end,
	}
end

--- Installs the boundaries the menu reaches: conflicts, notices, the picker and
--- a typed-parameter dialog that answers when the test says so.
--- @param seen table
local function install_boundaries(seen)
	package.loaded["gestures.ui.conflicts"] = {
		rows = function() return { { label = "overlap status" } } end,
		show = function(group) seen.shown[#seen.shown + 1] = group.key .. " " .. group.slot end,
		open_settings = function() seen.opened = seen.opened + 1; return true end,
	}
	package.loaded["menu.ui.builder.feature_notice"] = {
		feature = function(label, enabled) seen.notices[#seen.notices + 1] = { label, enabled } end,
	}
	package.loaded["shortcuts.ui.action_picker.bridge"] = {
		open = function(_, confirm) seen.confirm = confirm; return true end,
	}
	package.loaded["core.ui.ui.text_prompt"] = {
		run = function(fn)
			local sequence = coroutine.create(fn)
			assert(coroutine.resume(sequence))
			seen.answer = function(value) assert(coroutine.resume(sequence, value)) end
			return true, true
		end,
	}
	package.loaded["shortcuts.ui.user_action_editor"] = { collect = function() return coroutine.yield() end }
end

--- Runs a case with the real shared renderer and French catalogue.
--- @param body function Receives the world.
local function with_menu(body)
	local saved = {}
	for _, name in ipairs(NAMES) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
	local seen = { shown = {}, notices = {}, scopes = {}, questions = {}, redraws = 0, opened = 0 }
	local gestures = fake_gestures(seen)
	install_boundaries(seen)
	package.loaded["gestures.engine.manager"] = gestures
	package.loaded["settings.engine.preferences.program_binding_transaction"] = {
		pending = function() return false end,
		apply = function(binding, _, _, action) return gestures.set_action(binding, action) end,
	}
	local original_translator = rawget(_G, "i18n_safe")
	local i18n = require("core.i18n.engine.i18n")
	_G.i18n_safe = i18n.get
	local dialogs = require("menu.ui.builder.dialogs")
	local ask, show_error = dialogs.ask_yes_no, dialogs.show_error
	dialogs.ask_yes_no = function(...)
		seen.questions[#seen.questions + 1] = { ... }
		return seen.question_answer
	end
	local Modal = require("core.ui.ui.modal")
	local modal_run = Modal.run
	Modal.run = function() return true end
	local ok, err = xpcall(function()
		local ctx = { gestures = gestures, state_getters = {},
			on_menu_changed = function() seen.redraws = seen.redraws + 1 end }
		body({ seen = seen, gestures = gestures, ctx = ctx, tr = i18n.get,
			build = function(context) return require("gestures.ui.menu.gestures").build(context or ctx) end })
	end, debug.traceback)
	Modal.run = modal_run
	dialogs.ask_yes_no, dialogs.show_error = ask, show_error
	_G.i18n_safe = original_translator
	for _, name in ipairs(NAMES) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

--- @param rows table Rendered rows.
--- @param title string Exact title.
--- @return table|nil row
local function find(rows, title)
	for _, row in ipairs(rows or {}) do
		if row.title == title then return row end
	end
end

--- Opens the action picker of one slot and returns what confirms a choice.
--- @param world table
--- @param slot_title string The slot row's title.
--- @param context table|nil
--- @return function confirm(option, picked)
local function pick(world, slot_title, context)
	local row = find(world.build(context).submenu, slot_title)
	row.menu[1].fn()
	return function(option, picked) return world.seen.confirm(option, nil, picked) end
end

helpers.describe("gesture master switch", function()
	helpers.it("shows the switch state", function()
		with_menu(function(world)
			local on = world.build()
			helpers.assert_eq(on.checked, true)
			helpers.assert_eq(find(on.submenu, world.tr("menu.gestures.enable")).checked, true)
			world.gestures.is_enabled = function() return false end
			local off = world.build()
			helpers.assert_true(off.checked ~= true)
			helpers.assert_true(find(off.submenu, world.tr("menu.gestures.enable")).checked ~= true)
		end)
	end)

	helpers.it("announces each committed switch and redraws", function()
		with_menu(function(world)
			find(world.build().submenu, world.tr("menu.gestures.enable")).fn()
			find(world.build().submenu, world.tr("menu.gestures.enable")).fn()
			local title = world.tr("menu.gestures.notify_title")
			helpers.assert_eq(world.seen.notices, { { title, false }, { title, true } })
			helpers.assert_eq(world.seen.redraws, 2)
		end)
	end)

	helpers.it("switches without a redraw owner", function()
		with_menu(function(world)
			world.ctx.on_menu_changed = nil
			find(world.build().submenu, world.tr("menu.gestures.enable")).fn()
			helpers.assert_eq(world.gestures.is_enabled(), false)
		end)
	end)

	helpers.it("announces nothing when the switch is refused", function()
		with_menu(function(world)
			world.seen.refuse_toggle = true
			find(world.build().submenu, world.tr("menu.gestures.enable")).fn()
			helpers.assert_eq(#world.seen.notices, 0)
			helpers.assert_eq(world.seen.redraws, 1)
		end)
	end)
end)

helpers.describe("gesture restore and clear", function()
	helpers.it("asks the owner for the matching scope and redraws after a commit only", function()
		with_menu(function(world)
			local rows = world.build().submenu
			local restore = find(rows, world.tr("common.restore_recommended"))
			local clear = find(rows, world.tr("common.clear_to_system"))
			world.seen.scope_answer = true
			helpers.assert_eq(restore.fn(), true)
			helpers.assert_eq(clear.fn(), true)
			helpers.assert_eq(world.seen.scopes, { "recommended", "clear" })
			helpers.assert_eq(world.seen.redraws, 2)
			world.seen.scope_answer = false
			restore.fn()
			clear.fn()
			helpers.assert_eq(world.seen.redraws, 2)
		end)
	end)
end)

helpers.describe("gesture system rows", function()
	helpers.it("shows the conflict status rows", function()
		with_menu(function(world)
			helpers.assert_true(find(world.build().submenu, "overlap status") ~= nil)
		end)
	end)

	helpers.it("opens the desktop settings from their row", function()
		with_menu(function(world)
			find(world.build().submenu, world.tr("menu.gestures.system_settings")).fn()
			helpers.assert_eq(world.seen.opened, 1)
		end)
	end)

	for _, case in ipairs({ { answer = true, opens = 1 }, { answer = false, opens = 0 }, { opens = 0 } }) do
		helpers.it("explains the recommendation; answer " .. tostring(case.answer), function()
			with_menu(function(world)
				world.seen.question_answer = case.answer
				local result = find(world.build().submenu, world.tr("menu.gestures.recommended_info")).fn()
				helpers.assert_eq(result, true)
				local question = world.seen.questions[1]
				helpers.assert_eq(question[1], world.tr("menu.gestures.info_title_linux"))
				local note = world.tr("menu.gestures.recommended_note") .. "\n\n" .. world.tr("menu.gestures.recommended_reason_linux")
				helpers.assert_eq(question[2], require("menu.ui.builder.dialogs").plain_markup(note))
				helpers.assert_eq(question[3], world.tr("menu.gestures.system_settings"))
				helpers.assert_eq(question[4], world.tr("button.ok"))
				helpers.assert_eq(question[5], true, "OK stays the default button")
				helpers.assert_eq(world.seen.opened, case.opens)
			end)
		end)
	end
end)

helpers.describe("gesture slot assignment", function()
	helpers.it("warns about the slot once its action is committed, then redraws", function()
		with_menu(function(world)
			local confirm = pick(world, "slot swipe_3_left → action none")
			helpers.assert_eq(confirm("tab_next"), true)
			helpers.assert_eq(world.gestures.get_action("swipe_3_left"), "tab_next")
			helpers.assert_eq(world.seen.shown, { "swipe_3 swipe_3_left" })
			helpers.assert_true(world.seen.redraws >= 1)
		end)
	end)

	helpers.it("clears a slot without warning and redraws", function()
		with_menu(function(world)
			local row = find(world.build().submenu, "slot tap_3 → action tab_next")
			row.menu[2].fn()
			helpers.assert_eq(world.gestures.get_action("tap_3"), "none")
			helpers.assert_eq(#world.seen.shown, 0)
			helpers.assert_true(world.seen.redraws >= 1)
		end)
	end)

	helpers.it("neither warns nor redraws after a refused assignment", function()
		with_menu(function(world)
			world.seen.refuse_set = true
			local confirm = pick(world, "slot swipe_3_left → action none")
			helpers.assert_eq(confirm("tab_next"), false)
			helpers.assert_eq(#world.seen.shown, 0)
			helpers.assert_eq(world.seen.redraws, 0)
		end)
	end)

	helpers.it("assigns without a redraw owner", function()
		with_menu(function(world)
			world.ctx.on_menu_changed = nil
			local confirm = pick(world, "slot swipe_3_left → action none")
			helpers.assert_eq(confirm("tab_next"), true)
			helpers.assert_eq(world.gestures.get_action("swipe_3_left"), "tab_next")
		end)
	end)

	-- The dialog of a typed parameter opens first and answers later; the warning
	-- belongs to the committed assignment, not to the dialog (typed-parameter-warning).
	helpers.it("warns only once a typed parameter is accepted", function()
		with_menu(function(world)
			local confirm = pick(world, "slot swipe_3_left → action none")
			confirm("open_url")
			helpers.assert_eq(#world.seen.shown, 0, "nothing is assigned while the dialog is open")
			world.seen.redraws = 0
			world.seen.answer("https://example.org")
			helpers.assert_eq(world.seen.shown, { "swipe_3 swipe_3_left" })
			helpers.assert_eq(world.seen.redraws, 1)
		end)
	end)

	helpers.it("never warns about a canceled typed parameter", function()
		with_menu(function(world)
			local confirm = pick(world, "slot swipe_3_left → action none")
			confirm("open_url")
			world.seen.redraws = 0
			world.seen.answer(nil)
			helpers.assert_eq(#world.seen.shown, 0)
			helpers.assert_eq(world.seen.redraws, 0)
			helpers.assert_eq(world.gestures.get_action("swipe_3_left"), "none")
		end)
	end)

	helpers.it("warns once about a parameter the picker already collected", function()
		with_menu(function(world)
			local confirm = pick(world, "slot swipe_3_left → action none")
			helpers.assert_eq(confirm("open_url", "https://example.org"), true)
			helpers.assert_eq(world.seen.shown, { "swipe_3 swipe_3_left" })
		end)
	end)
end)
