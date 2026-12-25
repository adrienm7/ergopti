--- tests/unit/hotstrings/engine/dynamic/rules_engine/test_rules_interceptor.lua

--- ==============================================================================
--- MODULE: Dynamic Rules Interceptor And Preview
--- DESCRIPTION:
--- What the magic key does after a dynamic suffix: which keystrokes are left
--- alone, what is injected and recorded, what happens when the replacement is
--- refused, how the advertised tooltip result is reused and how the fallback
--- without a replacement primitive behaves.
--- ==============================================================================

local helpers = require("tests.helpers")

local World = require("tests.support.hotstrings.rules_interceptor_world")

local STAR = World.STAR
local world = World.world


helpers.describe("dynamic rules: the magic key (dynamic-rules-key)", function()
	helpers.it("replaces the suffix privately and records it (dynamic-rules-key)", function()
		local w = world()
		w.rule("éé", "mine", "0612")
		helpers.assert_eq(w.press("xéé"), "consume")
		local injected = w.injected[1]
		helpers.assert_eq(injected.n_back, 2, "characters, not bytes")
		helpers.assert_eq(injected.result, "0612")
		helpers.assert_eq(injected.source, "dynamic")
		helpers.assert_eq(injected.private, true)
		helpers.assert_eq(injected.emitted[1], "emitted")
		helpers.assert_eq(injected.emitted[2], "0612")
		helpers.assert_eq(w.typed[1], "0612")
		helpers.assert_eq(w.metrics[1], "éé" .. STAR .. "=0612")
		helpers.assert_eq(#w.errors, 0)
		helpers.assert_eq(w.press("éé"), "consume", "the next press is admitted again")
	end)

	helpers.it("reads flags and characters from the event without a context (dynamic-rules-key)", function()
		local w = world()
		w.rule("zz", "mine")
		helpers.assert_eq(w.press("zz", false), "consume")
		local asked
		local event = { getFlags = function() return { cmd = true } end,
			getCharacters = function() error("not read with a modifier") end }
		helpers.assert_eq(w.intercept(event, "zz", nil), nil)
		event = { getFlags = function() return {} end, getCharacters = function(_, raw) asked = raw return nil end }
		helpers.assert_eq(w.intercept(event, "zz", nil), nil, "no character is not the magic key")
		helpers.assert_eq(asked, false)
	end)

	helpers.it("leaves shortcuts, other keys and a switched-off group alone (dynamic-rules-key)", function()
		local w = world()
		w.rule("zz", "mine")
		helpers.assert_eq(w.press("zz", { chars = STAR, flags = { cmd = true } }), nil)
		helpers.assert_eq(w.press("zz", { chars = STAR, flags = { ctrl = true } }), nil)
		helpers.assert_eq(w.press("zz", { chars = "a", flags = {} }), nil)
		w.keymap.group_enabled = false
		helpers.assert_eq(w.press("zz"), nil)
		helpers.assert_eq(w.runs, 0)
		helpers.assert_eq(w.requested, nil)
		helpers.assert_eq(w.press(nil), nil)
	end)

	helpers.it("asks the programmable hotstrings only when no rule matches (dynamic-rules-key)", function()
		local w = world()
		helpers.assert_eq(w.press("abc"), nil)
		helpers.assert_eq(w.requested, "abc")
		w.user_answer = true
		helpers.assert_eq(w.press("abd"), "consume")
		helpers.assert_eq(w.press(nil), "consume")
		helpers.assert_eq(w.requested, "")
		w.lang[true] = false
		w.requested = nil
		helpers.assert_eq(w.press("abc"), nil)
		helpers.assert_eq(w.requested, nil, "an application without hotstrings runs no user code")
	end)

	helpers.it("honours the section switch and the application scope of each rule (dynamic-rules-key)", function()
		local w = world()
		w.rule("zz", "mine")
		w.sections.mine = false
		helpers.assert_eq(w.press("zz"), nil)
		w.sections.mine = true
		w.lang[false] = false
		helpers.assert_eq(w.press("zz"), nil)
		helpers.assert_eq(w.runs, 0)
		w.rule("yy", "personal")
		helpers.assert_eq(w.press("yy"), "consume", "a personal rule follows the personal scope")
		local open = world({ without = { "is_section_enabled", "is_group_enabled" } })
		open.rule("zz", "mine")
		helpers.assert_eq(open.press("zz"), "consume")
	end)
end)

helpers.describe("dynamic rules: the magic key, part 2 (dynamic-rules-key)", function()
	helpers.it("lets the key through when the rule's delay expired (dynamic-rules-key)", function()
		local w = world({ expired = true })
		w.rule("zz", "mine")
		helpers.assert_eq(w.press("zz", { chars = STAR, flags = {}, elapsed = 7 }), nil)
		helpers.assert_eq(w.delay_args[1][1], "mine")
		helpers.assert_eq(w.delay_args[1][2], 7)
		helpers.assert_eq(#w.injected, 0)
		helpers.assert_eq(w.requested, nil)
	end)

	helpers.it("keeps the key and records nothing when the replacement is refused (dynamic-rules-key)", function()
		local w = world({ reject = true })
		w.rule("zz", "mine")
		helpers.assert_eq(w.press("zz"), nil)
		helpers.assert_eq(#w.metrics, 0)
		helpers.assert_true(w.errors[1]:find("Dynamic rule injection failed", 1, true) ~= nil, w.errors[1])
		helpers.assert_true(w.errors[1]:find("rejected the dynamic replacement", 1, true) ~= nil, w.errors[1])
		helpers.assert_eq(w.press("zz"), nil)
		helpers.assert_eq(w.runs, 2, "a failed injection does not leave the engine deaf")
	end)

	helpers.it("types through the synthetic input when the expander helper is missing (dynamic-rules-key)", function()
		local w = world({ utils = false })
		w.rule("zz", "mine", "abc")
		helpers.assert_eq(w.press("zz"), "consume")
		helpers.assert_eq(w.typed[1], "raw:abc")
		helpers.assert_eq(w.injected[1].emitted[1], 3)
		helpers.assert_eq(w.injected[1].emitted[2], "abc")
		local refused = world({ utils = false, strokes = false })
		refused.rule("zz", "mine")
		helpers.assert_eq(refused.press("zz"), nil)
		helpers.assert_true(refused.errors[1]:find("fallback text could not be dispatched", 1, true) ~= nil)
	end)

	helpers.it("works without any statistics (dynamic-rules-key)", function()
		local w = world({ no_metrics = true })
		w.rule("zz", "mine")
		helpers.assert_eq(w.press("zz"), "consume")
		helpers.assert_eq(#w.errors, 0)
	end)

	helpers.it("gives up when the group or the key changes while a rule resolves (dynamic-rules-key)", function()
		local changes = {
			function(w) w.keymap.group_enabled = false end,
			function(w) w.engine.set_trigger_char("!") end,
			function(w) w.sections.mine = false end,
			function(w) w.engine.stop() end,
			function(w) w.engine.add_rule("qq", "mine", function() return "Q" end) end,
		}
		for index, change in ipairs(changes) do
			local w = world()
			assert(w.engine.add_rule("zz", "mine", function() change(w) return "R" end))
			helpers.assert_eq(w.press("zz"), nil, "change " .. index)
			helpers.assert_eq(#w.injected, 0, "change " .. index)
			helpers.assert_eq(w.requested, nil, "change " .. index)
		end
	end)

	helpers.it("reports a failing resolver through the mailbox (dynamic-rules-key)", function()
		local w = world()
		assert(w.engine.add_rule("zz", "mine", function() error("secret") end))
		helpers.assert_eq(w.press("zz"), nil)
		helpers.assert_eq(w.reported, "mine")
	end)
end)

helpers.describe("dynamic rules: the advertised result (dynamic-rules-preview)", function()
	helpers.it("advertises the result and types exactly what was shown, once (dynamic-rules-preview)", function()
		local w = world()
		w.rule("zz", "mine")
		local shown, token = w.preview("zz")
		helpers.assert_eq(shown, "RESULT")
		helpers.assert_eq(type(token), "table")
		w.lease_answer = true
		helpers.assert_eq(w.press("zz"), "consume")
		helpers.assert_eq(w.lease[1], token)
		helpers.assert_eq(w.lease[2], "zz")
		helpers.assert_eq(w.runs, 1, "the shown value is the typed value")
		helpers.assert_eq(w.press("zz"), "consume")
		helpers.assert_eq(w.runs, 2, "the lease is single use")
	end)

	helpers.it("resolves again when the tooltip is not on screen or the buffer moved (dynamic-rules-preview)", function()
		for _, case in ipairs({ { false, "zz" }, { "yes", "zz" }, { true, "azz" } }) do
			local w = world()
			w.rule("zz", "mine")
			w.preview("zz")
			w.lease_answer = case[1]
			helpers.assert_eq(w.press(case[2]), "consume")
			helpers.assert_eq(w.runs, 2)
		end
		local none = world({ without = { "owns_visible_magic_action" } })
		none.rule("zz", "mine")
		none.preview("zz")
		none.press("zz")
		helpers.assert_eq(none.runs, 2)
		local broken = world()
		broken.rule("zz", "mine")
		broken.preview("zz")
		broken.keymap.owns_visible_magic_action = function() error("lease broke", 0) end
		helpers.assert_eq(broken.press("zz"), "consume")
		helpers.assert_eq(broken.runs, 2)
		helpers.assert_true(broken.errors[1]:find("lease check failed: lease broke", 1, true) ~= nil)
	end)

	helpers.it("any other keystroke drops the advertised result (dynamic-rules-preview)", function()
		local strokes = { { chars = "a", flags = {} }, { chars = STAR, flags = { cmd = true } } }
		for _, stroke in ipairs(strokes) do
			local w = world()
			w.rule("zz", "mine")
			w.preview("zz")
			w.press("zz", stroke)
			w.lease_answer = true
			w.press("zz")
			helpers.assert_eq(w.runs, 2)
		end
		local off = world()
		off.rule("zz", "mine")
		off.preview("zz")
		off.keymap.group_enabled = false
		off.press("zz")
		off.keymap.group_enabled = true
		off.lease_answer = true
		off.press("zz")
		helpers.assert_eq(off.runs, 2)
	end)

	helpers.it("drops the advertised result when the magic key changes (dynamic-rules-preview)", function()
		local w = world()
		w.rule("zz", "mine")
		w.preview("zz")
		w.engine.set_trigger_char("!")
		w.lease_answer = true
		helpers.assert_eq(w.press("zz", { chars = "!", flags = {} }), "consume")
		helpers.assert_eq(w.runs, 2)
	end)
end)

helpers.describe("dynamic rules: the advertised result, part 2 (dynamic-rules-preview)", function()
	helpers.it("does not type a shown result whose section was switched off (dynamic-rules-preview)", function()
		local w = world()
		w.rule("zz", "mine")
		w.preview("zz")
		w.lease_answer = true
		w.sections.mine = false
		helpers.assert_eq(w.press("zz"), nil)
		helpers.assert_eq(#w.injected, 0)
	end)

	helpers.it("rechecks the word boundary of a shown built-in rule (dynamic-rules-preview)", function()
		local w = world()
		local shown = w.preview("td", true)
		helpers.assert_true(type(shown) == "string" and shown:match("^%d%d%d%d_%d%d_%d%d$") ~= nil)
		w.lease_answer = true
		helpers.assert_eq(w.press("td", { chars = STAR, flags = {}, start_is_word_boundary = false }), nil)
		helpers.assert_eq(#w.injected, 0)
		w.preview("td", true)
		helpers.assert_eq(w.press("td", { chars = STAR, flags = {}, start_is_word_boundary = true }), "consume")
		helpers.assert_eq(w.injected[1].result, shown)
		helpers.assert_eq(w.preview("atd", true), nil)
	end)

	helpers.it("previews nothing when the group or the application is off (dynamic-rules-preview)", function()
		local w = world()
		w.rule("zz", "mine")
		w.keymap.group_enabled = false
		helpers.assert_eq(w.preview("zz"), nil)
		helpers.assert_eq(w.runs, 0)
		w.keymap.group_enabled = true
		w.user_preview = "declared"
		w.lang[true] = false
		helpers.assert_eq(w.preview("abc"), nil)
		helpers.assert_eq(w.previewed, nil)
		w.lang[true] = true
		local shown = w.preview("abc")
		helpers.assert_eq(shown.text, "declared")
		helpers.assert_eq(shown.literal, true)
		helpers.assert_eq(w.previewed, "abc")
		w.user_preview = nil
		helpers.assert_eq(w.preview("abc"), nil)
	end)

	helpers.it("previews nothing when the rule changes its owner while resolving (dynamic-rules-preview)", function()
		local w = world()
		assert(w.engine.add_rule("zz", "mine", function() w.engine.set_trigger_char("!") return "R" end))
		helpers.assert_eq(w.preview("zz"), nil)
	end)
end)

helpers.describe("dynamic rules: typing without a replacement primitive (dynamic-rules-fallback)", function()
	local function fallback(options)
		options = options or {}
		options.without = options.without or {}
		options.without[#options.without + 1] = "inject_dynamic"
		local ready = world(options)
		ready.rule("ab", "mine", "XY")
		return ready
	end

	helpers.it("erases the suffix and types in one owned transaction (dynamic-rules-fallback)", function()
		local w = fallback()
		helpers.assert_eq(w.press("ab"), "consume")
		helpers.assert_eq(table.concat(w.calls, ","), "suppress,arm:2:XY,with:tx,delete,delete,finish:tx")
		helpers.assert_eq(w.typed[1], "XY")
		helpers.assert_eq(w.notified[1], "XY")
		helpers.assert_eq(w.notified[2], "hotstring")
		helpers.assert_eq(w.notified[3], 2)
		helpers.assert_eq(w.notified[4], "dynamic")
		helpers.assert_eq(w.notified[5], nil)
		helpers.assert_eq(w.notified[6], true)
		helpers.assert_eq(w.metrics[1], "ab" .. STAR .. "=XY")
		local bare = fallback({ utils = false, no_metrics = true, without = { "suppress_rescan" } })
		helpers.assert_eq(bare.press("ab"), "consume")
		helpers.assert_eq(bare.typed[1], "raw:XY")
	end)

	helpers.it("cancels the whole transaction when typing fails (dynamic-rules-fallback)", function()
		for _, case in ipairs({ { { stroke = false }, "fallback Backspace could not be dispatched" },
			{ { utils = false, strokes = false }, "fallback text could not be dispatched" } }) do
			local w = fallback(case[1])
			helpers.assert_eq(w.press("ab"), nil)
			helpers.assert_eq(w.calls[#w.calls], "cancel:tx")
			helpers.assert_true(w.errors[1]:find(case[2], 1, true) ~= nil, w.errors[1])
			helpers.assert_eq(#w.metrics, 0)
		end
	end)

	helpers.it("reports a transaction that cannot be closed (dynamic-rules-fallback)", function()
		local w = fallback({ close = "throw" })
		helpers.assert_eq(w.press("ab"), nil)
		helpers.assert_true(w.errors[1]:find("close failed: close broke (emission: ok)", 1, true) ~= nil, w.errors[1])
		local both = fallback({ close = "throw", stroke = false })
		both.press("ab")
		helpers.assert_true(both.errors[1]:find("Backspace", 1, true) ~= nil, both.errors[1])
		helpers.assert_true(both.errors[1]:find("close broke", 1, true) ~= nil)
	end)

	helpers.it("refuses a keymap without the whole synthetic transaction (dynamic-rules-fallback)", function()
		for _, name in ipairs({ "arm_synthetic", "with_synthetic_transaction", "finish_synthetic", "cancel_synthetic" }) do
			local w = fallback({ without = { name } })
			helpers.assert_eq(w.press("ab"), nil, name)
			helpers.assert_eq(#w.typed, 0, name)
			helpers.assert_true(w.errors[1]:find("synthetic-transaction API", 1, true) ~= nil, w.errors[1])
		end
	end)
end)
