--- _shared/tests/lua/ai/settings/profile_registry_codec_behaviour_contract.lua

--- ==============================================================================
--- MODULE: User LLM Profile Registry Codec Behaviour Contract
--- DESCRIPTION:
--- The llm.user_profiles string every OS shares: "v1:" + base64 of a JSON array,
--- the empty string for no profile, and a refusal of anything else so a stored
--- value this build cannot read is never overwritten. Envelopes are literals.
--- ==============================================================================

local M = {}
local Codec = require("ai.engine.settings.profile_registry_codec")
local Json = require("core.text.engine.json")

--- Asserts that a call raises with a message naming the problem.
--- @param helpers table
--- @param label string
--- @param needle string Part of the expected message.
--- @param call function
--- @param argument any
local function refuses(helpers, label, needle, call, argument)
	local ok, message = pcall(call, argument)
	helpers.assert_eq(ok, false, label .. " must raise")
	helpers.assert_contains(tostring(message), needle, label)
end

--- Registers the cases recognising an older build's payload.
--- @param helpers table
local function outdated_cases(helpers)
	helpers.it("only non-empty unversioned text is an older build's shape", function()
		local cases = {
			{ "legacy JSON", "[{}]", true },
			{ "plain word", "legacy", true },
			{ "version without number", "v:abc", true },
			{ "version without colon", "v1", true },
			{ "prefix not at the start", " v1:W10=", true },
			{ "empty", "", false },
			{ "current envelope", "v1:W10=", false },
			{ "newer version", "v12:abc", false },
			{ "damaged current envelope", "v1:!!!", false },
			{ "nil", nil, false },
			{ "number", 3, false },
			{ "table", {}, false },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(Codec.is_outdated(case[2]), case[3], case[1])
		end
	end)
end

--- Registers the decoding cases.
--- @param helpers table
local function decode_cases(helpers)
	helpers.it("the empty string is an empty registry", function()
		local registry = Codec.decode("")
		helpers.assert_eq(type(registry), "table")
		helpers.assert_eq(next(registry), nil)
	end)

	helpers.it("a v1 envelope yields its records", function()
		local registry = Codec.decode("v1:W3sibmFtZSI6IkEifV0=")
		helpers.assert_eq(#registry, 1)
		helpers.assert_eq(registry[1].name, "A")
		helpers.assert_eq(#Codec.decode("v1:ICAKWyBd"), 0, "leading whitespace before the array")
	end)

	helpers.it("unreadable entries and explicit nulls survive a round trip", function()
		local payload = "v1:WzEsbnVsbCwieCJd"
		local registry = Codec.decode(payload)
		helpers.assert_eq(#registry, 3)
		helpers.assert_eq(registry[1], 1)
		helpers.assert_eq(Json.is_null(registry[2]), true)
		helpers.assert_eq(registry[3], "x")
		helpers.assert_eq(Codec.encode(registry), payload)
	end)

	helpers.it("anything that is not a readable v1 array is refused", function()
		local cases = {
			{ "nil", nil, "requires a string" },
			{ "number", 1, "requires a string" },
			{ "newer version", "v2:W10=", "unknown user profile registry version" },
			{ "unversioned", "W10=", "unknown user profile registry version" },
			{ "damaged base64", "v1:!!!", "invalid user profile base64 envelope" },
			{ "JSON object", "v1:e30=", "JSON must be an array" },
			{ "object holding an array", "v1:eyJhIjpbMV19", "JSON must be an array" },
			{ "text before the bracket", "v1:eFtd", "JSON must be an array" },
			{ "truncated array", "v1:Ww==", "registry must be an array" },
		}
		for _, case in ipairs(cases) do
			refuses(helpers, case[1], case[3], Codec.decode, case[2])
		end
	end)
end

--- Registers the encoding cases.
--- @param helpers table
local function encode_cases(helpers)
	helpers.it("an empty registry stays sparse and records are enveloped", function()
		helpers.assert_eq(Codec.encode({}), "")
		helpers.assert_eq(Codec.encode({ { name = "A" } }), "v1:W3sibmFtZSI6IkEifV0=")
	end)

	helpers.it("only a dense array is encoded", function()
		local cases = {
			{ "nil", nil, "must be an array" },
			{ "string", "[]", "must be an array" },
			{ "named key", { "a", name = "x" }, "must be dense" },
			{ "index zero", { [0] = "z", "a" }, "must be dense" },
			{ "negative index", { [-1] = "z", "a" }, "must be dense" },
			{ "fractional index", { "a", "b", [1.5] = "c" }, "must be dense" },
			{ "index past the end", { [1] = "a", [5] = "e" }, "must be dense" },
			-- Constructors whose length counts the last index on Lua 5.4 and LuaJIT.
			{ "hole in the middle", { "a", nil, "c", "d" }, "must not contain holes" },
			{ "hole at the start", { nil, "b" }, "must not contain holes" },
		}
		for _, case in ipairs(cases) do
			refuses(helpers, case[1], case[3], Codec.encode, case[2])
		end
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Shared user profile registry codec", function()
		outdated_cases(helpers)
		decode_cases(helpers)
		encode_cases(helpers)
	end)
end

return M
