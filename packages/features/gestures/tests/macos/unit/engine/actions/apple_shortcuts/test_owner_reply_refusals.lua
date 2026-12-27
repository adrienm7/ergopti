--- tests/unit/gestures/engine/actions/apple_shortcuts/test_owner_reply_refusals.lua

--- ==============================================================================
--- MODULE: Replies the Apple Shortcut Owner Refuses (macOS)
--- DESCRIPTION:
--- One fault at a time in the packet a native transport answers: a library read
--- with a doubt must never reach the picker, and each closed refusal keeps the
--- category the user is told.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Adapter = require("shortcuts.adapters.apple_shortcuts")

local FIRST = "11111111-1111-1111-1111-111111111111"
local SECOND = "AbCdEf01-2345-6789-abcd-ef0123456789"
local DISCOVER = { nonce = 7, operation = "discover" }
local REVALIDATE = { nonce = 7, operation = "revalidate", id = FIRST }
local MAX_BYTES = 65536

local function row(changes)
	local value = { id = FIRST, name = "Resize", accepts_input = true }
	for key, change in pairs(changes or {}) do value[key] = change end
	return value
end

--- An observed packet, with changed or removed fields.
local function observed(rows, changes, removed)
	local data = { version = 1, nonce = 7, operation = "discover", status = "observed",
		rows = Json.array(rows or { row() }), truncated = false }
	for key, change in pairs(changes or {}) do data[key] = change end
	if removed then data[removed] = nil end
	return Json.encode(data)
end

local function refused(changes)
	local data = { version = 1, nonce = 7, operation = "discover", status = "refused", reason = "missing" }
	for key, change in pairs(changes or {}) do data[key] = change end
	return Json.encode(data)
end

local function assert_refused(raw, request, expected, label)
	local packet, reason = Adapter.validate_reply(raw, request)
	helpers.assert_nil(packet, label)
	helpers.assert_eq(reason, expected, label)
end

--- A library of `count` shortcuts with distinct identifiers.
local function library(count)
	local rows = {}
	for index = 1, count do
		rows[index] = row({ id = string.format("%08x-1111-1111-1111-111111111111", index) })
	end
	return rows
end

helpers.describe("a reply the owner accepts (macOS)", function()
	helpers.it("is returned with its rows, for a discovery and for a revalidation", function()
		local packet, reason = Adapter.validate_reply(observed({ row(), row({ id = SECOND, name = "Translate" }) }), DISCOVER)
		helpers.assert_nil(reason)
		helpers.assert_eq({ packet.rows[1].id, packet.rows[2].id, packet.rows[2].name }, { FIRST, SECOND, "Translate" })
		packet = Adapter.validate_reply(observed({ row() }, { operation = "revalidate" }), REVALIDATE)
		helpers.assert_eq(packet.rows[1].id, FIRST)
		packet = Adapter.validate_reply(observed({}, { truncated = true }), DISCOVER)
		helpers.assert_eq(packet.truncated, true)
	end)

	helpers.it("may fill every bound exactly, and passes none", function()
		helpers.assert_eq(#Adapter.validate_reply(observed(library(64)), DISCOVER).rows, 64)
		assert_refused(observed(library(65)), DISCOVER, "invalid_reply", "65 shortcuts")
		helpers.assert_eq(#Adapter.validate_reply(observed({ row({ name = string.rep("n", 4096) }) }), DISCOVER).rows[1].name, 4096)
		assert_refused(observed({ row({ name = string.rep("n", 4097) }) }), DISCOVER, "invalid_reply", "a name of 4097 bytes")
		local raw = observed()
		local full = raw .. string.rep(" ", MAX_BYTES - #raw)
		helpers.assert_true(Adapter.validate_reply(full, DISCOVER) ~= nil, "a reply of exactly the limit")
		assert_refused(full .. " ", DISCOVER, "invalid_reply", "one byte more")
	end)
end)

helpers.describe("a reply the owner refuses (macOS)", function()
	helpers.it("is no text, no object, or answers another request", function()
		local cases = { { nil, "nothing" }, { 42, "a number" }, { "", "empty" }, { "{", "cut" }, { "5", "a scalar" },
			{ observed(nil, { version = 2 }), "version" }, { observed(nil, { nonce = 8 }), "nonce" },
			{ observed(nil, { operation = "revalidate" }), "operation" } }
		for index = 1, #cases do assert_refused(cases[index][1], DISCOVER, "invalid_reply", cases[index][2]) end
	end)

	helpers.it("has a wrong, missing or additional field", function()
		for label, raw in pairs({
			status = observed(nil, { status = "refused" }), truncated = observed(nil, { truncated = "no" }),
			["rows object"] = observed(nil, { rows = { first = row() } }), additional = observed(nil, { extra = 1 }),
			["no truncated"] = observed(nil, nil, "truncated"), ["no rows"] = observed(nil, nil, "rows"),
		}) do assert_refused(raw, DISCOVER, "invalid_reply", label) end
	end)

	helpers.it("holds one shortcut it cannot vouch for", function()
		local nameless = row(); nameless.name = nil
		for label, bad in pairs({
			scalar = 5, nameless = nameless, additional = row({ path = "/private" }), ["short id"] = row({ id = "1111" }),
			["not hexadecimal"] = row({ id = string.rep("-", 36) }), ["number name"] = row({ name = 5 }),
			["NUL in the name"] = row({ name = "a\0b" }), ["input unknown"] = row({ accepts_input = "yes" }),
		}) do assert_refused(observed({ row({ id = SECOND }), bad }), DISCOVER, "invalid_reply", label) end
		assert_refused(observed({ row(), row({ name = "Other" }) }), DISCOVER, "invalid_reply", "one identifier twice")
	end)

	helpers.it("revalidates anything but the one chosen shortcut", function()
		local operation = { operation = "revalidate" }
		for label, raw in pairs({
			none = observed({}, operation), other = observed({ row({ id = SECOND }) }, operation),
			two = observed({ row(), row({ id = SECOND }) }, operation),
			truncated = observed(nil, { operation = "revalidate", truncated = true }),
		}) do assert_refused(raw, REVALIDATE, "stale_discovery", label) end
	end)
end)

helpers.describe("a refusal the native side declares (macOS)", function()
	helpers.it("keeps its category when it is a known one", function()
		for _, reason in ipairs({ "automation_permission_refused", "native_refused", "catalogue_limit", "missing" }) do
			assert_refused(refused({ reason = reason }), DISCOVER, reason, reason)
		end
	end)

	helpers.it("is an invalid reply when its category or its shape is not", function()
		assert_refused(refused({ reason = "PRIVATE detail" }), DISCOVER, "invalid_reply", "unknown reason")
		assert_refused(refused({ status = "observed" }), DISCOVER, "invalid_reply", "a reason without a refusal")
		assert_refused(refused({ extra = 1 }), DISCOVER, "invalid_reply", "an additional field")
	end)
end)

helpers.describe("the identifier of a shortcut (macOS)", function()
	helpers.it("is exactly one UUID", function()
		helpers.assert_eq(Adapter.valid_identifier(FIRST), true)
		helpers.assert_eq(Adapter.valid_identifier(SECOND), true)
		local cases = { nil, 42, "", "1111", FIRST .. "1", " " .. FIRST:sub(2), string.rep("-", 36), string.rep("1", 36),
			FIRST:sub(1, 35) .. "g" }
		for index = 1, 9 do helpers.assert_eq(Adapter.valid_identifier(cases[index]), false, "case " .. index) end
	end)
end)
