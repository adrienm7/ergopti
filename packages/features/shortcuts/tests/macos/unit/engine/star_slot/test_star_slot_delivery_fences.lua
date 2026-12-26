--- tests/unit/shortcuts/engine/star_slot/test_star_slot_delivery_fences.lua

--- ==============================================================================
--- MODULE: ★ key slot delivery fences (macOS)
--- DESCRIPTION:
--- A bound press runs the action only while the slot, its owner, its source and
--- its gates are the ones it was bound under, checked again at the executor.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.star_slot.star_slot_states_world")

--- Binds, changes one thing, presses, and expects no action.
local function silent(label, change)
	World.run(function(w)
		w.bound()
		change(w)
		helpers.assert_true(w.press() ~= true, label)
		helpers.assert_eq(w.state.actions, {}, label)
	end)
end

helpers.describe("★ key slot: a bound press", function()
	helpers.it("(star-press) runs the configured action under its binding", function()
		World.run(function(w)
			w.bound()
			w.press()
			helpers.assert_eq(w.state.actions, { { action = "open_hotstrings_editor", binding = "keyboard__secondary_star" } })
		end)
	end)

	helpers.it("(star-press) does nothing once a gate, the source or the settings change", function()
		silent("paused", function(w) w.state.paused = true end)
		silent("unknown pause", function(w) w.state.paused = nil end)
		silent("inhibited", function(w) w.state.inhibited = true end)
		silent("owner gone", function(w) w.state.current = false end)
		silent("other source", function(w) w.state.source_id = "source.other" end)
		silent("other action", function(w) w.spec.action = "script_pause_toggle" end)
		silent("other configuration", function(w) w.spec.configuration_generation = 2 end)
		silent("assigned elsewhere", function(w) w.spec.context.assignment_unavailable = true end)
		silent("explicit claim", function(w) w.registrar.replace_physical_claims("ordinary",
			{ { chord = "Ctrl+C", action = "none", binding_id = "keyboard__secondary_c" } }) end)
		silent("probe wrapped", function() setmetatable(package.loaded["layouts.adapters.keyboard_source_probe"], {}) end)
		silent("probe reader replaced", function()
			package.loaded["layouts.adapters.keyboard_source_probe"].current_source_id = function() return "source.first" end
		end)
	end)

end)

--- What the owner or its gates can change while one of them is being read.
local DURING = {
	stop = function(w) w.subject.stop() end,
	refresh = function(w) w.subject.refresh() end,
	context = function(w) w.spec.context = { paused = w.spec.context.paused, inhibited = w.spec.context.inhibited } end,
	action = function(w) w.spec.action = "script_pause_toggle" end,
	configuration = function(w) w.spec.configuration_generation = 2 end,
	assignment = function(w) w.spec.context.assignment_unavailable = true end,
	current = function(w) w.spec.is_current = function() return true end end,
	execute = function(w) w.spec.execute = function() error("replaced executor") end end,
	paused = function(w) w.spec.context.paused = function() return false end end,
	inhibited = function(w) w.spec.context.inhibited = function() return false end end,
	probe = function() setmetatable(package.loaded["layouts.adapters.keyboard_source_probe"], {}) end,
}

helpers.describe("★ key slot: a change while a bound press is judged", function()
	helpers.it("(star-press) stops when anything of its owner changes during a gate read", function()
		for label, change in pairs(DURING) do
			for _, gate in ipairs({ "paused", "inhibited" }) do
				World.run(function(w)
					local during
					local original = w.spec.context[gate]
					w.spec.context[gate] = function()
						if during then during = false; change(w) end
						return original()
					end
					w.bound()
					local press = w.native.hotkey._bound[1].pressed_fn
					during = true
					press()
					helpers.assert_eq(w.state.actions, {}, label .. " during " .. gate)
				end)
			end
		end
	end)

	helpers.it("(star-press) keeps a disabled slot silent after it was bound", function()
		World.run(function(w)
			w.bound()
			local press = w.native.hotkey._bound[1].pressed_fn
			helpers.assert_eq(w.subject.stop(), true)
			press()
			helpers.assert_eq(w.state.actions, {})
		end)
	end)

	helpers.it("(star-press) rechecks before the executor acts", function()
		World.run(function(w)
			local verdicts = {}
			w.spec.execute = function(_, _, current)
				verdicts[#verdicts + 1] = current()
				w.state.paused = true
				verdicts[#verdicts + 1] = current()
				return true
			end
			w.bound()
			w.press()
			helpers.assert_eq(verdicts, { true, false })
		end)
	end)

	helpers.it("(star-press) hands the executor's refusal back", function()
		World.run(function(w)
			w.spec.execute = function() return false end
			w.bound()
			helpers.assert_eq(w.press(), false)
		end)
	end)
end)

helpers.describe("★ key slot: the physical key the source names", function()
	helpers.it("(star-native) follows the keyboard model for the two swapped keys", function()
		for _, case in ipairs({ { keyboard = 7001, code = 10 }, { keyboard = 7002, code = 10 } }) do
			World.run(function(w)
				assert(w.subject.start(w.spec) == true)
				w.respond(nil, { { code = case.code, text = "★", direct = true, dead = false } }, case.keyboard)
				helpers.assert_eq(w.native.hotkey._bound[1].key, case.code)
				local named
				for _, candidate in ipairs(w.state.projections[1].source.candidates) do
					if candidate.native_code == case.code then named = candidate.code end
				end
				helpers.assert_eq(named, case.keyboard == 7001 and "IntlBackslash" or "Backquote")
			end)
		end
	end)

	helpers.it("(star-native) projects what the policy judges", function()
		World.run(function(w)
			w.spec.action = "script_pause_toggle"
			w.bound()
			local options = w.state.projections[1]
			helpers.assert_eq({ options.platform, options.stored_action, options.default_action,
				options.configuration_generation, options.source.status, options.admission },
				{ "macos", "script_pause_toggle", "open_hotstrings_editor", 1, "ready",
					{ master = true, paused = false, inhibited = false } })
			helpers.assert_eq(options.known_codes, { KeyA = true, KeyC = true, KeyB = true, KeyJ = true,
				Backquote = true, IntlBackslash = true })
		end)
	end)

	helpers.it("(star-native) says the source is unavailable without a receipt", function()
		World.run(function(w)
			helpers.assert_eq(w.subject.start(w.spec), true)
			w.state.requests[1].settled = true
			w.state.requests[1].observer(nil)
			helpers.assert_eq(w.state.projections[1].source.status, "unavailable")
			helpers.assert_eq(w.state.projections[1].source.candidates, {})
		end)
	end)
end)

helpers.describe("★ key slot: the last checks before the executor", function()
	helpers.it("(star-last) asks no further gate once its owner is gone", function()
		World.run(function(w)
			local reads = 0
			local inhibited, paused = w.spec.context.inhibited, w.spec.context.paused
			local during
			w.spec.context.paused = function()
				if during then during = false; w.subject.stop() end
				return paused()
			end
			w.spec.context.inhibited = function() reads = reads + 1 return inhibited() end
			w.bound()
			local press = w.native.hotkey._bound[1].pressed_fn
			during, reads = true, 0
			press()
			helpers.assert_eq(reads, 0)
		end)
	end)

	helpers.it("(star-last) does not act when reading the claims stopped the slot", function()
		World.run(function(w)
			w.bound()
			local claims = w.registrar.physical_claims
			local press = w.native.hotkey._bound[1].pressed_fn
			w.registrar.physical_claims = function()
				w.registrar.physical_claims = claims
				w.subject.stop()
				return claims()
			end
			press()
			helpers.assert_eq(w.state.actions, {})
		end)
	end)
end)
