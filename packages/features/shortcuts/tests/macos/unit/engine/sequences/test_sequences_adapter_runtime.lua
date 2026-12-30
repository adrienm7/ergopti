--- tests/unit/shortcuts/engine/sequences/test_sequences_adapter_runtime.lua

--- ==============================================================================
--- MODULE: The sequence adapter while it runs (macOS)
--- DESCRIPTION:
--- Its lifecycle, what it swallows while paused or suspended, the which-key and
--- unknown-key texts, and when the Karabiner rules are built again.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.sequences.sequences_adapter_world")

local SEQUENCE = '[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n'

local function logged(w, level, fragment)
	for _, entry in ipairs(w.logs) do
		if entry[1] == level and entry[2]:find(fragment, 1, true) then return true end
	end
	return false
end

helpers.describe("sequence adapter: lifecycle", function()
	helpers.it("(sequences-life) refuses a second start and a start missing a port", function()
		World.run(SEQUENCE, function(w)
			local ok, reason = pcall(w.sequences.start, w.deps)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(reason):find("start() called twice", 1, true) ~= nil, tostring(reason))
			w.sequences.stop()
			for _, name in ipairs({ "execute", "press", "notify", "app", "active", "action_label" }) do
				local broken = {}
				for key, value in pairs(w.deps) do broken[key] = value end
				broken[name] = nil
				local started, why = pcall(w.sequences.start, broken)
				helpers.assert_eq(started, false, name)
				helpers.assert_true(tostring(why):find("missing dependency " .. name, 1, true) ~= nil, tostring(why))
			end
		end)
	end)

	helpers.it("(sequences-life) does nothing on a reload that nothing started", function()
		World.run(SEQUENCE, function(w)
			w.sequences.reload()
			helpers.assert_eq(w.sequences._session(), nil)
			helpers.assert_eq(w.decides(40, { cmd = true }), false)
		end, function(w) w.unstarted = true end)
	end)

	helpers.it("(sequences-life) lets keys through while the editor records, then reads them again", function()
		World.run(SEQUENCE, function(w)
			helpers.assert_eq(w.down(40, { cmd = true }), true)
			w.sequences.suspend(true)
			helpers.assert_eq(w.sequences._session(), nil)
			helpers.assert_eq(w.down(40, { cmd = true }), false)
			w.sequences.suspend(false)
			helpers.assert_eq(w.down(1), false, "the waiting sequence was dropped")
			helpers.assert_eq(w.down(40, { cmd = true }), true)
		end)
	end)

	helpers.it("(sequences-life) lists what is configured, running or not", function()
		World.run(SEQUENCE, function(w)
			local function selects(rows)
				for _, row in ipairs(rows) do
					if row.id == "seq-primary_k-s" then return { row.action, row.enabled } end
				end
			end
			helpers.assert_eq(selects(w.sequences.list()), { "select_line", true })
			w.active = false
			helpers.assert_eq(selects(w.sequences.list()), { "select_line", false })
			w.sequences.stop()
			helpers.assert_eq(selects(w.sequences.list()), { "select_line", false })
		end)
	end)
end)

helpers.describe("sequence adapter: what a key press does", function()
	helpers.it("(sequences-keys) lets a first chord through and cancels while the script is paused", function()
		World.run(SEQUENCE, function(w)
			helpers.assert_eq(w.decides(40, { cmd = true }), true)
			w.active = false
			helpers.assert_eq(w.decides(40, { cmd = true }), false)
			helpers.assert_eq(w.down(40, { cmd = true }), false)
			w.active = true
			helpers.assert_eq(w.down(40, { cmd = true }), true)
			w.active = false
			helpers.assert_eq(w.down(1), false)
			w.active = true
			helpers.assert_eq(w.down(1), false, "the pause dropped the waiting sequence")
		end)
	end)

	helpers.it("(sequences-keys) replays a swallowed press when another key interrupts it", function()
		World.run('[shortcuts.sequences]\n"double-primary_c" = { action = "select_line", swallow = true }\n', function(w)
			helpers.assert_eq(w.down(8, { cmd = true }), true)
			helpers.assert_eq(w.down(999), false)
			w.advance(1001)
			helpers.assert_eq(w.pressed, {})
			w.advance(3000)
			helpers.assert_eq(w.pressed, { "cmd+c" })
		end)
	end)

	helpers.it("(sequences-keys) forgets a lone tap when a key or a click came under it", function()
		for _, between in ipairs({ function(w) w.down(999, { shift = true }) end,
			function(w) w.sequences.on_pointer() end }) do
			World.run('[shortcuts.sequences]\n"double-shift" = "select_line"\n', function(w)
				for _, at in ipairs({ 1000, 1150 }) do
					w.flags(56, { shift = true }, at)
					between(w)
					w.flags(56, {}, at + 40)
				end
				w.advance(3000)
				helpers.assert_eq(w.executed, {})
			end)
		end
	end)
end)

helpers.describe("sequence adapter: texts", function()
	helpers.it("(sequences-text) hides only the list it showed", function()
		World.run(SEQUENCE, function(w)
			w.down(40, { cmd = true })
			w.advance(1600)
			helpers.assert_eq(#w.shown, 1)
			helpers.assert_true(w.shown[1]:find("shortcut_sequences.waiting\n", 1, true) == 1, w.shown[1])
			w.down(1)
			helpers.assert_eq(w.hidden, 1)
			w.tooltip_accepts = false
			w.down(40, { cmd = true })
			w.advance(2300)
			w.down(1)
			helpers.assert_eq(w.hidden, 1, "a refused tooltip has no cleanup")
		end)
	end)

	helpers.it("(sequences-text) tells an unknown continuation", function()
		World.run('[shortcuts.sequence_settings]\nunknown_continuation = "report"\n' .. SEQUENCE, function(w)
			w.down(40, { cmd = true })
			helpers.assert_eq(w.down(8), true)
			helpers.assert_eq(w.notices, { { "menu.shortcuts.sequences", "shortcut_sequences.unknown" } })
		end)
	end)

	helpers.it("(sequences-text) logs a step it has no keystroke to replay", function()
		World.run('[shortcuts.sequences]\n"double-shift" = { action = "select_line", swallow = true }\n', function(w)
			w.sequences._session().deps.replay("shift")
			helpers.assert_true(logged(w, "error", "Cannot replay shift: no keystroke for it."))
			helpers.assert_eq(w.pressed, {})
		end)
	end)
end)

helpers.describe("sequence adapter: the Karabiner rules", function()
	local PAIRS = '[shortcuts.sequences]\nrelease-left_shift-right_shift = "select_line"\n'

	helpers.it("(sequences-rules) rebuilds only when the pairs differ from the built ones", function()
		World.run("", function(w)
			helpers.assert_eq(w.sequences.pairs_for_rules(), { { "left_ctrl", "left_shift" } })
			w.advance(1050)
			local file = assert(io.open(w.path, "wb"))
			file:write(PAIRS)
			file:close()
			w.sequences.reload()
			w.advance(1100)
			helpers.assert_eq(w.regenerated, 1, "one pair more is another text")
			helpers.assert_eq(#w.sequences.pairs_for_rules(), 2)
			w.sequences.reload()
			w.advance(1200)
			helpers.assert_eq(w.regenerated, 1)
		end)
	end)

	helpers.it("(sequences-rules) leaves them when the keyboard module is off or absent", function()
		for _, setup in ipairs({ function(w) w.enabled = false end, function(w) w.keyboard = false end }) do
			World.run("", function(w)
				w.sequences.pairs_for_rules()
				w.sequences.set_feature(false)
				w.advance(1100)
				helpers.assert_eq(w.regenerated, 0)
			end, setup)
		end
	end)

	helpers.it("(sequences-rules) takes only a boolean switch", function()
		World.run("", function(w)
			for _, value in ipairs({ "off", 0 }) do
				local ok, reason = pcall(w.sequences.set_feature, value)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(reason):find("the switch is a boolean", 1, true) ~= nil, tostring(reason))
			end
		end)
	end)
end)
