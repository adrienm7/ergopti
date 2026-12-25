--- tests/unit/ai/engine/bridge/test_bridge_escape_press.lua

--- ==============================================================================
--- MODULE: Bridge Escape Press Tests
--- DESCRIPTION:
--- What the armed Escape trap decides for each key: a consumed Escape always
--- dismisses something, and one it cannot act on reaches the application with
--- the typing context intact. Output claimed by the key is never lost, whatever
--- the decision.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_world = require("tests.support.ai.bridge_interaction_fixture").with_world

local KEY_ESCAPE = 53
local KEY_A = 0

--- Runs a scenario over an armed trap.
--- @param callback function Receives the world and press(event or key code),
---   which returns what the trap answers for that key.
local function with_trap(callback, options)
	with_world(function(world)
		helpers.assert_eq(world.show_tooltip(), true)
		local taps = world.hs.eventtap.__taps
		local trap = taps[#taps]
		world.clear()
		callback(world, function(key)
			if type(key) == "table" then return trap.fn(key) end
			return trap.fn({ code = key, getKeyCode = function(self) return self.code end })
		end)
	end, options)
end

helpers.describe("AI bridge escape press: over a tooltip", function()
	helpers.it("Escape over a tooltip is consumed and dismisses it after the callback", function()
		with_trap(function(world, press)
			world.tooltip_visible = true
			local consumed, events = press(KEY_ESCAPE)
			helpers.assert_eq(consumed, true)
			helpers.assert_nil(events)
			helpers.assert_eq(world.deferred[1].label, "LLM Escape dismissal")
			helpers.assert_eq(world.count("engine.reset"), 0, "no canvas work inside the eventtap")
			world.run_deferred()
			helpers.assert_eq(world.count("engine.reset"), 1)
			helpers.assert_eq(world.logged("debug"), { "Escape trap — Escape consumed, tooltip dismissed." })
		end)
	end)

	helpers.it("names itself and the event to the provenance reader", function()
		with_trap(function(world, press)
			local event = { getKeyCode = function() return KEY_ESCAPE end }
			press(event)
			local read = world.calls_of("provenance.classify_with_fence")
			helpers.assert_eq(#read, 1)
			helpers.assert_true(read[1][1] == event)
			helpers.assert_eq(read[1][2], "llm.escape_trap")
		end)
	end)

	for _, reset in ipairs({ true, false }) do
		helpers.it("a consumed Escape revokes the buffer, and the AI context only when the preference is "
			.. tostring(reset), function()
			with_trap(function(world, press)
				world.bridge.set_llm_reset_on_nav(reset)
				world.tooltip_visible = true
				press(KEY_ESCAPE)
				helpers.assert_eq(world.state.buffer, "")
				helpers.assert_eq(world.state.start_is_word_boundary, false)
				helpers.assert_eq(world.state.llm_buffer, reset and "" or "some text ")
			end)
		end)

		helpers.it("the hotstring dismissal follows the same preference (" .. tostring(reset) .. ")", function()
			with_trap(function(world, press)
				world.bridge.set_llm_reset_on_nav(reset)
				world.quarantine()
				world.hotstring_visible = true
				press(KEY_ESCAPE)
				helpers.assert_eq(world.state.buffer, "")
				helpers.assert_eq(world.state.llm_buffer, reset and "" or "some text ")
			end)
		end)
	end
end)

helpers.describe("AI bridge escape press: keys that are the application's", function()
	helpers.it("Escape without a tooltip is the application's", function()
		with_trap(function(world, press)
			helpers.assert_eq(press(KEY_ESCAPE), false)
			helpers.assert_eq(#world.deferred, 0)
			helpers.assert_eq(world.state.buffer, "text ")
		end)
	end)

	helpers.it("any other key over a tooltip is the application's", function()
		with_trap(function(world, press)
			world.tooltip_visible = true
			helpers.assert_eq(press(KEY_A), false)
			helpers.assert_eq(#world.deferred, 0)
		end)
	end)

	helpers.it("a key whose code cannot be read passes without an error line", function()
		with_trap(function(world, press)
			world.tooltip_visible = true
			helpers.assert_eq(press({ getKeyCode = function() error(KEY_ESCAPE, 0) end }), false)
			helpers.assert_eq(#world.deferred, 0)
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	helpers.it("an Escape the driver itself sent, or one of unknown origin, is not the user's", function()
		with_trap(function(world, press)
			world.tooltip_visible = true
			world.on["provenance.classify_with_fence"] = function() return { owner = "hotstrings" }, "owned", nil, false end
			helpers.assert_eq(press(KEY_ESCAPE), false)
			world.on["provenance.classify_with_fence"] = function() return nil, "unreadable", nil, false end
			helpers.assert_eq(press(KEY_ESCAPE), false)
			helpers.assert_eq(#world.deferred, 0)
		end)
	end)
end)

helpers.describe("AI bridge escape press: older output claimed by the key", function()
	for name, arrange in pairs({
		["no tooltip shows"] = function() return "foreign" end,
		["its origin is unreadable"] = function(world) world.tooltip_visible = true; return "unreadable" end,
		["an action is in flight"] = function(world) world.quarantine(); return "foreign" end,
	}) do
		helpers.it("an Escape passed because " .. name .. " still carries the output it claimed", function()
			with_trap(function(world, press)
				local older = { "older output" }
				local status = arrange(world)
				world.on["provenance.classify_with_fence"] = function() return nil, status, { events = older }, false end
				local consumed, events = press(KEY_ESCAPE)
				helpers.assert_eq(consumed, false)
				helpers.assert_true(events == older, "claimed output would otherwise be lost")
			end)
		end)
	end

	helpers.it("an event that cannot be classified returns no output of an earlier key", function()
		with_trap(function(world, press)
			local older = { "older output" }
			world.on["provenance.classify_with_fence"] = function() return nil, "foreign", { events = older }, false end
			press(KEY_A)
			world.on["provenance.classify_with_fence"] = function() error("event broke") end
			local consumed, events = press(KEY_A)
			helpers.assert_eq(consumed, false)
			helpers.assert_nil(events, "the same output would be posted twice")
		end)
	end)

	helpers.it("older output claimed by the key is returned whatever the decision", function()
		with_trap(function(world, press)
			local older = { "older output" }
			world.on["provenance.classify_with_fence"] = function() return nil, "foreign", { events = older }, false end
			local consumed, events = press(KEY_A)
			helpers.assert_eq(consumed, false)
			helpers.assert_true(events == older, "a passed key must still carry the older output")
			world.tooltip_visible = true
			consumed, events = press(KEY_ESCAPE)
			helpers.assert_eq(consumed, true)
			helpers.assert_true(events == older)
		end)
	end)

	helpers.it("a key held back for its replay is consumed and dismisses nothing", function()
		with_trap(function(world, press)
			local older = { "older output" }
			world.tooltip_visible = true
			world.on["provenance.classify_with_fence"] = function()
				return nil, "foreign", { events = older, consume_original = true }, false
			end
			local consumed, events = press(KEY_ESCAPE)
			helpers.assert_eq(consumed, true)
			helpers.assert_true(events == older)
			helpers.assert_eq(#world.deferred, 0, "the replayed copy takes the decision")
		end)
	end)
end)

helpers.describe("AI bridge escape press: a dismissal that cannot happen", function()
	helpers.it("a dismissal that cannot be scheduled lets Escape through with the context intact", function()
		with_trap(function(world, press)
			world.bridge.set_llm_reset_on_nav(true)
			world.tooltip_visible = true
			world.on["synthetic.defer_after_callback"] = function() return false end
			helpers.assert_eq(press(KEY_ESCAPE), false)
			helpers.assert_eq({ world.state.buffer, world.state.llm_buffer, world.state.start_is_word_boundary },
				{ "text ", "some text ", true })
			world.quarantine()
			world.hotstring_visible = true
			helpers.assert_eq(press(KEY_ESCAPE), false)
			helpers.assert_eq(world.state.buffer, "text ")
		end)
	end)

	helpers.it("a dismissal overtaken by a new action or by the tooltip's own end does nothing", function()
		with_trap(function(world, press)
			world.tooltip_visible = true
			press(KEY_ESCAPE)
			world.tooltip_visible = false
			world.run_deferred()
			world.tooltip_visible = true
			press(KEY_ESCAPE)
			world.quarantine()
			world.run_deferred()
			world.turn()
			helpers.assert_eq(world.count("engine.reset"), 0)
			helpers.assert_eq(world.count("tooltip.hide_forced_silent"), 0)
			helpers.assert_eq(world.logged("debug"), {})
		end)
	end)
end)

helpers.describe("AI bridge escape press: while an action is in flight", function()
	helpers.it("while an action is in flight Escape dismisses a hotstring row and nothing else", function()
		with_trap(function(world, press)
			world.show_hotstring()
			world.quarantine()
			world.hotstring_visible = true
			helpers.assert_eq(press(KEY_ESCAPE), true)
			helpers.assert_eq(world.deferred[1].label, "hotstring Escape dismissal")
			world.run_deferred()
			helpers.assert_eq(world.count("tooltip.hide_forced_silent"), 1)
			helpers.assert_eq(world.count("tooltip.hide_forced"), 0)
			helpers.assert_eq(world.count("engine.reset"), 0)
		end)
	end)

	helpers.it("the dismissed row no longer promises its action", function()
		with_trap(function(world, press)
			local action = world.show_hotstring()
			helpers.assert_eq(world.bridge.owns_visible_magic_action(action, "btw"), true)
			world.quarantine()
			world.hotstring_visible = true
			press(KEY_ESCAPE)
			world.run_deferred()
			helpers.assert_eq(world.bridge.owns_visible_magic_action(action, "btw"), false)
		end)
	end)

	helpers.it("while an action is in flight Escape is the application's over an AI tooltip", function()
		with_trap(function(world, press)
			world.quarantine()
			world.tooltip_visible = true
			helpers.assert_eq(press(KEY_ESCAPE), false)
			helpers.assert_eq(#world.deferred, 0)
			helpers.assert_eq(world.state.buffer, "text ")
		end)
	end)

	helpers.it("a tooltip without a hotstring reading never holds Escape during an action", function()
		with_trap(function(world, press)
			world.quarantine()
			world.tooltip_visible = true
			helpers.assert_eq(press(KEY_ESCAPE), false)
			helpers.assert_eq(world.logged("error"), {})
		end, { without = { tooltip = { "is_hotstring_visible" } } })
	end)

	helpers.it("the hotstring row is hidden through the plain hide when there is no silent one", function()
		with_trap(function(world, press)
			world.quarantine()
			world.hotstring_visible = true
			helpers.assert_eq(press(KEY_ESCAPE), true)
			world.run_deferred()
			helpers.assert_eq(world.count("tooltip.hide_forced"), 1)
		end, { without = { tooltip = { "hide_forced_silent" } } })
	end)

	helpers.it("a tooltip with no hide at all does not break the dismissal", function()
		with_trap(function(world, press)
			local action = world.show_hotstring()
			world.quarantine()
			world.hotstring_visible = true
			helpers.assert_eq(press(KEY_ESCAPE), true)
			-- Raising here would stop the deferred queue of the whole driver.
			world.run_deferred()
			helpers.assert_eq(world.bridge.owns_visible_magic_action(action, "btw"), false)
		end, { without = { tooltip = { "hide_forced_silent", "hide_forced" } } })
	end)
end)

helpers.describe("AI bridge escape press: a failing callback", function()
	helpers.it("an error in the callback passes the key, with the output already claimed", function()
		with_trap(function(world, press)
			local older = { "older output" }
			world.on["provenance.classify_with_fence"] = function() return nil, "foreign", { events = older }, false end
			world.on["tooltip.is_visible"] = function() error("tooltip broke") end
			local consumed, events = press(KEY_ESCAPE)
			helpers.assert_eq(consumed, false)
			helpers.assert_true(events == older, "claimed output would otherwise be lost")
			world.assert_logged("error", "Escape trap callback raised; event passed through: ")
			world.assert_logged("error", "tooltip broke")
		end)
	end)
end)
