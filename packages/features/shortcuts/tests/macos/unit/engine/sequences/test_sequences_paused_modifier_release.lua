--- tests/unit/shortcuts/engine/sequences/test_sequences_paused_modifier_release.lua

--- ==============================================================================
--- MODULE: A modifier let go during a pause (macOS sequences)
--- DESCRIPTION:
--- The flagsChanged tap keeps reporting edges while the script is paused. A
--- modifier released then must be forgotten as held, or the first lone tap after
--- the pause is ignored and a double tap fails once. Nothing fires while paused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.lua.shortcuts.sequences_world")

local LEFT_SHIFT = 56

--- Starts the adapter over a double Shift, runs the body, then puts all back.
local function with_adapter(body)
	local replace, put_back = World.replacements()
	local path = World.config_file('[shortcuts.sequences]\n"double-shift" = "select_line"\n')
	local seen = { executed = {}, queue = {}, now = 1000, active = true }
	local absolute_time = hs.timer.absoluteTime
	local Sequences
	local ok, reason = pcall(function()
		replace("settings.engine.paths", { get = function() return path end })
		replace("core.ui.ui.tooltip", { show = function() return false end })
		replace("shortcuts.engine.keyboard_shortcuts", { get_assignments = function() return {} end })
		replace("keyboard.engine", { claims_tap = function() return false end, get_enabled = function() return true end })
		replace("keyboard.engine.capsword_reports", { action = function() end, chord = function() end })
		replace("core.timing.engine.deferred_work", { after = function(delay, fn)
			seen.queue[#seen.queue + 1] = { at = seen.now + delay * 1000, fn = fn }
			return true
		end })
		hs.timer.absoluteTime = function() return seen.now * 1000000 end
		package.loaded["shortcuts.engine.sequences"] = nil
		Sequences = require("shortcuts.engine.sequences")
		Sequences.start({
			execute = function(action) seen.executed[#seen.executed + 1] = action end,
			press = function() end, notify = function() end, app = function() end,
			active = function() return seen.active end,
			action_label = function(action) return action end,
		})
		body(Sequences, seen)
	end)
	if Sequences then Sequences.stop() end
	package.loaded["shortcuts.engine.sequences"] = nil
	hs.timer.absoluteTime = absolute_time
	put_back()
	os.remove(path)
	if not ok then error(reason, 0) end
end

--- One lone tap of left Shift starting at a time.
local function tap(Sequences, seen, at)
	World.advance(seen, at)
	Sequences.on_flags_changed(LEFT_SHIFT, { shift = true })
	World.advance(seen, at + 50)
	Sequences.on_flags_changed(LEFT_SHIFT, {})
end

helpers.describe("shortcut sequences: macOS adapter: a modifier let go during a pause", function()
	helpers.it("(sequences-paused-release) a Shift held into the pause leaves the next double tap whole", function()
		with_adapter(function(Sequences, seen)
			Sequences.on_flags_changed(LEFT_SHIFT, { shift = true })
			seen.active = false
			World.advance(seen, 1100)
			Sequences.on_flags_changed(LEFT_SHIFT, {})
			seen.active = true
			tap(Sequences, seen, 3000)
			tap(Sequences, seen, 3150)
			World.advance(seen, 5000)
			helpers.assert_eq(seen.executed, { "select_line" })
		end)
	end)

	helpers.it("(sequences-paused-release) a Shift tapped while paused does nothing, then or later", function()
		with_adapter(function(Sequences, seen)
			seen.active = false
			tap(Sequences, seen, 1000)
			tap(Sequences, seen, 1150)
			World.advance(seen, 2000)
			helpers.assert_eq(seen.executed, {}, "nothing fires while paused")
			seen.active = true
			tap(Sequences, seen, 3000)
			tap(Sequences, seen, 3150)
			World.advance(seen, 5000)
			helpers.assert_eq(seen.executed, { "select_line" })
		end)
	end)
end)
