--- tests/unit/layouts/ui/test_layout_menu_game_keys.lua

--- ==============================================================================
--- MODULE: Layout Submenu Game Keys And Choices (Linux)
--- DESCRIPTION:
--- The ports layouts/ui/menu/layouts.lua gives the shared game keys rows and the
--- emulated layout's choice: which application they are about, what each choice
--- writes, and what follows at once, on the game being played.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.layout_menu_fixture")
local build, recording, with_menu = Fixture.build, Fixture.recording, Fixture.with_menu

local PREFERENCES, EMULATION = "layouts.engine.registry.emulation_preferences", "layouts.engine.registry.emulation"

--- The game keys collaborators, each recording what it was asked.
--- @param record table { app, running, own, refused, committed, active }
--- @return table stubs
local function game_stubs(record)
	record.calls = {}
	local function call(name, answer)
		return function(...)
			record.calls[#record.calls + 1] = { name, ... }
			return answer
		end
	end
	return {
		[PREFERENCES] = {
			snapshot = function() record.reads = (record.reads or 0) + 1; return "config" end,
			game_keys = function(config) return "games of " .. config end,
			game_chat = function(config) return "chats of " .. config end,
			game_chat_vision = function(config) return "looks of " .. config end,
			set_game_keys = function(app, choice)
				record.calls[#record.calls + 1] = { "set_game_keys", app or "every game", choice }
				return record.committed ~= false
			end,
			set_game_chat_keys = function(app) record.calls[#record.calls + 1] = { "chat keys", app }; return record.committed ~= false end,
			set_game_chat_vision = function(app, reference)
				record.calls[#record.calls + 1] = { "vision", app, reference or "removed" }
				return record.committed ~= false
			end,
		},
		[EMULATION] = { status = function() return { active = record.active } end },
		["layouts.engine.game_keys_focus"] = {
			is_initialised = function() return record.running ~= false end,
			current_app = function() return record.app end,
			vision_refused = function() return record.refused end,
			vision_changed = call("vision_changed"),
			on_focus = call("on_focus"),
			caps = function(app, settings)
				record.calls[#record.calls + 1] = { "caps", app, settings }
				return { installed_layout = true }, "installed"
			end,
			resync_label = function() return "F9" end,
			no_qwerty_reason = function() return "no qwerty" end,
		},
		["layouts.engine.emulation.game_keys"] = { MODE_EMULATION = "emulation", MODE_SYSTEM = "system",
			choice_for = function(settings, platform, app)
				record.asked = { settings, platform, app }
				return "chosen", record.own == true
			end,
			route = function(platform, mode, choice, caps) return { platform, mode, choice, caps } end },
		["layouts.engine.emulation.game_chat"] = {
			keys_for = function(settings, platform, app) return { settings, platform, app or "none" }, record.own == true end,
			format = function(keys) return table.concat(keys, "+") end, parse = function(text) return { text } end },
		["layouts.engine.emulation.game_chat_vision"] = {
			ref_for = function(settings, platform, app)
				record.looked = { settings, platform, app }
				return record.reference
			end,
			reason_key = function(reason) return "why " .. reason end,
		},
		["hotstrings.engine.expander.game_chat_capture"] = { run = function(app, done) record.capture = { app, done } end },
		["layouts.engine.emulation.menu"] = { game_keys_rows = function(ports) record.ports = ports; return { "rows" } end,
			choice_rows = function(ports) record.ports = ports; return { "choices" } end },
	}
end

--- Builds the game keys rows and hands their ports to a case.
local function with_game(record, body, extra)
	with_menu({ stubs = game_stubs(record) }, function(world)
		build(world, extra)
		helpers.assert_eq(world.providers.layout_game_keys(), { "rows" })
		body(record.ports, world)
	end)
end

local function port_cases()
	helpers.it("describes the application in front, and its own choice only when it has one", function()
		with_game({ app = "game", own = true }, function(ports)
			helpers.assert_eq({ ports.app, ports.app_choice, ports.settings, ports.t("key") }, { "game", "chosen", "games of config", "key" })
			helpers.assert_eq({ ports.chat.keys, ports.chat.resync_label, ports.chat.reason_key },
				{ { "chats of config", "linux", "game" }, "F9", "no qwerty" })
			helpers.assert_type(ports.chat.vision, "table")
		end)
		with_game({ app = "game" }, function(ports)
			helpers.assert_eq({ ports.app, ports.app_choice, ports.chat.vision }, { "game" })
		end)
		for _, record in ipairs({ { own = true }, { app = "game", running = false, own = true } }) do
			with_game(record, function(ports) helpers.assert_eq({ ports.app, ports.chat.vision }, {}) end)
		end
		local record = { app = "game" }
		with_game(record, function() helpers.assert_eq({ record.asked, record.reads }, { { "games of config", "linux", "game" }, 1 }) end)
	end)

	helpers.it("routes a choice by what the running session can do, else by the emulation alone", function()
		local record = { app = "game" }
		with_game(record, function(ports)
			helpers.assert_eq(ports.route("letters", true), { "linux", "installed", "letters", { installed_layout = true, game = true } })
			helpers.assert_eq(record.calls, { { "caps", "game", "games of config" } })
		end)
		for active, mode in pairs({ [true] = "emulation", [false] = "system" }) do
			with_game({ running = false, active = active }, function(ports)
				helpers.assert_eq(ports.route("letters", true), { "linux", mode, "letters", {} })
			end)
		end
	end)
end

local function change_cases()
	helpers.it("writes a choice for every game or for one, and gives the game its keys at once", function()
		local record = { app = "game" }
		with_game(record, function(ports, world)
			ports.choose("letters")
			ports.choose_app("none")
			helpers.assert_eq(record.calls, { { "set_game_keys", "every game", "letters" }, { "on_focus", "game" },
				{ "set_game_keys", "game", "none" }, { "on_focus", "game" } })
			helpers.assert_eq({ #world.shown, world.redraws }, { 0, 2 })
			record.committed = false
			ports.choose("letters")
			helpers.assert_eq({ world.shown, world.redraws, #record.calls }, { { { "menu.layout.emulation_not_saved" } }, 3, 5 })
		end)
		record = { running = false }
		with_game(record, function(ports, world)
			ports.choose("letters")
			helpers.assert_eq({ #record.calls, world.redraws }, { 1, 1 }, "no running game to tell")
		end)
	end)

	helpers.it("edits the chat keys of the application in front", function()
		local record = { app = "game" }
		with_game(record, function(ports, world)
			ports.chat.edit()
			world.asked[1][4]("enter")
			helpers.assert_eq({ record.calls, world.redraws }, { { { "chat keys", "game" }, { "on_focus", "game" } }, 1 })
		end)
	end)

	helpers.it("offers the chat detection of a listed game, and looks again after a change", function()
		local record = { app = "game", own = true, refused = "dark" }
		with_game(record, function(ports, world)
			local vision = ports.chat.vision
			helpers.assert_eq({ vision.has_ref, vision.refused_key, vision.can_capture }, { false, "why dark", true })
			helpers.assert_eq(record.looked, { "looks of config", "linux", "game" })
			vision.capture()
			helpers.assert_eq(record.capture[1], "game")
			record.capture[2](true)
			helpers.assert_eq({ record.calls, world.redraws }, { { { "vision_changed" }, { "on_focus", "game" } }, 1 })
			vision.remove()
			helpers.assert_eq(record.calls[3], { "vision", "game", "removed" })
			record.capture[2](false)
			helpers.assert_eq({ #record.calls, #world.shown, world.redraws }, { 5, 1, 3 }, "a capture not saved is said, and changes nothing")
			record.running = false
			record.capture[2](true)
			helpers.assert_eq(#record.calls, 5)
		end)
		with_game({ app = "game", own = true, reference = { 1 } }, function(ports)
			helpers.assert_eq({ ports.chat.vision.has_ref, ports.chat.vision.refused_key }, { true })
		end)
	end)
end

local function menu_cases()
	helpers.it("stores and applies the chosen layout, and reads the settings once per menu", function()
		local record = {}
		local stubs = game_stubs(record)
		stubs[PREFERENCES].settings = function(config) return "emulation of " .. config end
		stubs[PREFERENCES].choose = function(choice) record.chosen = choice; return record.committed ~= false end
		stubs[EMULATION] = { status = function() return "status" end, reload_if_started = function() record.reloads = (record.reloads or 0) + 1 end }
		stubs["layouts.engine.registry.registry"] = { snapshot = function() return "snapshot" end }
		stubs["layouts.engine.emulation.saved_port"] = { new = function(_, choose) return { choose = choose } end }
		with_menu({ stubs = stubs }, function(world)
			build(world)
			helpers.assert_eq(world.providers.layout_emulation(), { "choices" })
			world.providers.layout_game_keys()
			helpers.assert_eq(record.reads, 1)
			world.providers.layout_emulation()
			local ports = record.ports
			helpers.assert_eq({ ports.settings, ports.status, ports.snapshot }, { "emulation of config", "status", "snapshot" })
			helpers.assert_eq({ ports.choose("bepo"), record.chosen, record.reloads, world.redraws }, { true, "bepo", 1, 1 })
			record.committed = false
			helpers.assert_eq(ports.saved.choose("bepo"), false)
			local open = function() end
			local others = ports.others_rows(open)
			helpers.assert_eq(others.frame, "layout_emulation_others_commands")
			helpers.assert_eq(others.commands[require("settings._generated.keys").COMMAND.LAYOUT_EMULATION_OTHERS], open)
		end)
	end)

	helpers.it("says that the desktop refused the number row, and needs no redraw port", function()
		local stubs = { ["layouts.engine.keyboard_layout_scope"] = { request = function(_, done) done(false, "refused") end },
			["menu.ui.compose_input_method_row"] = { rows = function(ports) return { ports.t("composed") } end } }
		with_menu({ stubs = stubs }, function(world)
			local commands = build(world, { on_menu_changed = false, mine = "kept" })
			helpers.assert_eq(commands[require("settings._generated.keys").COMMAND.SCOPE_CLEAR](), false)
			helpers.assert_eq({ world.shown, world.redraws, world.ctx.mine }, { { { "layouts.linux_rows_not_applied" } }, 0, "kept" })
			helpers.assert_eq(world.providers.compose_input_method(), { "composed" })
		end)
	end)

	helpers.it("answers the letters of an accented key from their own frame", function()
		local stubs = { ["shortcuts.engine.accented_shortcuts"] = { IDS = { "e_grave" }, LETTERS = { e_grave = "è" },
			settings = function() return { e_grave = {} } end }, [EMULATION] = { accented_layout_letter = function() end } }
		with_menu({ stubs = stubs }, function(world)
			build(world)
			helpers.assert_eq(world.builders.accented_letters().items[1].items.frame, "accented_letter_picker_frame")
		end)
	end)
end

helpers.describe("layout submenu: without the menu renderer", function()
	helpers.it("draws no layout row when the renderer cannot load or is no module", function()
		local renderer, menu = "menu.engine.manifest_menu", "layouts.ui.menu.layouts"
		local saved = { package.loaded[renderer], package.loaded[menu], package.preload[renderer] }
		for _, broken in ipairs({ function() error("no manifest", 0) end, function() return true end }) do
			package.loaded[renderer], package.loaded[menu], package.preload[renderer] = nil, nil, broken
			local ok, item = pcall(function() return require(menu).build({}) end)
			helpers.assert_eq({ ok, item }, { true, nil })
		end
		package.loaded[renderer], package.loaded[menu], package.preload[renderer] = saved[1], saved[2], saved[3]
	end)
end)
helpers.describe("layout submenu: what the game keys rows know", port_cases)
helpers.describe("layout submenu: what a game keys row changes", change_cases)
helpers.describe("layout submenu: choices and commands", menu_cases)
