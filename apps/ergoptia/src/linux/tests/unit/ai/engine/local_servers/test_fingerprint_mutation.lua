--- tests/unit/ai/engine/local_servers/test_fingerprint_mutation.lua

--- ==============================================================================
--- MODULE: Local Server Fingerprint Boundaries
--- DESCRIPTION:
--- Pins rule validation, shared address grouping and body identification of
--- ai.engine.local_servers.fingerprint with their exact refusal reasons.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Fingerprint = require("ai.engine.local_servers.fingerprint")

local URL = "http://127.0.0.1:8000/v1"

--- Parses rows a and b of one shared address with the given fingerprints.
--- @param first any
--- @param second any
--- @return table identities
--- @return table errors
local function pair_of(first, second)
	return Fingerprint.parse({ servers = {
		a = { base_url = URL, fingerprint = first }, b = { base_url = URL, fingerprint = second },
	} }, { "a", "b" })
end

--- Builds a fingerprint rule.
--- @param value string
--- @param field string|nil
--- @return table
local function rule(value, field)
	return { model_field = field or "owned_by", equals = value }
end





-- =====================================
-- =====================================
-- ======= 1/ Parsing ==================
-- =====================================
-- =====================================

helpers.describe("local fingerprint parsing", function()
	helpers.it("groups rows sharing an address in server_order", function()
		local identities, errors = Fingerprint.parse({ servers = {
			a = { base_url = URL, fingerprint = rule("a", "_f1") }, b = { base_url = URL },
			c = { base_url = "http://other/v1" }, d = { base_url = 5 }, e = "text", f = { base_url = 5 },
		} }, { "b", "a", "c", "d", "e", "f", "missing" })
		helpers.assert_eq(errors, {})
		helpers.assert_eq(identities, {
			a = { group = { "b", "a" }, rule = rule("a", "_f1") },
			b = { group = { "b", "a" } },
		})
		helpers.assert_true(identities.a.group ~= identities.b.group, "each row owns its group list")
	end)

	helpers.it("answers nothing for a malformed catalogue", function()
		for index, root in ipairs({ "x", {}, { servers = "x" } }) do
			local identities, errors = Fingerprint.parse(root, { "a", "b" })
			helpers.assert_eq(identities, {}, "case " .. index)
			helpers.assert_eq(errors, {}, "case " .. index)
		end
		local identities = Fingerprint.parse(nil, { "a" })
		helpers.assert_eq(identities, {})
	end)

	helpers.it("refuses each invalid rule with its reason", function()
		local cases = {
			{ "text", "a.fingerprint must be an object" },
			{ Json.array({}), "a.fingerprint must be an object" },
			{ { equals = "x" }, "a.fingerprint.model_field must be a field name" },
			{ rule("x", "a-b"), "a.fingerprint.model_field must be a field name" },
			{ rule("x", "1a"), "a.fingerprint.model_field must be a field name" },
			{ rule("x", ""), "a.fingerprint.model_field must be a field name" },
			{ { model_field = "f" }, "a.fingerprint.equals must be a non-empty string" },
			{ { model_field = "f", equals = "" }, "a.fingerprint.equals must be a non-empty string" },
			{ { model_field = "f", equals = 5 }, "a.fingerprint.equals must be a non-empty string" },
		}
		for _, case in ipairs(cases) do
			local identities, errors = pair_of(case[1], nil)
			helpers.assert_eq(errors, { case[2] })
			helpers.assert_eq(identities.a, { group = { "a", "b" } })
		end
	end)

	helpers.it("refuses a rule on an address no other row shares", function()
		local identities, errors = Fingerprint.parse({ servers = {
			z = { base_url = "http://z/v1", fingerprint = rule("z") },
			y = { fingerprint = rule("y") },
			a = { base_url = "http://a/v1" },
		} }, { "z", "y", "a" })
		helpers.assert_eq(identities, {})
		helpers.assert_eq(errors, {
			"y.fingerprint is declared on an address no other row shares",
			"z.fingerprint is declared on an address no other row shares",
		})
	end)

	helpers.it("drops two identical rules and reports the later id once", function()
		local identities, errors = pair_of(rule("same"), rule("same"))
		helpers.assert_eq(errors, { "b.fingerprint repeats the one of a" })
		helpers.assert_eq(identities.a.rule, nil)
		helpers.assert_eq(identities.b.rule, nil)
	end)

	helpers.it("keeps rules that differ by value or by field", function()
		for _, second in ipairs({ rule("other"), rule("same", "root") }) do
			local identities, errors = pair_of(rule("same"), second)
			helpers.assert_eq(errors, {})
			helpers.assert_eq(identities.a.rule, rule("same"))
			helpers.assert_eq(identities.b.rule, second)
		end
	end)
end)

helpers.describe("local fingerprint comparison scope", function()
	helpers.it("compares only rows of the same address", function()
		local identities, errors = Fingerprint.parse({ servers = {
			a = { base_url = URL, fingerprint = rule("x") }, b = { base_url = URL },
			c = { base_url = "http://c/v1", fingerprint = rule("x") }, d = { base_url = "http://c/v1" },
		} }, { "a", "b", "c", "d" })
		helpers.assert_eq(errors, {})
		helpers.assert_eq(identities.a.rule, rule("x"))
		helpers.assert_eq(identities.c.rule, rule("x"))
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Identification ===========
-- =====================================
-- =====================================

helpers.describe("local fingerprint identification", function()
	local identities = pair_of(rule("a"), rule("b"))

	--- Identifies a body probed for row a.
	--- @param body any
	--- @param table_of table|nil
	--- @return table { named, reason }
	local function identify(body, table_of)
		return { Fingerprint.identify(body, "a", table_of or identities) }
	end

	helpers.it("reports unshared without an identity", function()
		helpers.assert_eq({ Fingerprint.identify("{}", "z", identities) }, { nil, "unshared" })
		helpers.assert_eq({ Fingerprint.identify("{}", "a", nil) }, { nil, "unshared" })
		helpers.assert_eq({ Fingerprint.identify("{}", "a", "x") }, { nil, "unshared" })
	end)

	helpers.it("reports invalid for every non-listing body", function()
		for _, body in ipairs({ "nope", "[]", "3", "{}", '{"data":{}}', '{"data":"x"}' }) do
			helpers.assert_eq(identify(body), { nil, "invalid" }, body)
		end
		helpers.assert_eq(identify(nil), { nil, "invalid" })
		helpers.assert_eq(identify(5), { nil, "invalid" })
	end)

	helpers.it("names the one matching row however many models carry it", function()
		helpers.assert_eq(identify('{"data":[1,null,{"owned_by":"b"},{"owned_by":"b"}]}'), { "b", "match" })
		helpers.assert_eq(identify('{"data":[{"owned_by":"zz"},{"owned_by":"a"}]}'), { "a", "match" })
	end)

	helpers.it("reports unknown and ambiguous listings", function()
		helpers.assert_eq(identify('{"data":[{"owned_by":"zz"}]}'), { nil, "unknown" })
		helpers.assert_eq(identify('{"data":[{"owned_by":"a"},{"owned_by":"b"}]}'), { nil, "ambiguous" })
	end)

	helpers.it("tolerates a group member without identity or rule", function()
		local partial = { a = { group = { "gone", "a", "b" } }, b = { group = { "a", "b" }, rule = rule("b") } }
		helpers.assert_eq(identify('{"data":[{"owned_by":"b"}]}', partial), { "b", "match" })
		helpers.assert_eq(identify('{"data":[{}]}', partial), { nil, "unknown" })
	end)
end)
