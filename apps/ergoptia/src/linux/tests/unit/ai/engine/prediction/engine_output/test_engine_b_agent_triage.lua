--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_agent_triage.lua

--- ==============================================================================
--- MODULE: Engine Agent, The Automatic Pause
--- DESCRIPTION:
--- When a typing pause wakes the automatic mode, and which sentence it triages.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.agent_world")
local Agent = require("ai.engine.agent.agent")
local with_engine, SENTENCE = World.with_engine, World.SENTENCE

helpers.describe("engine agent: the pause that wakes the automatic mode", function()
	helpers.it("waits exactly the configured pause after the last keystroke", function()
		with_engine({ mode = "auto" }, function(world)
			world.type("On se voit jeud")
			world.scheduler.test.advance(0.8)
			world.type(SENTENCE)
			world.scheduler.test.advance(0.89)
			helpers.assert_eq(#world.system1.chats, 0)
			world.scheduler.test.advance(0.011)
			helpers.assert_eq(#world.system1.chats, 1)
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			helpers.assert_eq(world.system1.chats[1].messages[2].content, SENTENCE)
		end)
	end)

	helpers.it("arms nothing in another mode, with the AI off, over a preview, in live mode or without text", function()
		local cases = {
			{ opts = { mode = "action" } }, { opts = { mode = "auto", enabled = false }, expired = true },
			{ opts = { mode = "auto" }, context = { app_id = "a", hotstring_preview_visible = true } },
			{ opts = { mode = "auto" }, text = "" },
			{ opts = { mode = "auto" }, before = function(world) world.config = nil end },
		}
		for index, case in ipairs(cases) do
			with_engine(case.opts, function(world)
				if case.before then case.before(world) end
				if case.expired then world.engine.on_hotstring_expired(SENTENCE, { app_id = "a" })
				else world.engine.on_char("i", case.text or SENTENCE, case.context) end
				helpers.assert_eq(world.scheduler.activeCount(), 0, "case " .. index)
			end)
		end
		with_engine({ mode = "auto" }, function(world)
			world.engine.on_char("i", SENTENCE, { hotstring_preview_visible = false })
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			world.engine.on_char("i", SENTENCE, "no table")
			helpers.assert_eq(world.scheduler.activeCount(), 1)
		end)
	end)

	helpers.it("remembers the last application typed in, whatever the mode", function()
		with_engine({ mode = "off" }, function(world)
			helpers.assert_nil(world.engine.get_agent_last_app())
			world.type("a", { app_id = "editor" })
			helpers.assert_eq(world.engine.get_agent_last_app(), "editor")
			for _, context in ipairs({ { app_id = "" }, { app_id = 4 }, {}, "x" }) do world.type("a", context) end
			helpers.assert_eq(world.engine.get_agent_last_app(), "editor", "an unnamed one changes nothing")
		end)
	end)

	helpers.it("a preview's expiry replaces the pause already armed", function()
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			local _, first = next(world.scheduler.pending)
			world.scheduler.test.advance(0.5)
			world.engine.on_hotstring_expired(SENTENCE, { app_id = "mailer" })
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			local _, second = next(world.scheduler.pending)
			helpers.assert_true(second ~= first, "a fresh pause")
			helpers.assert_eq(second.at, 0.5 + world.config.system1.pause_ms / 1000)
			world.pause()
			helpers.assert_eq(#world.system1.chats, 1)
			world.engine.on_hotstring_expired(5, { app_id = "mailer" })
			helpers.assert_eq(world.scheduler.activeCount(), 0, "no text, no pause")
		end)
	end)
end)

helpers.describe("engine agent: the pause that wakes the automatic mode, part 2", function()
	helpers.it("a pause that fired late leaves the newer one alone", function()
		with_engine({ mode = "auto" }, function(world)
			local cancelled = {}
			local cancel = world.scheduler.cancel
			world.scheduler.cancel = function(timer) cancelled[timer] = (cancelled[timer] or 0) + 1; return cancel(timer) end
			world.type("On se voit jeud")
			local _, old = next(world.scheduler.pending)
			world.type(SENTENCE)
			local _, newer = next(world.scheduler.pending)
			helpers.assert_eq(cancelled[old], 1)
			old.fn()
			helpers.assert_eq(cancelled[old], 2, "a late timer is retired once more")
			world.pause()
			helpers.assert_eq(#world.system1.chats, 1)
			helpers.assert_eq(world.system1.chats[1].messages[2].content, SENTENCE)
			helpers.assert_eq(cancelled[newer], 1, "a fired timer is retired too")
		end)
	end)

	helpers.it("each timer is retired through the scheduler method that was there when it was armed", function()
		with_engine({ mode = "auto" }, function(world)
			local original, later = 0, 0
			local cancel = world.scheduler.cancel
			world.scheduler.cancel = function(timer) original = original + 1; return cancel(timer) end
			world.type(SENTENCE)
			world.scheduler.cancel = function(timer) later = later + 1; return cancel(timer) end
			world.engine.withdraw()
			helpers.assert_eq(original, 1, "the pause")
			helpers.assert_eq(later, 0)
			world.system1.busy = true
			world.type(SENTENCE)
			world.pause()
			later = 0
			world.scheduler.cancel = function(timer) original = original + 1; return cancel(timer) end
			world.engine.withdraw()
			helpers.assert_eq(later, 1, "the wait for a backend")
			helpers.assert_eq(original, 1)
		end)
	end)

	helpers.it("a timer that cannot be cancelled is never joined by another", function()
		with_engine({ mode = "auto" }, function(world)
			world.scheduler.cancel = function() return false end
			world.type("On se voit jeud")
			world.type(SENTENCE)
			helpers.assert_eq(world.scheduler.activeCount(), 1)
		end)
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			world.scheduler.cancel = function() return false end
			world.type(SENTENCE)
			world.system1.busy = true
			world.pause()
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			helpers.assert_eq(world.logged("Agent triage waits"), false)
		end)
	end)

	helpers.it("a pause refused its replacement is forgotten once it is cancelled", function()
		with_engine({ mode = "auto" }, function(world)
			local refused = false
			local cancel = world.scheduler.cancel
			world.scheduler.cancel = function(timer) if refused then return false end return cancel(timer) end
			world.type(SENTENCE)
			refused = true
			world.engine.on_hotstring_expired(SENTENCE, { app_id = "mailer" })
			helpers.assert_eq(world.scheduler.activeCount(), 1, "nothing joins a timer that will not stop")
			refused = false
			helpers.assert_eq(world.engine.runtime_pending(), false)
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			local owner = { pending = function() return false end }
			helpers.assert_true(world.engine.acquire_configuration(owner))
			helpers.assert_not_nil(world.engine.configuration_snapshot(owner))
		end)
	end)
end)

helpers.describe("engine agent: the pause that wakes the automatic mode, part 3", function()
	helpers.it("a wait that ends is retired once", function()
		with_engine({ mode = "auto" }, function(world)
			local cancelled = {}
			local cancel = world.scheduler.cancel
			world.scheduler.cancel = function(timer) cancelled[timer] = (cancelled[timer] or 0) + 1; return cancel(timer) end
			world.system1.busy = true
			world.type(SENTENCE)
			world.pause()
			local _, wait = next(world.scheduler.pending)
			helpers.assert_nil(cancelled[wait])
			world.system1.busy = false
			world.scheduler.test.advance(5)
			helpers.assert_eq(#world.system1.chats, 1)
			helpers.assert_eq(cancelled[wait], 1)
		end)
	end)

	helpers.it("a configuration change while the pause is being armed arms none", function()
		for index, close in ipairs({
			function(world) world.engine.acquire_configuration({ pending = function() return false end }) end,
			function(world) world.engine.shutdown_runtime() end,
		}) do
			with_engine({ mode = "auto" }, function(world)
				world.on_config = function() world.on_config = nil; close(world) end
				world.type(SENTENCE)
				helpers.assert_eq(world.scheduler.activeCount(), 0, "case " .. index)
			end)
		end
	end)

	helpers.it("no finished, cancelled or failed timer holds up a configuration change", function()
		local owner = { pending = function() return false end }
		local function settled(world, text)
			helpers.assert_true(world.engine.acquire_configuration(owner))
			helpers.assert_not_nil(world.engine.configuration_snapshot(owner), text)
			helpers.assert_true(world.engine.release_configuration(owner))
		end
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			helpers.assert_true(world.engine.acquire_configuration(owner))
			helpers.assert_nil(world.engine.configuration_snapshot(owner), "an armed pause does")
			helpers.assert_true(world.engine.release_configuration(owner))
			world.engine.withdraw()
			settled(world, "a cancelled pause")
			world.system1.busy = true
			world.type("court")
			world.pause()
			settled(world, "a pause that asked nothing")
			world.type(SENTENCE)
			world.pause()
			world.engine.withdraw()
			settled(world, "a cancelled wait")
			world.type(SENTENCE)
			world.pause()
			world.system1.busy = false
			world.scheduler.test.advance(5)
			helpers.assert_eq(#world.system1.chats, 1)
			world.system1.chats[1].on_done("INTENT: none\nPROBABILITY: 1")
			settled(world, "a wait that sent its request")
			world.scheduler.after = function() return { armed = false } end
			world.type(SENTENCE)
			settled(world, "a pause that could not be armed")
		end)
		with_engine({ mode = "auto" }, function(world)
			world.system1.busy = true
			world.type(SENTENCE)
			world.scheduler.after = function() return { armed = false } end
			world.pause()
			settled(world, "a wait that could not be armed")
		end)
	end)
end)

helpers.describe("engine agent: the pause that wakes the automatic mode, part 4", function()
	helpers.it("a scheduler that cannot arm or fires at once leaves no pause and says so", function()
		for index, after in ipairs({
			function() return nil end, function() return { armed = false } end,
			function(_, fn) fn(); return { armed = true } end, function() return "handle" end,
		}) do
			with_engine({ mode = "auto" }, function(world)
				world.scheduler.after = after
				world.type(SENTENCE)
				helpers.assert_eq(#world.system1.chats, 0, "case " .. index)
				helpers.assert_true(world.logged("error: The agent's typing pause could not be armed"), "case " .. index)
				local notices = #world.logs
				world.engine.drop_agent_triage("check")
				helpers.assert_eq(#world.logs, notices)
			end)
		end
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			helpers.assert_eq(world.logged("could not be armed"), false)
		end)
	end)

	helpers.it("retires an unarmed pause through the scheduler that made it", function()
		with_engine({ mode = "auto" }, function(world)
			local handle, cancelled = { armed = false }, {}
			world.scheduler.after = function() return handle end
			world.scheduler.cancel = function(timer) cancelled[#cancelled + 1] = timer; return true end
			world.type(SENTENCE)
			helpers.assert_eq(#cancelled, 1)
			helpers.assert_eq(cancelled[1], handle)
		end)
	end)
end)

helpers.describe("engine agent: the sentence it triages", function()
	helpers.it("sends System 1 the trimmed sentence and its application's window", function()
		with_engine({ mode = "auto" }, function(world)
			world.type("Bonjour. " .. SENTENCE .. " ")
			world.pause()
			local chat = world.system1.chats[1]
			helpers.assert_eq(chat.target, "t1")
			helpers.assert_eq(chat.model, "fast")
			helpers.assert_eq(#chat.messages, 2)
			helpers.assert_eq(chat.messages[1].role, "system")
			helpers.assert_eq(chat.messages[1].content, Agent.system1_prompt(world.config, { app = "Mail", tools = world.tools }))
			helpers.assert_eq(chat.messages[2].role, "user")
			helpers.assert_eq(chat.messages[2].content, SENTENCE)
			helpers.assert_eq(chat.opts.max_tokens, world.config.system1.max_tokens)
			helpers.assert_eq(chat.opts.verify_local_model, true)
			helpers.assert_nil(chat.opts.runtime_response)
			helpers.assert_eq(world.checked_app, "mailer")
			helpers.assert_eq(world.tools_config, world.config)
			helpers.assert_true(world.logged("Agent triage sent", "chat, 16 char(s)"))
			helpers.assert_nil(world.shown, "a triage shows nothing")
		end)
	end)

	helpers.it("counts characters, not bytes, against the minimum length", function()
		with_engine({ mode = "auto" }, function(world)
			helpers.assert_eq(world.config.system1.min_chars, 12)
			world.type("été été été")
			world.pause()
			helpers.assert_eq(#world.system1.chats, 0, "11 characters in 17 bytes")
			world.type("été été étés")
			world.pause()
			helpers.assert_eq(#world.system1.chats, 1, "12 characters")
		end)
	end)

	helpers.it("an excluded application, a secure field or a system that cannot answer stops it", function()
		local cases = {
			function(world) world.excluded.mailer = true end, function(world) world.secure = true end,
			function(world) world.targets.system1 = nil end, function(world) world.targets.system2 = nil end,
			function(world) world.paused = true end, function(world) world.mode = "action" end,
			function(world) world.config = nil end,
		}
		for index, block in ipairs(cases) do
			with_engine({ mode = "auto" }, function(world)
				world.type(SENTENCE)
				local config = world.config
				block(world)
				world.scheduler.test.advance(config.system1.pause_ms / 1000)
				helpers.assert_eq(#world.system1.chats, 0, "case " .. index)
				helpers.assert_eq(#world.notices, 0, "the automatic mode asks nothing of the user")
				if index == 5 or index == 6 then helpers.assert_nil(world.checked_app, "blocked before any look") end
			end)
		end
		with_engine({ mode = "auto" }, function(world)
			world.targets.system1, world.reasons.system1 = nil, "no key"
			world.type(SENTENCE)
			world.pause()
			helpers.assert_true(world.logged("System 1 (no key) or System 2 (ready)"))
		end)
		with_engine({ mode = "auto" }, function(world)
			world.targets.system2, world.reasons.system2 = nil, "no key"
			world.type(SENTENCE)
			world.pause()
			helpers.assert_true(world.logged("System 1 (ready) or System 2 (no key)"))
		end)
	end)

	helpers.it("a paused engine is not asked for the agent's mode", function()
		with_engine({ mode = "auto" }, function(world)
			world.type(SENTENCE)
			world.paused = true
			local reads = world.mode_reads
			world.pause()
			helpers.assert_eq(world.mode_reads, reads)
		end)
	end)
end)

helpers.describe("engine agent: the sentence it triages, part 2", function()
	helpers.it("a keystroke received while the systems are read asks nothing", function()
		with_engine({ mode = "auto" }, function(world)
			world.on_target = function(system)
				if system == "system2" then world.on_target = nil; world.engine.withdraw() end
			end
			world.type(SENTENCE)
			world.pause()
			helpers.assert_eq(#world.system1.chats, 0)
			world.type(SENTENCE)
			world.pause()
			helpers.assert_eq(#world.system1.chats, 1, "and the sentence was not counted as triaged")
		end)
	end)

	helpers.it("remembers the last 32 sentences and asks again about an older one", function()
		with_engine({ mode = "auto", prefs = { ["llm.trigger.min_request_interval_ms"] = 0 } }, function(world)
			local function triage(index)
				world.type(string.format("Phrase numero %02d", index))
				world.pause()
				return #world.system1.chats
			end
			for index = 1, 32 do helpers.assert_eq(triage(index), index) end
			helpers.assert_eq(triage(1), 32, "the oldest of 32 is still remembered")
			helpers.assert_eq(triage(32), 32)
			helpers.assert_eq(triage(33), 33)
			helpers.assert_eq(triage(2), 33, "one more forgets only the oldest")
			helpers.assert_eq(triage(1), 34)
		end)
	end)

	helpers.it("a Jev System 1 answers its typed question instead of a chat", function()
		with_engine({ mode = "auto" }, function(world)
			world.targets.system1.decision = true
			world.type(SENTENCE)
			world.pause()
			helpers.assert_eq(#world.system1.chats, 0)
			local decision = world.system1.decisions[1]
			helpers.assert_eq(decision.target, "t1")
			helpers.assert_eq(decision.state, "App: Mail\nText: " .. SENTENCE)
			helpers.assert_eq(decision.questions.intent.type, "choice")
			helpers.assert_true(world.logged("Agent triage sent", "Jev decision"))
			decision.on_done({ intent = { choice = "mail", probabilities = { mail = 0.9 } } })
			world.scheduler.test.advance(1)
			helpers.assert_eq(#world.system2.chats, 1, "a confident decision wakes System 2")
		end)
		with_engine({ mode = "auto" }, function(world)
			world.targets.system1.decision = true
			world.type(SENTENCE)
			world.pause()
			world.system1.decisions[1].on_done(nil, "HTTP 500")
			world.scheduler.test.advance(1)
			helpers.assert_eq(#world.system2.chats, 0)
			helpers.assert_true(world.logged("Agent triage failed: HTTP 500"))
			helpers.assert_eq(world.logged("Agent triage unreadable"), false)
		end)
	end)

	helpers.it("a managed Ollama System 1 carries its runtime receipt", function()
		with_engine({ mode = "auto" }, function(world)
			world.targets.system1.kind = "ollama"
			world.type(SENTENCE)
			world.pause()
			helpers.assert_eq(type(world.system1.chats[1].opts.runtime_response), "table")
		end)
	end)
end)
