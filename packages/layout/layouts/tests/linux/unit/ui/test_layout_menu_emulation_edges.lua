--- tests/unit/layouts/ui/test_layout_menu_emulation_edges.lua

--- ==============================================================================
--- MODULE: Layout Submenu Emulation And Game Keys (Linux)
--- DESCRIPTION:
--- The emulation switches, the number-row ordering and the game chat keys that
--- layouts/ui/menu/layouts.lua wires: what is written, which failure is said,
--- and what reloads.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.layout_menu_fixture")
local build, recording, with_menu = Fixture.build, Fixture.recording, Fixture.with_menu

local COMMAND = require("settings._generated.keys").COMMAND

--- The emulation collaborators behind the switches and the choice.
--- @param record table
--- @return table stubs
local function emulation_stubs(record)
	return {
		["layouts.engine.registry.emulation"] = {
			reload_if_started = function() record.reloads = (record.reloads or 0) + 1; return record.reload_answer end,
			status = function() return { number_row = record.number_row } end,
		},
		["layouts.engine.registry.emulation_preferences"] = {
			snapshot = function() return {} end,
			settings = function() return {} end,
			set_switch = function(path, value) record.switch = { path, value }; return record.committed end,
		},
		["layouts.engine.emulation.menu"] = {
			switch_row = function(options) record.row = options; return options end,
		},
		["layouts.engine.emulation.settings"] = { switch_value = function(_, path) return path end },
	}
end

helpers.describe("layout submenu: emulation switches", function()
	helpers.it("says what did not save or reload, reloads and redraws", function()
		local cases = {
			{ committed = true, reload = true, shown = {} },
			{ committed = true, reload = nil, shown = {} },
			{ committed = true, reload = false, shown = { { "menu.layout.emulation_failed" } } },
			{ committed = false, reload = false, shown = { { "menu.layout.emulation_not_saved" } } },
		}
		for index, case in ipairs(cases) do
			local record = { committed = case.committed, reload_answer = case.reload }
			with_menu({ stubs = emulation_stubs(record) }, function(world)
				build(world)
				world.providers.layout_features_altgr()
				record.row.toggle("value")
				helpers.assert_eq(world.shown, case.shown, "case " .. index)
				helpers.assert_eq({ record.reloads, world.redraws }, { 1, 1 }, "case " .. index)
			end)
		end
	end)

	helpers.it("draws each switch with its own key and state", function()
		local record = {}
		with_menu({ stubs = emulation_stubs(record) }, function(world)
			build(world)
			local keys = require("settings._generated.keys").KEY
			local cases = {
				{ world.providers.layout_features_base, keys.LAYOUT_ERGOPTI_BASE, "layout.ergoptibase" },
				{ world.providers.layout_features_altgr, keys.LAYOUT_ERGOPTI_ALT_GR, "layout.ergoptialtgr" },
				{ world.ctx.feature_rows["layout.emulate_top_row"], "layout.emulate_top_row",
					"menu.layout.emulate_top_row" },
			}
			for index, case in ipairs(cases) do
				case[1]()
				helpers.assert_eq({ record.row.checked, record.row.label_key }, { case[2], case[3] }, "case " .. index)
			end
		end)
	end)
end)

--- The number-row collaborators.
--- @param record table
local function number_row_stubs(record)
	local stubs = emulation_stubs(record)
	stubs["layouts.engine.emulation.number_row_live"] = {
		available = function() return record.available, record.reason end,
		stored = function() return { order = "stored order", edges = "stored edges" } end,
		set = function(name, value, done) record.set = { name, value }; record.done = done; return "queued" end,
	}
	return stubs
end

--- Builds the number-row policy rows and returns what the renderer was given.
--- @param record table
--- @param body function Receives the world and the port.
local function number_row(record, body)
	local policy = require("layouts.engine.layout.number_row_policy")
	local real, port = policy.native_rows, nil
	policy.native_rows = function(_, _, given) port = given; return { "rows" } end
	local ok, err = pcall(with_menu, { stubs = number_row_stubs(record) }, function(world)
		build(world)
		helpers.assert_eq(world.providers.number_row_policy(), { "rows" })
		body(world, port)
	end)
	policy.native_rows = real
	assert(ok, err)
end

helpers.describe("layout submenu: number row ordering", function()
	helpers.it("is available when the session or an emulation can apply it", function()
		local cases = {
			{ available = false, number_row = false, expected = false },
			{ available = true, number_row = false, expected = true },
			{ available = false, number_row = true, expected = true },
			{ available = false, number_row = "yes", expected = false },
		}
		for index, case in ipairs(cases) do
			number_row(case, function(_, port)
				helpers.assert_eq(port.available, case.expected, "case " .. index)
				helpers.assert_eq({ port.get_order(), port.get_edges() }, { "stored order", "stored edges" })
			end)
		end
		number_row({ reason = "no_source_layout" }, function(_, port)
			helpers.assert_eq(port.reason_key, "platform_reason.number_row_live_no_layout")
		end)
		number_row({ reason = "session_unsupported" }, function(_, port)
			helpers.assert_eq(port.reason_key, "platform_reason.number_row_live_session")
		end)
	end)

	helpers.it("says a refused application, except the two the grayed row explains", function()
		local cases = {
			{ ok = true, shown = 0 }, { ok = false, code = "other", shown = 1 },
			{ ok = false, code = "session_unsupported", shown = 0 }, { ok = false, code = "no_source_layout", shown = 0 },
		}
		for index, case in ipairs(cases) do
			local record = {}
			number_row(record, function(world, port)
				helpers.assert_eq(port.set_order("o"), "queued")
				helpers.assert_eq(record.set, { "order", "o" })
				helpers.assert_eq(port.set_edges("e"), "queued")
				helpers.assert_eq(record.set, { "edges", "e" })
				record.done(case.ok, case.code)
				helpers.assert_eq({ #world.shown, world.redraws, record.reloads }, { case.shown, 1, nil }, "case " .. index)
				helpers.assert_eq(world.shown[1], case.shown == 1 and { "layouts.linux_rows_not_applied" } or nil)
			end)
		end
	end)

	helpers.it("reloads the emulation that types the row", function()
		local record = { number_row = true }
		number_row(record, function(_, port)
			port.set_order("o")
			record.done(true)
			helpers.assert_eq(record.reloads, 1)
		end)
	end)
end)

--- The game chat collaborators of the prompt.
--- @param written table Records each write.
--- @return table stubs
local function chat_stubs(written)
	return {
		["layouts.engine.emulation.game_chat"] = {
			keys_for = function() return { "stored" }, written.own end,
			format = function(keys) return table.concat(keys, "+") end,
			parse = function(text)
				if text == "bad" then return nil, "bad" end
				return { text }
			end,
		},
		["layouts.engine.registry.emulation_preferences"] = {
			set_game_chat_keys = function(app, codes)
				written[#written + 1] = { app, codes or "default" }
				return written.refused ~= true
			end,
		},
	}
end

--- Opens the prompt and returns what it was asked with.
--- @param world table
--- @param changes table
--- @param ports table|nil
--- @return table call { title, prompt, initial, on_answer }
--- @return boolean opened
local function ask(world, changes, ports)
	local opened = world.menu.edit_chat_keys("game", { default_keys = { "enter", "t" } }, recording(changes), ports)
	return world.asked[#world.asked], opened
end

helpers.describe("layout submenu: a game's chat keys", function()
	helpers.it("prompts with the app, the defaults and only its own keys", function()
		local written = {}
		local texts = { ["menu.layout.game_chat_prompt"] = "for {1}, default {2}",
			["menu.layout.game_chat_app_keys"] = "now {1}" }
		with_menu({ stubs = chat_stubs(written), texts = texts }, function(world)
			local call, opened = ask(world, {})
			helpers.assert_eq(opened, true)
			helpers.assert_eq({ call[1], call[2], call[3] }, { "now stored", "for game, default enter+t", "" })
			written.own = true
			helpers.assert_eq((ask(world, {}))[3], "stored")
		end)
	end)

	helpers.it("writes parsed keys, the default for a blank answer, and refuses a bad token", function()
		local written = {}
		with_menu({ stubs = chat_stubs(written), texts = { ["menu.layout.game_chat_invalid"] = "no {1}" } },
			function(world)
				local changes = {}
				local answer = ask(world, changes)[4]
				helpers.assert_nil(answer(nil))
				helpers.assert_eq(answer("bad"), false)
				helpers.assert_eq(world.shown, { { "no bad" } })
				helpers.assert_eq({ #written, #changes }, { 0, 0 })
				helpers.assert_eq(answer("  "), true)
				helpers.assert_eq(answer("enter"), true)
				helpers.assert_eq(written, { { "game", "default" }, { "game", { "enter" } } })
				written.refused = true
				helpers.assert_eq(answer("t"), false)
				helpers.assert_eq(changes, { { true }, { true }, { false } })
			end)
	end)

	helpers.it("uses the injected ports, and answers false when no prompt opened", function()
		local written = {}
		with_menu({ stubs = chat_stubs(written) }, function(world)
			local asked, failed, writes = nil, {}, {}
			local ports = { ask = function(...) asked = { ... }; return "no" end, show_error = recording(failed),
				write = recording(writes, true) }
			helpers.assert_eq(world.menu.edit_chat_keys("game", { default_keys = {} }, function() end, ports), false)
			asked[4]("bad")
			asked[4]("x")
			helpers.assert_eq({ #failed, #writes, #written, #world.shown }, { 1, 1, 0, 0 })
		end)
	end)
end)

return true
