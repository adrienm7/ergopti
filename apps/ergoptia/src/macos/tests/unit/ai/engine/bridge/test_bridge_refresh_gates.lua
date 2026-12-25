--- tests/unit/ai/engine/bridge/test_bridge_refresh_gates.lua

--- ==============================================================================
--- MODULE: What one preview refresh asks, and when it stops early
--- DESCRIPTION:
--- Before any row exists a refresh warns the agent, cancels the running
--- prediction, asks the providers, then the expander. These tests pin the order,
--- the arguments and every reason not to go further.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bridge_refresh_fixture")


helpers.describe("private context", function()
	helpers.it("refuses to forget a context before the bridge is initialised", function()
		Fixture.with({ uninitialised = true }, function(world)
			local ok, failure = pcall(function() world.bridge.mark_private_context("abc") end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(failure, "keymap LLM bridge is not initialised")
			helpers.assert_contains(failure, "test_bridge_refresh_gates", "the error points at the caller")
			helpers.assert_eq(#world.logged("error", "'mark_private_context' called before M.init()"), 1)
		end)
	end)

	helpers.it("refuses a buffer that is not text and keeps the context", function()
		Fixture.with(nil, function(world)
			local ok, failure = pcall(function() world.bridge.mark_private_context(nil) end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(failure, "private context buffer must be a string")
			helpers.assert_contains(failure, "test_bridge_refresh_gates", "the error points at the caller")
			helpers.assert_nil(world.state.llm_private_mark)
			helpers.assert_eq(world.state.llm_buffer, "one word ")
		end)
	end)

	helpers.it("remembers the buffer and empties the AI context", function()
		Fixture.with(nil, function(world)
			world.bridge.mark_private_context("FR76 1234")
			helpers.assert_eq(world.state.llm_private_mark, "FR76 1234")
			helpers.assert_eq(world.state.llm_buffer, "")
			helpers.assert_eq(world.logged("debug", ""), { "Private expansion — AI typing context forgotten." })
		end)
	end)
end)


helpers.describe("preview refresh: before anything is resolved", function()
	helpers.it("does nothing but report when the bridge is not initialised", function()
		Fixture.with({ uninitialised = true }, function(world)
			world.bridge.update_preview("word")
			helpers.assert_eq(#world.logged("error", "'update_preview' called before M.init()"), 1)
			helpers.assert_eq(#world.observed, 0)
			helpers.assert_eq(#world.calls, 0)
		end)
	end)

	helpers.it("shows the agent the AI context, not the short hotstring buffer", function()
		Fixture.with({ ai_text = "a longer sentence " }, function(world)
			world.type("sentence ")
			helpers.assert_eq(world.observed, { "a longer sentence " })
		end)
	end)

	helpers.it("contains an agent failure and still resolves the hotstring", function()
		Fixture.with({ agent = function() error("agent down", 0) end }, function(world)
			world.type("word")
			local errors = world.logged("error", "Agent typing observer raised: agent down")
			helpers.assert_eq(#errors, 1)
			helpers.assert_contains(errors[1], "traceback")
			helpers.assert_eq(world.resolved, { "word" })
		end)
	end)
end)


helpers.describe("preview refresh: the running prediction", function()
	helpers.it("cancels the running prediction only while the AI is on and safe", function()
		for _, case in ipairs({
			{ enabled = true, stops = 1 }, { enabled = false, stops = 0 },
			{ enabled = true, quarantined = true, stops = 0 },
		}) do
			Fixture.with({ llm_enabled = case.enabled }, function(world)
				if case.quarantined then world.epoch = {} end
				world.type("word")
				helpers.assert_eq(world.count("stop_timer"), case.stops)
				helpers.assert_eq(world.logged("error", ""), {})
				helpers.assert_eq(world.armed(), case.stops == 1 and "word_end/0" or "")
			end)
		end
	end)

	helpers.it("reports a cancellation that did not commit and arms nothing behind it", function()
		for _, case in ipairs({
			{ script = false, text = "result: false" },
			{ script = function() error("stream stuck", 0) end, text = "result: stream stuck" },
		}) do
			Fixture.with({ llm_enabled = true, engine = { stop_timer = case.script } }, function(world)
				world.type("word")
				local errors = world.logged("error", "LLM timer/stream cancellation did not commit")
				helpers.assert_eq(#errors, 1)
				helpers.assert_contains(errors[1], case.text)
				helpers.assert_eq(world.resolved, { "word" }, "hotstring previews stay available")
				helpers.assert_eq(world.armed(), "")
			end)
		end
	end)
end)


helpers.describe("preview refresh: when it goes on to resolve", function()
	helpers.it("clears the predictions without a buffer", function()
		Fixture.with({ llm_enabled = true }, function(world)
			world.bridge.update_preview(nil)
			helpers.assert_eq(world.count("reset"), 1)
			helpers.assert_eq(world.resolved, {})
			helpers.assert_eq(world.armed(), "")
			helpers.assert_eq(world.logged("debug", ""), { "Empty buffer — predictions cleared." })
		end)
	end)

	helpers.it("resolves for any of the three surfaces and for none of them stops at the reset", function()
		for _, case in ipairs({
			{ star = true }, { autocorrect = true }, { llm = true }, {},
		}) do
			local asked = 0
			Fixture.with({ llm_enabled = case.llm == true,
				keymap = { preview_star_enabled = case.star == true,
					preview_autocorrect_enabled = case.autocorrect == true },
				state = { preview_providers = { function() asked = asked + 1; return nil end } } }, function(world)
				world.type("word")
				local wanted = (case.star or case.autocorrect or case.llm) and 1 or 0
				helpers.assert_eq(#world.resolved, wanted)
				helpers.assert_eq(asked, wanted)
				helpers.assert_eq(world.count("reset"), 1)
			end)
		end
	end)

	helpers.it("times the providers, the resolution and the whole refresh apart", function()
		Fixture.with(nil, function(world)
			world.type("word")
			helpers.assert_eq(world.phases, { "preview.providers@2", "preview.resolve@3", "preview.total@1" })
		end)
	end)
end)


helpers.describe("preview refresh: the engine's suppression window", function()
	helpers.it("resolves nothing before the window ends and resolves at its last instant", function()
		for _, case in ipairs({ { ends = 100.25, resolved = 0 }, { ends = 100, resolved = 1 } }) do
			Fixture.with({ state = { no_rescan_until = case.ends } }, function(world)
				world.type("word")
				helpers.assert_eq(#world.resolved, case.resolved)
				helpers.assert_eq(world.logged("debug", "engine suppressed"), case.resolved == 0
					and { "Preview: static mappings skipped — engine suppressed for 0.250s more." } or {})
			end)
		end
	end)

	helpers.it("reads a state that never expanded as open, from the first instant of the clock", function()
		Fixture.with({ now = 0 }, function(world)
			world.state.no_rescan_until = nil
			world.type("word")
			helpers.assert_eq(world.resolved, { "word" })
		end)
	end)

	helpers.it("leaves the providers out of the window", function()
		Fixture.with({ state = { no_rescan_until = 200, preview_providers = { function() return "given" end } } },
			function(world)
				world.type("word")
				world.tick()
				helpers.assert_eq(world.rows()[1].text, "given")
			end)
	end)
end)


helpers.describe("preview refresh: the providers", function()
	helpers.it("asks them in order with the buffer and its boundary until one answers", function()
		local asked = {}
		local function provider(name, result)
			return function(buffer, at_word_start)
				asked[#asked + 1] = name .. ":" .. buffer .. ":" .. tostring(at_word_start)
				return result
			end
		end
		Fixture.with({ resolution = Fixture.ledger({ Fixture.action("star", "engine") }),
			state = { start_is_word_boundary = false, preview_providers = {
				provider("first", nil), provider("second", false), provider("third", "claimed"),
				provider("fourth", "late") } } }, function(world)
			world.type("word")
			world.tick()
			helpers.assert_eq(asked, { "first:word:false", "second:word:false", "third:word:false" })
			helpers.assert_eq(world.resolved, {}, "a claimed key never reaches the static engine")
			helpers.assert_eq(#world.rows(), 1)
			helpers.assert_eq(world.rows()[1].text, "claimed")
			helpers.assert_eq(world.logged("error", ""), {})
		end)
	end)

	helpers.it("names a raising provider by its position and asks the next one", function()
		Fixture.with({ state = { preview_providers = {
			function() return nil end, function() error("broken") end, function() return "claimed" end } } },
			function(world)
				world.type("word")
				world.tick()
				helpers.assert_eq(world.provider_failures, { 2 })
				helpers.assert_eq(world.rows()[1].text, "claimed")
			end)
	end)

	helpers.it("skips an unusable answer and says what it was", function()
		for _, case in ipairs({ { value = "", kind = "string" }, { value = {}, kind = "table" },
			{ value = { text = 12 }, kind = "number" }, { value = true, kind = "boolean" } }) do
			Fixture.with({ state = { preview_providers = {
				function() return case.value end, function() return "claimed" end } } }, function(world)
				world.type("word")
				world.tick()
				helpers.assert_eq(world.logged("error", ""),
					{ "Preview provider returned an invalid payload (" .. case.kind .. ")." })
				helpers.assert_eq(world.rows()[1].text, "claimed")
			end)
		end
	end)
end)


helpers.describe("preview refresh: what a provider answers", function()
	helpers.it("shows a literal answer as written and any other as the text it types", function()
		for _, case in ipairs({
			{ answer = "a{U+0062}c", shown = "abc" },
			{ answer = { text = "a{U+0062}c" }, shown = "abc" },
			{ answer = { text = "a{U+0062}c", literal = "yes" }, shown = "abc" },
			{ answer = { text = "a{U+0062}c", literal = true }, shown = "a{U+0062}c" },
		}) do
			Fixture.with({ state = { preview_providers = { function() return case.answer end } } }, function(world)
				world.type("word")
				world.tick()
				helpers.assert_eq(world.rows()[1].text, case.shown)
			end)
		end
	end)

	helpers.it("leases the visible row to the provider's own action", function()
		local direct, carried = {}, {}
		for _, case in ipairs({
			{ provider = function() return "text", direct end, token = direct },
			{ provider = function() return { text = "text", action_token = carried } end, token = carried },
			{ provider = function() return { text = "text", action_token = carried }, direct end, token = direct },
		}) do
			Fixture.with({ state = { preview_providers = { case.provider } } }, function(world)
				world.type("word")
				helpers.assert_eq(world.bridge.owns_visible_magic_action(case.token, "word"), false,
					"nothing is promised before the row is drawn")
				world.tick()
				helpers.assert_true(world.rows()[1].lease_token == case.token)
				helpers.assert_eq(world.bridge.owns_visible_magic_action(case.token, "word"), true)
				helpers.assert_eq(world.bridge.owns_visible_magic_action(case.token, "words"), false)
			end)
		end
	end)
end)


helpers.describe("preview refresh: the deadline of an ordinary automatic mapping", function()
	--- Runs one refresh and returns what the gate answered the expander.
	local function gate_answer(state, delay)
		local mapping, answered, asked = {}, nil, nil
		state.mapping_delay_remaining = delay and function(...)
			asked = table.pack(...)
			return delay()
		end or nil
		Fixture.with({ state = state, resolution = function(_, gate)
			answered = table.pack(gate(mapping))
			return nil
		end }, function(world) world.type("word") end)
		if asked then helpers.assert_true(asked[1] == mapping) end
		return answered, asked
	end

	helpers.it("measures from the last key and allows the widest complex-key window", function()
		local answered, asked = gate_answer({ last_key_time = 99.75, COMPLEX_DELAY_MULT = 3 },
			function() return true, 0.5 end)
		helpers.assert_eq(asked[2], 0.25)
		helpers.assert_eq(asked[3], 3)
		helpers.assert_eq(answered[1], true)
		helpers.assert_eq(answered[2], 0.5)
	end)

	helpers.it("counts no time without a last key, or when the clock reads before it", function()
		for _, last_key in ipairs({ false, 100.5 }) do
			local _, asked = gate_answer({ last_key_time = last_key or nil }, function() return true, 0.5 end)
			helpers.assert_eq(asked[2], 0)
			helpers.assert_eq(asked[3], 1, "an absent multiplier stretches nothing")
		end
	end)

	helpers.it("never advertises a mapping with no time left, though the engine still fires it", function()
		local answered = gate_answer({}, function() return true, 0 end)
		helpers.assert_eq(answered[1], false)
		helpers.assert_eq(answered[2], 0)
	end)

	helpers.it("keeps a mapping without deadline and refuses an expired one", function()
		helpers.assert_eq(gate_answer({}, function() return true, nil end)[1], true)
		helpers.assert_eq(gate_answer({}, function() return false, 0.5 end)[1], false)
	end)

	helpers.it("allows every mapping when the state measures no delay", function()
		local answered = gate_answer({}, nil)
		helpers.assert_eq(answered[1], true)
		helpers.assert_nil(answered[2])
	end)
end)

return true
