--- tests/unit/clipboard/ui/test_history_menu.lua

--- ==============================================================================
--- MODULE: Clipboard History Menu Tests (Linux)
--- DESCRIPTION:
--- The rows of the history under Shortcuts, built from the real manifest: each
--- setting shows its value and writes it, the space used is shown, and nothing is
--- forgotten before the user agreed.
--- ==============================================================================

local helpers = require("tests.helpers")
local ConfigKeys = require("settings._generated.keys")
local KEY = ConfigKeys.KEY

local MODULE = "clipboard.ui.menu_history"
local DOUBLES = { "clipboard.engine.history_owner", "clipboard.engine.clipboard_settings", "core.ui.ui.async_dialog",
	"core.ui.ui.webview_manager", "menu.ui.builder.feature_notice" }

--- Builds the menu over settings kept in a table.
local function with_menu(case)
	local saved = {}
	for _, name in ipairs(DOUBLES) do saved[name] = package.loaded[name] end
	local Manifest = require("menu.engine.manifest_reader")
	local world = { values = {}, writes = {}, refreshed = 0, redrawn = 0, forgotten = 0, refused = 0, notices = {} }
	for _, key in ipairs(require("clipboard.engine.clipboard_settings").KEYS) do world.values[key] = Manifest.default_for(key) end
	package.loaded["clipboard.engine.clipboard_settings"] = {
		get = function(key) return world.values[key] end,
		set = function(key, value)
			if world.fails then return false end
			world.values[key] = value
			world.writes[#world.writes + 1] = { key, value }
			return true
		end,
	}
	package.loaded["clipboard.engine.history_owner"] = {
		refresh = function() world.refreshed = world.refreshed + 1 end,
		refusal = function() return world.refusal end,
		names_no_app = function() return world.unnamed == true end,
		service = function()
			return { usage = function() return { count = 12, letters = 3456, bytes = 7000000 } end,
				forget = function() world.forgotten = world.forgotten + 1 end }
		end,
	}
	package.loaded["core.ui.ui.async_dialog"] = { confirm = function(title, text, agree, cancel, done)
		world.question = { title, text, agree, cancel }
		world.answer = done
	end }
	package.loaded["core.ui.ui.webview_manager"] = { open_app = function(app) world.opened = app; return true end,
		command_unavailable_reason = function() return nil end, page_unavailable_reason = function() return nil end }
	package.loaded["menu.ui.builder.feature_notice"] = { feature = function(label, on)
		world.notices[#world.notices + 1] = { label, on }
	end }
	package.loaded[MODULE] = nil
	function world.build()
		return require(MODULE).build({ on_menu_changed = function() world.redrawn = world.redrawn + 1 end },
			function() world.refused = world.refused + 1 end)
	end
	local ok, failure = xpcall(function() case(world, require("core.i18n.engine.i18n")) end, debug.traceback)
	package.loaded[MODULE] = nil
	for _, name in ipairs(DOUBLES) do package.loaded[name] = saved[name] end
	if not ok then error(failure, 0) end
end

--- The row whose title starts with this text.
local function row_of(rows, label)
	for _, row in ipairs(rows) do
		if type(row.title) == "string" and row.title:sub(1, #label) == label then return row end
	end
	error("no row « " .. label .. " »", 2)
end

helpers.describe("clipboard history menu (Linux)", function()
	helpers.it("shows each switch with its value, and turns it", function()
		with_menu(function(world, I18n)
			for key, label in pairs({ [KEY.CLIPBOARD_HISTORY_ENABLED] = "menu.clipboard_history.enable",
				[KEY.CLIPBOARD_PRIVATE_WINDOWS] = "menu.clipboard_history.private_windows",
				[KEY.CLIPBOARD_PICTURES_ENABLED] = "menu.clipboard_history.pictures_enabled",
				[KEY.CLIPBOARD_CLEAN_LINKS] = "menu.clipboard_history.clean_links" }) do
				local before = world.values[key]
				local row = row_of(world.build(), I18n.get(label))
				helpers.assert_eq(row.checked == true, before, key)
				local refreshed = world.refreshed
				row.fn()
				helpers.assert_eq(world.values[key], not before, key)
				helpers.assert_true(world.refreshed > refreshed, "it takes effect at once")
				helpers.assert_eq(row_of(world.build(), I18n.get(label)).checked == true, not before, key)
			end
			helpers.assert_eq(#world.notices, 4)
			helpers.assert_eq(world.redrawn, 4)
		end)
	end)

	helpers.it("says when the desktop does not let the copies be seen", function()
		with_menu(function(world, I18n)
			local sentence = I18n.get("menu.clipboard_history.unwatched")
			helpers.assert_eq((pcall(row_of, world.build(), sentence)), false, "said only when it is so")
			world.refusal = "no watcher"
			helpers.assert_true(row_of(world.build(), sentence).disabled == true)
		end)
	end)

	helpers.it("says when the desktop does not name the active application", function()
		with_menu(function(world, I18n)
			local sentence = I18n.get("menu.clipboard_history.unnamed")
			helpers.assert_eq((pcall(row_of, world.build(), sentence)), false, "said only when it is so")
			world.unnamed = true
			helpers.assert_true(row_of(world.build(), sentence).disabled == true)
			world.refusal = "no watcher"
			helpers.assert_eq((pcall(row_of, world.build(), sentence)), false, "nothing is kept: only that is said")
		end)
	end)

	helpers.it("offers every limit with its choices, the one in force checked", function()
		with_menu(function(world, I18n)
			for name, key in pairs({ days = KEY.CLIPBOARD_DAYS, most = KEY.CLIPBOARD_MOST, longest = KEY.CLIPBOARD_LONGEST,
				heaviest = KEY.CLIPBOARD_HEAVIEST, code_minutes = KEY.CLIPBOARD_CODE_MINUTES,
				sensitive_minutes = KEY.CLIPBOARD_SENSITIVE_MINUTES, pictures_most = KEY.CLIPBOARD_PICTURES_MOST,
				pictures_days = KEY.CLIPBOARD_PICTURES_DAYS, picture_megabytes = KEY.CLIPBOARD_PICTURE_MEGABYTES,
				pictures_megabytes = KEY.CLIPBOARD_PICTURES_MEGABYTES }) do
				local label = I18n.get("menu.clipboard_history." .. name)
				local row = row_of(world.build(), label)
				local choices, checked, other = row.menu, 0, nil
				helpers.assert_not_nil(choices, key)
				for _, choice in ipairs(choices) do
					if choice.checked then checked = checked + 1 elseif choice.fn then other = other or choice end
				end
				helpers.assert_eq(checked, 1, key)
				local before = world.values[key]
				other.fn()
				helpers.assert_eq(world.writes[#world.writes][1], key)
				helpers.assert_true(world.values[key] ~= before, key)
			end
		end)
	end)
end)

helpers.describe("clipboard history menu (Linux): what it asks and says", function()
	helpers.it("shows the space used", function()
		with_menu(function(world, I18n)
			local found = nil
			for _, row in ipairs(world.build()) do
				if type(row.title) == "string" and row.title:find("12", 1, true) and row.disabled then found = row end
			end
			helpers.assert_not_nil(found)
			helpers.assert_nil(found.title:find("{", 1, true))
			helpers.assert_true(I18n.get("menu.clipboard_history.usage") ~= found.title)
		end)
	end)

	helpers.it("forgets only once the user agreed", function()
		with_menu(function(world, I18n)
			local row = row_of(world.build(), I18n.get("clipboard_history.action.forget"))
			row.fn()
			helpers.assert_eq(world.question[2], I18n.get("clipboard_history.forget_question"))
			helpers.assert_eq(world.forgotten, 0)
			world.answer(false)
			helpers.assert_eq(world.forgotten, 0)
			row.fn()
			world.answer(true)
			helpers.assert_eq(world.forgotten, 1)
		end)
	end)

	helpers.it("opens the window, and says when a setting could not be saved", function()
		with_menu(function(world, I18n)
			row_of(world.build(), I18n.get("menu.clipboard_history.open")).fn()
			helpers.assert_eq(world.opened, "clipboard_history")
			world.fails = true
			local before = world.values[KEY.CLIPBOARD_CLEAN_LINKS]
			row_of(world.build(), I18n.get("menu.clipboard_history.clean_links")).fn()
			helpers.assert_eq(world.refused, 1)
			helpers.assert_eq(world.values[KEY.CLIPBOARD_CLEAN_LINKS], before)
			helpers.assert_eq(#world.notices, 0)
		end)
	end)
end)
