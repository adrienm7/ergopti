--- tests/unit/shortcuts/engine/sequences/test_sequences_adapter_edges.lua

--- ==============================================================================
--- MODULE: Edges of the sequence adapter (macOS)
--- DESCRIPTION:
--- Exact messages and timings, keys that have no step, a candidate key under a
--- held modifier, and the Karabiner rebuild through either keyboard module name.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.sequences.sequences_adapter_world")

local SEQUENCE = '[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n'

helpers.describe("sequence adapter: what it writes", function()
	helpers.it("(sequences-edge) logs its lifecycle under its own name", function()
		World.run(SEQUENCE, function(w)
			local seen = 0
			for _, entry in ipairs(w.logs) do
				if entry[2]:find("hortcut sequences", 1, true) then
					seen = seen + 1
					helpers.assert_eq(entry[3], "shortcuts.engine.sequences", entry[2])
				end
			end
			helpers.assert_true(seen >= 2)
		end)
	end)

	helpers.it("(sequences-edge) reports a bad file with its own message alone", function()
		World.run("", function(w)
			local file = assert(io.open(w.path, "wb"))
			file:write("[broken\n")
			file:close()
			local ok, reason = pcall(w.sequences.read_config)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(reason):find("shortcut sequences: ", 1, true) == 1, tostring(reason))
			local readable = w.path
			w.path = "/dev/null/config.toml"
			ok, reason = pcall(w.sequences.read_config)
			w.path = readable
			helpers.assert_true(tostring(reason):find("shortcut sequences: ", 1, true) == 1, tostring(reason))
		end)
	end)

	helpers.it("(sequences-edge) shows the list as a tooltip that stays until hidden", function()
		World.run(SEQUENCE, function(w)
			w.down(40, { cmd = true })
			w.advance(1600)
			helpers.assert_eq(w.show_options, { false, true })
		end)
	end)

	helpers.it("(sequences-edge) arms its waits in whole milliseconds", function()
		World.run(SEQUENCE, function(w)
			w.down(40, { cmd = true })
			helpers.assert_true(#w.queue >= 1)
			for _, item in ipairs(w.queue) do
				local delay = item.at - w.now
				helpers.assert_true(math.abs(delay - math.floor(delay + 0.5)) < 1e-6, tostring(delay))
			end
		end)
	end)
end)

helpers.describe("sequence adapter: unusual keys", function()
	helpers.it("(sequences-edge) gives no step to an unnamed key under a modifier", function()
		World.run("", function(w)
			helpers.assert_eq(w.sequences.step_of(48, { cmd = true }, "tab"), nil)
		end)
	end)

	helpers.it("(sequences-edge) keeps a sequence waiting through a chord that has no step", function()
		World.run(SEQUENCE, function(w)
			helpers.assert_eq(w.down(40, { cmd = true }), true)
			helpers.assert_eq(w.down(27, { cmd = true }), false)
			helpers.assert_eq(w.down(1), true)
			w.advance(1001)
			helpers.assert_eq(w.executed, { "select_line@sequence__seq-primary_k-s" })
		end)
	end)

	helpers.it("(sequences-edge) ignores a flags edge of a key that is no modifier", function()
		World.run(SEQUENCE, function(w)
			w.flags(63, {})
			w.flags(57, { capslock = true })
			helpers.assert_eq(w.executed, {})
		end)
	end)

	helpers.it("(sequences-edge) spoils two held modifiers with a chord that starts something", function()
		World.run('[shortcuts.sequences]\n"double-primary_c" = "copy"\nrelease-left_ctrl-left_shift = "select_line"\n',
			function(w)
				w.release_pair(59, 56, 1000, function() w.down(8, { cmd = true }) end)
				w.advance(3000)
				helpers.assert_eq(w.executed, {})
			end)
	end)

	helpers.it("(sequences-edge) asks no tap-hold about a modifier that has none", function()
		World.run('[shortcuts.sequences]\n"double-secondary" = "select_line"\n', function(w)
			w.tap(62, "ctrl", 1000)
			w.tap(62, "ctrl", 1150)
			w.advance(3000)
			helpers.assert_eq(w.executed, { "select_line@sequence__double-secondary" })
		end, function(w) w.keyboard.claims_tap = function(id) return id == nil end end)
	end)

	helpers.it("(sequences-edge) respects a one millisecond lone-tap window", function()
		World.run('[tap_holds]\nlone_modifier_tap_max_ms = 1\n[shortcuts.sequences]\n"double-shift" = "select_line"\n',
			function(w)
				w.tap(56, "shift", 1000)
				w.tap(56, "shift", 1150)
				w.advance(3000)
				helpers.assert_eq(w.executed, {})
			end)
	end)
end)

helpers.describe("sequence adapter: rebuilding the rules", function()
	helpers.it("(sequences-edge) rebuilds through the module loaded under its init name", function()
		World.run("", function(w)
			local rebuilt = 0
			package.loaded["keyboard.engine.init"] = { get_enabled = function() return true end,
				regenerate = function() rebuilt = rebuilt + 1 end }
			w.sequences.pairs_for_rules()
			w.advance(1050)
			w.sequences.set_feature(false)
			w.advance(1100)
			helpers.assert_eq({ rebuilt, w.regenerated }, { 1, 0 })
		end)
	end)

	helpers.it("(sequences-edge) does nothing when the switch does not move", function()
		World.run("", function(w)
			w.sequences.pairs_for_rules()
			w.enabled = false
			w.sequences.set_feature(false)
			w.advance(1100)
			w.enabled = true
			w.sequences.set_feature(false)
			w.advance(1200)
			helpers.assert_eq(w.regenerated, 0)
		end)
	end)
end)
