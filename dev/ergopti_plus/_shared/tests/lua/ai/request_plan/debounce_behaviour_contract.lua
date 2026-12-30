--- _shared/tests/lua/ai/request_plan/debounce_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Request Plan Debounce Behaviour Contract
--- DESCRIPTION:
--- States what the debounce plan promises its drivers: which texts end a word,
--- when a timer is armed, superseded or stale, when a request must wait for the
--- user's minimum interval, and which misuse is refused and blamed on the caller.
--- Every expected delay, token and label is a literal.
--- ==============================================================================

local M = {}
local Debounce = require("ai.engine.request_plan.debounce")

local NAN = 0 / 0
local OWN_LINE = "^[^:]*debounce_behaviour_contract%.lua:%d+: "

--- Creates an enabled plan.
--- @param settings table|nil Settings applied over a 300 ms debounce.
--- @param floor_ms any What the floor port answers, 1000 when left out.
--- @return table plan
local function enabled_plan(settings, floor_ms)
	local plan = Debounce.new(function() return floor_ms or 1000 end)
	plan:configure({ enabled = true, debounce_ms = 300 })
	plan:configure(settings or {})
	return plan
end

--- Registers one case per refused call: each must name its cause and blame its caller.
--- @param helpers table Driver assertions and case registration.
--- @param cases table List of { label, expected fragment, function }.
local function register_refusals(helpers, cases)
	for _, case in ipairs(cases) do
		helpers.it("refuses " .. case[1], function()
			local ok, err = pcall(case[3])
			helpers.assert_eq(ok, false, "the call must raise")
			helpers.assert_contains(tostring(err), case[2])
			helpers.assert_not_nil(tostring(err):match(OWN_LINE), "blames its caller: " .. tostring(err))
		end)
	end
end

--- Registers the word boundary cases.
--- @param helpers table Driver assertions and case registration.
local function run_word_boundary(helpers)
	local cases = {
		{ "an empty text", "", false },
		{ "an unfinished word", "mot", false },
		{ "one letter", "a", false },
		{ "one letter then a space", "a ", true },
		{ "a bare space", " ", false },
		{ "only spaces", "   ", false },
		{ "a word then several boundaries", "mot.  ", true },
		{ "a tab", "mot\t", true },
		{ "a line feed", "mot\n", true },
		{ "a carriage return", "mot\r", true },
		{ "a full stop", "mot.", true },
		{ "a comma", "mot,", true },
		{ "a semicolon", "mot;", true },
		{ "a colon", "mot:", true },
		{ "an exclamation mark", "mot!", true },
		{ "a question mark", "mot?", true },
		{ "a closing parenthesis", "mot)", true },
		{ "a closing bracket", "mot]", true },
		{ "a closing brace", "mot}", true },
		{ "a closing guillemet", "mot»", true },
		{ "an ellipsis", "mot…", true },
		{ "a no-break space", "mot\194\160", true },
		{ "a narrow no-break space", "mot\226\128\175", true },
		{ "an accented letter", "café", false },
		{ "an accented letter then a space", "é ", true },
		{ "an apostrophe", "l'", false },
		{ "a hyphen", "peut-", false },
		{ "an opening parenthesis", "mot (", false },
		{ "only closing guillemets", "»»", false },
		{ "only an ellipsis and a space", "… ", false },
		{ "an emoji", "ok 😀", false },
		{ "an emoji then a space", "😀 ", true },
		{ "a lone continuation byte", "\128", false },
		{ "a truncated character then a space", "\128 ", true },
	}
	for _, case in ipairs(cases) do
		helpers.it("word boundary: " .. case[1], function()
			helpers.assert_eq(Debounce.ends_at_word_boundary(case[2]), case[3])
		end)
	end
end

--- Registers what one input event answers for each setting.
--- @param helpers table Driver assertions and case registration.
local function run_first_event(helpers)
	local arm = function(delay_ms, why) return { { action = "arm", token = 1, delay_ms = delay_ms, why = why } } end
	local skip = function(why) return { { action = "skip", why = why } } end
	local word_end = { cause = "typing", ends_word = true }
	local cases = {
		{ "a word end waits the debounce", {}, word_end, arm(300, "Inactivity") },
		{ "a zero debounce still arms", { debounce_ms = 0 }, word_end, arm(0, "Inactivity") },
		{ "never is off", { debounce_ms = -1 }, word_end, skip("automatic trigger off") },
		{ "any negative debounce is never", { debounce_ms = -0.5 }, word_end, skip("automatic trigger off") },
		{ "a keystroke inside a word arms nothing", {}, { cause = "typing", ends_word = false }, skip("mid-word") },
		{ "an unclassified keystroke arms nothing", {}, { cause = "typing" }, skip("mid-word") },
		{ "an instant word end does not wait", { instant_on_word_end = true }, word_end, arm(0, "Word-end") },
		{ "live mode has its own delay", { live_debounce_ms = 80 }, word_end, arm(80, "Live") },
		{ "live mode overrides never", { debounce_ms = -1, live_debounce_ms = 0 }, word_end, arm(0, "Live") },
		{ "a word end is instant in live mode too", { instant_on_word_end = true, live_debounce_ms = 80 }, word_end,
			arm(0, "Word-end") },
		{ "an explicit trigger waits the debounce", {}, { cause = "explicit_trigger" }, arm(300, "Explicit-trigger") },
		{ "an explicit trigger ignores never", { debounce_ms = -1 }, { cause = "explicit_trigger" },
			arm(0, "Explicit-trigger") },
		{ "an expiry fires at once", {}, { cause = "expiry", ends_word = true }, arm(0, "Hotstring-expiry") },
		{ "an expiry in live mode is named", { live_debounce_ms = 80 }, { cause = "expiry", ends_word = true },
			arm(0, "Live hotstring-expiry") },
		{ "an expiry inside a word is skipped", {}, { cause = "expiry" }, skip("mid-word") },
		{ "an override carries its delay", {}, { cause = "override", delay_ms = 45 }, arm(45, "Override") },
		{ "an override may be immediate", {}, { cause = "override", delay_ms = 0 }, arm(0, "Override") },
		{ "a disabled plan skips", { enabled = false }, word_end, skip("disabled") },
	}
	for _, case in ipairs(cases) do
		helpers.it("input: " .. case[1], function()
			helpers.assert_eq(enabled_plan(case[2]):on_input(case[3]), case[4])
		end)
	end

	helpers.it("a new plan is off until it is enabled", function()
		local plan = Debounce.new(function() return 0 end)
		plan:configure({ debounce_ms = 300 })
		helpers.assert_eq(plan:on_input(word_end), skip("disabled"))
		plan:configure({ enabled = true })
		helpers.assert_eq(plan:on_input(word_end), arm(300, "Inactivity"))
	end)

	helpers.it("live mode turned off gives the debounce back", function()
		local plan = enabled_plan({ live_debounce_ms = 80 })
		plan:configure({ live_debounce_ms = false })
		helpers.assert_eq(plan:on_input(word_end), arm(300, "Inactivity"))
	end)

	helpers.it("the stored value of the never choice is minus one", function()
		helpers.assert_eq(Debounce.NEVER_MS, -1)
	end)
end

--- Registers the life of a timer: superseded, cancelled, fired, stale.
--- @param helpers table Driver assertions and case registration.
local function run_timer(helpers)
	local word_end = { cause = "typing", ends_word = true }

	helpers.it("a second word end supersedes the first timer", function()
		local plan = enabled_plan()
		plan:on_input(word_end)
		helpers.assert_eq(plan:on_input(word_end), {
			{ action = "cancel", token = 1 },
			{ action = "arm", token = 2, delay_ms = 300, why = "Inactivity" },
		})
		helpers.assert_eq(plan:on_timer(1), { { action = "stale", token = 1 } })
		helpers.assert_eq(plan:on_timer(2), { { action = "fire", token = 2, why = "Inactivity" } })
		helpers.assert_eq(plan:on_timer(2), { { action = "stale", token = 2 } }, "a timer fires once")
	end)

	for _, cause in ipairs({ "typing", "expiry" }) do
		helpers.it("a mid-word " .. cause .. " withdraws the armed timer", function()
			local plan = enabled_plan()
			plan:on_input(word_end)
			helpers.assert_eq(plan:on_input({ cause = cause, ends_word = false }), {
				{ action = "cancel", token = 1 },
				{ action = "skip", why = "mid-word" },
			})
			helpers.assert_eq(plan:on_timer(1), { { action = "stale", token = 1 } })
		end)
	end

	helpers.it("a cancel withdraws the timer once", function()
		local plan = enabled_plan()
		helpers.assert_eq(plan:on_cancel(), {}, "nothing is pending")
		plan:on_input(word_end)
		helpers.assert_eq(plan:on_cancel(), { { action = "cancel", token = 1 } })
		helpers.assert_eq(plan:on_cancel(), {}, "it was already withdrawn")
	end)

	helpers.it("a reset forgets the timer and the last request", function()
		local plan = enabled_plan()
		plan:on_input(word_end)
		plan:on_sent(5000)
		plan:reset()
		helpers.assert_eq(plan:on_cancel(), {})
		helpers.assert_eq(plan:on_dispatch({}, 5001), { { action = "send" } })
	end)
end

--- Registers the rate floor and the explicit shortcut decisions.
--- @param helpers table Driver assertions and case registration.
local function run_dispatch(helpers)
	local send = { { action = "send" } }
	local defer = function(delay_ms) return { { action = "defer", delay_ms = delay_ms, why = "rate floor" } } end
	local cases = {
		{ "an automatic request waits the rest of the interval", {}, 5200, defer(800) },
		{ "one millisecond early still waits", {}, 5999, defer(1) },
		{ "the exact end of the interval sends", {}, 6000, send },
		{ "the first variant waits", { variant = 1 }, 5200, defer(800) },
		{ "the second variant never waits", { variant = 2 }, 5200, send },
		{ "an explicit request never waits", { explicit = true }, 5200, send },
		{ "a request marked not explicit waits", { explicit = false }, 5200, defer(800) },
	}
	for _, case in ipairs(cases) do
		helpers.it("dispatch: " .. case[1], function()
			local plan = enabled_plan()
			plan:on_sent(5000)
			helpers.assert_eq(plan:on_dispatch(case[2], case[3]), case[4])
		end)
	end

	helpers.it("the first request of a session never waits", function()
		helpers.assert_eq(enabled_plan():on_dispatch({}, 0), send)
	end)

	helpers.it("a zero interval never waits", function()
		local plan = enabled_plan({}, 0)
		plan:on_sent(5000)
		helpers.assert_eq(plan:on_dispatch({}, 5000), send)
	end)

	helpers.it("a repeated shortcut supersedes only the request in flight", function()
		local plan = enabled_plan()
		helpers.assert_eq(plan:on_explicit({ key = "ctrl+k", in_flight = false }), send)
		helpers.assert_eq(plan:on_explicit({ key = "ctrl+k", in_flight = true }),
			{ { action = "supersede", key = "ctrl+k" }, { action = "send" } })
	end)
end

--- Registers the refused settings and constructions.
--- @param helpers table Driver assertions and case registration.
local function run_setting_refusals(helpers)
	local function configure(settings)
		return function() enabled_plan():configure(settings) end
	end
	register_refusals(helpers, {
		{ "a boundary question without a text", "needs a string", function() Debounce.ends_at_word_boundary(nil) end },
		{ "a plan without a floor port", "floor_ms", function() Debounce.new(500) end },
		{ "settings that are not a table", "settings table", configure("on") },
		{ "a switch that is not a boolean", "enabled must", configure({ enabled = 1 }) },
		{ "a word-end switch that is not a boolean", "instant_on_word_end must", configure({ instant_on_word_end = 1 }) },
		{ "a debounce that is not a number", "debounce_ms must be a number", configure({ debounce_ms = "300" }) },
		{ "a debounce that is not a number value", "debounce_ms must be a number", configure({ debounce_ms = NAN }) },
		{ "an endless debounce", "the debounce must", configure({ debounce_ms = math.huge }) },
		{ "a live debounce that is not a number", "the live debounce must", configure({ live_debounce_ms = "80" }) },
		{ "a negative live debounce", "the live debounce must", configure({ live_debounce_ms = -1 }) },
		{ "an undefined live debounce", "the live debounce must", configure({ live_debounce_ms = NAN }) },
		{ "an endless live debounce", "the live debounce must", configure({ live_debounce_ms = math.huge }) },
	})
end

--- Registers the refused events and requests.
--- @param helpers table Driver assertions and case registration.
local function run_event_refusals(helpers)
	local function call(method, ...)
		local first, second = ...
		return function()
			local plan = enabled_plan({}, -1)
			plan:on_sent(0)
			plan[method](plan, first, second)
		end
	end
	register_refusals(helpers, {
		{ "an event that is not a table", "known cause", call("on_input", "typing") },
		{ "an unknown cause", "known cause", call("on_input", { cause = "paste" }) },
		{ "an override without a delay", "the override delay must", call("on_input", { cause = "override" }) },
		{ "typing before the debounce is known", "never configured", function()
			local plan = Debounce.new(function() return 0 end)
			plan:configure({ enabled = true })
			plan:on_input({ cause = "typing", ends_word = true })
		end },
		{ "a dispatch without a request", "request table", call("on_dispatch", nil, 10) },
		{ "a dispatch without a clock", "needs the clock", call("on_dispatch", {}, nil) },
		{ "a negative interval", "the request floor must", call("on_dispatch", {}, 10) },
		{ "a shortcut that is not a table", "shortcut key", call("on_explicit", "ctrl+k") },
		{ "a shortcut without a key", "shortcut key", call("on_explicit", { in_flight = true }) },
		{ "a shortcut with a blank key", "shortcut key", call("on_explicit", { key = "", in_flight = true }) },
		{ "a shortcut without its flight state", "needs in_flight", call("on_explicit", { key = "ctrl+k" }) },
		{ "a sent request without a clock", "needs the clock", call("on_sent", "now") },
	})
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Request plan debounce behaviour", function()
		run_word_boundary(helpers)
		run_first_event(helpers)
		run_timer(helpers)
		run_dispatch(helpers)
		run_setting_refusals(helpers)
		run_event_refusals(helpers)
	end)
end

return M
