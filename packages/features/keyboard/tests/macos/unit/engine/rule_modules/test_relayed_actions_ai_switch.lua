--- tests/unit/keyboard/engine/rule_modules/test_relayed_actions_ai_switch.lua

--- ==============================================================================
--- MODULE: Following The AI Switch
--- DESCRIPTION:
--- The rules read the AI switch when they are built. The relay asks for them
--- anew when the switch says something else, only while a key set apart names an
--- AI action, and never twice for the same word.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "keyboard.engine.runtime.relayed_actions"
local ENGINE, GATE = "ai.engine.prediction.engine", "shortcuts.engine.ai_actions"
local AI = "llm_generate_prediction"
local TOLD = "info karabiner.relayed_actions The AI was switched %s: redeploying the keys bound to an AI action."

--- Runs body(relay, host): host.on is the AI switch, host.say(on) tells it,
--- host.asked keeps the callback of each redeployment, host.said the log.
local function with_relay(body)
	helpers.with_fresh_modules({ MODULE, ENGINE, GATE, "core.logger.engine.logger" }, function()
		local host = { on = true, asked = {}, said = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "info", "warn", "error" }) do
			logger[level] = function(tag, fmt, ...)
				if level == "error" or tag == "karabiner.relayed_actions" then host.said[#host.said + 1] = level .. " " .. tag .. " " .. fmt:format(...) end
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded[ENGINE] = { get_llm_enabled = function()
			if host.on == nil then error("no switch", 0) end
			return host.on
		end }
		function host.say(on)
			host.on = on
			require(GATE).notify()
		end
		function host.redeploy(on_done) host.asked[#host.asked + 1] = on_done end
		body(require(MODULE), host)
	end)
end

--- One keyboard with a key and a chord.
local function pad(binding, tap)
	return { pad = { keys = { KeyA = binding }, definitions = {}, chords = { { name = "ctrl_KeyB", tap = tap } } } }
end

helpers.describe("Relayed actions: following the AI switch (relayed-actions-ai-switch)", function()
	helpers.it("asks once for each word the rules were not built with", function()
		with_relay(function(relay, host)
			relay.follow_ai_switch(pad({ tap = AI }, "none"), host.redeploy)
			host.say(true)
			helpers.assert_eq({ #host.asked, host.said }, { 0, {} })
			host.say(false)
			helpers.assert_eq({ #host.asked, host.said }, { 1, { TOLD:format("off") } })
			relay.follow_ai_switch(pad({ tap = AI }, "none"), host.redeploy)
			host.say(false)
			helpers.assert_eq(#host.asked, 1)
			host.say(true)
			helpers.assert_eq({ #host.asked, host.said }, { 2, { TOLD:format("off"), TOLD:format("on") } })
		end)
	end)

	helpers.it("asks only while a key or a chord names an AI action", function()
		with_relay(function(relay, host)
			for _, case in ipairs({ { pad({ tap = "copy", tap_action_2 = AI }, "none"), 1 }, { pad({ tap = "copy" }, AI), 1 },
				{ pad({ tap = "copy" }, "track_play"), 0 }, { nil, 0 } }) do
				host.on, host.asked = true, {}
				relay.follow_ai_switch(case[1], host.redeploy)
				host.say(false)
				helpers.assert_eq(#host.asked, case[2], helpers.inspect(case[1]))
			end
		end)
	end)

	helpers.it("says why the rules do not follow yet, and nothing when they do", function()
		with_relay(function(relay, host)
			relay.follow_ai_switch(pad({ tap = AI }, "none"), host.redeploy)
			host.say(false)
			host.asked[1](true, "ready")
			helpers.assert_eq(#host.said, 1)
			host.asked[1](false, "script-paused")
			helpers.assert_eq(host.said[2],
				"warn karabiner.relayed_actions The keys bound to an AI action do not follow the AI switch yet: script-paused.")
		end)
	end)

	helpers.it("asks nothing once stopped", function()
		with_relay(function(relay, host)
			relay.follow_ai_switch(pad({ tap = AI }, "none"), host.redeploy)
			helpers.assert_eq(relay.stop(), true)
			host.say(false)
			helpers.assert_eq({ #host.asked, host.said }, { 0, {} })
		end)
	end)

	helpers.it("asks nothing while the switch cannot be read", function()
		with_relay(function(relay, host)
			host.on = nil
			relay.follow_ai_switch(pad({ tap = AI }, "none"), host.redeploy)(true)
			host.say(nil)
			helpers.assert_eq(#host.asked, 0)
			host.on = true
			relay.follow_ai_switch(pad({ tap = AI }, "none"), host.redeploy)
			host.say(nil)
			helpers.assert_eq(#host.asked, 0)
			helpers.assert_eq(host.said[1], "error karabiner.relayed_actions The AI switch could not be read, "
				.. "so the keys bound to an AI action keep it: no switch.")
		end)
	end)
end)

helpers.describe("Relayed actions: a switch flipped during a deployment (relayed-actions-ai-switch-late)", function()
	helpers.it("is caught up once the rules are live, whatever became of the first request", function()
		with_relay(function(relay, host)
			local settled = relay.follow_ai_switch(pad({ tap = AI }, "none"), host.redeploy)
			settled(true)
			helpers.assert_eq(#host.asked, 0, "nothing changed meanwhile")
			host.say(false)
			settled(true)
			helpers.assert_eq(#host.asked, 2)
		end)
	end)

	helpers.it("is deployed at its next word when the rules did not go live", function()
		with_relay(function(relay, host)
			local settled = relay.follow_ai_switch(pad({ tap = AI }, "none"), host.redeploy)
			settled(false)
			helpers.assert_eq(#host.asked, 0, "a failure is not tried again by itself")
			host.say(true)
			helpers.assert_eq(#host.asked, 1)
		end)
	end)

	helpers.it("is not the concern of an older build, nor of one no key depends on", function()
		with_relay(function(relay, host)
			local older = relay.follow_ai_switch(pad({ tap = AI }, "none"), host.redeploy)
			relay.follow_ai_switch(pad({ tap = AI }, "none"), host.redeploy)
			older(false)
			host.say(true)
			host.on = false
			older(true)
			helpers.assert_eq(#host.asked, 0)
			relay.follow_ai_switch(nil, host.redeploy)(false)
			relay.follow_ai_switch(nil, host.redeploy)(true)
			older(true)
			helpers.assert_eq(#host.asked, 0)
		end)
	end)
end)
