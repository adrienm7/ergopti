--- tests/unit/hotstrings/engine/dynamic/test_prefix_mappings.lua

--- ==============================================================================
--- MODULE: Personal Prefix Mappings (Linux)
--- DESCRIPTION:
--- The exact mappings a phone number, a social security number and an IBAN
--- give: which prefix types which form, the length each needs, the families
--- switched off, the magic key, and values that build nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local Prefix = require("hotstrings.engine.dynamic.prefix_rules")
local Defaults = require("hotstrings.engine.personal_info.defaults")

local INFO = {
	phone_number = "0612345678",
	phone_number_clean = "06 12 34 56 78",
	social_security_number = "1 85 02 75 111 222",
	iban = "FR76 3000 6000 0112",
}

--- The mappings as `trigger>replacement` rows of one section, in order.
local function rows(mappings, section)
	local found = {}
	for _, mapping in ipairs(mappings) do
		if mapping.section == section then found[#found + 1] = mapping.trigger .. ">" .. mapping.replacement end
	end
	return found
end

--- The rows of one field alone.
local function phone(value) return rows(Prefix.build({ phone_number = value }, nil, "*"), "phoneprefixes") end

helpers.describe("personal prefix mappings", function()
	helpers.it("completes each stored value from its first characters, in the form typed", function()
		local mappings = Prefix.build(INFO, nil, "*")
		helpers.assert_eq(rows(mappings, "phoneprefixes"), {
			"06*>0612345678", "+3306>+33612345678", "0612>0612345678", "+33612>+33612345678",
			"6123>0612345678", "06 12>06 12 34 56 78",
		})
		helpers.assert_eq(rows(mappings, "ssnprefixes"),
			{ "18502>1850275111222", "1 85 02>1 85 02 75 111 222" })
		helpers.assert_eq(rows(mappings, "ibanprefixes"),
			{ "FR7630>FR76300060000112", "FR76 30>FR76 3000 6000 0112" })
		helpers.assert_eq(#mappings, 10)
	end)

	helpers.it("marks every mapping private and automatic, and only the IBAN case-blind", function()
		local seen = {}
		for _, mapping in ipairs(Prefix.build(INFO, nil, "*")) do
			local field = mapping.field
			seen[field] = true
			helpers.assert_eq(mapping, {
				trigger = mapping.trigger, replacement = mapping.replacement, group = "dynamichotstrings",
				section = mapping.section, field = field, is_word = true, auto_expand = true,
				is_case_sensitive = field ~= "iban", is_private = true, final_result = false,
			})
		end
		helpers.assert_eq(seen, { phone_number = true, phone_number_clean = true,
			social_security_number = true, iban = true })
	end)

	helpers.it("asks more characters of a phone number for each further form", function()
		helpers.assert_eq(phone("6"), {})
		helpers.assert_eq(phone("é"), {}, "one character of two bytes")
		helpers.assert_eq(phone("61"), { "61*>61", "+3361>+3361" })
		helpers.assert_eq(#phone("612"), 2)
		helpers.assert_eq(phone("6123"), { "61*>6123", "+3361>+336123", "6123>6123", "+336123>+336123" })
		helpers.assert_eq(#phone("61234"), 4)
		helpers.assert_eq(#phone("612345"), 5)
		helpers.assert_eq(phone("612345")[5], "1234>612345")
	end)

	helpers.it("needs five characters of the spaced phone number and of the SSN, six of the IBAN", function()
		local function built(field, value)
			return #Prefix.build({ [field] = value }, nil, "*")
		end
		helpers.assert_eq(built("phone_number_clean", "06 1"), 0)
		helpers.assert_eq(built("phone_number_clean", "06 12"), 1)
		helpers.assert_eq(built("social_security_number", "1234"), 0)
		helpers.assert_eq(built("social_security_number", "12345"), 1)
		helpers.assert_eq(built("social_security_number", "1 234"), 0, "spaces do not count")
		helpers.assert_eq(built("iban", "FR123"), 0)
		helpers.assert_eq(built("iban", "FR1234"), 1)
		helpers.assert_eq(built("iban", "FR 123"), 0)
	end)

	helpers.it("gives the first-boot example number only its magic-key trigger", function()
		local mappings = Prefix.build({ phone_number = Defaults.info.phone_number,
			phone_number_clean = Defaults.info.phone_number_clean }, nil, "*")
		helpers.assert_eq(rows(mappings, "phoneprefixes"),
			{ Defaults.info.phone_number:sub(1, 2) .. "*>" .. Defaults.info.phone_number })
	end)
end)

helpers.describe("personal prefix mappings: triggers and families", function()
	helpers.it("keeps the first of two values sharing a trigger", function()
		local found = rows(Prefix.build({ phone_number = "061234", phone_number_clean = "06123 4" }, nil, "*"),
			"phoneprefixes")
		helpers.assert_eq(found[3], "0612>061234")
		helpers.assert_eq(#found, 6)
		found = rows(Prefix.build({ phone_number = "061234", phone_number_clean = "0612 34" }, nil, "*"),
			"phoneprefixes")
		helpers.assert_eq(found[6], "0612 >0612 34")
		helpers.assert_eq(phone("111111"), { "11*>111111", "+3311>+33111111", "1111>111111", "+331111>+33111111" },
			"the inner slice repeats the plain prefix")
		found = rows(Prefix.build({ phone_number = "121212" }, nil, "*"), "phoneprefixes")
		helpers.assert_eq(found[3], "1212>121212")
		helpers.assert_eq(found[5], "2121>121212")
	end)

	helpers.it("adds no short trigger without a magic key, and the manifest's when none is given", function()
		for _, magic in ipairs({ "", false }) do
			helpers.assert_eq(rows(Prefix.build({ phone_number = "61" }, nil, magic), "phoneprefixes"),
				{ "+3361>+3361" })
		end
		local default = require("menu.engine.manifest_reader").default_for(
			require("settings._generated.keys").KEY.HOTSTRINGS_TRIGGER_CHAR)
		helpers.assert_eq(Prefix.build({ phone_number = "61" })[1].trigger, "61" .. default)
	end)

	helpers.it("builds only the families switched on", function()
		local asked = {}
		for _, section in ipairs({ "phoneprefixes", "ssnprefixes", "ibanprefixes" }) do
			local mappings = Prefix.build(INFO, function(group, name)
				asked[#asked + 1] = group .. "/" .. name
				return name == section and "yes" or nil
			end, "*")
			helpers.assert_true(#mappings > 0, section)
			for _, mapping in ipairs(mappings) do helpers.assert_eq(mapping.section, section) end
		end
		helpers.assert_eq({ asked[1], asked[2], asked[3] }, { "dynamichotstrings/phoneprefixes",
			"dynamichotstrings/ssnprefixes", "dynamichotstrings/ibanprefixes" })
	end)

	helpers.it("builds nothing from a value that is no text", function()
		helpers.assert_eq(Seams.logs(function() helpers.assert_eq(Prefix.build(nil), {}) end), {})
		helpers.assert_eq(Prefix.build("0612345678"), {})
		helpers.assert_eq(Prefix.build({ phone_number = 612345678, iban = {}, social_security_number = true }, nil, "*"), {})
	end)

	helpers.it("logs how many mappings it built and no value", function()
		local lines = Seams.logs(function() Prefix.build(INFO, nil, "*") end)
		helpers.assert_eq(Seams.level(lines, "debug"), { "Built 10 prefix mapping(s)." })
		helpers.assert_eq(#lines, 1)
		helpers.assert_eq(Seams.tags(function() Prefix.build(INFO, nil, "*") end),
			{ "hotstrings.engine.dynamic.prefix_rules" })
	end)

	helpers.it("counts each field's triggers for the menu", function()
		helpers.assert_eq(Prefix.counts({ phone_number = "0612", phone_number_clean = "06 12",
			social_security_number = "12345", iban = "FR 1234" }),
			{ phoneprefixes = 5, ssnprefixes = 1, ibanprefixes = 2 })
		for _, info in ipairs({ false, "x" }) do
			helpers.assert_eq(Prefix.counts(info), { phoneprefixes = 0, ssnprefixes = 0, ibanprefixes = 0 })
		end
		helpers.assert_eq(Prefix.counts({ phone_number = 5 }), { phoneprefixes = 0, ssnprefixes = 0, ibanprefixes = 0 })
	end)
end)
