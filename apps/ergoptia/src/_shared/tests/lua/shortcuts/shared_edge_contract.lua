--- _shared/tests/lua/shortcuts/shared_edge_contract.lua

--- ==============================================================================
--- MODULE: Shortcut Shared Edges Contract
--- DESCRIPTION:
--- Edges of the shared shortcut rules: a session timer that fires late after a
--- newer decision, the fast path between two taps of a longer run and a display
--- text with a missing value, the slot of four native modifiers and a physical
--- event with an unknown modifier. macOS and Linux register it.
--- ==============================================================================

--- A session whose timers are only run by hand.
local function session(Session, bindings)
	local world = { now = 0, timers = {}, fired = {}, replayed = {} }
	world.session = Session.new({
		bindings = bindings, groups = {}, leader = "alt_space", unknown = "pass", hints_on = false,
		hint_wait_ms = 400, double_window_ms = 300, step_wait_ms = 1500, modifier_tap_max_ms = 500,
	}, {
		tag = "test", logger = { warn = function() end, debug = function() end },
		now = function() return world.now end,
		schedule = function(fn) world.timers[#world.timers + 1] = fn end,
		fire = function(action) world.fired[#world.fired + 1] = action end,
		replay = function(step) world.replayed[#world.replayed + 1] = step end,
		hints_on = function() end, hide_hints = function() end, report_unknown = function() end,
	})
	return world
end

local function session_cases(helpers)
	local Session = require("shortcuts.engine.sequences.session")
	helpers.describe("shortcut sequences: shared edges of the session", function()
		helpers.it("(sequence-edges) a late timer of an older step leaves the wait to the newer one", function()
			local world = session(Session, { { trigger = "seq-primary_k-s-t", action = "save" } })
			world.session:press("primary_k")
			local older = world.timers[#world.timers]
			world.now = 1000
			world.session:press("s")
			world.now = 3000
			older()
			helpers.assert_eq(world.session.engine:waiting(), true)
			world.timers[#world.timers]()
			helpers.assert_eq(world.session.engine:waiting(), false)
		end)

		helpers.it("(sequence-edges) a run that can still grow keeps every key a candidate", function()
			local world = session(Session, { { trigger = "tap3-shift", action = "palette" } })
			helpers.assert_eq(world.session:is_candidate("v"), false)
			world.session:press("shift")
			helpers.assert_eq(world.session:is_candidate("v"), true)
		end)
	end)
end

local function other_cases(helpers)
	helpers.describe("shortcuts: shared edges of the display and slot rules", function()
		helpers.it("(shared-edges) four native modifiers in any order name one slot", function()
			local SlotRoles = require("shortcuts.engine.slot_roles")
			for _, modifiers in ipairs({ { "ctrl", "super", "alt", "shift" }, { "shift", "alt", "super", "ctrl" } }) do
				helpers.assert_eq(SlotRoles.from_native("linux", modifiers, "g"), "primary_alt_meta_shift_g")
			end
		end)

		helpers.it("(shared-edges) an event with a modifier outside the closed set matches no slot", function()
			local owner = require("shortcuts.engine.physical_slots").new({ schema_version = 1, forms = { "ansi" },
				keys = { KeyA = { kind = "key", group = "letters", evdev = 30 } } })
			local slot, reason = owner.match({ physical = true, code = "KeyA", mods = { ctrl = true, hyper = true } })
			helpers.assert_eq(slot, nil)
			helpers.assert_eq(reason, "invalid_modifiers")
		end)

		helpers.it("(shared-edges) a text value that is missing is refused by the display module", function()
			local Display = require("shortcuts.engine.sequences.display")
			local ok, message = pcall(function() return (Display.fill("{keys}", {})) end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(message:find("display%.lua:%d+: sequence display: no value for {keys}") ~= nil,
				message)
		end)
	end)
end

--- @param helpers table Actual driver assertion helpers.
return function(helpers)
	session_cases(helpers)
	other_cases(helpers)
end
