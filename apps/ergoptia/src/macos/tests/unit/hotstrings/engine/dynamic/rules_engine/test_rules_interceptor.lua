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

local STAR = "\u{2605}"

--- Loads the rules engine over a recording keymap and desktop.
local function world(options)
	options = options or {}
	local w = { calls = {}, errors = {}, runs = 0, lang = { [true] = true, [false] = true }, asked = {},
		sections = {}, injected = {}, typed = {}, metrics = {}, delay_args = {} }
	local logger = helpers.make_logger_stub()
	logger.error = function(_, format, ...) w.errors[#w.errors + 1] = string.format(format, ...) end
	local function note(...) w.calls[#w.calls + 1] = table.concat({ ... }, ":") end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["hotstrings.engine.expander.utils"] = options.utils == false and {} or {
		emit_text = function(text) w.typed[#w.typed + 1] = text return "emitted", text end }
	package.loaded["metrics.engine"] = options.no_metrics and {} or {
		log_private_hotstring = function(trigger, text) w.metrics[#w.metrics + 1] = trigger .. "=" .. text end,
		notify_synthetic = function(...) w.notified = table.pack(...) end,
	}
	package.loaded["platform.input.synthetic_input"] = {
		emit_key_strokes = function(text) w.typed[#w.typed + 1] = "raw:" .. text return options.strokes ~= false end,
		emit_key_stroke = function(_, key) note(key) return options.stroke ~= false end,
	}
	package.loaded["hotstrings.engine.expander.language_filter"] = {
		runs = function(personal) w.asked[#w.asked + 1] = personal return w.lang[personal] end }
	package.loaded["hotstrings.engine.catalogue.app_scope"] = {
		is_personal_rule = function(section) return section == "personal" end }
	package.loaded["layouts.engine.layers.terminators"] = {
		matches_magic_event = function(char, trigger) return char == trigger end }
	package.loaded["diagnostics.engine.hid_diagnostic_mailbox"] = {
		report_resolver_failure = function(rule) w.reported = rule.section return true end }
	package.loaded["hotstrings.engine.dynamic.user_code"] = {
		request = function(buffer) w.requested = buffer return w.user_answer end,
		preview = function(buffer) w.previewed = buffer return w.user_preview end,
	}
	package.loaded["core.i18n.engine.locale"] = { get = function() return "" end }
	package.loaded["menu.engine.manifest_menu"] = { get_dynamic_hotstring_families = function() return {} end }
	package.loaded["hotstrings.engine.dynamic.core"] = nil
	package.loaded["hotstrings.engine.dynamic.rules_engine"] = nil
	package.loaded["hotstrings.engine.dynamic.resolution_owner"] = nil
	w.shared = require("hotstrings.engine.dynamic.core")
	w.engine = require("hotstrings.engine.dynamic.rules_engine")

	local keymap = {
		group_enabled = true,
		invalidate_hotstring_preview = function() return true end,
		registry_transaction = function(_, fn) return fn() end,
		register_lua_group = function() end, set_group_context = function() end, add = function() end,
		sort_mappings = function() end, set_post_load_hook = function() end,
		register_interceptor = function(fn) w.intercept = fn end,
		register_preview_provider = function(fn) w.preview = fn end,
		is_group_enabled = function() return w.keymap.group_enabled end,
		is_section_enabled = function(_, section) return w.sections[section] ~= false end,
		dynamic_rule_within_delay = function(section, elapsed)
			w.delay_args[#w.delay_args + 1] = { section, elapsed }
			return options.expired ~= true
		end,
		owns_visible_magic_action = function(token, buffer) w.lease = { token, buffer } return w.lease_answer end,
		inject_dynamic = function(n_back, result, emit, source, private)
			w.injected[#w.injected + 1] = { n_back = n_back, result = result, source = source, private = private,
				emitted = table.pack(emit()) }
			if options.reject then return false end
			return true
		end,
		suppress_rescan = function() note("suppress") end,
		arm_synthetic = function(n_back, result) note("arm", n_back, result) return "tx" end,
		with_synthetic_transaction = function(tx, fn) note("with", tx) return fn() end,
		finish_synthetic = function(tx) note("finish", tx) if options.close == "throw" then error("close broke", 0) end end,
		cancel_synthetic = function(tx) note("cancel", tx) if options.close == "throw" then error("close broke", 0) end end,
	}
	for _, name in ipairs(options.without or {}) do keymap[name] = nil end
	w.keymap = keymap
	assert(w.engine.start(keymap) == true)
	--- A rule with a counted resolver.
	function w.rule(suffix, section, result)
		assert(w.engine.add_rule(suffix, section, function() w.runs = w.runs + 1 return result or "RESULT" end))
	end
	--- Presses the magic key after `buffer`.
	function w.press(buffer, ctx)
		local event = { getFlags = function() return {} end, getCharacters = function() return STAR end }
		if ctx == false then return w.intercept(event, buffer, nil) end
		return w.intercept(event, buffer, ctx or { chars = STAR, flags = {} })
	end
	return w
end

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
		local w = world(options)
		w.rule("ab", "mine", "XY")
		return w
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
