--- tests/unit/shortcuts/keyboard/test_keyboard_dispatch_custody.lua

--- ==============================================================================
--- MODULE: Keyboard Slots, Which Press Runs And When It Is Withdrawn (Linux)
--- DESCRIPTION:
--- A bound chord is claimed once and runs once on the next tick; whatever
--- changes between the claim and the run (pause, gates, AI, configuration, the
--- queue itself) withdraws it, and a key that cannot be queued is typed.
--- ==============================================================================

local helpers = require("tests.helpers")
local logged = require("tests.support.logger_capture")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Writer = require("core.text.engine.toml_codec.writer")
local Assignment = require("shortcuts.engine.assignment")

local ROWS = '[shortcuts.keyboard]\nprimary_shift_p = "select_line"\nalt_a = "llm_generate"\n'
local CHORD = { key = "P", mods = { ctrl = true, shift = true } }
local KNOWN = { none = true, select_line = true, llm_generate = true }

--- Runs a body over a fresh module bound to ROWS and a recording executor.
--- @param body function Receives (Shortcuts, seen).
local function with_module(body)
	local path = os.tmpname()
	Sandbox.write_bytes(path, ROWS)
	local restore = helpers.keep_loaded({ "shortcuts.engine.keyboard_shortcuts", "settings.engine.paths",
		"gestures.engine.manager", "ai.engine.prediction.engine" })
	local seen = { path = path, fired = {}, queue = {}, accept = true }
	package.loaded["settings.engine.paths"] = { config = function() return path end }
	package.loaded["ai.engine.prediction.engine"] = nil
	seen.catalogue = {
		is_assignable = function(id) return KNOWN[id] == true end,
		execute_action = function(action, binding) seen.fired[#seen.fired + 1] = action .. "@" .. binding end,
	}
	package.loaded["gestures.engine.manager"] = seen.catalogue
	package.loaded["shortcuts.engine.keyboard_shortcuts"] = nil
	local shipped = Assignment.manifest_defaults
	Assignment.manifest_defaults = function() return {} end
	seen.defer = function(fn) seen.queue[#seen.queue + 1] = fn return seen.accept end
	seen.gates = { master = true, paused = false, inhibited = false }
	seen.opts = function(extra)
		local opts = { defer = seen.defer }
		for key, value in pairs(extra or {}) do opts[key] = value end
		return opts
	end
	seen.admission = function()
		return { master = seen.gates.master, paused = seen.gates.paused, inhibited = seen.gates.inhibited }
	end
	local ok, err = pcall(function() body(require("shortcuts.engine.keyboard_shortcuts"), seen) end)
	Assignment.manifest_defaults = shipped
	restore()
	os.remove(path)
	os.remove(path .. ".tmp")
	if not ok then error(err, 0) end
end

--- Claims the chord, expecting it to be taken.
local function claim(Shortcuts, seen, extra)
	local consumed, slot = Shortcuts.consume(CHORD, seen.opts(extra))
	helpers.assert_eq(consumed, true)
	helpers.assert_eq(slot, "primary_shift_p")
	return seen.queue[#seen.queue]
end

local function has(lines, level, text)
	for _, line in ipairs(lines) do
		if line:sub(1, #level + 1) == level .. " " and line:find(text, 1, true) then return true end
	end
	return false
end

helpers.describe("keyboard dispatch: which press is claimed", function()
	helpers.it("keyboard-dispatch: exactly the bound modifiers, once, on the next tick", function()
		with_module(function(Shortcuts, seen)
			local run
			local lines = logged(function()
				run = claim(Shortcuts, seen)
				helpers.assert_eq(seen.fired, {}, "nothing runs inside the key's own callback")
				run()
				run()
			end)
			helpers.assert_eq(seen.fired, { "select_line@keyboard__primary_shift_p" })
			helpers.assert_true(has(lines, "debug", "fired: primary_shift_p → select_line"), table.concat(lines, "\n"))
			for name, detail in pairs({
				["one modifier missing"] = { key = "p", mods = { ctrl = true } },
				["one more"] = { key = "p", mods = { ctrl = true, shift = true, alt = true } },
				["another key"] = { key = "q", mods = CHORD.mods },
				["no key"] = { mods = CHORD.mods },
				["empty key"] = { key = "", mods = CHORD.mods },
				["no modifiers"] = { key = "p" },
			}) do
				local consumed, slot = Shortcuts.consume(detail, seen.opts())
				helpers.assert_eq(consumed, false, name)
				helpers.assert_eq(slot, nil, name)
			end
			helpers.assert_eq(Shortcuts.consume(nil, seen.opts()), false)
		end)
	end)

	helpers.it("keyboard-dispatch: without a way to defer, the key is typed and it is said", function()
		with_module(function(Shortcuts)
			for _, opts in ipairs({ false, {}, { defer = 3 } }) do
				local consumed, slot
				local lines = logged(function() consumed, slot = Shortcuts.consume(CHORD, opts or nil) end)
				helpers.assert_eq(consumed, false)
				helpers.assert_eq(slot, nil)
				helpers.assert_true(has(lines, "error", "no deferral seam"), table.concat(lines, "\n"))
			end
		end)
	end)

	helpers.it("keyboard-dispatch: an owned configuration neither claims nor reads", function()
		with_module(function(Shortcuts, seen)
			Shortcuts.get_assignments()
			Shortcuts.acquire_configuration({})
			local lines = logged(function()
				helpers.assert_eq(Shortcuts.consume(CHORD, {}), false)
				helpers.assert_eq(Shortcuts.consume(CHORD, seen.opts()), false)
				helpers.assert_eq(Shortcuts.dispatch(CHORD), false)
			end)
			helpers.assert_eq(lines, {})
			helpers.assert_eq(#seen.queue, 0)
			helpers.assert_eq(#seen.fired, 0)
		end)
	end)
end)

helpers.describe("keyboard dispatch: the observe path", function()
	helpers.it("keyboard-dispatch: the observe path runs, holds back and reports the slot", function()
		with_module(function(Shortcuts, seen)
			local fired, slot
			local lines = logged(function() fired, slot = Shortcuts.dispatch(CHORD, { only_script = true }) end)
			helpers.assert_eq(fired, false)
			helpers.assert_eq(slot, "primary_shift_p")
			helpers.assert_true(has(lines, "debug", "primary_shift_p → select_line held back"),
				table.concat(lines, "\n"))
			helpers.assert_eq(#seen.fired, 0)
			helpers.assert_eq((Shortcuts.dispatch({ key = "a", mods = { alt = true } })), false,
				"an AI action is unarmed while the AI is off")
			local miss, none = Shortcuts.dispatch({ key = "q", mods = CHORD.mods })
			helpers.assert_eq(miss, false)
			helpers.assert_eq(none, nil)
			helpers.assert_eq((Shortcuts.dispatch(CHORD)), true)
			helpers.assert_eq(seen.fired, { "select_line@keyboard__primary_shift_p" })
		end)
	end)

	helpers.it("keyboard-dispatch: a missing executor is reported with the bound action", function()
		with_module(function(Shortcuts, seen)
			Shortcuts.get_assignments()
			seen.catalogue.execute_action = nil
			local lines = logged(function() Shortcuts.dispatch(CHORD) end)
			helpers.assert_true(has(lines, "error", "'primary_shift_p' is bound to select_line and cannot run"),
				table.concat(lines, "\n"))
		end)
	end)
end)

helpers.describe("keyboard dispatch: what withdraws a claimed chord", function()
	helpers.it("keyboard-dispatch: a pause that begins before delivery, or an unreadable one", function()
		with_module(function(Shortcuts, seen)
			local epoch = 1
			local function reader() return epoch end
			local run = claim(Shortcuts, seen, { pause_epoch = reader, admission = seen.admission })
			run()
			helpers.assert_eq(#seen.fired, 1, "the same pause lifetime delivers")
			run = claim(Shortcuts, seen, { pause_epoch = reader })
			epoch = 2
			run()
			helpers.assert_eq(#seen.fired, 1, "a pause began")
			local opts = seen.opts({ pause_epoch = reader })
			helpers.assert_eq((Shortcuts.consume(CHORD, opts)), true)
			opts.pause_epoch = function() return 2 end
			seen.queue[#seen.queue]()
			helpers.assert_eq(#seen.fired, 1, "another pause owner")
			for name, broken in pairs({ ["not a function"] = 3, failing = function() error("gone") end,
				["not a number"] = function() return "1" end }) do
				local consumed, slot = Shortcuts.consume(CHORD, seen.opts({ pause_epoch = broken }))
				helpers.assert_eq(consumed, false, name)
				helpers.assert_eq(slot, nil, name)
			end
			local fails = false
			local function fading() if fails then error("gone") end return 7 end
			run = claim(Shortcuts, seen, { pause_epoch = fading })
			fails = true
			run()
			helpers.assert_eq(#seen.fired, 1, "a pause reader that stops answering")
		end)
	end)

	helpers.it("keyboard-dispatch: closed or unreadable gates refuse the claim", function()
		with_module(function(Shortcuts, seen)
			local answers = {
				paused = { master = true, paused = true, inhibited = false },
				["master off"] = { master = false, paused = false, inhibited = false },
				inhibited = { master = true, paused = false, inhibited = true },
				["no master"] = { paused = false, inhibited = false },
				["no pause state"] = { master = true, inhibited = false },
				["no inhibition state"] = { master = true, paused = false },
				["not a table"] = false,
			}
			for name, answer in pairs(answers) do
				local consumed = Shortcuts.consume(CHORD, seen.opts({ admission = function() return answer or "no" end }))
				helpers.assert_eq(consumed, false, name)
			end
			helpers.assert_eq(Shortcuts.consume(CHORD, seen.opts({ admission = 3 })), false)
			helpers.assert_eq(Shortcuts.consume(CHORD, seen.opts({ admission = function() error("gone") end })), false)
			helpers.assert_eq(#seen.queue, 0)
		end)
	end)

	helpers.it("keyboard-dispatch: gates, reader, AI or configuration changing before the run", function()
		local changes = {
			paused = function(_, seen) seen.gates.paused = true end,
			master = function(_, seen) seen.gates.master = false end,
			inhibited = function(_, seen) seen.gates.inhibited = true end,
			reader = function(_, seen, opts) opts.admission = function() return seen.admission() end end,
			edit = function(Shortcuts) Shortcuts.set_action("primary_b", "select_line") end,
			owner = function(Shortcuts)
				local owner = {}
				Shortcuts.acquire_configuration(owner)
				Shortcuts.release_configuration(owner)
			end,
			["held owner"] = function(Shortcuts) Shortcuts.acquire_configuration({}) end,
			reset = function(Shortcuts) Shortcuts._reset() end,
		}
		for name, change in pairs(changes) do
			with_module(function(Shortcuts, seen)
				local opts = seen.opts({ admission = seen.admission })
				helpers.assert_eq((Shortcuts.consume(CHORD, opts)), true)
				change(Shortcuts, seen, opts)
				seen.queue[1]()
				helpers.assert_eq(seen.fired, {}, name)
			end)
		end
	end)
end)

helpers.describe("keyboard dispatch: what a callback or the queue changes", function()
	helpers.it("keyboard-dispatch: an AI action switched off before the run", function()
		with_module(function(Shortcuts, seen)
			local enabled = true
			package.loaded["ai.engine.prediction.engine"] = { is_enabled = function() return enabled end }
			local chord = { key = "a", mods = { alt = true } }
			helpers.assert_eq((Shortcuts.consume(chord, seen.opts())), true)
			seen.queue[1]()
			helpers.assert_eq(seen.fired, { "llm_generate@keyboard__alt_a" })
			helpers.assert_eq((Shortcuts.consume(chord, seen.opts())), true)
			enabled = false
			seen.queue[2]()
			helpers.assert_eq(#seen.fired, 1)
		end)
	end)

	helpers.it("keyboard-dispatch: an owner taken by a gate's own callback claims nothing", function()
		with_module(function(Shortcuts, seen)
			local function retiring()
				local owner = {}
				Shortcuts.acquire_configuration(owner)
				Shortcuts.release_configuration(owner)
				return seen.admission()
			end
			helpers.assert_eq(Shortcuts.consume(CHORD, seen.opts({ admission = retiring })), false)
			local calls = 0
			local epoch = function()
				calls = calls + 1
				local owner = {}
				Shortcuts.acquire_configuration(owner)
				Shortcuts.release_configuration(owner)
				return 1
			end
			helpers.assert_eq(Shortcuts.consume(CHORD, seen.opts({ pause_epoch = epoch })), false)
			helpers.assert_eq(#seen.queue, 0)
		end)
	end)
end)

helpers.describe("keyboard dispatch: the queue", function()
	helpers.it("keyboard-dispatch: a queue that refuses, fails or runs early keeps the key typed", function()
		local queues = {
			refused = function(seen) return function(fn) seen.queue[#seen.queue + 1] = fn return false end end,
			["no answer"] = function(seen) return function(fn) seen.queue[#seen.queue + 1] = fn end end,
			failing = function(seen)
				return function(fn) seen.queue[#seen.queue + 1] = fn error("full") end
			end,
			early = function() return function(fn) fn() return true end end,
		}
		for name, queue in pairs(queues) do
			with_module(function(Shortcuts, seen)
				local consumed, slot
				local lines = logged(function()
					consumed, slot = Shortcuts.consume(CHORD, { defer = queue(seen) })
				end)
				helpers.assert_eq(consumed, false, name)
				helpers.assert_eq(slot, nil, name)
				helpers.assert_true(has(lines, "error", "primary_shift_p could not be queued"), name)
				for _, fn in ipairs(seen.queue) do fn() end
				helpers.assert_eq(seen.fired, {}, name .. ": an unacknowledged callback has no rights")
			end)
		end
	end)

	helpers.it("keyboard-dispatch: a gate closed by the queueing itself takes the key back", function()
		with_module(function(Shortcuts, seen)
			local consumed = Shortcuts.consume(CHORD, {
				admission = seen.admission,
				defer = function(fn) seen.queue[#seen.queue + 1] = fn seen.gates.paused = true return true end,
			})
			helpers.assert_eq(consumed, false)
			seen.gates.paused = false
			seen.queue[1]()
			helpers.assert_eq(seen.fired, {})
		end)
	end)
end)

helpers.describe("keyboard dispatch: script control only", function()
	helpers.it("keyboard-dispatch: a chord held back by a pause is never claimed", function()
		with_module(function(Shortcuts, seen)
			local consumed, slot = Shortcuts.consume(CHORD, seen.opts({ only_script = true }))
			helpers.assert_eq(consumed, false)
			helpers.assert_eq(slot, nil)
			helpers.assert_eq(#seen.queue, 0)
		end)
	end)
end)
