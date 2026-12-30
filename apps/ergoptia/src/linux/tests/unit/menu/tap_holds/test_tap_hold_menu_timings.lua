--- tests/unit/menu/tap_holds/test_tap_hold_menu_timings.lua

--- ==============================================================================
--- MODULE: Timings And Windows Of The Linux Tap-Holds Menu
--- DESCRIPTION:
--- The rows of the Tap-Holds menu that no other file clicks: the global delay,
--- the wait of a one-shot modifier, how long a modifier alone still taps, a key
--- given back to the global delay, and the three windows. The manager, the
--- writer and the files are the real ones, so each case reads what the engine
--- runs after the click. Only the dialogs and the windows are stood in for.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapHoldFiles = require("tests.support.keyboard.tap_hold_fixture")

local DEFAULTS = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml")
local OWN_DELAY = '[tap_hold.keys.left_shift]\ntime_activation_seconds = 0.42\n'
-- An action no shared label names, as an extension brings one.
local EXTENSION_ACTION = "extension_word_count"
local MODULES = { "tap_hold.engine.manager", "tap_hold.engine.writer", "menu.ui.builder.builder",
	"tap_hold.ui.menu_tap_holds", "tap_hold.ui.delay_prompts", "core.ui.ui.webview_manager",
	"layouts.ui.layout_manager.bridge", "shortcuts.ui.action_picker.bridge" }

--- A keyboard hook that takes the remapper and holds nothing.
local function idle_hook()
	local function none() return {} end
	return { set_remapper = function() return true end, key_text = function() return nil end,
		held_modifiers = none, held_text_modifier_codes = none, held_shortcut_modifier_codes = none }
end

--- Finds the first row whose title starts with the fixed part of a caption.
local function find(items, key)
	local caption = require("core.i18n.engine.i18n").get(key)
	local prefix = caption:match("^(.-)%%s") or caption
	for _, row in ipairs(items or {}) do
		if type(row.title) == "string" and row.title:sub(1, #prefix) == prefix then return row end
		local inside = find(row.menu, key)
		if inside then return inside end
	end
	return nil
end

--- The world the cases click in.
--- @param manager table The started tap-hold manager.
--- @param context table What the tray hands the menu.
--- @return table world { manager, errors, opened, context, section, click }
local function new_world(manager, context)
	local world = { manager = manager, errors = {}, opened = {}, context = context }
	--- The menu as it is drawn now.
	function world.section()
		return assert(find(require("menu.ui.builder.builder").build(context), "menu.tapholds.title"), "the Tap-Holds menu")
	end
	--- Clicks a row by its caption, from `items` or from a menu drawn afresh.
	function world.click(key, items)
		local row = assert(find(items or world.section().menu, key), "no row " .. key)
		return assert(row.fn, "the row " .. key .. " runs nothing")()
	end
	return world
end

--- Runs body on a menu over real files, and restores every seam.
--- @param body function(world)
--- @param user_text string|nil The tap_hold.toml of the user.
local function with_menu(body, user_text)
	local saved = {}
	for _, name in ipairs(MODULES) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
	local Prompt = require("core.ui.ui.text_prompt")
	local ask_async, execute = Prompt.ask_async, os.execute
	local user_path = os.tmpname()
	os.remove(user_path)
	local config_path = TapHoldFiles.write(user_path, user_text)
	local manager = require("tap_hold.engine.manager")
	local ok, err = xpcall(function()
		require("core.i18n.engine.i18n").init()
		assert(manager.init({ defaults_path = DEFAULTS, user_path = user_path, config_path = config_path,
			keyboard_hook = idle_hook(), execute_action = function() end, on_text_injected = function() end,
			action_names = function() return {} end }))
		local world = new_world(manager, { _version = "test", tap_holds = manager, on_quit = function() end,
			is_paused = function() return false end, on_menu_changed = function() end })
		require("tap_hold.engine.writer").init({ path = user_path, config_path = config_path,
			is_tap_action = manager.is_tap_action, canonical_hold = manager.canonical_hold,
			reload = function() return not world.reload_refused and manager.reload() end })
		Prompt.ask_async = function(_, _, shown, _, _, on_answer)
			world.shown, world.answer = shown, on_answer
			return true
		end
		os.execute = function(command)
			if type(command) == "string" and command:find("dialog_host.lua' --error", 1, true) then
				world.errors[#world.errors + 1] = command
				return 0
			end
			return execute(command)
		end
		body(world)
	end, debug.traceback)
	Prompt.ask_async, os.execute = ask_async, execute
	manager._reset_for_test()
	for _, name in ipairs(MODULES) do package.loaded[name] = saved[name] end
	for _, path in ipairs({ user_path, config_path }) do os.remove(path) end
	if not ok then error(err, 0) end
end

--- The typed delays: the row, what the engine runs, and a value to type.
local TYPED = {
	{ row = "menu.tapholds.tap_hold_title", typed = "275", becomes = 275,
		read = function(manager) return math.floor(manager.global_seconds() * 1000 + 0.5) end },
	{ row = "menu.tapholds.sticky_title", typed = "750", becomes = 750,
		read = function(manager) return manager.one_shot_timeout_ms() end },
}

helpers.describe("Linux Tap-Holds menu: a delay the person types", function()
	for _, delay in ipairs(TYPED) do
		helpers.it("runs the typed value of " .. delay.row .. ", and an empty answer brings the default back", function()
			with_menu(function(world)
				local default = delay.read(world.manager)
				helpers.assert_true(default ~= delay.becomes, "the case types something new")
				helpers.assert_eq(world.click(delay.row), true, "the row opens its dialog")
				helpers.assert_contains(tostring(world.shown), tostring(default), "the dialog starts from the delay in force")
				helpers.assert_eq(world.answer(delay.typed), true)
				helpers.assert_eq(delay.read(world.manager), delay.becomes, "the engine runs it at once")
				world.click(delay.row)
				helpers.assert_eq(world.answer(""), true)
				helpers.assert_eq(delay.read(world.manager), default)
				helpers.assert_eq(#world.errors, 0)
			end)
		end)

		helpers.it("keeps the delay of " .. delay.row .. " on a cancel, and says why a wrong value is refused", function()
			with_menu(function(world)
				local before = delay.read(world.manager)
				world.click(delay.row)
				helpers.assert_nil(world.answer(nil), "a cancel is no answer")
				helpers.assert_eq(#world.errors, 0, "a cancel is no fault")
				helpers.assert_eq(world.answer("-5"), false)
				helpers.assert_eq(#world.errors, 1, "the refusal is shown")
				helpers.assert_eq(delay.read(world.manager), before)
			end)
		end)

		helpers.it("writes nothing for " .. delay.row .. " when a pause came while the dialog was open", function()
			with_menu(function(world)
				local before = delay.read(world.manager)
				world.click(delay.row)
				assert(world.manager.set_paused(true))
				helpers.assert_eq(world.answer(delay.typed), false)
				helpers.assert_eq(#world.errors, 1, "the person is told that it was not saved")
				helpers.assert_eq(delay.read(world.manager), before)
			end)
		end)

		helpers.it("opens no dialog for " .. delay.row .. " when no edit can start", function()
			with_menu(function(world)
				local menu = world.section().menu
				world.manager.capture_configuration_edit = nil
				helpers.assert_eq(world.click(delay.row, menu), false)
				helpers.assert_nil(world.answer)
				helpers.assert_eq(#world.errors, 1)
			end)
		end)
	end
end)

helpers.describe("Linux Tap-Holds menu: a delay chosen by a click", function()
	--- The windows offered for a modifier pressed alone.
	local function windows(world) return assert(find(world.section().menu, "menu.tapholds.lone_tap_title")).menu end
	--- The one window that is ticked.
	local function ticked(world)
		local found
		for index, row in ipairs(windows(world)) do
			if row.checked then helpers.assert_nil(found, "one window is ticked"); found = index end
		end
		return found
	end

	helpers.it("changes how long a modifier alone still taps, and ticks it", function()
		with_menu(function(world)
			local offered, before = windows(world), world.manager.lone_tap_max_ms()
			local target = ticked(world) == #offered and 1 or #offered
			helpers.assert_eq(offered[target].fn(), true)
			helpers.assert_true(world.manager.lone_tap_max_ms() ~= before, "the engine runs the new window")
			helpers.assert_eq(ticked(world), target)
		end)
	end)

	helpers.it("keeps the window when the engine refuses it, and says so", function()
		with_menu(function(world)
			local offered, before, tick = windows(world), world.manager.lone_tap_max_ms(), ticked(world)
			world.reload_refused = true
			helpers.assert_eq(offered[tick == #offered and 1 or #offered].fn(), false)
			helpers.assert_eq(world.manager.lone_tap_max_ms(), before)
			helpers.assert_eq(#world.errors, 1)
		end)
	end)

	helpers.it("gives a key back to the global delay", function()
		with_menu(function(world)
			helpers.assert_true(world.manager.has_own_delay("left_shift"), "the file gives the key its own delay")
			local key = assert(find(world.section().menu, "key_name.left_shift")).menu
			helpers.assert_eq(world.click("menu.tapholds.key_tap_delay_use_global", key), true)
			helpers.assert_true(not world.manager.has_own_delay("left_shift"))
			helpers.assert_eq(#world.errors, 0)
		end, OWN_DELAY)
	end)

	helpers.it("says that a key keeps its delay when the engine refuses or no edit can start", function()
		with_menu(function(world)
			local key = assert(find(world.section().menu, "key_name.left_shift")).menu
			world.reload_refused = true
			helpers.assert_eq(world.click("menu.tapholds.key_tap_delay_use_global", key), false)
			helpers.assert_eq(#world.errors, 1)
			world.manager.capture_configuration_edit = nil
			helpers.assert_eq(world.click("menu.tapholds.key_tap_delay_use_global", key), false)
			helpers.assert_eq(#world.errors, 2)
			helpers.assert_true(world.manager.has_own_delay("left_shift"))
		end, OWN_DELAY)
	end)
end)

helpers.describe("Linux Tap-Holds menu: what a row opens", function()
	helpers.it("opens the home row and the keyboards windows", function()
		with_menu(function(world)
			local manager = require("core.ui.ui.webview_manager")
			manager.open_app = function(app) world.opened[#world.opened + 1] = app; return true end
			helpers.assert_eq(world.click("menu.tapholds.home_row"), true)
			helpers.assert_eq(world.click("menu.tapholds.keyboards"), true)
			helpers.assert_eq(world.opened, { "home_row", "keyboards_editor" })
		end)
	end)

	helpers.it("opens the layout editor on the navigation layer, and nothing without a window manager", function()
		with_menu(function(world)
			local bridge = require("layouts.ui.layout_manager.bridge")
			local nav = 0
			bridge.editor.want_nav = function() nav = nav + 1 end
			world.click("menu.tapholds.edit_nav_layer")
			helpers.assert_eq(nav, 0, "no window can open yet")
			world.context.webview = { show = function(app) world.opened[#world.opened + 1] = app; return true end }
			world.click("menu.tapholds.edit_nav_layer")
			helpers.assert_eq(nav, 1, "the page is asked for the navigation layer")
			helpers.assert_eq(#world.opened, 1, "one window opens")
		end)
	end)

	helpers.it("names an extension's action as the extension does, and by its id when it has no name", function()
		with_menu(function()
			local label = require("tap_hold.ui.menu_tap_holds")._tap_hold_action_label
			helpers.assert_eq(label(EXTENSION_ACTION, { get_action_label = function(id)
				return id == EXTENSION_ACTION and "Count the words" or nil
			end }), "Count the words")
			helpers.assert_eq(label(EXTENSION_ACTION, { get_action_label = function() return "" end }), EXTENSION_ACTION)
			helpers.assert_eq(label(EXTENSION_ACTION, { get_action_label = function() error("the extension is gone") end }),
				EXTENSION_ACTION)
		end)
	end)

	helpers.it("changes no key when the action picker cannot open", function()
		with_menu(function(world)
			package.loaded["shortcuts.ui.action_picker.bridge"] = {}
			local before = world.manager.keys().left_shift
			local key = assert(find(world.section().menu, "key_name.left_shift")).menu
			world.click("tap_hold.picker.tap", key)
			helpers.assert_eq(world.click("tap_hold.picker.hold", key), false)
			helpers.assert_eq(world.manager.keys().left_shift, before)
		end)
	end)
end)
