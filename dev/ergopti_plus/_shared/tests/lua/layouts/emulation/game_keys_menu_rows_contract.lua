--- _shared/tests/lua/layouts/emulation/game_keys_menu_rows_contract.lua

--- ==============================================================================
--- MODULE: Game Keys Menu Rows Contract
--- DESCRIPTION:
--- The game keys submenu of layouts/engine/emulation/menu.lua: the global
--- choice, the override of the application in front, and its chat rows.
--- ==============================================================================

local Menu = require("layouts.engine.emulation.menu")

local M = {}

local function t(key)
	local texts = {
		["menu.layout.game_chat_help"] = "help {1}", ["menu.layout.game_keys_app"] = "app {1}",
		["menu.layout.game_chat_app_keys"] = "keys {1}",
	}
	return texts[key] or key
end

local function options(over)
	local env = { chosen = {}, app_chosen = {}, routed = {} }
	local opts = {
		t = t, settings = { choice = "physical" }, app = "game.exe",
		choose = function(choice) env.chosen[#env.chosen + 1] = choice end,
		choose_app = function(choice) env.app_chosen[#env.app_chosen + 1] = choice or "default" end,
		route = function(choice, game)
			env.routed[#env.routed + 1] = choice .. ":" .. tostring(game)
			if choice == "letters" then return { available = false, reason_key = "why", note_key = "note" } end
			return { available = true, reason_key = "unused", note_key = env.note }
		end,
		chat = { keys = { "Enter", "KeyT" }, resync_label = "F12", edit = function() return "edit" end },
	}
	for key, value in pairs(over or {}) do opts[key] = value end
	return opts, env
end

local function field(list, name)
	local out = {}
	for _, row in ipairs(list) do out[#out + 1] = tostring(row[name]) end
	return table.concat(out, "|")
end

local function global_cases(helpers)
	helpers.it("draws the global choices with their refusal, then the chat help", function()
		local opts, env = options()
		local rows = Menu.game_keys_rows(opts)
		helpers.assert_eq(rows[1].label, "menu.layout.game_keys: menu.layout.game_keys.physical")
		local items = rows[1].items
		helpers.assert_eq(field(items, "label"), "menu.layout.game_keys.physical|menu.layout.game_keys.letters"
			.. "|help F12|app game.exe: menu.layout.game_keys_app_default")
		helpers.assert_eq(items[1].checked, true)
		helpers.assert_eq(items[2].checked, false)
		helpers.assert_eq(items[1].radio, true)
		helpers.assert_nil(items[1].disabled)
		helpers.assert_nil(items[1].disabled_reason_key)
		helpers.assert_eq(items[2].disabled, true)
		helpers.assert_eq(items[2].disabled_reason_key, "why")
		helpers.assert_eq(items[3].disabled, true)
		helpers.assert_eq(env.routed[1], "physical:false")
		items[1].action()
		items[2].action()
		helpers.assert_eq(table.concat(env.chosen, " "), "physical letters")
	end)

	helpers.it("notes the ticked route and the OS limit, and says no application is in front", function()
		local opts = options({ settings = { choice = "letters" } })
		opts.app = nil
		opts.chat.reason_key = "os_limit"
		local items = Menu.game_keys_rows(opts)[1].items
		helpers.assert_eq(field(items, "label"), "menu.layout.game_keys.physical|menu.layout.game_keys.letters"
			.. "|note|help F12|os_limit|menu.layout.game_keys_no_app")
		for index = 3, 6 do helpers.assert_eq(items[index].disabled, true, index) end
	end)
end

local function app_cases(helpers)
	helpers.it("lets an application without its own choice follow the default", function()
		local opts, env = options({ app_name = "My Game" })
		local app = Menu.game_keys_rows(opts)[1].items[4]
		helpers.assert_eq(app.label, "app My Game: menu.layout.game_keys_app_default")
		helpers.assert_eq(field(app.items, "label"),
			"menu.layout.game_keys_app_default|menu.layout.game_keys.physical|menu.layout.game_keys.letters")
		helpers.assert_eq(field(app.items, "checked"), "true|false|false")
		helpers.assert_eq(app.items[1].radio, true)
		helpers.assert_eq(env.routed[3], "physical:true")
		app.items[1].action()
		app.items[2].action()
		app.items[3].action()
		helpers.assert_eq(table.concat(env.app_chosen, " "), "default physical letters")
	end)

	helpers.it("shows the chat keys of a listed game and the capture of its chat box", function()
		local capture, remove = function() end, function() end
		for _, case in ipairs({
			{ vision = nil, labels = {} },
			{ vision = { capture = capture, can_capture = true },
				labels = { "menu.layout.game_chat_vision_capture" }, action = capture, disabled = false },
			{ vision = { capture = capture }, labels = { "menu.layout.game_chat_vision_capture" },
				action = capture, disabled = true },
			{ vision = { has_ref = true, remove = remove }, labels = { "menu.layout.game_chat_vision_remove" },
				action = remove },
			{ vision = { has_ref = true, remove = remove, refused_key = "r" }, action = remove,
				labels = { "menu.layout.game_chat_vision_refused — r", "menu.layout.game_chat_vision_remove" } },
		}) do
			local opts = options({ app_choice = "letters" })
			opts.chat.vision = case.vision
			local app = Menu.game_keys_rows(opts)[1].items[4]
			helpers.assert_eq(app.label, "app game.exe: menu.layout.game_keys.letters")
			helpers.assert_eq(field({ app.items[1], app.items[2], app.items[3] }, "checked"), "false|false|true")
			helpers.assert_eq(app.items[4].separator, true)
			helpers.assert_eq(app.items[5].label, "keys Enter, T")
			helpers.assert_true(app.items[5].action == opts.chat.edit)
			helpers.assert_eq(#app.items, 5 + #case.labels)
			for index, label in ipairs(case.labels) do helpers.assert_eq(app.items[5 + index].label, label) end
			if #case.labels == 2 then helpers.assert_eq(app.items[6].disabled, true) end
			if case.action then
				local last = app.items[#app.items]
				helpers.assert_true(last.action == case.action)
				helpers.assert_eq(last.disabled, case.disabled)
			end
		end
	end)

	helpers.it("needs its ports", function()
		for _, missing in ipairs({ "choose", "choose_app", "route" }) do
			local opts = options()
			opts[missing] = nil
			local ok, failure = pcall(Menu.game_keys_rows, opts)
			helpers.assert_eq(ok, false, missing)
			helpers.assert_true(tostring(failure):find("choose_app and route", 1, true) ~= nil)
		end
		for _, missing in ipairs({ "edit", "keys", "resync_label" }) do
			local opts = options()
			opts.chat[missing] = nil
			local ok, failure = pcall(Menu.game_keys_rows, opts)
			helpers.assert_eq(ok, false, missing)
			helpers.assert_true(tostring(failure):find("chat port", 1, true) ~= nil)
		end
		local opts = options()
		opts.chat = "chat"
		helpers.assert_eq(pcall(Menu.game_keys_rows, opts), false)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("game keys menu rows (shared contract)", function()
		global_cases(helpers)
		app_cases(helpers)
	end)
end

return M
