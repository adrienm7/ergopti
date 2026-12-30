--- tests/unit/core/network/engine/test_failure_edges.lua

--- ==============================================================================
--- MODULE: Managed Network Failure Contract Refusals
--- DESCRIPTION:
--- Breaks a small hand-written failure policy one field at a time and checks
--- which refusal names it, then pins how a receipt is classified: malformed
--- evidence proves nothing, the first matching rule wins, an action needs every
--- capability it names. The loader and the report run over recorded ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Failure = require("core.network.engine.failure")

--- A minimal valid policy: two rules that both match curl exit 5 at the resolve
--- stage, so their order is observable.
--- @return table
local function policy()
	return {
		schema_version = 1,
		fields = { stage = { type = "string", values = { "resolve", "connect" } }, exit = { type = "integer" },
			code = { type = "integer", values = { 1, 2 } }, note = { type = "string" } },
		capabilities = { "alive", "ready" },
		kinds = { "offline", "error" },
		actions = { retry = { label_key = "label.retry", requires = { "alive", "ready" } },
			report = { label_key = "label.report", requires = { "alive" } } },
		causes = { unknown = { message_key = "message.unknown", kind = "error", actions = { "report" } },
			proxy = { message_key = "message.proxy", kind = "offline", actions = { "retry", "report" } } },
		default_cause = "unknown",
		rules = { { id = "resolve_five", cause = "proxy", when = { stage = { "resolve" }, exit = { 5, 6 } } },
			{ id = "any_five", cause = "unknown", when = { exit = { 5 } } } },
	}
end

--- Lists of the declared length that are not dense: an unexpected key hides the
--- hole at one, so only looking at each key tells them from a real list.
local function not_lists(first, second)
	return { "text", {}, { first, nil, second }, { nil, second, extra = first }, { nil, second, [0] = first },
		{ nil, second, [5] = first }, { nil, second, [1.5] = first } }
end

--- The refusal a call raises, without the source position LuaJIT may prefix.
--- @param fn function
--- @param label string|nil
--- @return string
local function raised(fn, label)
	return (tostring(helpers.assert_throws(fn, label)):gsub("^.-%.lua:%d+: ", ""))
end

--- @param message string The refusal expected.
--- @param mutate function Breaks one part of the policy.
--- @param label string
local function refuses(message, mutate, label)
	local value = policy()
	local replaced = mutate(value)
	local err = raised(function() Failure.new(replaced ~= nil and replaced or value) end, label)
	helpers.assert_eq(err, message, label)
end

helpers.describe("network failure policy: refusals", function()
	helpers.it("accepts the small policy the refusals below start from", function()
		helpers.assert_eq(Failure.new(policy()).kind("proxy"), "offline")
	end)

	helpers.it("refuses another schema", function()
		refuses("unsupported managed network policy", function() return 7 end, "a number")
		refuses("unsupported managed network policy", function(value) value.schema_version = 2 end, "schema 2")
	end)

	helpers.it("refuses a policy that misses a section", function()
		for _, section in ipairs({ "fields", "causes", "actions", "rules", "capabilities" }) do
			refuses("incomplete managed network policy", function(value) value[section] = nil end, section)
		end
		for _, list in ipairs(not_lists("alive", "ready")) do
			refuses("incomplete managed network policy", function(value) value.capabilities = list end, "capabilities")
		end
	end)

	helpers.it("refuses a default cause it does not declare", function()
		refuses("invalid default cause", function(value) value.default_cause = nil end, "absent")
		refuses("invalid default cause", function(value) value.default_cause = "other" end, "undeclared")
		refuses("invalid default cause", function(value) value.default_cause = 1; value.causes[1] = value.causes.unknown end, "a number")
	end)

	helpers.it("refuses capabilities that are not distinct names", function()
		for _, wrong in ipairs({ "", 1, "alive" }) do
			refuses("invalid capability", function(value) value.capabilities[2] = wrong end, tostring(wrong))
		end
	end)

	helpers.it("refuses a receipt field without a known type or with a wrong enum", function()
		refuses("invalid receipt field", function(value) value.fields[1] = { type = "string" } end, "a numeric name")
		refuses("invalid receipt field", function(value) value.fields.note = 7 end, "not a table")
		refuses("invalid receipt field", function(value) value.fields.note.type = "boolean" end, "another type")
		refuses("receipt enum must not be empty", function(value) value.fields.stage.values = {} end, "an empty enum")
		for _, wrong in ipairs({ "1", 1.5, 0 / 0, math.huge, -math.huge }) do
			refuses("invalid receipt enum value", function(value) value.fields.code.values[2] = wrong end, tostring(wrong))
		end
		refuses("invalid receipt enum value", function(value) value.fields.stage.values[2] = 1 end, "a number among strings")
	end)
end)

helpers.describe("network failure policy: refused actions, causes and rules", function()
	helpers.it("refuses an action without a label or a declared capability", function()
		local message = "invalid managed network action"
		refuses(message, function(value) value.actions[1] = value.actions.retry end, "a numeric id")
		refuses(message, function(value) value.actions.retry = 7 end, "not a table")
		refuses(message, function(value) value.actions.retry.label_key = 1 end, "a numeric label")
		refuses(message, function(value) value.actions.retry.label_key = "" end, "an empty label")
		refuses(message, function(value) value.actions.retry.requires = {} end, "no capability")
		refuses("action needs an undeclared capability", function(value) value.actions.retry.requires[2] = "other" end, "undeclared")
	end)

	helpers.it("refuses kinds that are not names", function()
		refuses("managed network policy needs its presentation kinds", function(value) value.kinds = nil end, "absent")
		for _, wrong in ipairs({ "", 1 }) do
			refuses("invalid failure kind", function(value) value.kinds[2] = wrong end, tostring(wrong))
		end
	end)

	helpers.it("refuses a cause without a message, a declared kind or a declared action", function()
		local message = "invalid managed network cause"
		refuses(message, function(value) value.causes[1] = value.causes.proxy end, "a numeric id")
		refuses(message, function(value) value.causes.proxy = 7 end, "not a table")
		refuses(message, function(value) value.causes.proxy.message_key = 1 end, "a numeric message")
		refuses(message, function(value) value.causes.proxy.message_key = "" end, "an empty message")
		refuses(message, function(value) value.causes.proxy.actions = {} end, "no action")
		refuses(message, function(value) value.causes.proxy.kind = "other" end, "an undeclared kind")
		refuses("cause has an undeclared action", function(value) value.causes.proxy.actions[2] = "other" end, "undeclared")
	end)

	helpers.it("refuses a rule without an identity, a cause or evidence", function()
		local message = "invalid failure rule"
		refuses(message, function(value) value.rules[2] = 7 end, "not a table")
		refuses(message, function(value) value.rules[2].id = 1 end, "a numeric id")
		refuses(message, function(value) value.rules[2].id = "" end, "an empty id")
		refuses(message, function(value) value.rules[2].id = "resolve_five" end, "a repeated id")
		refuses(message, function(value) value.rules[2].cause = "other" end, "an undeclared cause")
		refuses(message, function(value) value.rules[2].when = "always" end, "evidence that is not a table")
		refuses(message, function(value) value.rules[2].when = {} end, "no evidence")
		refuses("rule has an undeclared receipt field", function(value) value.rules[2].when.other = { 1 } end, "undeclared")
		refuses("rule has an undeclared receipt field", function(value) value.rules[2].when.exit = {} end, "no value")
		refuses("invalid rule receipt value", function(value) value.rules[2].when.exit = { "5" } end, "a mistyped value")
		refuses("invalid rule receipt value", function(value) value.rules[2].when.stage = { "other" } end, "outside the enum")
	end)
end)

helpers.describe("network failure contract: classification", function()
	local contract = Failure.new(policy())
	local all = { alive = true, ready = true }

	helpers.it("reports the first rule whose every field matches", function()
		helpers.assert_eq(contract.classify({ stage = "resolve", exit = 5 }, all), { cause = "proxy", message_key = "message.proxy",
			kind = "offline", evidence = "resolve_five", actions = { { id = "retry", label_key = "label.retry" },
				{ id = "report", label_key = "label.report" } } })
		helpers.assert_eq(contract.classify({ stage = "connect", exit = 5 }, all), { cause = "unknown", message_key = "message.unknown",
			kind = "error", evidence = "any_five", actions = { { id = "report", label_key = "label.report" } } })
	end)

	helpers.it("proves nothing from evidence no rule names", function()
		for _, receipt in ipairs({ {}, { exit = 7 }, { exit = 6 }, { stage = "resolve" }, { stage = "resolve", other = 5 } }) do
			local report = contract.classify(receipt, all)
			helpers.assert_eq({ report.cause, report.evidence }, { "unknown", "insufficient_evidence" })
		end
	end)

	helpers.it("discards a receipt whose declared field is malformed, whatever else it holds", function()
		for _, wrong in ipairs({ { exit = 5, stage = "other" }, { exit = 5, stage = 1 }, { exit = 5, note = 1 }, { exit = 5, code = 3 },
			{ exit = "5", stage = "resolve" }, { exit = "five" }, { exit = {} }, { exit = 5.5 }, { exit = math.huge }, { exit = -math.huge }, { exit = 0 / 0 } }) do
			local report = contract.classify(wrong, all)
			helpers.assert_eq({ report.cause, report.evidence }, { "unknown", "invalid_receipt" })
		end
		helpers.assert_eq(contract.classify({ exit = 5, undeclared = {} }, all).evidence, "any_five", "undeclared metadata is ignored")
	end)

	helpers.it("fails closed on a field whose type it no longer knows", function()
		local changing = policy()
		local built = Failure.new(changing)
		changing.fields.note.type = "boolean"
		for _, note in ipairs({ true, "text", 5 }) do
			helpers.assert_eq(built.classify({ exit = 5, note = note }, all).evidence, "invalid_receipt")
		end
	end)

	helpers.it("offers an action only when each capability is exactly true", function()
		for _, case in ipairs({ { { alive = true, ready = true }, 2 }, { { alive = true, ready = false }, 1 },
			{ { alive = true, ready = "yes" }, 1 }, { { ready = true }, 0 }, { {}, 0 } }) do
			helpers.assert_eq(#contract.actions("proxy", case[1]), case[2])
		end
	end)

	helpers.it("refuses an unknown cause, absent capabilities and a receipt that is not a table", function()
		helpers.assert_eq(raised(function() contract.actions("other", {}) end), "invalid failure action context")
		helpers.assert_eq(raised(function() contract.actions("proxy", nil) end), "invalid failure action context")
		helpers.assert_eq(raised(function() contract.kind("other") end), "unknown managed network cause")
		helpers.assert_eq(raised(function() contract.kind(nil) end), "unknown managed network cause")
		helpers.assert_eq(raised(function() contract.classify("receipt", {}) end),
			"managed network receipt must be a table")
	end)
end)

helpers.describe("network failure contract: canonical loader", function()
	local POLICY = '{"schema_version":1,"fields":{"exit":{"type":"integer"}},"capabilities":["alive"],"kinds":["offline"],'
		.. '"actions":{"retry":{"label_key":"l","requires":["alive"]}},'
		.. '"causes":{"proxy":{"message_key":"m","kind":"offline","actions":["retry"]}},"default_cause":"proxy",'
		.. '"rules":[{"id":"five","cause":"proxy","when":{"exit":[5]}}]}'

	helpers.it("reads the shared policy once and keeps its contract", function()
		local resolved, reads = {}, {}
		local load = Failure.canonical_loader(function(relative) resolved[#resolved + 1] = relative; return "/shared/" .. relative end,
			function(path) reads[#reads + 1] = path; return POLICY end)
		local contract = load()
		helpers.assert_eq(contract.kind("proxy"), "offline")
		helpers.assert_true(load() == contract)
		helpers.assert_eq(resolved, { "core/network/data/managed_network.json" })
		helpers.assert_eq(reads, { "/shared/core/network/data/managed_network.json" })
	end)

	helpers.it("raises when the policy has no path or no content, and tries again later", function()
		local reads, content = 0, nil
		local function read() reads = reads + 1; return content end
		local message = "the canonical managed network policy is unreadable"
		helpers.assert_eq(raised(Failure.canonical_loader(function() return nil end, read)), message)
		helpers.assert_eq(reads, 0, "no path, no read")
		local load = Failure.canonical_loader(function() return "/policy" end, read)
		helpers.assert_eq(raised(load), message)
		content = POLICY
		helpers.assert_eq(load().kind("proxy"), "offline")
	end)
end)

helpers.describe("network failure contract: report of one receipt", function()
	--- @return table logger, table lines
	local function recorder()
		local lines = {}
		return { error = function(tag, message, ...) lines[#lines + 1] = tag .. "|" .. string.format(message, ...) end }, lines
	end

	helpers.it("reports a receipt without offering an action, and logs nothing", function()
		local contract = Failure.new(policy())
		local logger, lines = recorder()
		local report = Failure.report(function() return contract end, { stage = "resolve", exit = 5 }, logger, "net", "registry")
		helpers.assert_eq(report, { cause = "proxy", message_key = "message.proxy", kind = "offline", evidence = "resolve_five", actions = {} })
		helpers.assert_eq(lines, {})
	end)

	helpers.it("proves nothing without a receipt, and never loads the policy for it", function()
		local logger, lines = recorder()
		local loads = 0
		local function contract() loads = loads + 1; error("unreadable", 0) end
		for _, receipt in ipairs({ false, "receipt", {} }) do
			helpers.assert_nil(Failure.report(contract, receipt, logger, "net", "registry"))
		end
		helpers.assert_eq({ loads, #lines }, { 0, 0 })
	end)

	helpers.it("says a computer is offline for that kind alone", function()
		local contract = Failure.new(policy())
		local logger = recorder()
		local function is_offline(receipt)
			return Failure.is_offline(function() return contract end, receipt, logger, "net", "registry")
		end
		helpers.assert_eq(is_offline({ stage = "resolve", exit = 5 }), true)
		helpers.assert_eq(is_offline({ stage = "resolve", exit = 99 }), false)
		helpers.assert_eq(is_offline(nil), false)
	end)

	helpers.it("logs whose receipt could not be classified, and why", function()
		local logger, lines = recorder()
		helpers.assert_nil(Failure.report(function() error("unreadable", 0) end, { exit = 5 }, logger, "net", "registry"))
		helpers.assert_eq(lines, { "net|The registry failure receipt could not be classified: unreadable." })
	end)
end)
