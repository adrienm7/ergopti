--- tests/unit/ai/engine/remote/test_token_exchange_parse_mutation.lua

--- ==============================================================================
--- MODULE: Token Exchange Auth Blocks, Every Refusal (Linux)
--- DESCRIPTION:
--- Pins _shared/ai/engine/api/token_exchange.lua parse(): the exact copy an
--- accepted auth block gives, the exact reason of each refusal, and both sides
--- of every bound.
---
--- FEATURES & RATIONALE:
--- 1. One valid block per describe, changed one field at a time: a refusal can
---    only come from the field named, and its reason names that field.
--- 2. The shared corpus replays validity alone, so a check that refused for
---    another reason, or a bound moved by one, passed it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Exchange = require("ai.engine.api.token_exchange")

-- A value that removes a field from the valid block.
local ABSENT = {}

--- A copy of a table with some fields replaced or, given ABSENT, removed.
--- @param base table
--- @param set table|nil
--- @return table copy
local function changed(base, set)
	local copy = {}
	for key, value in pairs(base) do copy[key] = value end
	for key, value in pairs(set or {}) do copy[key] = value end
	for key, value in pairs(copy) do
		if value == ABSENT then copy[key] = nil end
	end
	return copy
end

--- A valid auth block without an assertion.
--- @param set table|nil Fields to replace.
--- @return table
local function auth_block(set)
	return changed({
		kind = "token_exchange", token_url = "https://token.example/v1",
		body = { grant_type = "apikey", secret = "{key}" },
		token_field = "access_token", expires_field = "expires_in",
		default_expires_seconds = 3600, refresh_margin_seconds = 300,
	}, set)
end

--- A valid auth block whose assertion block has some fields replaced.
--- @param set table|nil Fields of the assertion block to replace.
--- @return table
local function assertion_block(set)
	return auth_block({ assertion = changed({
		key_type = "service_account", body = { grant_type = "jwt", assertion = "{assertion}" },
		issuer_field = "client_email", private_key_field = "private_key", key_id_field = "private_key_id",
		scope = "https://scope.example/all", lifetime_seconds = 600,
	}, set) })
end

--- Asserts that a block is refused for exactly one reason.
--- @param block any
--- @param expected string
--- @param label string
local function assert_refused(block, expected, label)
	local auth, reason = Exchange.parse(block)
	helpers.assert_nil(auth, label)
	helpers.assert_eq(reason, expected, label)
end

--- Asserts that a block is accepted with no reason.
--- @param block table
--- @param label string
--- @return table auth
local function assert_accepted(block, label)
	local auth, reason = Exchange.parse(block)
	helpers.assert_type(auth, "table", label .. ": " .. tostring(reason))
	helpers.assert_nil(reason, label)
	return auth
end

-- Values that are no field name: wrong type, empty, or refused by one end of
-- the pattern.
local BAD_NAMES = { ABSENT, 5, true, {}, "", "1a", "-a", "a-b", "a b", "a.b", "a\n" }
local GOOD_NAMES = { "a", "_", "_a1", "Z9_z" }




-- =========================================
-- =========================================
-- ======= 1/ The auth block ===============
-- =========================================
-- =========================================

helpers.describe("Token exchange parse: the auth block", function()
	helpers.it("publishes its bounds", function()
		helpers.assert_eq(Exchange.MIN_EXPIRES_SECONDS, 60)
		helpers.assert_eq(Exchange.MAX_EXPIRES_SECONDS, 86400)
		helpers.assert_eq(Exchange.MAX_ASSERTION_SECONDS, 3600)
		helpers.assert_eq(Exchange.MAX_SERVICE_MESSAGE_BYTES, 200)
	end)

	helpers.it("an absent block is neither an auth nor a refusal", function()
		helpers.assert_eq({ n = select("#", Exchange.parse(nil)), Exchange.parse(nil) }, { n = 2 })
	end)

	helpers.it("copies every field of an accepted block and nothing else", function()
		local raw = auth_block({ note = "not a field of the contract" })
		local auth = assert_accepted(raw, "valid block")
		helpers.assert_eq(auth, {
			kind = "token_exchange", token_url = "https://token.example/v1",
			body = { grant_type = "apikey", secret = "{key}" },
			token_field = "access_token", expires_field = "expires_in",
			default_expires_seconds = 3600, refresh_margin_seconds = 300,
		})
		raw.body.secret = "changed later"
		helpers.assert_eq(auth.body.secret, "{key}", "the body is a copy")
	end)

	helpers.it("refuses a block that is no object, or of another kind", function()
		for _, raw in ipairs({ "token_exchange", 5, true, false }) do
			assert_refused(raw, "auth must be an object", tostring(raw))
		end
		for _, kind in ipairs({ ABSENT, "token_exchang", "Token_exchange", true }) do
			assert_refused(auth_block({ kind = kind }), "auth.kind must be token_exchange", tostring(kind))
		end
	end)

	helpers.it("takes only a whole https token address", function()
		for _, url in ipairs({ ABSENT, 5, {}, "", "https://", "http://token.example", "xhttps://token.example",
			"https://token.example/a b", "https://token.example/{key}", "https://token.example/}",
			"https://token.example\n" }) do
			assert_refused(auth_block({ token_url = url }), "auth.token_url must be an https address", tostring(url))
		end
		helpers.assert_eq(assert_accepted(auth_block({ token_url = "https://t" }), "one character").token_url, "https://t")
	end)

	helpers.it("names the answer field that is no field name", function()
		for _, field in ipairs({ "token_field", "expires_field" }) do
			for _, value in ipairs(BAD_NAMES) do
				assert_refused(auth_block({ [field] = value }), "auth." .. field .. " must be a field name",
					field .. " = " .. tostring(value))
			end
			for _, value in ipairs(GOOD_NAMES) do
				helpers.assert_eq(assert_accepted(auth_block({ [field] = value }), value)[field], value)
			end
		end
	end)

	helpers.it("bounds the default lifetime, both ends included", function()
		local reason = "auth.default_expires_seconds must be a whole number of seconds in bounds"
		for _, value in ipairs({ ABSENT, "3600", true, 59, 86401, 0, -3600, 3600.5, 0 / 0, math.huge }) do
			assert_refused(auth_block({ default_expires_seconds = value, refresh_margin_seconds = 0 }), reason, tostring(value))
		end
		for _, value in ipairs({ 60, 61, 86399, 86400 }) do
			local auth = assert_accepted(auth_block({ default_expires_seconds = value, refresh_margin_seconds = 0 }), tostring(value))
			helpers.assert_eq(auth.default_expires_seconds, value)
		end
	end)

	helpers.it("bounds the refresh margin from zero to just under half the default lifetime", function()
		local reason = "auth.refresh_margin_seconds must be a whole number below half the default lifetime"
		for _, value in ipairs({ ABSENT, "10", true, -1, 0.5, 29.5, 50, 51, 0 / 0 }) do
			assert_refused(auth_block({ default_expires_seconds = 100, refresh_margin_seconds = value }), reason, tostring(value))
		end
		for _, value in ipairs({ 0, 1, 49 }) do
			local auth = assert_accepted(auth_block({ default_expires_seconds = 100, refresh_margin_seconds = value }), tostring(value))
			helpers.assert_eq(auth.refresh_margin_seconds, value)
		end
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ The form body ================
-- =========================================
-- =========================================

helpers.describe("Token exchange parse: the form body", function()
	helpers.it("refuses a body that is no object or holds nothing", function()
		for _, body in ipairs({ ABSENT, "secret={key}", 5, {} }) do
			assert_refused(auth_block({ body = body }), "auth.body must be a non-empty object", type(body))
		end
	end)

	helpers.it("takes only names holding strings", function()
		local reason = "auth.body fields must be names holding strings"
		assert_refused(auth_block({ body = { "{key}" } }), reason, "a list")
		for _, name in ipairs({ "", "1a", "a-b", "a b", "a&b" }) do
			assert_refused(auth_block({ body = { [name] = "{key}" } }), reason, name)
		end
		for _, value in ipairs({ 5, true, { "{key}" } }) do
			assert_refused(auth_block({ body = { secret = value } }), reason, tostring(value))
		end
	end)

	helpers.it("accepts the key and its named fields as placeholders", function()
		for _, value in ipairs({ "{key}", "{key.client_id}", "{key._a1}", "a{key}b", "{key.a}:{key.b}", "{key} {" }) do
			helpers.assert_eq(assert_accepted(auth_block({ body = { secret = value } }), value).body, { secret = value })
		end
	end)

	helpers.it("names the unknown placeholder and the field that holds it", function()
		for _, placeholder in ipairs({ "", "Key", "keys", "xkey", "xkey.a", "keyXid", "key.", "key.1a", "key.a-b", "key.a.b",
			"assertion", "secret" }) do
			assert_refused(auth_block({ body = { secret = "{" .. placeholder .. "}" } }),
				"auth.body.secret holds an unknown placeholder {" .. placeholder .. "}", placeholder)
		end
		assert_refused(auth_block({ body = { secret = "{key}{other}" } }),
			"auth.body.secret holds an unknown placeholder {other}", "after a known one")
	end)

	helpers.it("refuses a body that never reads the key", function()
		assert_refused(auth_block({ body = { grant_type = "x", secret = "key" } }), "auth.body never reads the key", "no placeholder")
		assert_refused(auth_block({ body = { secret = "{key" } }), "auth.body never reads the key", "an open brace")
	end)
end)




-- =========================================
-- =========================================
-- ======= 3/ The signed assertion =========
-- =========================================
-- =========================================

helpers.describe("Token exchange parse: the assertion block", function()
	helpers.it("copies every field of an accepted assertion and nothing else", function()
		local raw = assertion_block({ note = "not a field of the contract" })
		local auth = assert_accepted(raw, "valid assertion")
		helpers.assert_eq(auth.assertion, {
			key_type = "service_account", body = { grant_type = "jwt", assertion = "{assertion}" },
			issuer_field = "client_email", private_key_field = "private_key", key_id_field = "private_key_id",
			scope = "https://scope.example/all", lifetime_seconds = 600,
		})
		helpers.assert_eq(auth.body, { grant_type = "apikey", secret = "{key}" }, "the key's own body is kept")
		raw.assertion.body.assertion = "changed later"
		helpers.assert_eq(auth.assertion.body.assertion, "{assertion}", "the body is a copy")
	end)

	helpers.it("refuses an assertion that is no object", function()
		for _, raw in ipairs({ "x", 5, true, false }) do
			assert_refused(auth_block({ assertion = raw }), "auth.assertion must be an object", tostring(raw))
		end
	end)

	helpers.it("names each field that is no name", function()
		local reasons = {
			key_type = "auth.assertion.key_type must be a key type name",
			issuer_field = "auth.assertion.issuer_field must be a field name",
			private_key_field = "auth.assertion.private_key_field must be a field name",
			key_id_field = "auth.assertion.key_id_field must be a field name",
		}
		for field, reason in pairs(reasons) do
			for _, value in ipairs(BAD_NAMES) do
				-- The key id alone is optional
				if not (field == "key_id_field" and value == ABSENT) then
					assert_refused(assertion_block({ [field] = value }), reason, field .. " = " .. tostring(value))
				end
			end
			for _, value in ipairs(GOOD_NAMES) do
				helpers.assert_eq(assert_accepted(assertion_block({ [field] = value }), value).assertion[field], value)
			end
		end
		assert_refused(assertion_block({ key_id_field = false }), reasons.key_id_field, "false is no absence")
		helpers.assert_nil(assert_accepted(assertion_block({ key_id_field = ABSENT }), "no key id").assertion.key_id_field)
	end)

	helpers.it("the assertion body may hold only the assertion", function()
		assert_refused(assertion_block({ body = {} }), "auth.assertion.body must be a non-empty object", "empty")
		assert_refused(assertion_block({ body = { assertion = 5 } }),
			"auth.assertion.body fields must be names holding strings", "a number")
		for _, placeholder in ipairs({ "key", "key.private_key", "assertions", "" }) do
			assert_refused(assertion_block({ body = { assertion = "{assertion}{" .. placeholder .. "}" } }),
				"auth.assertion.body.assertion holds an unknown placeholder {" .. placeholder .. "}", placeholder)
		end
		assert_refused(assertion_block({ body = { assertion = "assertion" } }),
			"auth.assertion.body never reads the assertion", "no placeholder")
	end)

	helpers.it("takes only a whole https scope", function()
		for _, scope in ipairs({ ABSENT, 5, {}, "", "https://", "http://scope.example", "xhttps://scope.example",
			"https://scope.example/a https://scope.example/b", "https://scope.example/{key}", "https://scope.example/}" }) do
			assert_refused(assertion_block({ scope = scope }), "auth.assertion.scope must be an https scope", tostring(scope))
		end
		helpers.assert_eq(assert_accepted(assertion_block({ scope = "https://s" }), "one character").assertion.scope, "https://s")
	end)

	helpers.it("bounds the assertion's lifetime, both ends included", function()
		local reason = "auth.assertion.lifetime_seconds must be a whole number of seconds in bounds"
		for _, value in ipairs({ ABSENT, "600", true, 59, 3601, 0, -600, 600.5, 0 / 0 }) do
			assert_refused(assertion_block({ lifetime_seconds = value }), reason, tostring(value))
		end
		for _, value in ipairs({ 60, 61, 3599, 3600 }) do
			helpers.assert_eq(assert_accepted(assertion_block({ lifetime_seconds = value }), tostring(value))
				.assertion.lifetime_seconds, value)
		end
	end)
end)
