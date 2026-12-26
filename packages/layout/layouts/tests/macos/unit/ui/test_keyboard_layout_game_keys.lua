--- tests/unit/layouts/ui/test_keyboard_layout_game_keys.lua

--- ==============================================================================
--- MODULE: Keyboard Layout Menu — Game Keys And Game Chat
--- DESCRIPTION:
--- What the game rows are handed for the front application, and what their
--- actions store, reload, redeploy and report: the chat keys prompt, the capture
--- of the chat reference and its removal.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.layouts.keyboard_layout_ports")

local function t(key)
	return require("core.i18n.engine.i18n").get(key)
end

--- Builds the menu and answers the options of the game rows.
local function game_rows(world, ctx)
	world.build(ctx)
	return world.providers.layout_game_keys()
end

--- A context whose remap engine records each redeploy.
local function with_remapper(world, raises)
	local ctx = world.context_of()
	world.deploys = {}
	ctx.karabiner = { regenerate = function(on_done)
		world.deploys[#world.deploys + 1] = on_done
		if raises then error("no remapper") end
	end }
	return ctx
end

helpers.describe("keyboard layout menu: what the game rows are handed", function()
	helpers.it("describes the front application and its chat", function()
		Ports.with_menu(function(world)
			local rows = game_rows(world)
			helpers.assert_eq({ rows.settings, rows.app, rows.app_name },
				{ "game settings", "org.example.game", "Sample game" })
			helpers.assert_nil(rows.app_choice)
			helpers.assert_eq(rows.route("auto", true), "macos/installed/auto/true")
			helpers.assert_eq(rows.chat.keys, "keys")
			helpers.assert_eq(rows.chat.resync_label, "right_option@macos + label resync")
			helpers.assert_nil(rows.chat.reason_key)
			helpers.assert_nil(rows.chat.vision, "only a listed game has a chat reference")
			world.status.active, world.own_choice, world.overridden, world.no_qwerty = true, "scancode", true, true
			rows = game_rows(world)
			helpers.assert_eq(rows.app_choice, "scancode")
			helpers.assert_eq(rows.route("auto"), "macos/emulation/auto/nil")
			helpers.assert_eq(rows.chat.reason_key, "platform_reason.game_chat_no_qwerty_layout")
			helpers.assert_eq({ rows.chat.vision.has_ref, rows.chat.vision.can_capture }, { false, true })
			helpers.assert_nil(rows.chat.vision.refused_key)
			world.ref, world.refusal = { image = "a.png" }, "too_small"
			rows = game_rows(world)
			helpers.assert_eq({ rows.chat.vision.has_ref, rows.chat.vision.refused_key }, { true, "reason.too_small" })
		end)
	end)

	helpers.it("works with no front application", function()
		Ports.with_menu(function(world)
			world.front, world.overridden = nil, true
			local rows = game_rows(world)
			helpers.assert_nil(rows.app)
			helpers.assert_nil(rows.app_name)
			helpers.assert_nil(rows.app_choice)
		end)
	end)

	helpers.it("stores the global choice without touching the games", function()
		Ports.with_menu(function(world)
			local rows = game_rows(world, with_remapper(world))
			rows.choose("scancode")
			local set = Ports.calls(world, "set_game_keys")[1]
			helpers.assert_eq({ set.n, set[1], set[2] }, { 2, nil, "scancode" })
			helpers.assert_eq({ #Ports.calls(world, "reload"), #Ports.calls(world, "chat_reload"), #world.deploys },
				{ 1, 0, 0 })
		end)
	end)

	helpers.it("rereads and redeploys only for a game that was listed", function()
		Ports.with_menu(function(world)
			local rows = game_rows(world, with_remapper(world))
			rows.choose_app("layout")
			local set = Ports.calls(world, "set_game_keys")[1]
			helpers.assert_eq({ set[1], set[2] }, { "org.example.game", "layout" })
			helpers.assert_eq({ #Ports.calls(world, "chat_reload"), #world.deploys, world.errors }, { 1, 1, 0 })
			helpers.assert_eq(#Ports.calls(world, "reload"), 1, "the emulation reads the game too")
			world.deploys[1](false, "busy")
			world.committed = false
			rows.choose_app("layout")
			helpers.assert_eq({ #Ports.calls(world, "chat_reload"), #world.deploys }, { 1, 1 })
			helpers.assert_eq(Ports.calls(world, "notify")[1][1], t("menu.layout.emulation_not_saved"))
		end)
		Ports.with_menu(function(world)
			game_rows(world, with_remapper(world, true)).choose_app("layout")
			helpers.assert_eq(world.errors, 1)
		end)
	end)
end)

--- Opens the chat-key prompt with the given typed answers.
local function edit(world, answers)
	for _, answer in ipairs(answers) do world.prompts[#world.prompts + 1] = answer end
	game_rows(world).chat.edit()
end

helpers.describe("keyboard layout menu: the chat keys", function()
	helpers.it("saves the typed keys and reads them at once", function()
		Ports.with_menu(function(world)
			edit(world, { { t("button.ok"), "enter" } })
			local prompt = Ports.calls(world, "prompt")[1]
			helpers.assert_eq({ prompt[1], prompt[3], prompt[4], prompt[5] },
				{ t("menu.layout.game_chat_keys"), "", t("button.ok"), t("button.cancel") })
			helpers.assert_eq(prompt[2], (t("menu.layout.game_chat_prompt")
				:gsub("{1}", "Sample game"):gsub("{2}", "[defaults]")))
			local set = Ports.calls(world, "set_chat")[1]
			helpers.assert_eq({ set[1], set[2] }, { "org.example.game", "codes:enter" })
			helpers.assert_eq(#Ports.calls(world, "info"), 1)
			helpers.assert_contains(Ports.calls(world, "info")[1][1], "[codes:enter]")
			helpers.assert_eq(#Ports.calls(world, "chat_reload"), 1)
			helpers.assert_eq(world.deferred[#world.deferred].name, "menu_keyboard_layout.refresh")
		end)
	end)

	helpers.it("shows the game's own keys and names it by its id without a name", function()
		Ports.with_menu(function(world)
			world.own_keys, world.front_name = true, nil
			edit(world, { { t("button.cancel"), "x" } })
			local prompt = Ports.calls(world, "prompt")[1]
			helpers.assert_eq(prompt[3], "[keys]")
			helpers.assert_contains(prompt[2], "org.example.game")
			helpers.assert_eq(#Ports.calls(world, "set_chat"), 0)
		end)
	end)

	helpers.it("goes back to the default for a blank answer", function()
		Ports.with_menu(function(world)
			edit(world, { { t("button.ok"), "  " } })
			local set = Ports.calls(world, "set_chat")[1]
			helpers.assert_eq({ set[1], set[2] }, { "org.example.game", nil })
			helpers.assert_contains(Ports.calls(world, "info")[1][1], "default")
		end)
	end)

	helpers.it("explains an unreadable key and asks again with what was typed", function()
		Ports.with_menu(function(world)
			edit(world, { { t("button.ok"), "bad" }, { t("button.ok"), "tab" } })
			local alert = Ports.calls(world, "alert")[1]
			helpers.assert_eq({ alert[1], alert[3] }, { t("menu.layout.game_chat_keys"), t("button.retry") })
			helpers.assert_eq(alert[2], (t("menu.layout.game_chat_invalid"):gsub("{1}", function() return "bad%1" end)))
			helpers.assert_eq(Ports.calls(world, "prompt")[2][3], "bad")
			helpers.assert_eq(Ports.calls(world, "set_chat")[1][2], "codes:tab")
		end)
	end)

	helpers.it("says when the keys could not be saved", function()
		Ports.with_menu(function(world)
			world.committed = false
			edit(world, { { t("button.ok"), "enter" } })
			helpers.assert_eq(Ports.calls(world, "notify")[1][1], t("menu.layout.emulation_not_saved"))
			helpers.assert_eq(#Ports.calls(world, "chat_reload"), 0)
			helpers.assert_eq(world.deferred[#world.deferred].name, "menu_keyboard_layout.refresh")
		end)
	end)

	helpers.it("stops on a prompt that fails or answers no text", function()
		Ports.with_menu(function(world)
			edit(world, {})
			helpers.assert_eq(world.errors, 1)
			edit(world, { { t("button.ok"), false } })
			helpers.assert_eq(#Ports.calls(world, "set_chat"), 0)
		end)
	end)
end)

helpers.describe("keyboard layout menu: the chat reference", function()
	--- The vision actions of a listed game.
	local function vision(world)
		world.overridden = true
		return game_rows(world).chat.vision
	end

	helpers.it("saves a captured reference for the game and reads it", function()
		Ports.with_menu(function(world)
			vision(world).capture()
			local call = Ports.calls(world, "capture")[1]
			helpers.assert_eq(call[2], "org.example.game")
			helpers.assert_eq(call[1].save("ref"), true)
			local set = Ports.calls(world, "set_vision")[1]
			helpers.assert_eq({ set[1], set[2] }, { "org.example.game", "ref" })
			call[3](true)
			helpers.assert_eq({ #Ports.calls(world, "chat_reload"), #Ports.calls(world, "notify") }, { 1, 0 })
			helpers.assert_eq(world.deferred[#world.deferred].name, "menu_keyboard_layout.refresh")
			local redraws = #world.deferred
			call[3](false, "cancelled")
			helpers.assert_eq({ #Ports.calls(world, "notify"), #world.deferred }, { 0, redraws })
			call[3](false, "denied")
			helpers.assert_eq(Ports.calls(world, "notify")[1][1], t("capture.denied"))
		end)
	end)

	helpers.it("removes the reference and only then its image", function()
		Ports.with_menu(function(world)
			world.ref = { image = "a.png" }
			local actions = vision(world)
			actions.remove()
			local set = Ports.calls(world, "set_vision")[1]
			helpers.assert_eq({ set[1], set[2] }, { "org.example.game", nil })
			helpers.assert_eq(Ports.calls(world, "remove_file")[1][1], "/refs/a.png")
			helpers.assert_eq(#Ports.calls(world, "chat_reload"), 1)
			world.committed = false
			actions.remove()
			helpers.assert_eq(#Ports.calls(world, "remove_file"), 1)
			helpers.assert_eq(Ports.calls(world, "notify")[1][1], t("menu.layout.emulation_not_saved"))
			world.committed, world.ref = true, nil
			actions.remove()
			helpers.assert_eq(#Ports.calls(world, "remove_file"), 1)
		end)
	end)
end)
