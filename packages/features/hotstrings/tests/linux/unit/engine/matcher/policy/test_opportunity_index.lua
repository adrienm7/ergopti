--- tests/unit/hotstrings/engine/matcher/policy/test_opportunity_index.lua

--- ==============================================================================
--- MODULE: Missed Opportunity Index (shared)
--- DESCRIPTION:
--- Which entries the missed-hotstring index offers, in what order when several
--- give one text, and how it refuses arguments it cannot work with.
--- ==============================================================================

local helpers = require("tests.helpers")
local Opportunity = require("hotstrings.engine.matcher.opportunity")

local function entry(trigger, output, fields)
	local record = { trigger = trigger, output = output, mode = "fold", priority = 0, seq = 1 }
	for key, value in pairs(fields or {}) do record[key] = value end
	return record
end

--- The triggers offered for « by the way », best first: each one found is then
--- refused, so the next one shows.
local function ranking(entries)
	local index, refused, order = Opportunity.build(entries, 2, 1), {}, {}
	while true do
		local found = Opportunity.find(index, "by the way ", 11, true, function(e) return refused[e] end)
		if not found then return table.concat(order, " ") end
		refused[found.entry] = true
		order[#order + 1] = found.trigger
	end
end

local function way(trigger, seq, fields)
	local record = entry(trigger, "by the way", fields)
	record.seq = seq
	return record
end

helpers.describe("shared.opportunity: the order of the entries of one text", function()
	helpers.it("offers the shortest trigger, then the higher priority, then the first", function()
		helpers.assert_eq(ranking({ way("btwx", 1), way("bt", 3), way("by", 2) }), "by bt btwx")
		helpers.assert_eq(ranking({ way("lo", 1), way("hi", 2, { priority = 5 }) }), "hi lo")
	end)

	helpers.it("keeps the registration order whatever order it is given", function()
		local entries = {}
		for _, seq in ipairs({ 7, 2, 9, 4, 1, 8, 3, 6, 5, 12, 10, 11 }) do
			entries[#entries + 1] = way(string.format("%c%c", 96 + seq, 96 + seq), seq)
		end
		helpers.assert_eq(ranking(entries), "aa bb cc dd ee ff gg hh ii jj kk ll")
	end)
end)

helpers.describe("shared.opportunity: which rule owns a trigger", function()
	local function offered(entries, typed)
		local found = Opportunity.find(Opportunity.build(entries, 2, 1), typed .. " ", #typed + 1, true)
		return found and found.trigger or "none"
	end

	helpers.it("gives a trigger to its higher rule, then to its first", function()
		local high = entry("ab", "alpha", { priority = 2 })
		local low = entry("ab", "omega", { seq = 2 })
		helpers.assert_eq(offered({ high, low }, "omega"), "none")
		helpers.assert_eq(offered({ high, low }, "alpha"), "ab")
		local first, second = entry("cd", "first", { seq = 1 }), entry("cd", "second", { seq = 2 })
		helpers.assert_eq(offered({ second, first }, "second"), "none")
		helpers.assert_eq(offered({ second, first }, "first"), "cd")
	end)

	helpers.it("never confuses a trigger starting with = or ~ with another rule's", function()
		local plain = entry("x", "plain text", { mode = "exact", priority = 9 })
		helpers.assert_eq(offered({ plain, entry("=x", "equals text") }, "equals text"), "=x")
		local tilde = entry("~y", "tilde text", { mode = "exact", priority = 9 })
		helpers.assert_eq(offered({ tilde, entry("y", "other text") }, "other text"), "y")
	end)
end)

helpers.describe("shared.opportunity: what is worth offering", function()
	helpers.it("offers a rule saving exactly the minimum", function()
		helpers.assert_eq(Opportunity.build({ entry("ab", "abcd") }, 2, 1).size, 1)
		helpers.assert_eq(Opportunity.build({ entry("ab", "abc") }, 2, 1).size, 0)
		helpers.assert_eq(Opportunity.build({ entry("ab", "abc") }, 1, 1).size, 1)
	end)

	helpers.it("counts the offered rules only", function()
		local entries = { entry("ab", "alphabet"), entry("cd", "cedilla"), entry("ef", "x") }
		helpers.assert_eq(Opportunity.build(entries, 2, 1).size, 2)
		helpers.assert_eq(Opportunity.build({}, 2, 1).size, 0)
	end)

	helpers.it("offers an exact rule only in the casing it types", function()
		local index = Opportunity.build({ entry("btw", "by the way", { mode = "exact" }) }, 2, 1)
		helpers.assert_nil(Opportunity.find(index, "By the way ", 11, true))
		helpers.assert_eq(Opportunity.find(index, "by the way ", 11, true).trigger, "btw")
	end)
end)

helpers.describe("shared.opportunity: arguments it refuses, blaming the caller", function()
	local function refuses(entries, min_saved, max_closing, message)
		local ok, err = pcall(function()
			Opportunity.build(entries, min_saved, max_closing)
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("test_opportunity_index%.lua:%d+: opportunity%.build%(%): ") ~= nil, err)
		helpers.assert_contains(tostring(err), message)
	end

	helpers.it("needs a table of entries, a positive minimum and a number of marks", function()
		refuses("entries", 2, 1, "entries must be a table")
		refuses({}, 0, 1, "min_saved must be a positive number")
		refuses({}, "2", 1, "min_saved must be a positive number")
		refuses({}, 2, nil, "max_closing must be a number")
		helpers.assert_not_nil(Opportunity.build({}, 1, 0))
	end)
end)
