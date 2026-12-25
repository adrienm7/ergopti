--- _shared/tests/lua/ai/policy/thinking_off_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Thinking Off Behaviour Contract
--- DESCRIPTION:
--- What the shared corpus of thinking_off.lua cannot state: the reason each
--- malformed table is refused for, the edges of the glob matcher, how a
--- capability listing or a refused field changes the resolution, and the whole
--- life of a refusal, from the HTTP 400 to the persisted store.
---
--- FEATURES & RATIONALE:
--- 1. The families and the dialect are small fixtures, apart from the shipped
---    catalogue, so a catalogue change never edits these cases.
--- 2. Every expected value is a literal.
--- ==============================================================================

local M = {}

local ThinkingOff = require("ai.engine.policy.thinking_off")

-- The end of a raised error's position when it blames its caller
local OWN_FILE = "thinking_off_behaviour_contract.lua:"

-- The instant the refusal cases happen at, and how long a refusal lives there
local NOW = 1000000
local LIFETIME = 100

--- Builds a families document the module accepts.
--- @param path table|nil Keys of one member to change.
--- @param value any Its value; nil removes the member.
--- @return table raw
local function document(path, value)
	local raw = {
		refusal_expiry_days = 2,
		ollama_think_levels = { "low", "high" },
		capability_listing = { ttl_hours = 1, providers = { router = "openrouter" }, page_query = {} },
		families = {
			{ models = { "fixed*" }, controls = {}, default_sampling_only = true },
			{
				_note = "hybrid", models = { "other", "hybrid*" },
				controls = { { kind = "toggle", intent = "off" }, { kind = "effort", intent = "lowest", level = "low" } },
			},
			{ models = { "budget" }, controls = { { kind = "gemini_budget", intent = "lowest", level = 128 } } },
		},
	}
	local node, last = raw, path and #path or 0
	for index = 1, last - 1 do node = node[path[index]] end
	if last > 0 then node[path[last]] = value end
	return raw
end

--- Parses a document that must be accepted.
--- @param path table|nil See document().
--- @param value any
--- @return table families
local function parsed(path, value)
	return assert(ThinkingOff.parse_families(document(path, value)))
end

local EXPIRY, LEVELS, FAMILIES = { "refusal_expiry_days" }, { "ollama_think_levels" }, { "families" }
local FAMILY, MODELS, CONTROLS = { "families", 2 }, { "families", 2, "models" }, { "families", 2, "controls" }
local PLAIN = { models = { "plain" }, controls = {} }

local NO_FAMILIES = "holds no families array"
local BAD_EXPIRY = "refusal_expiry_days must be a positive integer"
local NO_LEVELS = "ollama_think_levels must be a non-empty array"
local BAD_LEVEL = "ollama_think_levels holds an invalid level"
local BAD_CONTROL = "family 2 has an invalid control"
local BAD_TOGGLE = "family 2: a toggle only turns off"
local NO_LEVEL = "family 2: a effort control needs a level"

-- label, the member changed, its value, what the reason says. A foreign key
-- beside a hole makes the number of keys equal to the array's length.
local REFUSED_DOCUMENTS = {
	{ "an array beside its members", { 1 }, "x", NO_FAMILIES },
	{ "families missing", FAMILIES, nil, NO_FAMILIES },
	{ "families empty", FAMILIES, {}, NO_FAMILIES },
	{ "families with a hole", { "families", 5 }, PLAIN, NO_FAMILIES },
	{ "a named member beside a hole", FAMILIES, { PLAIN, nil, PLAIN, extra = PLAIN }, NO_FAMILIES },
	{ "an index of 0 beside a hole", FAMILIES, { PLAIN, nil, PLAIN, [0] = PLAIN }, NO_FAMILIES },
	{ "a fraction beside a hole", FAMILIES, { PLAIN, nil, PLAIN, [1.5] = PLAIN }, NO_FAMILIES },
	{ "expiry missing", EXPIRY, nil, BAD_EXPIRY },
	{ "expiry as text", EXPIRY, "30", BAD_EXPIRY },
	{ "expiry of zero", EXPIRY, 0, BAD_EXPIRY },
	{ "expiry of a day and a half", EXPIRY, 1.5, BAD_EXPIRY },
	{ "expiry without end", EXPIRY, math.huge, BAD_EXPIRY },
	{ "Ollama levels as text", LEVELS, "low", NO_LEVELS },
	{ "Ollama levels empty", LEVELS, {}, NO_LEVELS },
	{ "an Ollama level as a number", LEVELS, { "low", 3 }, BAD_LEVEL },
	{ "an Ollama level in capitals", LEVELS, { "low", "High" }, BAD_LEVEL },
	{ "no capability listing", { "capability_listing" }, nil, "thinking_off.json capability_listing must be an object" },
	{ "a family as text", FAMILY, "hybrid", "family 2 is not an object" },
	{ "a family as an array", FAMILY, { "hybrid" }, "family 2 is not an object" },
	{ "an unknown family key", { "families", 2, "modles" }, {}, "family 2 has an unknown key modles" },
	{ "models empty", MODELS, {}, "family 2 names no model" },
	{ "a glob as a number", MODELS, { "ok", 5 }, "family 2 has an invalid glob" },
	{ "a glob with a space", MODELS, { "ok", "gpt 5" }, "family 2 has an invalid glob" },
	{ "controls missing", CONTROLS, nil, "family 2 has no controls array" },
	{ "sampling flag as text", { "families", 2, "default_sampling_only" }, "yes", "default_sampling_only must be" },
	{ "a control as text", CONTROLS, { "toggle" }, BAD_CONTROL },
	{ "an unknown kind", CONTROLS, { { kind = "dial", intent = "off", level = "low" } }, BAD_CONTROL },
	{ "an unknown intent", CONTROLS, { { kind = "effort", intent = "high", level = "low" } }, BAD_CONTROL },
	{ "a toggle with a level", CONTROLS, { { kind = "toggle", intent = "off", level = "low" } }, BAD_TOGGLE },
	{ "a toggle asking for the lowest", CONTROLS, { { kind = "toggle", intent = "lowest" } }, BAD_TOGGLE },
	{ "an effort without a level", CONTROLS, { { kind = "effort", intent = "off" } }, NO_LEVEL },
	{ "a boolean level", CONTROLS, { { kind = "effort", intent = "off", level = false } }, NO_LEVEL },
}

--- Registers one case per row of a table whose first column is the label.
--- @param helpers table Driver assertions and case registration.
--- @param cases table Rows.
--- @param check function check(row) asserts one row.
local function each(helpers, cases, check)
	for _, case in ipairs(cases) do
		helpers.it(case[1], function() check(case) end)
	end
end

--- Asserts that a parser refuses a value whole, with its reason.
--- @param helpers table Driver assertions.
--- @param expected string What the reason says.
--- @param result any What the parser gave, nil expected.
--- @param reason string
local function assert_refused(helpers, expected, result, reason)
	helpers.assert_nil(result)
	helpers.assert_contains(reason, expected)
end

--- Registers the validation of the families document.
--- @param helpers table Driver assertions and case registration.
local function families_cases(helpers)
	helpers.describe("Thinking off: a families document is refused whole or read", function()
		each(helpers, REFUSED_DOCUMENTS, function(case)
			assert_refused(helpers, case[4], ThinkingOff.parse_families(document(case[2], case[3])))
		end)
		helpers.it("text", function() assert_refused(helpers, NO_FAMILIES, ThinkingOff.parse_families("[]")) end)
		helpers.it("gives the families in order, with their controls", function()
			local families = parsed()
			helpers.assert_eq(#families, 3)
			helpers.assert_eq(families[1], { models = { "fixed*" }, controls = {}, default_sampling_only = true })
			helpers.assert_eq(families[2], {
				models = { "other", "hybrid*" }, default_sampling_only = false,
				controls = { { kind = "toggle", intent = "off" }, { kind = "effort", intent = "lowest", level = "low" } },
			})
			helpers.assert_eq(families[3].controls, { { kind = "gemini_budget", intent = "lowest", level = 128 } })
		end)
		helpers.it("gives the expiry in seconds, the Ollama levels as a set and the listing", function()
			local families = parsed()
			helpers.assert_eq({ families.expiry_sec, families.ollama_levels }, { 172800, { low = true, high = true } })
			helpers.assert_eq(families.capability.ttl_sec, 3600)
		end)
		helpers.it("accepts one day, one level and one family", function()
			helpers.assert_eq({ parsed(EXPIRY, 1).expiry_sec, #parsed(FAMILIES, { PLAIN }) }, { 86400, 1 })
			helpers.assert_eq(parsed(LEVELS, { "low" }).ollama_levels, { low = true })
		end)
	end)
end

-- label, thinking_dialect, what the reason says
local REFUSED_DIALECTS = {
	{ "text", "off", "thinking_dialect must be an object" },
	{ "an array", { "toggle" }, "thinking_dialect must be an object" },
	{ "an unknown kind", { dial = { think = false } }, "thinking_dialect has an unknown kind dial" },
	{ "fields as text", { toggle = "think" }, "thinking_dialect.toggle has invalid fields" },
	{ "no field", { toggle = {} }, "thinking_dialect.toggle has invalid fields" },
	{ "a field name with a dash", { toggle = { ["no-think"] = true } }, "thinking_dialect.toggle has invalid fields" },
	{ "a nested empty object", { toggle = { think = {} } }, "thinking_dialect.toggle has invalid fields" },
	{ "a function as a value", { toggle = { think = print } }, "thinking_dialect.toggle has invalid fields" },
	{ "a toggle holding a level", { toggle = { think = "$level" } }, "thinking_dialect.toggle cannot hold a level" },
	{ "a toggle holding a nested level", { toggle = { think = { effort = "$level" } } }, "cannot hold a level" },
	{ "an effort holding no level", { effort = { think = { effort = "low" } } }, "thinking_dialect.effort needs a level" },
}

--- Registers the validation of a provider's dialect.
--- @param helpers table Driver assertions and case registration.
local function dialect_cases(helpers)
	helpers.describe("Thinking off: a dialect is refused whole or read", function()
		each(helpers, REFUSED_DIALECTS, function(case)
			assert_refused(helpers, case[3], ThinkingOff.parse_dialect(case[2]))
		end)
		helpers.it("is empty for a provider that has none", function()
			helpers.assert_eq({ ThinkingOff.parse_dialect(nil) }, { {} })
		end)
		helpers.it("keeps every kind and drops the comments", function()
			local template = { config = { level = "$level" } }
			local kinds = {
				toggle = { think = false, budget = 0, mode = "off" }, effort = template, anthropic_thinking = template,
				anthropic_effort = template, gemini_budget = template, gemini_level = template,
			}
			local raw = { _comment = "documentation" }
			for kind, fields in pairs(kinds) do raw[kind] = fields end
			helpers.assert_eq({ ThinkingOff.parse_dialect(raw) }, { kinds })
		end)
	end)
end

-- glob, model, whether it matches
local GLOBS = {
	{ "a**c", "abc", true },
	{ "ab*bc", "abc", false },
	{ "a*b*b*c", "abc", false },
	{ "a*b*b*c", "abbc", true },
	{ "x*c", "abc", false },
	{ "a*x", "abc", false },
	{ "a.c*", "abcd", false },
	{ "a*.*c", "abc", false },
	{ 5, "5", false },
	{ "5", 5, false },
}

--- Registers the glob matcher and what a family says of a model.
--- @param helpers table Driver assertions and case registration.
local function matching_cases(helpers)
	helpers.describe("Thinking off: matching a model", function()
		for _, case in ipairs(GLOBS) do
			helpers.it(("glob %s against %s (%s)"):format(tostring(case[1]), tostring(case[2]), type(case[2])), function()
				helpers.assert_eq(ThinkingOff.matches(case[1], case[2]), case[3])
			end)
		end
		helpers.it("normalizes an id to one value: path, tag and capitals dropped", function()
			helpers.assert_eq({ ThinkingOff.normalize("Hub/Org/Hybrid-1:8B:q4") }, { "hybrid-1" })
			helpers.assert_eq({ ThinkingOff.normalize(7) }, { "7" })
		end)
		helpers.it("says which models take only the default sampling", function()
			local families = parsed()
			for model, expected in pairs({ ["org/Fixed-1"] = true, ["hybrid-1"] = false, unknown = false }) do
				helpers.assert_eq(ThinkingOff.default_sampling_only(families, model), expected, model)
			end
		end)
	end)
end

--- Registers the think value of an Ollama body.
--- @param helpers table Driver assertions and case registration.
local function ollama_cases(helpers)
	local effort_low = { kind = "effort", intent = "lowest", level = "low" }
	local effort_off = { kind = "effort", intent = "off", level = "high" }
	local minimal = { kind = "effort", intent = "lowest", level = "minimal" }
	local other_lowest = { kind = "anthropic_effort", intent = "lowest", level = "high" }
	local other_off = { kind = "gemini_level", intent = "off", level = "high" }
	local cases = {
		{ "a toggle turns it off before any effort", { { kind = "toggle", intent = "off" }, effort_low }, false },
		{ "a lowest effort Ollama takes is its level", { effort_low }, "low" },
		{ "an off effort turns it off even at a level Ollama takes", { effort_off, effort_low }, false },
		{ "an effort Ollama does not take leaves the next one", { minimal, effort_low }, "low" },
		{ "another kind says nothing of the effort", { other_lowest, other_off, effort_low }, "low" },
		{ "no control turns it off", {}, false },
	}
	helpers.describe("Thinking off: the think value of Ollama", function()
		each(helpers, cases, function(case)
			helpers.assert_eq(ThinkingOff.ollama_think(parsed(CONTROLS, case[2]), "hybrid:8b"), case[3])
		end)
		helpers.it("is false without a family, and with an unreadable catalogue", function()
			local bare = { { models = { "hybrid" }, controls = { effort_low } } }
			for _, families in ipairs({ parsed(FAMILIES, { PLAIN }), {}, bare }) do
				helpers.assert_eq(ThinkingOff.ollama_think(families, "hybrid"), false)
			end
		end)
	end)
end

--- Builds the dialect of the resolution cases.
--- @return table dialect
local function dialect()
	return assert(ThinkingOff.parse_dialect({
		toggle = { thinking = { type = "disabled" }, extra = false },
		effort = { reasoning = { effort = "$level", summary = "none" } },
	}))
end

--- Registers the resolution of a model through a dialect.
--- @param helpers table Driver assertions and case registration.
local function resolution_cases(helpers)
	helpers.describe("Thinking off: resolving a model", function()
		helpers.it("applies the first control the provider carries", function()
			helpers.assert_eq({ ThinkingOff.resolve(parsed(), dialect(), "hybrid") },
				{ 2, "toggle", { thinking = { type = "disabled" }, extra = false } })
		end)
		helpers.it("asks the listing about each control and skips the one the model lacks", function()
			local asked = {}
			local function lacks(control, level, template)
				asked[#asked + 1] = { control, level or "no level", template }
				return control == "toggle"
			end
			helpers.assert_eq({ ThinkingOff.resolve(parsed(), dialect(), "hybrid", nil, lacks) },
				{ 2, "effort", { reasoning = { effort = "low", summary = "none" } } })
			helpers.assert_eq(asked, {
				{ "toggle", "no level", { thinking = { type = "disabled" }, extra = false } },
				{ "effort", "low", { reasoning = { effort = "$level", summary = "none" } } },
			})
		end)
		helpers.it("leaves a refused field out, and names the control when none is left", function()
			local families = parsed()
			helpers.assert_eq({ ThinkingOff.resolve(families, dialect(), "hybrid", { extra = 5 }) },
				{ 2, "toggle", { thinking = { type = "disabled" } } })
			helpers.assert_eq({ ThinkingOff.resolve(families, dialect(), "hybrid", { extra = 5, thinking = 5 }) },
				{ 2, "toggle" })
		end)
		helpers.it("names only the family when the provider carries none of its controls", function()
			helpers.assert_eq({ ThinkingOff.resolve(parsed(), dialect(), "budget") }, { 3 })
			helpers.assert_eq({ ThinkingOff.resolve(parsed(), dialect(), "unknown") }, {})
		end)
	end)
end

--- Registers what is written into a request body.
--- @param helpers table Driver assertions and case registration.
local function body_cases(helpers)
	helpers.describe("Thinking off: writing into a body", function()
		helpers.it("adds the fields and reports the family, the control and the paths", function()
			local body = { model = "hybrid", reasoning = { summary = "auto" } }
			helpers.assert_eq({ ThinkingOff.apply(parsed(), { effort = dialect().effort }, "hybrid", body) },
				{ 2, "effort", { { "reasoning", "effort" } } })
			helpers.assert_eq(body, { model = "hybrid", reasoning = { summary = "auto", effort = "low" } })
		end)
		helpers.it("passes the refused fields and the listing on, and reports no path when nothing applies", function()
			local body = {}
			local function lacks(control) return control == "toggle" end
			helpers.assert_eq({ ThinkingOff.apply(parsed(), dialect(), "hybrid", body, { reasoning = 5 }, lacks) },
				{ 2, "effort", {} })
			helpers.assert_eq(body, {})
		end)
		helpers.it("never shares a table with the catalogue", function()
			local fields, body = { thinking = { mode = { type = "$level" } } }, {}
			ThinkingOff.merge(body, fields)
			helpers.assert_eq(body, { thinking = { mode = { type = "$level" } } })
			body.thinking.mode.type = "changed"
			helpers.assert_eq(fields, { thinking = { mode = { type = "$level" } } })
		end)
		helpers.it("keeps an array or a false the body holds in place of an object", function()
			local body = { thinking = { "kept" }, reasoning = false }
			local added = ThinkingOff.merge(body, { thinking = { type = "off" }, reasoning = { effort = "low" } })
			helpers.assert_eq({ added, body }, { {}, { thinking = { "kept" }, reasoning = false } })
		end)
		helpers.it("refuses a body that is not a table, blaming the caller", function()
			local message = helpers.assert_throws(function() ThinkingOff.apply({}, {}, "hybrid", "{}") end)
			helpers.assert_contains(message, OWN_FILE)
			helpers.assert_contains(message, "the body must be a table")
		end)
	end)
end

--- Registers how an HTTP 400 names the field a provider refused.
--- @param helpers table Driver assertions and case registration.
local function refusal_cases(helpers)
	local config = { { "generationConfig", "thinkingConfig" } }
	local typed = { { "first" }, { "thinking", "type" } }
	-- label, status, message, added paths, the field named (nil when none)
	local cases = {
		{ "a camel case key as sent", 400, "Unknown name thinkingConfig", config, "generationConfig" },
		{ "a camel case key in snake case", 400, "bad THINKING_CONFIG", config, "generationConfig" },
		{ "a snake case key that opens the message", 400, "thinking_config: unknown", config, "generationConfig" },
		{ "a status given as text", "400", "thinkingconfig", config, "generationConfig" },
		{ "another status", 422, "thinkingConfig", config, nil },
		{ "a generic key with its parent", 400, "thinking.type is invalid", typed, "thinking" },
		{ "a generic key alone", 400, "the type is invalid", typed, nil },
		{ "a generic key at the top level", 400, "enabled is unknown", { { "enabled" } }, "enabled" },
		{ "an effort without its parent", 400, "effort is invalid", { { "output_config", "effort" } }, nil },
		{ "an enabled without its parent", 400, "enabled is invalid", { { "reasoning", "enabled" } }, nil },
		{ "a key that holds a pattern character", 400, "no thinkingXtype here", typed, nil },
		{ "no message", 400, nil, config, nil },
		{ "no added path", 400, "thinkingConfig", nil, nil },
	}
	helpers.describe("Thinking off: the field a provider refused", function()
		each(helpers, cases, function(case)
			helpers.assert_eq(ThinkingOff.refused_field(case[2], case[3], case[4]), case[5])
		end)
		helpers.it("removes only the added paths under that field", function()
			local body = { a = { b = { c = 1, kept = 2 } }, d = 3, e = "text" }
			local added = { { "a", "b", "c" }, { "a", "gone", "deep", "x" }, { "d" } }
			helpers.assert_true(ThinkingOff.strip(body, added, "a") == body, "the same body is returned")
			helpers.assert_eq(body, { a = { b = { kept = 2 } }, d = 3, e = "text" })
			helpers.assert_eq(ThinkingOff.strip(body, { { "e", "x" }, { "e", "x", "y" } }, "e").e, "text")
		end)
	end)
end

--- Fills a refusal store with distinct pairs.
--- @param count integer
--- @return table refused
local function full_store(count)
	local refused = {}
	for index = 1, count do refused["p|m" .. index] = { think = NOW } end
	return refused
end

--- Registers what a persisted store keeps.
--- @param helpers table Driver assertions and case registration.
local function store_cases(helpers)
	-- label, the fields stored under one pair, the fields kept (nil when the pair is dropped)
	local cases = {
		{ "a refusal of this instant", { think = NOW }, { think = NOW } },
		{ "a refusal one second before it expires", { think = NOW - 99 }, { think = NOW - 99 } },
		{ "a refusal that just expired", { think = NOW - LIFETIME }, nil },
		{ "a refusal of the future", { think = NOW + 1 }, nil },
		{ "a time as text", { think = "5" }, nil },
		{ "an invalid field beside a valid one", { ["a-b"] = NOW, think = NOW }, { think = NOW } },
		{ "an array of fields", { NOW }, nil },
	}
	helpers.describe("Thinking off: the persisted refusals", function()
		each(helpers, cases, function(case)
			helpers.assert_eq({ ThinkingOff.refusals_parse({ ["p|m"] = case[2] }, NOW, LIFETIME) },
				{ { ["p|m"] = case[3] }, case[3] and 0 or 1 })
		end)
		helpers.it("counts one drop for an unreadable store and none for a missing one", function()
			helpers.assert_eq({ ThinkingOff.refusals_parse("damaged", NOW, LIFETIME) }, { {}, 1 })
			helpers.assert_eq({ ThinkingOff.refusals_parse(nil, NOW, LIFETIME) }, { {}, 0 })
		end)
		helpers.it("drops each key without a separator, wherever it stands in the others", function()
			local at = { think = NOW }
			local raw = { model = at, [4] = at, ["p|m"] = at, ["|m"] = at }
			helpers.assert_eq({ ThinkingOff.refusals_parse(raw, NOW, LIFETIME) }, { { ["p|m"] = at, ["|m"] = at }, 2 })
		end)
		helpers.it("keeps 200 pairs and drops the rest", function()
			local refused, dropped = ThinkingOff.refusals_parse(full_store(203), NOW, LIFETIME)
			local kept = 0
			for _ in pairs(refused) do kept = kept + 1 end
			helpers.assert_eq({ kept, dropped }, { 200, 3 })
		end)
		helpers.it("records a 200th pair and refuses the next, but still updates a known one", function()
			local refused = full_store(199)
			for _, step in ipairs({
				{ "last", "think", true, { think = 7 } },
				{ "over", "think", false, nil },
				{ "m1", "effort", true, { think = NOW, effort = 7 } },
			}) do
				helpers.assert_eq(ThinkingOff.record_refusal(refused, "p", step[1], step[2], 7), step[3], step[1])
				helpers.assert_eq(refused["p|" .. step[1]], step[4], step[1])
			end
		end)
	end)
end

--- Handles one refusal at a fixed instant and records what the driver sees.
--- @param refusals table The driver's store.
--- @param saved boolean What save() answers.
--- @param message string The provider's message.
--- @return table seen { retry, saves, warn, error, body, loads }
local function handle(refusals, saved, message)
	local seen = { saves = 0, loads = 0, warn = {}, error = {}, body = { model = "m", think = false } }
	local function note(level)
		return function(tag, format, ...) table.insert(seen[level], tag .. ": " .. format:format(...)) end
	end
	local real_time = os.time
	os.time = function() return NOW end
	local ok, retry = pcall(ThinkingOff.handle_refusal, function()
		seen.loads = seen.loads + 1
		return refusals
	end, function()
		seen.saves = seen.saves + 1
		return saved
	end, { warn = note("warn"), error = note("error") }, "tag", "p", "m", 400, message, { { "think" } }, seen.body)
	os.time = real_time
	if not ok then error(retry, 0) end
	seen.retry = retry
	return seen
end

--- Registers the handling of a refusal through the driver's ports.
--- @param helpers table Driver assertions and case registration.
local function handling_cases(helpers)
	helpers.describe("Thinking off: handling a refusal", function()
		helpers.it("does nothing for a message that names no added field", function()
			local refusals = {}
			local seen = handle(refusals, true, "quota exceeded")
			local untouched = { model = "m", think = false }
			helpers.assert_eq(seen, { retry = false, saves = 0, loads = 0, warn = {}, error = {}, body = untouched })
			helpers.assert_eq(refusals, {})
		end)
		-- label, the store, what save() answers, { saves, errors, warnings }
		each(helpers, {
			{ "remembers the field and saves it", {}, true, { 1, 0, 1 } },
			{ "reports a store that could not be saved", {}, false, { 1, 1, 1 } },
			{ "keeps the field for this session, unsaved, when the store is full", full_store(200), true, { 0, 0, 2 } },
		}, function(case)
			local seen = handle(case[2], case[3], "think is unknown")
			helpers.assert_eq({ seen.saves, #seen.error, #seen.warn }, case[4])
			helpers.assert_eq({ seen.retry, seen.body }, { true, { model = "m" } }, "stripped and sent once more")
			helpers.assert_eq(case[2]["p|m"], { think = NOW }, "remembered for this session")
			for _, part in ipairs({ "tag: ", "'p'", "'think'", "model m" }) do
				helpers.assert_contains(seen.warn[#seen.warn], part)
			end
			for _, line in ipairs({ seen.warn[1], seen.error[1] }) do
				helpers.assert_true(line:match("^tag: .+") ~= nil, "the log says something under the driver's tag")
			end
			if #seen.warn == 2 then helpers.assert_contains(seen.warn[1], "'think' for model m") end
		end)
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	for _, register in ipairs({
		families_cases, dialect_cases, matching_cases, ollama_cases, resolution_cases,
		body_cases, refusal_cases, store_cases, handling_cases,
	}) do register(helpers) end
end

return M
