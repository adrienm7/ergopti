--- tests/unit/core/text/toml/test_registration_order_holes.lua

--- ==============================================================================
--- MODULE: Registration Order With Skipped Entries
--- DESCRIPTION:
--- The macOS registry hands the shared reader its own registrations, which have
--- a hole wherever an entry was skipped (a refused template or action, « never
--- correct this word », an entry turned off). registration_order walked them with
--- ipairs, so the first hole ended the section: every later entry of it was never
--- registered.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("TOML reader registration order (registration-order-holes)", function()
	helpers.it("keeps every entry after a skipped one (registration-order-holes)", function()
		local reader = require("core.text.engine.toml_codec.reader")
		local data = { sections_order = { "first", "second" }, sections = {} }
		local registrations = {
			first = { [2] = "b", [4] = "d" },
			second = { "x" },
		}
		local records = reader.registration_order(data, "personal", registrations)
		local order = {}
		for _, record in ipairs(records) do
			local registration = registrations[record.section][record.index]
			if registration then order[#order + 1] = registration end
		end
		helpers.assert_eq(table.concat(order, ","), "b,d,x", "the entries after a hole keep their order")
	end)
end)
