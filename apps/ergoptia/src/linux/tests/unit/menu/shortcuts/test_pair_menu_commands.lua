--- tests/unit/menu/shortcuts/test_pair_menu_commands.lua

--- ==============================================================================
--- MODULE: The Commands of the « Key combinations » Submenu (Linux)
--- DESCRIPTION:
--- The switch, recommended, clear, symmetry, copy and delay rows each write
--- what they say from a source proved current, and write nothing otherwise.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.menu.shortcuts.key_combinations_menu_fixture")
local PAIR, TEXT = Fixture.PAIR, Fixture.TEXT
local FAILURE = { "dialog.bulk_toggle.save_failed", "common.error_title" }
local SWITCH, SYMMETRIC = "menu.shortcuts.key_combinations_enable", "menu.tapholds.symmetric"
local SYMMETRIC_TEXT = "[mod_combos]\nsymmetric = true\n" .. TEXT

--- The rows that write at once, and the call each one makes.
local COMMANDS = {
	{ SWITCH, "set_enabled", false },
	{ "common.restore_recommended", "apply", "recommended" },
	{ "common.clear_to_system", "apply", "clear" },
	{ SYMMETRIC, "set_chord_settings", { simultaneous_threshold_ms = 100, combo_symmetric = true } },
	{ "menu.tapholds.copy_tap_to_combo", "copy_taps_to_chords" },
}

--- Clicks a row of the submenu by its label.
local function click(world, label) return Fixture.click(Fixture.row(world.rows, label)) end

--- Clears « Caps + Tab ».
local function clear_pair(world) return Fixture.click(Fixture.children(Fixture.pair(world, "Caps", "Tab"))[1]) end

helpers.describe("the commands of the submenu", function()
	for _, command in ipairs(COMMANDS) do
		helpers.it("runs « " .. command[1] .. " » once and redraws", function()
			Fixture.with(nil, function(world)
				helpers.assert_eq(click(world, command[1]), true)
				helpers.assert_eq(#world.writes, 1)
				local write = world.writes[1]
				local source = write[#write]
				helpers.assert_eq(write[1], command[2])
				if command[3] ~= nil then helpers.assert_eq(write[2], command[3]) end
				helpers.assert_eq({ source.path, source.content, source.guard() }, { "/controlled/config.toml", TEXT, true })
				helpers.assert_eq({ world.redrawn, #world.errors }, { 1, 0 })
			end)
		end)
		helpers.it("reports « " .. command[1] .. " » refused by the writer", function()
			Fixture.with(nil, function(world)
				world.accepts = false
				helpers.assert_eq(click(world, command[1]), false)
				helpers.assert_eq({ #world.writes, world.redrawn, world.errors, world.notices }, { 1, 0, { FAILURE }, {} })
			end)
		end)
	end
	helpers.it("announces the switch, on and off, and nothing else", function()
		Fixture.with(nil, function(world)
			click(world, SWITCH)
			helpers.assert_eq(world.notices, { { "menu.shortcuts.key_combinations", false } })
			click(world, "common.clear_to_system")
			helpers.assert_eq(#world.notices, 1)
		end)
		Fixture.with({ text = "[category_enabled]\nkey_combinations = false\n" .. TEXT }, function(world)
			click(world, SWITCH)
			helpers.assert_eq(world.writes[1][2], true)
			helpers.assert_eq(world.notices, { { "menu.shortcuts.key_combinations", true } })
		end)
	end)
	helpers.it("switches a set symmetry off and keeps the delay", function()
		Fixture.with({ text = "[mod_combos]\nsimultaneous_threshold_ms = 250\nsymmetric = true\n" .. TEXT }, function(world)
			helpers.assert_eq(click(world, SYMMETRIC), true)
			helpers.assert_eq(world.writes[1][2], { simultaneous_threshold_ms = 250, combo_symmetric = false })
		end)
	end)
	helpers.it("clears the three slots of one pair, and its shared chord", function()
		local slots = { { section = "shortcuts.key_combination_taps", key = PAIR, delete = true },
			{ section = "shortcuts.key_combination_holds", key = PAIR, delete = true } }
		local chord = { section = "mod_combos.config." .. PAIR, key = "combo", delete = true }
		Fixture.with(nil, function(world)
			helpers.assert_eq(clear_pair(world), true)
			helpers.assert_eq(world.writes, { { "edit", { slots[1], slots[2], chord } } })
			helpers.assert_eq(world.edited_source.guard(), true)
		end)
		Fixture.with({ undeclared = true }, function(world)
			helpers.assert_eq(clear_pair(world), true)
			helpers.assert_eq(world.writes, { { "edit", slots } }, "no chord to clear on a build without chords")
		end)
		Fixture.with({ text = SYMMETRIC_TEXT }, function(world)
			Fixture.click(Fixture.children(Fixture.pair(world, "Tab", "Caps"))[1])
			helpers.assert_eq(world.writes[1][2][3], chord, "the chord both orders share")
			helpers.assert_eq(world.writes[1][2][1].key, "tab_then_caps_lock")
		end)
	end)
end)

helpers.describe("a source that is not proved current", function()
	--- Every click that needs the source, whatever it then does.
	local function each_click(world, label)
		local slots = Fixture.children(Fixture.pair(world, "Caps", "Tab"))
		local clicks = { function() return clear_pair(world) end, function() return Fixture.click(slots[3]) end,
			function() return Fixture.click(slots[4]) end, function() return Fixture.click(slots[5]) end,
			function() return click(world, "Delay = ") end }
		for _, command in ipairs(COMMANDS) do clicks[#clicks + 1] = function() return click(world, command[1]) end end
		for index, run in ipairs(clicks) do
			world.errors = {}
			helpers.assert_eq(run(), false, label .. ", click " .. index)
			helpers.assert_eq(world.errors, { FAILURE }, label .. ", click " .. index)
		end
		helpers.assert_eq({ world.writes, world.picker, world.prompt, world.redrawn, world.notices }, { {}, nil, nil, 0, {} }, label)
	end
	--- Makes the settings owner answer another receipt.
	local function receipt(change)
		return function(world)
			local original = world.state.module.capture_edit_source
			world.state.module.capture_edit_source = function() return change(original()) end
		end
	end
	local failures = {
		{ "a restore still pending", function(world) world.settled = function() return "pending" end end },
		{ "a failing restore", function(world) world.settled = function() error("lost", 0) end end },
		{ "a file changed since it was loaded", function(world) world.state.bytes = "" end },
		{ "a failing settings owner", function(world) world.state.module.capture_edit_source = function() error("lost", 0) end end },
		{ "a receipt that is no table", receipt(function() return "receipt" end) },
		{ "a receipt that ended", receipt(function(source) source.guard = function() return false end; return source end) },
		{ "a receipt that answers a vague yes", receipt(function(source) source.guard = function() return "yes" end; return source end) },
		{ "a receipt that fails", receipt(function(source) source.guard = function() error("lost", 0) end; return source end) },
		{ "a stale parameter table", function(world) world.parameters_current = false end },
		{ "a vague answer about the parameters", function(world) world.parameters_current = "yes" end },
		{ "no check of the parameters", function(world) world.no_parameter_guard = true end },
		{ "a failing check of the parameters", function(world)
			world.ctx.gestures.capture_parameter_source_guard = function() error("lost", 0) end
		end },
	}
	for _, failure in ipairs(failures) do
		helpers.it("opens and writes nothing with " .. failure[1], function()
			Fixture.with(nil, function(world)
				failure[2](world)
				each_click(world, failure[1])
			end)
		end)
	end
	helpers.it("opens and writes nothing when the file cannot be decoded", function()
		for _, answer in ipairs({ function() error("lost", 0) end, function() return "no table" end }) do
			Fixture.with(nil, function(world)
				local Codec = require("core.text.engine.toml_codec")
				local decode = Codec.decode
				Codec.decode = answer
				local ok, reason = pcall(each_click, world, "undecodable")
				Codec.decode = decode
				if not ok then error(reason, 0) end
			end)
		end
	end)
	helpers.it("checks the parameters against the very document that is edited", function()
		Fixture.with(nil, function(world)
			helpers.assert_eq(world.document.shortcuts.key_combination_taps, { [PAIR] = "copy" })
			helpers.assert_eq(world.parameters_admitted, true)
			world.state.owner = nil
			receipt(function() return { status = "absent", content = "[[[", guard = function() return true end } end)(world)
			helpers.assert_eq(click(world, "common.clear_to_system"), true)
			helpers.assert_eq(world.document, {}, "an absent file is an empty document")
		end)
	end)
end)

helpers.describe("the delay of the chords", function()
	helpers.it("asks with the current and the default delay, and writes the answer", function()
		for _, case in ipairs({ { "200", 200 }, { "", 100 }, { " 90 ", 90 } }) do
			Fixture.with({ text = "[mod_combos]\nsimultaneous_threshold_ms = 250\nsymmetric = true\n" .. TEXT }, function(world)
				helpers.assert_eq(Fixture.row(world.rows, "Delay = ").title, "Delay = 250 ms")
				helpers.assert_eq(click(world, "Delay = "), true)
				helpers.assert_eq({ world.prompt.current, world.prompt.default, #world.writes }, { 250, 100, 0 })
				helpers.assert_eq(world.prompt.confirm(case[1]), true)
				helpers.assert_eq({ world.writes[1][1], world.writes[1][2] },
					{ "set_chord_settings", { simultaneous_threshold_ms = case[2], combo_symmetric = true } })
				helpers.assert_eq(world.writes[1][3].content, world.state.bytes)
				helpers.assert_eq({ world.redrawn, #world.errors }, { 1, 0 })
			end)
		end
	end)
	helpers.it("names the accepted range on a wrong answer", function()
		Fixture.with(nil, function(world)
			click(world, "Delay = ")
			for _, wrong in ipairs({ "0", "fast" }) do
				world.errors = {}
				helpers.assert_eq(world.prompt.confirm(wrong), false)
				helpers.assert_eq(world.errors, { { "dialog.value_check.range_integer_unit", "dialog.value_check.title" } })
			end
			helpers.assert_eq({ world.writes, world.redrawn }, { {}, 0 })
		end)
	end)
	helpers.it("changes nothing on a cancel, a file changed meanwhile or a refused write", function()
		Fixture.with(nil, function(world)
			click(world, "Delay = ")
			helpers.assert_eq(world.prompt.confirm(nil), false)
			helpers.assert_eq({ #world.writes, #world.errors }, { 0, 0 }, "a cancel is no failure")
			world.accepts = false
			helpers.assert_eq(world.prompt.confirm("200"), false)
			helpers.assert_eq({ #world.writes, world.errors }, { 1, { FAILURE } })
			world.state.bytes = ""
			helpers.assert_eq(world.prompt.confirm("200"), false)
			helpers.assert_eq({ #world.writes, #world.errors, world.redrawn }, { 1, 2, 0 })
		end)
	end)
	helpers.it("says whether the question was shown", function()
		Fixture.with(nil, function(world)
			world.ui.prompt_delay = function() return "busy" end
			helpers.assert_eq(click(world, "Delay = "), false)
			helpers.assert_eq(world.errors, {})
			world.ui.prompt_delay = nil
			helpers.assert_eq(click(world, "Delay = "), false)
			helpers.assert_eq(world.errors, { FAILURE })
		end)
	end)
end)
