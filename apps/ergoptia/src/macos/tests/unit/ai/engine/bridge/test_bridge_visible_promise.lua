--- tests/unit/ai/engine/bridge/test_bridge_visible_promise.lua

--- ==============================================================================
--- MODULE: Bridge Visible Promise
--- DESCRIPTION:
--- A row on screen promises one exact action for one exact buffer: the magic key
--- honours it while the pixels are there, and never another one. Escape takes the
--- cursor context back, and gives it all back when it cannot be deferred.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bridge_ownership_fixture")

local ESCAPE = 53

helpers.describe("AI bridge: the promise of a visible row", function()
	helpers.it("covers its own action on its own buffer", function()
		Fixture.with_world(function(world)
			local winner = world.show_hotstring()
			helpers.assert_eq(world.bridge.owns_visible_magic_action(winner, "btw"), true)
			helpers.assert_eq(world.calls_of("tooltip.has_visible_hotstring_lease"), { { n = 1, winner } })
			helpers.assert_eq(world.bridge.owns_visible_magic_action({ group = "custom" }, "btw"), false)
			helpers.assert_eq(world.bridge.owns_visible_magic_action(winner, "btw2"), false)
			helpers.assert_eq(world.count("tooltip.has_visible_hotstring_lease"), 1,
				"another action never reaches the tooltip")
		end)
	end)

	helpers.it("does not exist before a row is drawn", function()
		Fixture.with_world(function(world)
			helpers.assert_eq(world.bridge.owns_visible_magic_action(nil, nil), false)
			helpers.assert_eq(world.bridge.owns_visible_magic_action({}, "btw"), false)
		end)
	end)

	helpers.it("ends when the tooltip no longer shows the row, or cannot tell", function()
		Fixture.with_world(function(world)
			local winner = world.show_hotstring()
			for _, answer in ipairs({ function() return false end, function() return "yes" end,
				function() error("canvas gone") end }) do
				world.on["tooltip.has_visible_hotstring_lease"] = answer
				helpers.assert_eq(world.bridge.owns_visible_magic_action(winner, "btw"), false)
			end
		end)
	end)

	helpers.it("is refused over a tooltip without a lease reader", function()
		Fixture.with_world(function(world)
			local winner = world.show_hotstring()
			helpers.assert_eq(world.bridge.owns_visible_magic_action(winner, "btw"), false)
		end, { without = { tooltip = { "has_visible_hotstring_lease" } } })
	end)

	helpers.it("is taken back by a quarantine", function()
		Fixture.with_world(function(world)
			local winner = world.show_hotstring()
			world.bridge.set_runtime_quarantined(true)
			helpers.assert_eq(world.bridge.owns_visible_magic_action(winner, "btw"), false)
		end)
	end)

	helpers.it("survives a new render request for the same screen", function()
		Fixture.with_world(function(world)
			local winner = world.show_hotstring()
			-- Refused pixels: the row stays, so its action must still be honoured.
			world.on["tooltip.hide_forced_silent"] = function() return false end
			helpers.assert_eq(world.bridge.invalidate_hotstring_preview(), false)
			helpers.assert_eq(world.bridge.owns_visible_magic_action(winner, "btw"), true)
		end)
	end)
end)

helpers.describe("AI bridge: Escape and the cursor context", function()
	--- Presses Escape on the bridge's trap over a visible tooltip.
	--- @param world table
	--- @return boolean consumed
	local function press_escape(world)
		local trap
		local new = world.hs.eventtap.new
		world.hs.eventtap.new = function(types, callback)
			trap = callback
			return new(types, callback)
		end
		world.show_tooltip()
		world.hs.eventtap.new = new
		world.tooltip_visible = true
		return (trap({ getKeyCode = function() return ESCAPE end }))
	end

	--- The context an Escape may take away.
	local function context_of(state)
		return { state.buffer, state.llm_buffer, state.llm_context_text, state.llm_context_mark,
			state.start_is_word_boundary }
	end

	for _, boundary in ipairs({ true, false }) do
		for _, refusal in ipairs({ { "refuses", function() return false end }, { "raises", function() error("queue full") end } }) do
			helpers.it("gives everything back when the deferral " .. refusal[1] .. ", word start " .. tostring(boundary), function()
				Fixture.with_world(function(world)
					world.bridge.set_llm_reset_on_nav(true)
					local Context = require("ai.engine.api.context")
					Context.mark_private(world.state)
					Context.append(world.state, "after ")
					world.state.start_is_word_boundary = boundary
					local before, generation = context_of(world.state), world.state.llm_context_generation
					world.on["synthetic.defer_after_callback"] = refusal[2]
					world.clear()
					helpers.assert_eq(press_escape(world), false, "the application receives this Escape")
					helpers.assert_eq(context_of(world.state), before)
					helpers.assert_true(world.state.llm_context_generation > generation + 1,
						"both the loss and the return invalidate what was computed before")
					world.assert_logged("error",
						"LLM Escape dismissal could not be deferred; Escape passed through and cursor context was restored")
				end, { context = "secret text " })
			end)
		end
	end

	helpers.it("takes the hotstring buffer and, by the setting, the AI context", function()
		for _, resets in ipairs({ true, false }) do
			Fixture.with_world(function(world)
				world.bridge.set_llm_reset_on_nav(resets)
				helpers.assert_eq(press_escape(world), true)
				helpers.assert_eq(world.state.buffer, "")
				helpers.assert_eq(world.state.start_is_word_boundary, false)
				helpers.assert_eq(world.state.llm_buffer, resets and "" or "some text ")
				helpers.assert_eq(world.deferred[1].label, "LLM Escape dismissal")
				helpers.assert_eq(world.logged("error"), {})
			end)
		end
	end)

	helpers.it("restarts the generation count of a state that lost it", function()
		Fixture.with_world(function(world)
			world.bridge.set_llm_reset_on_nav(false)
			world.state.llm_context_generation = nil
			world.on["synthetic.defer_after_callback"] = function() return false end
			helpers.assert_eq(press_escape(world), false)
			helpers.assert_eq(world.state.llm_context_generation, 1)
		end)
	end)
end)

helpers.describe("AI bridge: what the telemetry may keep", function()
	helpers.it("is any match that is not private, and nothing else", function()
		Fixture.with_world(function(world)
			local may_persist = world.bridge._may_persist_preview
			helpers.assert_eq(may_persist({ is_private = true }), false)
			helpers.assert_eq(may_persist({ is_private = false }), true)
			helpers.assert_eq(may_persist({}), true)
			helpers.assert_eq(may_persist(nil), false)
			helpers.assert_eq(may_persist("row"), false)
		end)
	end)
end)
