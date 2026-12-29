--- tests/unit/hotstrings/engine/dynamic/rules_engine/test_menu_sections.lua

--- ==============================================================================
--- MODULE: Dynamic menu sections
--- DESCRIPTION:
--- The rows the menu shows for this group: their order, the date written in each
--- description, and the hotstring count of each personal-data family.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.dynamic_rules_world")

local ORDER = { "datelongfr", "datefr", "date", "phoneprefixes", "ssnprefixes", "ibanprefixes",
	"-", "textexpansionpersonalinformation" }

--- The registered group label and its sections, keyed by name.
local function published(world)
	local call = World.calls(world, "register_lua_group")[1]
	local by_name = {}
	for _, section in ipairs(call[3]) do by_name[section.name] = section end
	return call, by_name
end

helpers.describe("dynamic sections: the published rows", function()
	helpers.it("publishes every family in order with its count", function()
		World.run(function(world, engine)
			World.start(world, engine)
			local call, by_name = published(world)
			helpers.assert_eq(call[1], "dynamichotstrings")
			local names = {}
			for _, section in ipairs(call[3]) do names[#names + 1] = section.name end
			helpers.assert_eq(table.concat(names, ","), table.concat(ORDER, ","))
			for _, name in ipairs({ "datelongfr", "datefr", "date" }) do
				helpers.assert_eq(by_name[name].count, 1)
			end
			for _, name in ipairs({ "phoneprefixes", "ssnprefixes", "ibanprefixes" }) do
				helpers.assert_eq(by_name[name].count, 0)
			end
			helpers.assert_eq(by_name.textexpansionpersonalinformation.count, 0)
			helpers.assert_eq(by_name.textexpansionpersonalinformation.is_module_placeholder, true)
			helpers.assert_nil(by_name.textexpansionpersonalinformation.description)
		end)
	end)

	helpers.it("writes today's date into the translated descriptions", function()
		World.run(function(world, engine)
			local today = os.date("*t")
			world.locale = {
				["dynamichotstrings.datefr"] = "fr:{date}",
				["dynamichotstrings.datelongfr"] = "long:{date}",
				["dynamichotstrings.date"] = "iso:{date}",
				["dynamichotstrings.phoneprefixes"] = "phones",
				["dynamichotstrings.group_label"] = "Dynamic",
			}
			World.start(world, engine)
			local call, by_name = published(world)
			local strings = world.shared.today_date_strings(function() return today end)
			helpers.assert_eq(call[2], "Dynamic")
			helpers.assert_eq(by_name.datefr.description, "fr:" .. strings.fr)
			helpers.assert_eq(by_name.datelongfr.description, "long:" .. strings.long_fr)
			helpers.assert_eq(by_name.date.description, "iso:" .. strings.iso)
			helpers.assert_eq(by_name.phoneprefixes.description, "phones")
		end)
	end)

	helpers.it("names each date trigger when no translation exists", function()
		World.run(function(world, engine)
			local today = os.date("*t")
			engine.set_trigger_char("!")
			World.start(world, engine)
			local call, by_name = published(world)
			local strings = world.shared.today_date_strings(function() return today end)
			helpers.assert_eq(call[2], "")
			helpers.assert_eq(by_name.datefr.description, "dt! inserts current date (" .. strings.fr .. ")")
			helpers.assert_eq(by_name.datelongfr.description,
				"date! inserts long date (" .. strings.long_fr .. ")")
			helpers.assert_eq(by_name.date.description, "td! inserts current date (" .. strings.iso .. ")")
		end)
	end)
end)

helpers.describe("dynamic sections: the personal-data counts", function()
	helpers.it("counts the data known before the start", function()
		World.run(function(world, engine)
			engine.inject_data({ phone_number = "0712345678", social_security_number = "1 85 05 78",
				iban = "FR763000" }, World.MAGIC)
			World.start(world, engine)
			local _, by_name = published(world)
			helpers.assert_eq(by_name.phoneprefixes.count, 5)
			helpers.assert_eq(by_name.ssnprefixes.count, 2)
			helpers.assert_eq(by_name.ibanprefixes.count, 1)
		end)
	end)

	helpers.it("updates the counts of the rows already published", function()
		World.run(function(world, engine)
			World.start(world, engine)
			local _, by_name = published(world)
			engine.inject_data({ phone_number = "71" }, World.MAGIC)
			helpers.assert_eq(by_name.phoneprefixes.count, 2)
			helpers.assert_eq(by_name.datefr.count, 1)
		end)
	end)
end)

return true
