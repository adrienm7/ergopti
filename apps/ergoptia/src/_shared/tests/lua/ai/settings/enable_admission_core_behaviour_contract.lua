--- _shared/tests/lua/ai/settings/enable_admission_core_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Local AI Enable Admission Behaviour Contract
--- DESCRIPTION:
--- An Ollama enable is admitted only on a complete /api/version receipt, and
--- only while the request that asked for it still describes the live, disabled,
--- unpaused and unblocked preference. Every other input is a refusal.
--- ==============================================================================

local M = {}
local Policy = require("ai.engine.settings.enable_admission_core")

--- Registers the probe requirement and receipt cases.
--- @param helpers table
local function receipt_cases(helpers)
	helpers.it("only the Ollama backend needs a probe, of /api/version", function()
		helpers.assert_eq(Policy.VERSION_PATH, "/api/version")
		helpers.assert_eq(Policy.requires_probe("ollama"), true)
		for _, backend in ipairs({ "api", "Ollama", "", 1 }) do
			helpers.assert_eq(Policy.requires_probe(backend), false, tostring(backend))
		end
		helpers.assert_eq(Policy.requires_probe(nil), false, "nil")
	end)

	helpers.it("a complete version answer is admitted without a reason", function()
		for _, truncated in ipairs({ false, "none" }) do
			local result = { ok = true, status = 200, body = '{"version":"0.6.2","extra":1}' }
			if truncated == false then result.body_truncated = false end
			local admitted, reason = Policy.receipt(result)
			helpers.assert_eq(admitted, true, tostring(truncated))
			helpers.assert_eq(reason, nil)
		end
	end)

	helpers.it("a failed or unreadable answer is refused with its reason", function()
		local body = '{"version":"1"}'
		local down, unread = "ollama_unreachable", "unreadable_ollama_receipt"
		local cases = {
			{ "no result", nil, down },
			{ "a string result", "200", down },
			{ "transport failure", { ok = false, status = 200, body = body }, down },
			{ "truthy but not true", { ok = "true", status = 200, body = body }, down },
			{ "status 199", { ok = true, status = 199, body = body }, down },
			{ "status 201", { ok = true, status = 201, body = body }, down },
			{ "textual status", { ok = true, status = "200", body = body }, down },
			{ "no body", { ok = true, status = 200 }, unread },
			{ "non-text body", { ok = true, status = 200, body = { version = "1" } }, unread },
			{ "truncated body", { ok = true, status = 200, body = body, body_truncated = true }, unread },
			{ "invalid JSON", { ok = true, status = 200, body = "{" }, unread },
			{ "a JSON string", { ok = true, status = 200, body = '"version"' }, unread },
			{ "a JSON number", { ok = true, status = 200, body = "1" }, unread },
			{ "a JSON array", { ok = true, status = 200, body = '["1"]' }, unread },
			{ "a JSON null", { ok = true, status = 200, body = "null" }, unread },
			{ "no version", { ok = true, status = 200, body = "{}" }, unread },
			{ "numeric version", { ok = true, status = 200, body = '{"version":1}' }, unread },
			{ "empty version", { ok = true, status = 200, body = '{"version":""}' }, unread },
		}
		for _, case in ipairs(cases) do
			local admitted, reason = Policy.receipt(case[2])
			helpers.assert_eq(admitted, false, case[1])
			helpers.assert_eq(reason, case[3], case[1])
		end
	end)
end

--- A matching captured and live pair, with one side's field replaced.
--- @param side string|nil "captured", "live" or "both".
--- @param key string|nil Field to replace.
--- @param value any Replacement; nil removes the field.
--- @return table captured
--- @return table live
local function pair_with(side, key, value)
	local captured = { backend = "ollama", model = "qwen3:4b", origin = "http://127.0.0.1:11434", generation = 3 }
	local live = { backend = "ollama", model = "qwen3:4b", origin = "http://127.0.0.1:11434", generation = 3,
		enabled = false, paused = false, blocked = false }
	if side == "captured" or side == "both" then captured[key] = value end
	if side == "live" or side == "both" then live[key] = value end
	return captured, live
end

--- Registers the currency cases.
--- @param helpers table
local function current_cases(helpers)
	helpers.it("an unchanged request on a disabled preference is current", function()
		helpers.assert_eq(Policy.current(pair_with()), true)
		helpers.assert_eq(Policy.current(pair_with("both", "generation", 0)), true, "generation zero")
	end)

	helpers.it("a missing snapshot is not current", function()
		local captured, live = pair_with()
		for _, bad in ipairs({ 5, "ollama", true }) do
			helpers.assert_eq(Policy.current(bad, live), false, "captured " .. tostring(bad))
			helpers.assert_eq(Policy.current(captured, bad), false, "live " .. tostring(bad))
		end
		helpers.assert_eq(Policy.current(nil, live), false, "no captured snapshot")
		helpers.assert_eq(Policy.current(captured, nil), false, "no live snapshot")
	end)

	helpers.it("any gate, identity or generation that moved makes it stale", function()
		local cases = {
			{ "already enabled", "live", "enabled", true },
			{ "unknown enabled state", "live", "enabled", nil },
			{ "paused", "live", "paused", true },
			{ "unknown pause state", "live", "paused", nil },
			{ "blocked", "live", "blocked", true },
			{ "unknown block state", "live", "blocked", nil },
			{ "backend changed", "live", "backend", "api" },
			{ "model changed", "live", "model", "llama3" },
			{ "origin changed", "live", "origin", "http://other:11434" },
			{ "another backend on both sides", "both", "backend", "api" },
			{ "no model on either side", "both", "model", nil },
			{ "numeric model on both sides", "both", "model", 4 },
			{ "empty origin on both sides", "both", "origin", "" },
			{ "newer generation", "live", "generation", 4 },
			{ "older generation", "live", "generation", 2 },
			{ "no generation on either side", "both", "generation", nil },
			{ "textual generation", "both", "generation", "3" },
			{ "negative generation", "both", "generation", -1 },
			{ "fractional generation", "both", "generation", 1.5 },
			{ "infinite generation", "both", "generation", math.huge },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(Policy.current(pair_with(case[2], case[3], case[4])), false, case[1])
		end
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Shared local AI enable admission", function()
		receipt_cases(helpers)
		current_cases(helpers)
	end)
end

return M
