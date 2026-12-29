--- tests/unit/shortcuts/engine/sequences/test_sequences_adapter_steps.lua

--- ==============================================================================
--- MODULE: Sequence steps and keystrokes (macOS)
--- DESCRIPTION:
--- Which step a key press is under every modifier and named key, the keystroke
--- that replays a step, the modifiers a lone tap can come from, and how the
--- configuration file is read.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.sequences.sequences_adapter_world")

helpers.describe("sequence steps: what a key press is", function()
	helpers.it("(sequences-step) names every special key and keeps its key id", function()
		World.run("", function(w)
			local step = w.sequences.step_of
			for name, id in pairs({ [" "] = "space", space = "space", ["return"] = "enter", ["."] = "period",
				[","] = "comma", ["'"] = "quote", capslock = "capslock", C = "c", ["7"] = "7" }) do
				helpers.assert_eq({ step(0, {}, name) }, { id, id }, name)
				helpers.assert_eq({ step(0, { cmd = true }, name) }, { "primary_" .. id, id }, name)
			end
			for _, name in ipairs({ "", "tab", "f1" }) do helpers.assert_eq(step(0, {}, name), nil, name) end
			helpers.assert_eq(step(0, {}, nil), nil)
			helpers.assert_eq(step(0, {}, 3), nil)
			helpers.assert_eq({ step(53, { cmd = true }, nil) }, { "escape", "escape" })
		end)
	end)

	helpers.it("(sequences-step) orders the neutral roles of held modifiers", function()
		World.run("", function(w)
			local step = w.sequences.step_of
			helpers.assert_eq(step(8, { cmd = true, ctrl = true, alt = true, shift = true }, "c"),
				"primary_secondary_alt_shift_c")
			helpers.assert_eq(step(8, { ctrl = true }, "c"), "secondary_c")
			helpers.assert_eq(step(8, { alt = true }, "c"), "alt_c")
			helpers.assert_eq(step(8, { shift = true }, "c"), "shift_c")
		end)
	end)

	helpers.it("(sequences-step) replays a step with the keystroke of each role and key", function()
		World.run("", function(w)
			local replay = w.sequences.replay_of
			helpers.assert_eq(replay("primary_secondary_alt_shift_c"),
				{ modifiers = { "cmd", "ctrl", "alt", "shift" }, key = "c" })
			for id, key in pairs({ space = "space", enter = "return", period = ".", comma = ",", quote = "'",
				capslock = "capslock", c = "c" }) do
				helpers.assert_eq(replay("primary_" .. id), { modifiers = { "cmd" }, key = key }, id)
			end
			helpers.assert_eq(replay("c"), nil, "a bare key is no chord to replay")
		end)
	end)

	helpers.it("(sequences-step) lists the modifiers a lone tap can come from", function()
		World.run("", function(w)
			helpers.assert_eq(w.sequences.modifiers(), {
				{ role = "primary", key = "right_command" },
				{ role = "primary", key = "left_command" },
				{ role = "shift", key = "left_shift" },
				{ role = "alt", key = "left_option" },
				{ role = "secondary", key = "left_control" },
				{ role = "shift", key = "right_shift" },
				{ role = "secondary" },
			})
		end)
	end)
end)

helpers.describe("sequence adapter: reading the configuration", function()
	helpers.it("(sequences-config) gives nothing for an absent file, and its exact source", function()
		World.run("", function(w)
			os.remove(w.path)
			local decoded, source = w.sequences.read_config()
			helpers.assert_eq({ decoded, source }, { {}, { status = "absent" } })
		end)
		World.run('[tap_holds]\nlone_modifier_tap_max_ms = 100\n', function(w)
			local decoded, source = w.sequences.read_config()
			helpers.assert_eq(decoded.tap_holds.lone_modifier_tap_max_ms, 100)
			helpers.assert_eq(source, { status = "ok", content = '[tap_holds]\nlone_modifier_tap_max_ms = 100\n' })
		end)
	end)

	helpers.it("(sequences-config) refuses an unreadable or malformed file by name", function()
		for _, case in ipairs({
			{ "shortcut sequences: cannot read configuration", function(w) w.path = "/dev/null/config.toml" end },
			{ "shortcut sequences: malformed configuration", function(w)
				local file = assert(io.open(w.path, "wb"))
				file:write("[broken\n")
				file:close()
			end },
		}) do
			World.run("", function(w)
				local readable = w.path
				case[2](w)
				local ok, reason = pcall(w.sequences.read_config)
				w.path = readable
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(reason):find(case[1], 1, true) ~= nil, tostring(reason))
			end)
		end
	end)
end)
