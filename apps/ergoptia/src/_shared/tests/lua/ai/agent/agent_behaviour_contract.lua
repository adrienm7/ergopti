--- _shared/tests/lua/ai/agent/agent_behaviour_contract.lua

--- ==============================================================================
--- MODULE: AI Agent Behaviour Contract
--- DESCRIPTION:
--- States what the shared agent logic promises both Lua drivers: prompts that
--- carry the context, a triage read strictly, a proleptic Gregorian calendar,
--- actions refused with the field at fault, and iCalendar (RFC 5545) and
--- mailto: (RFC 6068) payloads. The configuration is a small fixture, so every
--- expected value below can be checked by reading this file alone.
--- ==============================================================================

local M = {}

local Agent = require("ai.engine.agent.agent")

local CALLER_PREFIX = "^[^:]*agent_behaviour_contract%.lua:%d+: "

local CONFIG = {
	intents = { "none", "calendar", "mail" },
	default_models = { ["local"] = "small:1b" },
	system1 = {
		prompt = "In {app} with {tools}, keep {unknown}",
		jev = {
			question_id = "wanted", instructions = "Which action?",
			criteria = { none = "Nothing", calendar = "An event", mail = "An email", extra = "Not an intent" },
		},
	},
	system2 = {
		max_actions = 2,
		-- Parentheses are magic in a Lua pattern: the tag must be searched literally
		tag = "Actions (json):",
		user_prefix = "SOURCE:\n",
		prompt = "{source_kind}|{app}|{window}|{now}|{weekday}|{timezone}|{language}|{max_actions}|{tools}",
	},
	actions = {
		calendar = {
			title = { type = "text", required = true, max = 5 },
			start = { type = "datetime", required = true }, ["end"] = { type = "datetime" },
		},
		mail = { to = { type = "emails", max = 3 }, body = { type = "text", required = true, max = 50 } },
		shortcut = { name = { type = "tool", required = true } },
		broken = { size = { type = "number" } },
	},
	source_kinds = { typing = "is typing" }, default_duration_minutes = 45,
	learning = { step = 0.05, min_threshold = 0.5, max_threshold = 0.95 },
	ics = { prodid = "-//Test//EN" },
}

--- The prompts sent to both systems.
--- @param helpers table Driver assertions and case registration.
local function register_prompts(helpers)
	helpers.it("the triage prompt carries the app and the tools, and keeps an unknown placeholder", function()
		for _, case in ipairs({
			{ { app = "Mail", tools = { "Lock", "Mute" } }, "In Mail with Lock, Mute, keep {unknown}" },
			{ { app = "100%1", tools = { "Lock" } }, "In 100%1 with Lock, keep {unknown}" },
			{ { tools = {} }, "In  with (none), keep {unknown}" },
			{ { app = "Mail" }, "In Mail with (none), keep {unknown}" },
			{ { app = "Mail", tools = "Lock" }, "In Mail with (none), keep {unknown}" },
		}) do
			helpers.assert_eq(Agent.system1_prompt(CONFIG, case[1]), case[2])
		end
	end)

	helpers.it("the action prompt carries the whole context, and an absent app or window is blank", function()
		local ctx = {
			source = "typing", app = "Notes", window = "Draft", now = "2026-03-05T10:00", weekday = "Thursday",
			timezone = "Europe/Paris", language = "French", tools = { "Lock" },
		}
		helpers.assert_eq(Agent.system2_prompt(CONFIG, ctx),
			"is typing|Notes|Draft|2026-03-05T10:00|Thursday|Europe/Paris|French|2|Lock")
		ctx.app, ctx.window, ctx.tools = nil, nil, nil
		helpers.assert_eq(Agent.system2_prompt(CONFIG, ctx),
			"is typing|||2026-03-05T10:00|Thursday|Europe/Paris|French|2|(none)")
	end)

	helpers.it("an unknown source is a caller error naming it", function()
		-- Not a tail call: the error must be able to name this file
		local ok, err = pcall(function()
			local prompt = Agent.system2_prompt(CONFIG, { source = "fax" })
			return prompt
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):match(CALLER_PREFIX .. "agent: unknown source fax$"), tostring(err))
	end)

	helpers.it("the user turn is the prefix, then the text", function()
		helpers.assert_eq(Agent.system2_user_text(CONFIG, "Lunch?"), "SOURCE:\nLunch?")
	end)

	helpers.it("the modes are off, action and auto", function()
		helpers.assert_eq(Agent.MODES, { off = true, action = true, auto = true })
	end)

	helpers.it("a backend setting resolves to its own model, else to its default", function()
		local providers = { providers = {
			acme = { default_model = "acme-1" }, blank = { default_model = "" },
			numeric = { default_model = 5 }, bare = {}, malformed = 7,
		} }
		for _, case in ipairs({
			{ "named model", { backend = "acme", model = "acme-9" }, "acme-9" },
			{ "named local model", { backend = "local", model = "big:70b" }, "big:70b" },
			{ "local default", { backend = "local" }, "small:1b" },
			{ "provider default", { backend = "acme" }, "acme-1" },
			{ "blank default", { backend = "blank" }, nil },
			{ "default that is no text", { backend = "numeric" }, nil },
			{ "no default", { backend = "bare" }, nil },
			{ "malformed provider", { backend = "malformed" }, nil },
			{ "unknown provider", { backend = "other" }, nil },
			{ "setting off", nil, nil },
		}) do
			helpers.assert_eq(Agent.resolve_model(case[2], CONFIG, providers), case[3], case[1])
		end
	end)
end

--- The triage a chat model writes.
--- @param helpers table Driver assertions and case registration.
local function register_chat_triage(helpers)
	helpers.it("a chat triage is read only when its intent is known and its probability lies in 0..1", function()
		for _, case in ipairs({
			{ "two lines", "INTENT: mail\nPROBABILITY: 0.8", "mail", 0.8 },
			{ "any case, loose spacing", "Sure.\niNtEnT :  MAIL\npRoBaBiLiTy\t:0.25 ok", "mail", 0.25 },
			{ "first intent", "INTENT: none\nPROBABILITY: 0.5", "none", 0.5 },
			{ "lower bound", "INTENT: mail\nPROBABILITY: 0", "mail", 0 },
			{ "upper bound", "INTENT: mail\nPROBABILITY: 1", "mail", 1 },
			{ "negative exponent", "INTENT: mail\nPROBABILITY: 5e-1", "mail", 0.5 },
			{ "below the bound", "INTENT: mail\nPROBABILITY: -0.01" },
			{ "above the bound", "INTENT: mail\nPROBABILITY: 1.01" },
			{ "unknown intent", "INTENT: dance\nPROBABILITY: 0.8" },
			{ "no intent", "PROBABILITY: 0.8" },
			{ "no probability", "INTENT: mail" },
			{ "hexadecimal probability", "INTENT: mail\nPROBABILITY: 0x1" },
			{ "malformed probability", "INTENT: mail\nPROBABILITY: 0.8.1" },
			{ "percentage", "INTENT: mail\nPROBABILITY: 1%" },
			{ "no text", nil },
			{ "not a text", {} },
		}) do
			local expected = case[3] and { intent = case[3], probability = case[4] } or nil
			helpers.assert_eq(Agent.parse_system1(CONFIG, case[2]), expected, case[1])
		end
	end)

	helpers.it("System 2 wakes for a real intent at or above the threshold", function()
		for _, case in ipairs({
			{ "above", { intent = "mail", probability = 0.8 }, true },
			{ "at the threshold", { intent = "mail", probability = 0.7 }, true },
			{ "below", { intent = "mail", probability = 0.69 }, false },
			{ "no intent", { intent = "none", probability = 1 }, false },
			{ "no triage", nil, false },
		}) do
			helpers.assert_eq(Agent.should_act(case[2], 0.7), case[3], case[1])
		end
	end)
end

--- The Jev question and its answers.
--- @param helpers table Driver assertions and case registration.
local function register_jev(helpers)
	helpers.it("the Jev question offers exactly the intents", function()
		helpers.assert_eq(Agent.jev_questions(CONFIG), { wanted = {
			type = "choice", instructions = "Which action?",
			criteria = { none = "Nothing", calendar = "An event", mail = "An email" },
		} })
	end)

	helpers.it("a Jev answer gives its choice, else the most probable intent", function()
		for _, case in ipairs({
			{ "explicit choice", { type = "choice", choice = "mail", probabilities = { mail = 0.2, none = 0.8 } }, "mail", 0.2 },
			{ "type left out", { choice = "mail", probabilities = { mail = 0.2 } }, "mail", 0.2 },
			{ "most probable", { probabilities = { none = 0.1, calendar = 0.3, mail = 0.6 } }, "mail", 0.6 },
			{ "earlier intent on a tie", { probabilities = { none = 0.2, calendar = 0.4, mail = 0.4 } }, "calendar", 0.4 },
			{ "every intent at zero", { probabilities = { none = 0, calendar = 0, mail = 0 } }, "none", 0 },
			{ "a text is no probability", { probabilities = { none = "0.9", mail = 0.4 } }, "mail", 0.4 },
			{ "a stranger is ignored", { probabilities = { dance = 0.9, mail = 0.1 } }, "mail", 0.1 },
			{ "certain", { choice = "mail", probabilities = { mail = 1 } }, "mail", 1 },
			{ "impossible", { choice = "mail", probabilities = { mail = 0 } }, "mail", 0 },
			{ "above one", { choice = "mail", probabilities = { mail = 1.01 } } },
			{ "below zero", { choice = "mail", probabilities = { mail = -0.01 } } },
			{ "every intent below zero", { probabilities = { none = -0.5, mail = -0.2 } } },
			{ "unknown choice", { choice = "dance", probabilities = { dance = 0.9 } } },
			{ "choice without probability", { choice = "mail", probabilities = { none = 0.9 } } },
			{ "choice with a text", { choice = "mail", probabilities = { mail = "0.9" } } },
			{ "no candidate", { probabilities = {} } },
			{ "another question type", { type = "score", choice = "mail", probabilities = { mail = 0.9 } } },
			{ "no probabilities", { choice = "mail" } },
			{ "answer that is no object", 5 },
			{ "no answer", nil },
		}) do
			local expected = case[3] and { intent = case[3], probability = case[4] } or nil
			helpers.assert_eq(Agent.parse_jev_answers(CONFIG, { wanted = case[2] }), expected, case[1])
			helpers.assert_eq(Agent.parse_jev(CONFIG, { answers = { wanted = case[2] } }), expected, case[1] .. " (response)")
		end
	end)

	helpers.it("a Jev response that is no object is unreadable", function()
		for _, value in ipairs({ 5, "text", true }) do
			helpers.assert_eq(Agent.parse_jev_answers(CONFIG, value), nil)
			helpers.assert_eq(Agent.parse_jev(CONFIG, value), nil)
			helpers.assert_eq(Agent.parse_jev(CONFIG, { answers = value }), nil)
		end
		helpers.assert_eq(Agent.parse_jev(CONFIG, nil), nil)
	end)
end

-- Minutes since 1970-01-01T00:00, from an independent calendar; year 0 has 366
-- days and ends the day before 0001-01-01.
local DATES = {
	{ "0000-01-01T00:00", -1036120320, "the first minute of year 0" }, { "0000-02-29T00:00", -1036035360, "year 0 is a leap year" },
	{ "0000-03-01T00:00", -1036033920, "the day after it" }, { "0001-01-01T00:00", -1035593280, "year 1" },
	{ "0100-02-28T23:59", -983439361, "century 100 has no 29 February" }, { "0100-03-01T00:00", -983439360, "the minute after it" },
	{ "0400-02-29T12:00", -825654960, "leap century 400" }, { "1600-02-29T00:00", -194516640, "leap century 1600" },
	{ "1899-12-31T23:59", -36816481, "the last minute of 1899" }, { "1900-02-28T23:59", -36731521, "century 1900 has no 29 February" },
	{ "1900-03-01T00:00", -36731520, "the minute after it" }, { "1969-12-31T23:59", -1, "the minute before the epoch" },
	{ "1970-01-01T00:00", 0, "the epoch" }, { "1970-01-01T00:01", 1, "the minute after the epoch" },
	{ "1970-01-01T01:00", 60, "one hour after the epoch" }, { "1972-02-29T00:00", 1136160, "an ordinary leap year" },
	{ "1999-12-31T23:59", 15778079, "the last minute of 1999" }, { "2000-02-29T23:59", 15864479, "leap century 2000" },
	{ "2000-03-01T00:00", 15864480, "the minute after it" }, { "2000-12-31T00:00", 16303680, "day 366 of a leap year" },
	{ "2024-02-29T09:30", 28486650, "a leap morning" }, { "2026-01-31T00:00", 29496960, "the end of January" },
	{ "2026-04-30T00:00", 29625120, "the end of April" }, { "2026-05-01T00:00", 29626560, "the start of May" },
	{ "2026-07-01T00:00", 29714400, "the start of July" }, { "2026-07-31T00:00", 29757600, "the end of July" },
	{ "2026-08-31T00:00", 29802240, "the end of August" }, { "2026-11-30T00:00", 29933280, "the end of November" },
	{ "2100-02-28T23:59", 68459039, "century 2100 has no 29 February" }, { "2100-03-01T00:00", 68459040, "the minute after it" },
	{ "2400-02-29T00:00", 226242720, "leap century 2400" }, { "9999-12-31T23:59", 4223371679, "the last minute four digits write" },
}

--- Local times and their minute count.
--- @param helpers table Driver assertions and case registration.
local function register_dates(helpers)
	helpers.it("a local time and its minutes since the epoch convert both ways", function()
		for _, case in ipairs(DATES) do
			helpers.assert_eq(Agent.parse_datetime(case[1]), case[2], case[3] .. " (parse)")
			helpers.assert_eq(Agent.format_datetime(case[2]), case[1], case[3] .. " (format)")
		end
	end)

	helpers.it("a time that does not exist or is written otherwise is refused", function()
		for _, text in ipairs({
			"2026-00-10T10:00", "2026-13-10T10:00", "2026-01-00T10:00", "2026-01-32T10:00", "2026-04-31T10:00",
			"2026-02-29T10:00", "2100-02-29T10:00", "2000-02-30T10:00", "2026-12-32T10:00", "2026-11-31T10:00",
			"2026-01-10T24:00", "2026-01-10T10:60", "2026-1-10T10:00", "2026-01-10 10:00", "2026-01-10T10:00:00",
			" 2026-01-10T10:00", "",
		}) do
			helpers.assert_eq(Agent.parse_datetime(text), nil, text)
		end
		helpers.assert_eq(Agent.parse_datetime(nil), nil, "nil")
		helpers.assert_eq(Agent.parse_datetime(20260110), nil, "a number")
	end)
end

local NULL = {}

--- Tells the fixture's JSON null.
--- @param value any
--- @return boolean
local function is_null(value) return value == NULL end

-- 254 octets, the longest address RFC 5321 lets a path carry
local LONGEST_ADDRESS = ("a"):rep(248) .. "@bc.de"
local START = "2026-03-05T23:30"

-- { label, action, normalized action or nil, reason of the refusal }
local ACTIONS = {
	{ "text is trimmed, the end defaults to the configured duration", { type = "calendar", title = " Lunch\n", start = START },
		{ type = "calendar", title = "Lunch", start = START, ["end"] = "2026-03-06T00:15" } },
	{ "a null field is absent", { type = "calendar", title = "a", start = START, ["end"] = NULL },
		{ type = "calendar", title = "a", start = START, ["end"] = "2026-03-06T00:15" } },
	{ "a default end past the last year", { type = "calendar", title = "a", start = "9999-12-31T23:30" },
		nil, "end is not a local time" },
	{ "an end one minute later", { type = "calendar", title = "a", start = START, ["end"] = "2026-03-05T23:31" },
		{ type = "calendar", title = "a", start = START, ["end"] = "2026-03-05T23:31" } },
	{ "an end at the start", { type = "calendar", title = "a", start = START, ["end"] = START }, nil, "end is not after start" },
	{ "an end before the start", { type = "calendar", title = "a", start = START, ["end"] = "2026-03-05T23:29" },
		nil, "end is not after start" },
	{ "the length counts code points", { type = "calendar", title = "ééééé", start = START, ["end"] = "2026-03-06T01:00" },
		{ type = "calendar", title = "ééééé", start = START, ["end"] = "2026-03-06T01:00" } },
	{ "one code point too many", { type = "calendar", title = "abcdef", start = START }, nil, "title is too long" },
	{ "invalid UTF-8", { type = "calendar", title = "a\255", start = START }, nil, "title is too long" },
	{ "a blank text", { type = "calendar", title = " \t", start = START }, nil, "title is empty" },
	{ "a text of another type", { type = "calendar", title = 5, start = START }, nil, "title is not text" },
	{ "a false text", { type = "calendar", title = false, start = START }, nil, "title is not text" },
	{ "a missing required field", { type = "calendar", start = START }, nil, "title is missing" },
	{ "a null required field", { type = "calendar", title = NULL, start = START }, nil, "title is missing" },
	{ "an impossible date", { type = "calendar", title = "a", start = "2026-02-29T10:00" }, nil, "start is not a local time" },
	{ "a field outside the schema", { type = "calendar", title = "a", start = START, run = "x" }, nil, "unknown field" },
	{ "a type outside the schema", { type = "delete" }, nil, "unknown type" },
	{ "no type", {}, nil, "unknown type" },
	{ "no object", "calendar", nil, "not an object" },
	{ "a mail without recipient", { type = "mail", body = "Hi" }, { type = "mail", body = "Hi" } },
	{ "as many addresses as allowed", { type = "mail", body = "Hi", to = { "a@b.c", "d@e.f", LONGEST_ADDRESS } },
		{ type = "mail", body = "Hi", to = { "a@b.c", "d@e.f", LONGEST_ADDRESS } } },
	{ "one address too many", { type = "mail", body = "Hi", to = { "a@b.c", "a@b.c", "a@b.c", "a@b.c" } },
		nil, "to is not a short list" },
	{ "a user's tool", { type = "shortcut", name = "Mute" }, { type = "shortcut", name = "Mute" } },
	{ "a tool the user lacks", { type = "shortcut", name = "Erase" }, nil, "name is not one of the user's tools" },
	{ "a tool that is no text", { type = "shortcut", name = 5 }, nil, "name is not text" },
}

--- The validation of one action.
--- @param helpers table Driver assertions and case registration.
local function register_validation(helpers)
	local opts = { tools = { "Lock", "Mute" }, is_null = is_null }

	helpers.it("an action is normalized, or refused with the field at fault", function()
		for _, case in ipairs(ACTIONS) do
			local action, reason = Agent.validate_action(CONFIG, case[2], opts)
			helpers.assert_eq(action, case[3], case[1])
			helpers.assert_eq(reason, case[4], case[1] .. " (reason)")
		end
	end)

	helpers.it("a recipient that is no address is refused", function()
		for _, address in ipairs({
			"plain", "a@b", "@b.c", "a@.c", "a@b.", "a b@c.d", "a@b@c.d", "a@b.c,d@e.f", "a@b.c;", "<a@b.c>", "\"a\"@b.c",
			"\255a@b.c", "a" .. LONGEST_ADDRESS, 5, false,
		}) do
			local action, reason = Agent.validate_action(CONFIG, { type = "mail", body = "Hi", to = { "x@y.z", address } }, opts)
			helpers.assert_eq(action, nil, tostring(address))
			helpers.assert_eq(reason, "to holds a non-address", tostring(address))
		end
	end)

	helpers.it("a recipient list with a hole or a stray key is refused whole", function()
		-- Each stray key makes up for the hole, which comes first so both runtimes count 3
		for label, to in pairs({
			["text"] = "a@b.c", ["object"] = { first = "a@b.c" }, ["hole"] = { nil, "a@b.c", "d@e.f" },
			["hole and named key"] = { nil, "a@b.c", "d@e.f", first = "g@h.i" },
			["hole and zero"] = { nil, "a@b.c", "d@e.f", [0] = "g@h.i" },
			["hole and fraction"] = { nil, "a@b.c", "d@e.f", [1.5] = "g@h.i" },
			["hole and far index"] = { nil, "a@b.c", "d@e.f", [9] = "g@h.i" },
		}) do
			local action, reason = Agent.validate_action(CONFIG, { type = "mail", body = "Hi", to = to }, opts)
			helpers.assert_eq(action, nil, label)
			helpers.assert_eq(reason, "to is not a short list", label)
		end
	end)

	helpers.it("tools and the null test are optional", function()
		local action, reason = Agent.validate_action(CONFIG, { type = "shortcut", name = "Lock" }, {})
		helpers.assert_eq(action, nil)
		helpers.assert_eq(reason, "name is not one of the user's tools")
	end)

	helpers.it("a schema rule this module does not know raises, naming it", function()
		local ok, err = pcall(Agent.validate_action, CONFIG, { type = "broken", size = 1 }, {})
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "agent: unknown field rule number")
	end)
end

--- The answer of System 2.
--- @param helpers table Driver assertions and case registration.
local function register_answers(helpers)
	local mail = function(body) return { type = "mail", body = body } end
	local decoded = {
		["[none]"] = {}, ["[[x]]"] = { mail("a") }, ["[text]"] = "text",
		["[many]"] = { { type = "delete" }, mail("a"), mail(" "), mail("b"), mail("c"), 7 },
	}
	local received
	local function decode(text)
		received[#received + 1] = text
		return decoded[text] or error("malformed")
	end

	helpers.it("the array after the tag is decoded, bounded and its refusals explained", function()
		for _, case in ipairs({
			{ "tag at the start", "Actions (json):[none]", "[none]", {}, {} },
			{ "tag in another case, text around", "Look [here]\nACTIONS (JSON): so [[x]] done", "[[x]]", { mail("a") }, {} },
			{ "one character after the array", "actions (json): [[x]].", "[[x]]", { mail("a") }, {} },
			{ "only the first actions are kept", "Actions (json): [many]", "[many]", { mail("a"), mail("b") },
				{ "unknown type", "body is empty", "not an object" } },
			{ "decoded value that is no list", "Actions (json): [text]", "[text]", nil, {} },
			{ "malformed JSON", "Actions (json): [oops]", "[oops]", nil, {} },
			{ "no tag", "[none]", nil, nil, {} },
			{ "no array", "Actions (json): nothing", nil, nil, {} },
			{ "unopened array", "Actions (json): none]", nil, nil, {} },
			{ "unclosed array", "Actions (json): [none", nil, nil, {} },
			{ "brackets the wrong way round", "Actions (json): ] [", nil, nil, {} },
			{ "no text", nil, nil, nil, {} },
		}) do
			received = {}
			local actions, rejected = Agent.parse_actions(CONFIG, case[2], decode, {})
			helpers.assert_eq(received, { case[3] }, case[1] .. " (decoded text)")
			helpers.assert_eq(actions, case[4], case[1])
			helpers.assert_eq(rejected, case[5], case[1] .. " (rejected)")
		end
	end)
end

--- The tooltip labels.
--- @param helpers table Driver assertions and case registration.
local function register_labels(helpers)
	helpers.it("a label names the action, and shortens a topic beyond 60 code points", function()
		for _, case in ipairs({
			{ { type = "calendar", title = "Lunch", start = START }, "calendar", { "Lunch", "2026-03-05 23:30" } },
			{ { type = "reminder", title = "Call", due = START }, "reminder_due", { "Call", "2026-03-05 23:30" } },
			{ { type = "reminder", title = "Call" }, "reminder", { "Call" } },
			{ { type = "shortcut", name = "Lock" }, "shortcut", { "Lock" } },
			{ { type = "mail", subject = "Hi", body = "Text", to = { "a@b.c", "d@e.f" } }, "mail_to", { "Hi", "a@b.c, d@e.f" } },
			{ { type = "mail", subject = "Hi", body = "Text", to = { "a@b.c" } }, "mail_to", { "Hi", "a@b.c" } },
			{ { type = "mail", body = "First\r\nSecond", to = {} }, "mail", { "First" } },
			{ { type = "mail", body = "First\nSecond" }, "mail", { "First" } },
			{ { type = "mail", body = ("é"):rep(60) }, "mail", { ("é"):rep(60) } },
			{ { type = "mail", body = ("é"):rep(61) }, "mail", { ("é"):rep(60) .. "…" } },
		}) do
			local key, args = Agent.label(case[1])
			helpers.assert_eq(key, "llm.agent.label." .. case[2])
			helpers.assert_eq(args, case[3], case[2])
		end
	end)
end

--- Returns the lines of a reminder file that sit between its stamp and its end.
--- @param title string
--- @return string
local function summary_of(title)
	local content = Agent.ics(CONFIG, { type = "reminder", title = title }, "id", "20260301T080000Z")
	return content:match("DTSTAMP:20260301T080000Z\r\n(.-)\r\nEND:VTODO")
end

--- The iCalendar files.
--- @param helpers table Driver assertions and case registration.
local function register_ics(helpers)
	helpers.it("an event and a task are complete CRLF iCalendar files", function()
		helpers.assert_eq(Agent.ics(CONFIG, {
			type = "calendar", title = "Lunch", start = "2026-03-05T12:00", ["end"] = "2026-03-05T13:30",
			location = "Room 1, left", notes = "Bring; it", attendees = { "a@b.c", "d+e?@f.g" },
		}, "id-1", "20260301T080000Z"), table.concat({
			"BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Test//EN", "BEGIN:VEVENT", "UID:id-1", "DTSTAMP:20260301T080000Z",
			"DTSTART:20260305T120000", "DTEND:20260305T133000", "SUMMARY:Lunch", "LOCATION:Room 1\\, left",
			"DESCRIPTION:Bring\\; it", "ATTENDEE:mailto:a@b.c", "ATTENDEE:mailto:d%2Be%3F@f.g", "END:VEVENT", "END:VCALENDAR", "",
		}, "\r\n"))
		helpers.assert_eq(Agent.ics(CONFIG, { type = "reminder", title = "Call", due = "2026-03-05T09:05" },
			"id-2", "20260301T080000Z"), table.concat({
			"BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Test//EN", "BEGIN:VTODO", "UID:id-2", "DTSTAMP:20260301T080000Z",
			"DUE:20260305T090500", "SUMMARY:Call", "END:VTODO", "END:VCALENDAR", "",
		}, "\r\n"))
	end)

	helpers.it("a text value is escaped and a line folds at 75 octets, between characters", function()
		for _, case in ipairs({
			{ "escapes", "a\\b;c,d", "SUMMARY:a\\\\b\\;c\\,d" },
			{ "every line break", "a\r\nb\nc\rd", "SUMMARY:a\\nb\\nc\\nd" },
			{ "75 octets", ("a"):rep(67), "SUMMARY:" .. ("a"):rep(67) },
			{ "76 octets", ("a"):rep(68), "SUMMARY:" .. ("a"):rep(67) .. "\r\n a" },
			{ "a full second line", ("a"):rep(141), "SUMMARY:" .. ("a"):rep(67) .. "\r\n " .. ("a"):rep(74) },
			{ "a third line", ("a"):rep(142), "SUMMARY:" .. ("a"):rep(67) .. "\r\n " .. ("a"):rep(74) .. "\r\n a" },
			{ "a character across the limit", ("a"):rep(66) .. "éb", "SUMMARY:" .. ("a"):rep(66) .. "\r\n éb" },
		}) do
			helpers.assert_eq(summary_of(case[2]), case[3], case[1])
		end
	end)
end

--- The mailto: links, the AppleScript literals and the learned threshold.
--- @param helpers table Driver assertions and case registration.
local function register_links_and_learning(helpers)
	helpers.it("a mailto: link encodes everything but the @ of an address", function()
		for _, case in ipairs({
			{ { to = { "a@b.c", "d+e@f.g" }, subject = "Hi & bye", body = "50% é" },
				"mailto:a@b.c,d%2Be@f.g?subject=Hi%20%26%20bye&body=50%25%20%C3%A9" },
			{ { body = "a\r\nb\nc\rd @" }, "mailto:?body=a%0D%0Ab%0D%0Ac%0D%0Ad%20%40" },
		}) do
			helpers.assert_eq(Agent.mailto(case[1]), case[2])
		end
	end)

	helpers.it("an AppleScript literal escapes its backslashes and quotes", function()
		helpers.assert_eq(Agent.applescript_string("say \"a\\b\""), "\"say \\\"a\\\\b\\\"\"")
	end)

	helpers.it("accepting lowers a threshold by one step and dismissing raises it, within the bounds", function()
		for _, case in ipairs({
			{ 0.7, true, 0.65 }, { 0.7, false, 0.75 }, { 0.55, true, 0.5 }, { 0.52, true, 0.5 }, { 0.5, true, 0.5 },
			{ 0.9, false, 0.95 }, { 0.92, false, 0.95 }, { 0.95, false, 0.95 }, { 0.7004, true, 0.65 }, { 0.7006, true, 0.651 },
		}) do
			helpers.assert_eq(Agent.learn(CONFIG, case[1], case[2]), case[3], case[1] .. " " .. tostring(case[2]))
		end
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("AI agent behaviour", function()
		register_prompts(helpers)
		register_chat_triage(helpers)
		register_jev(helpers)
		register_dates(helpers)
		register_validation(helpers)
		register_answers(helpers)
		register_labels(helpers)
		register_ics(helpers)
		register_links_and_learning(helpers)
	end)
end

return M
