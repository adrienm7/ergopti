--- _shared/tests/lua/onboarding/answers_payload_mutation_contract.lua

--- ==============================================================================
--- MODULE: Onboarding Finish Payload Contract
--- DESCRIPTION:
--- The finish payload over a recording manifest reader.
--- ==============================================================================

local function register_value_cases(helpers, t, index, accepted, refused)
		helpers.it("takes a boolean for a switch", function()
			accepted("a.enabled", true)
			accepted("a.sub", false)
			for _, value in ipairs({ 0, "true" }) do
				refused("a.enabled", value, "a category switch takes true or false")
			end
			refused("a.sub", nil, "a category switch takes true or false")
		end)

		helpers.it("takes a written value for a control", function()
			accepted("c.one", "l")
			accepted("c.one", "r")
			accepted("c.two", 1)
			for _, value in ipairs({ "d1", "x", 1 }) do
				refused("c.one", value, "a control takes one of the values its choices write")
			end
		end)

		helpers.it("takes distinct allowed members for a list", function()
			accepted("g.list", {})
			accepted("g.list", { "y", "x" })
			for _, value in ipairs({ "x", { "z" }, { "x", "x" }, { "x", extra = "y" }, { n = "x" } }) do
				refused("g.list", value, "a list takes distinct members the setting allows")
			end
		end)

		helpers.it("takes the recommendation or the neutral value, compared structurally", function()
			local reason = "an imported item takes its recommendation or its neutral value"
			accepted("g.choice", "on")
			accepted("g.choice", "off")
			accepted("g.item", 3)
			accepted("g.item", 0)
			accepted("g.deep", { n = { 1, 2 } })
			accepted("g.deep", { n = {} })
			refused("g.choice", "other", reason)
			refused("g.item", "3", reason)
			for _, value in ipairs({ { n = { 1 } }, { n = { 1, 2, 3 } }, { n = { 1, 3 } }, { n = { 1, 2 }, m = 1 },
				{}, { m = { 1, 2 } } }) do
				refused("g.deep", value, reason)
			end
			refused("keys.k1", "mine", reason)
		end)

		helpers.it("takes one visible trigger character, and names the translated refusal", function()
			accepted("a.trigger", "*")
			accepted("a.trigger", "é")
			for _, value in ipairs({ 1, "", " ", "  ", "a\1", "a\127" }) do
				refused("a.trigger", value, "the trigger character must be visible text", "dialog.magic_key.error_empty")
			end
			local length = "the trigger character is at most 2 characters"
			refused("a.trigger", "abc", length, "dialog.magic_key.error_length")
			refused("a.trigger", "\255", length, "dialog.magic_key.error_length")
			refused("a.trigger", "ab", "the trigger character is not one character", "dialog.magic_key.error_length")
		end)
end

local function register_row_cases(helpers, t, index, accepted, refused)
	local Answers = t.Answers
	local load_pages = t.load_pages
	local manifest = t.manifest
		helpers.it("counts characters up to the limit and gives no translated key without a validation", function()
			local free = load_pages({ { magic_key = { path = "t", default = "*", max_characters = 2 } } })
			local rows = Answers.rows(free, { { path = "t", value = "éé" } }, manifest())
			helpers.assert_eq(rows, { { section = "s", key = "t", value = "éé" } })
			for _, case in ipairs({ { "ééé", "the trigger character is at most 2 characters" },
				{ " ", "the trigger character must be visible text" } }) do
				local refused_rows, why, key = Answers.rows(free, { { path = "t", value = case[1] } }, manifest())
				helpers.assert_nil(refused_rows)
				helpers.assert_eq(why, "t: " .. case[2])
				helpers.assert_nil(key)
			end
		end)

		helpers.it("builds rows in answer order and imports only checked tap-hold keys", function()
			local two = load_pages({ { master = { path = "m" }, groups = { { items = {
				{ path = "k.a", tap_hold_key = "a", customised_value = "c", value = true, default = false },
				{ path = "k.b", tap_hold_key = "b", customised_value = "c", value = true, default = false },
				{ path = "k.c", tap_hold_key = "c", customised_value = "c", value = true, default = false },
				{ path = "n", value = 1, default = 0 },
			} } } } })
			local operations = {
				{ path = "n", value = 0 }, { path = "k.c", value = true }, { path = "k.b", value = false },
				{ path = "m", value = false }, { path = "k.a", value = true },
			}
			local reader = manifest()
			helpers.assert_eq(Answers.rows(two, operations, reader),
				{ { section = "s", key = "n", value = 0 }, { section = "s", key = "m", value = false } })
			helpers.assert_eq(reader.log, { { count = 2, "n", 0 }, { count = 2, "m", false } })
			helpers.assert_eq(Answers.tap_hold_keys(two, operations, manifest()), { "c", "a" })
			helpers.assert_eq(Answers.rows(two, {}, manifest()), {})
			helpers.assert_eq(Answers.tap_hold_keys(two, {}, manifest()), {})
			local keys, why = Answers.tap_hold_keys(two, { { path = "n", value = 5 } }, manifest())
			helpers.assert_nil(keys)
			helpers.assert_contains(why, "n: an imported item")
		end)

		helpers.it("refuses a missing index, manifest or operation list", function()
			local function why(...)
				local rows, reason = Answers.rows(...)
				helpers.assert_nil(rows)
				return reason
			end
			helpers.assert_eq(why(nil, {}, manifest()), "no catalogue index")
			helpers.assert_eq(why("index", {}, manifest()), "no catalogue index")
			helpers.assert_eq(why({ entries = 1 }, {}, manifest()), "no catalogue index")
			helpers.assert_eq(why(index, {}, nil), "no manifest reader")
			helpers.assert_eq(why(index, {}, "reader"), "no manifest reader")
			helpers.assert_eq(why(index, {}, {}), "no manifest reader")
			helpers.assert_eq(why(index, "ops", manifest()), "the answers carry no operations")
			helpers.assert_eq(why(index, nil, manifest()), "the answers carry no operations")
			local one = { path = "a.enabled", value = true }
			for _, operations in ipairs({ { x = one }, { [0] = one }, { [1.5] = one }, { [-1] = one },
				{ [2] = one }, { one, [3] = one }, { [0] = one, [2] = one }, { [1.5] = one, [2] = one } }) do
				helpers.assert_eq(why(index, operations, manifest()), "the operations are not a list")
			end
		end)
end

local function register_bad_operation_cases(helpers, t, index, accepted, refused)
	local Answers = t.Answers
	local manifest = t.manifest
		helpers.it("names the position or the path of a bad operation", function()
			local good = { path = "a.enabled", value = true }
			local function why(operations)
				local rows, reason = Answers.rows(index, operations, manifest())
				helpers.assert_nil(rows)
				return reason
			end
			helpers.assert_eq(why({ good, "x" }), "operation 2 is not a table")
			helpers.assert_eq(why({ good, { value = true } }), "operation 2 names no wizard path")
			helpers.assert_eq(why({ { path = 4, value = true } }), "operation 1 names no wizard path")
			helpers.assert_eq(why({ { path = "a.unknown", value = true } }), "operation 1 names no wizard path")
			helpers.assert_eq(why({ good, good }), "a.enabled is answered twice")
		end)

		helpers.it("refuses a path the manifest does not turn into a row", function()
			local operations = { { path = "a.enabled", value = true } }
			local rows, why = Answers.rows(index, operations,
				{ sparse_operation = function() error("undeclared", 0) end })
			helpers.assert_nil(rows)
			helpers.assert_eq(why, "a.enabled is not a configuration path of this driver: undeclared")
			rows, why = Answers.rows(index, operations, { sparse_operation = function() return "row" end })
			helpers.assert_nil(rows)
			helpers.assert_eq(why, "a.enabled is not a configuration path of this driver: row")
		end)
end

return function(helpers)
	local t = require("tests.lua.onboarding.answers_fixture")(helpers)
local index = t.load_pages(t.full_pages())

	local function answer(path, value)
		local reader = t.manifest()
		local rows, why, key = t.Answers.rows(index, { { path = path, value = value } }, reader)
		return rows, why, key, reader
	end

	local function accepted(path, value)
		local rows, why = answer(path, value)
		helpers.assert_nil(why, path)
		helpers.assert_eq(rows, { { section = "s", key = path, value = value } })
	end

	local function refused(path, value, reason, reason_key)
		local rows, why, key, reader = answer(path, value)
		helpers.assert_nil(rows, path)
		helpers.assert_eq(why, path .. ": " .. reason)
		helpers.assert_eq(key, reason_key)
		helpers.assert_eq(#reader.log, 0)
	end

	helpers.describe("onboarding finish payload", function()
		register_value_cases(helpers, t, index, accepted, refused)
		register_row_cases(helpers, t, index, accepted, refused)
		register_bad_operation_cases(helpers, t, index, accepted, refused)
	end)
end
