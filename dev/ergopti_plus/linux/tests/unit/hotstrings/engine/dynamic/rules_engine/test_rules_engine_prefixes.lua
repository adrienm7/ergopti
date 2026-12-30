--- tests/unit/hotstrings/engine/dynamic/rules_engine/test_rules_engine_prefixes.lua

--- ==============================================================================
--- MODULE: Dynamic Prefix Rules
--- DESCRIPTION:
--- The spaced and international forms of a stored value, and how many triggers
--- each value registers at every length threshold.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("hotstrings.engine.dynamic.core")

local NBSP, NNBSP = "\194\160", "\226\128\175"

local function counts(phone, fphone, ssn, iban)
	local out = Core.compute_prefix_counts(phone, fphone or "", ssn or "", iban or "")
	return out.phoneprefixes, out.ssnprefixes, out.ibanprefixes
end

helpers.describe("dynamic prefixes: forms", function()
	helpers.it("strips every kind of spacing", function()
		helpers.assert_eq(Core.strip_prefix_spacing(" a b\tc\nd" .. NBSP .. "e" .. NNBSP .. "f "), "abcdef")
		helpers.assert_eq(Core.strip_prefix_spacing("é-1"), "é-1")
	end)

	helpers.it("cuts the shortest prefix holding the asked characters", function()
		helpers.assert_eq(Core.spaced_prefix("12 34 56", 3), "12 3")
		helpers.assert_eq(Core.spaced_prefix("12 34", 2), "12")
		helpers.assert_eq(Core.spaced_prefix("1" .. NBSP .. "23", 2), "1" .. NBSP .. "2")
		helpers.assert_eq(Core.spaced_prefix("é ùa", 2), "é ù")
		helpers.assert_eq(Core.spaced_prefix("12", 5), "12")
		helpers.assert_eq(Core.spaced_prefix("12", 2), "12")
		helpers.assert_eq(Core.spaced_prefix("", 1), "")
		helpers.assert_eq(Core.spaced_prefix("\128ab", 2), "\128a")
	end)

	helpers.it("dials the country code instead of the trunk zero", function()
		helpers.assert_eq(Core.FRANCE_DIAL_PREFIX, "+33")
		helpers.assert_eq(Core.international_phone("0612"), "+33612")
		helpers.assert_eq(Core.international_phone("612"), "+33612")
		helpers.assert_eq(Core.international_prefix("0612345678", 4), "+33612")
		helpers.assert_eq(Core.international_prefix("612345678", 4), "+336123")
		helpers.assert_eq(Core.international_prefix("0612345678", 2), "+336")
	end)

	helpers.it("does not complete the first-boot example number", function()
		helpers.assert_eq(Core.completes_phone("0600000000"), false)
		helpers.assert_eq(Core.completes_phone("0600000001"), true)
		helpers.assert_eq(Core.completes_phone("06 00 00 00 00", "phone_number_clean"), false)
		helpers.assert_eq(Core.completes_phone("06 00 00 00 00"), true)
		helpers.assert_eq(Core.completes_phone("0600000000", "phone_number_clean"), true)
	end)
end)

helpers.describe("dynamic prefixes: counts", function()
	helpers.it("registers one trigger, two when the spacing changes the prefix", function()
		helpers.assert_eq(Core.distinct_trigger_count("1234", 5), 0)
		helpers.assert_eq(Core.distinct_trigger_count("12345", 5), 1)
		helpers.assert_eq(Core.distinct_trigger_count("1234 5", 5), 2)
		helpers.assert_eq(Core.distinct_trigger_count("12345 6", 5), 1)
		helpers.assert_eq(Core.distinct_trigger_count("1 2 3 4", 5), 0)
		helpers.assert_eq(Core.distinct_trigger_count("éééé", 5), 0)
	end)

	helpers.it("counts the phone triggers at each length", function()
		local expected = { [1] = 0, [2] = 2, [3] = 2, [4] = 4, [5] = 4, [6] = 5, [7] = 5 }
		for length, total in pairs(expected) do
			helpers.assert_eq(counts(string.sub("0712345", 1, length)), total, "length " .. length)
		end
		helpers.assert_eq(counts("0600000000"), 1, "the example keeps one explicit trigger")
		helpers.assert_eq(counts(""), 0)
	end)

	helpers.it("adds the formatted number from five characters", function()
		helpers.assert_eq(counts("", "07 1"), 0)
		helpers.assert_eq(counts("", "07 12"), 1)
		helpers.assert_eq(counts("", "06 00 00 00 00"), 0)
		helpers.assert_eq(counts("07", "07 12"), 3)
	end)

	helpers.it("uses five characters for the social number and six for the IBAN", function()
		local _, ssn, iban = counts("", "", "1234", "12345")
		helpers.assert_eq(ssn, 0)
		helpers.assert_eq(iban, 0)
		_, ssn, iban = counts("", "", "12345", "123456")
		helpers.assert_eq(ssn, 1)
		helpers.assert_eq(iban, 1)
		_, ssn, iban = counts("", "", "1 2345", "1234 56")
		helpers.assert_eq(ssn, 2)
		helpers.assert_eq(iban, 2)
	end)
end)
