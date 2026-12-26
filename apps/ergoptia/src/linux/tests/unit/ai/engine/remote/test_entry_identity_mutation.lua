--- tests/unit/ai/engine/remote/test_entry_identity_mutation.lua

--- ==============================================================================
--- MODULE: API Entry Identity Allocation Pins
--- DESCRIPTION:
--- Pins _shared/ai/engine/api/entry_identity.lua: the legacy ID format, the
--- skipping of every durable ID, the untouched entry list and the refusal of
--- each invalid argument.
--- ==============================================================================

local helpers = require("tests.helpers")

local Identity = require("ai.engine.api.entry_identity")

--- Asserts one call raises the named contract.
--- @param message string Expected assertion text.
--- @param ... any Arguments of next().
local function assert_refused(message, ...)
	local args, count = { ... }, select("#", ...)
	local err = helpers.assert_throws(function() Identity.next((table.unpack or unpack)(args, 1, count)) end)
	helpers.assert_contains(tostring(err), message)
end





-- ============================================
-- ============================================
-- ======= 1/ Allocation ======================
-- ============================================
-- ============================================

helpers.describe("entry_identity allocates an unused id", function()
	helpers.it("formats provider, clock second and the next sequence", function()
		local id, sequence = Identity.next("openai", 1700000000, 0, {})
		helpers.assert_eq(id, "openai-1700000000-1")
		helpers.assert_eq(sequence, 1)
	end)

	helpers.it("continues from the last sequence", function()
		local id, sequence = Identity.next("groq", 5, 41, {})
		helpers.assert_eq(id, "groq-5-42")
		helpers.assert_eq(sequence, 42)
	end)

	helpers.it("skips every id the durable list already holds, in any order", function()
		local entries = { { id = "p-9-3" }, { id = "p-9-1" }, { id = "p-9-2" } }
		local id, sequence = Identity.next("p", 9, 0, entries)
		helpers.assert_eq(id, "p-9-4")
		helpers.assert_eq(sequence, 4)
		helpers.assert_eq(entries, { { id = "p-9-3" }, { id = "p-9-1" }, { id = "p-9-2" } })
	end)

	helpers.it("takes the first gap", function()
		local id, sequence = Identity.next("p", 9, 0, { { id = "p-9-2" } })
		helpers.assert_eq(id, "p-9-1")
		helpers.assert_eq(sequence, 1)
	end)

	helpers.it("ignores ids of another provider or second", function()
		local id = Identity.next("p", 9, 0, { { id = "q-9-1" }, { id = "p-8-1" } })
		helpers.assert_eq(id, "p-9-1")
	end)
end)





-- ============================================
-- ============================================
-- ======= 2/ Refused arguments ===============
-- ============================================
-- ============================================

helpers.describe("entry_identity refuses invalid arguments", function()
	helpers.it("requires a non-empty string provider", function()
		assert_refused("provider identity is required", "", 1, 0, {})
		assert_refused("provider identity is required", nil, 1, 0, {})
		assert_refused("provider identity is required", 7, 1, 0, {})
	end)

	helpers.it("requires an integer clock second", function()
		assert_refused("clock second must be an integer", "p", 1.5, 0, {})
		assert_refused("clock second must be an integer", "p", "1", 0, {})
		assert_refused("clock second must be an integer", "p", nil, 0, {})
	end)

	helpers.it("requires a nonnegative integer sequence", function()
		assert_refused("sequence must be a nonnegative integer", "p", 1, -1, {})
		assert_refused("sequence must be a nonnegative integer", "p", 1, 0.5, {})
		assert_refused("sequence must be a nonnegative integer", "p", 1, "0", {})
		assert_refused("sequence must be a nonnegative integer", "p", 1, nil, {})
	end)

	helpers.it("requires the durable entry list", function()
		assert_refused("durable entry list is required", "p", 1, 0, nil)
		assert_refused("durable entry list is required", "p", 1, 0, "entries")
	end)
end)
