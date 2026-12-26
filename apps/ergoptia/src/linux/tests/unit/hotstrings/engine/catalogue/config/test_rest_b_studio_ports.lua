--- tests/unit/hotstrings/engine/catalogue/config/test_rest_b_studio_ports.lua

--- ==============================================================================
--- MODULE: Studio Hotstrings Ports Order And Defaults (Linux)
--- DESCRIPTION:
--- The personal sources are listed in one order whatever the catalogue's, since
--- the page caches by that list, and the ports are built over the daemon's own
--- modules when no seam is given.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local StudioPorts = require("hotstrings.engine.catalogue.studio_ports")
local PersonalFiles = require("hotstrings.engine.catalogue.personal_files")
local PERSONAL = require("hotstrings.engine.catalogue.files").PERSONAL_CATEGORY

--- Additional personal files enough that an unstable order would show.
local function many_categories()
	local categories, ids = { [PERSONAL] = { path = "/p" } }, { PERSONAL }
	for index = 1, 60 do
		local id = PersonalFiles.describe({ string.format("file_%02d.toml", (index * 37) % 61) }).id
		categories[id], ids[#ids + 1] = { path = "/" .. index }, id
	end
	table.sort(ids)
	return categories, ids
end

helpers.describe("studio hotstrings ports", function()
	helpers.it("lists the personal sources by name", function()
		local categories, ids = many_categories()
		local ports = StudioPorts.ports({ config = { get_categories = function() return categories end },
			reader = {}, terminators = {}, word_reset = {} })
		local listed = {}
		for _, source in ipairs(ports.personal_sources()) do listed[#listed + 1] = source.group end
		helpers.assert_eq(listed, ids)
	end)

	helpers.it("reads the daemon's own modules when given no seam", function()
		local ports
		Seams.with_modules({
			["hotstrings.engine.catalogue.config"] = { is_section_enabled = function() return true end },
			["core.text.engine.toml.reader"] = { parse = function(path) return "parsed " .. path end },
			["layouts.engine.layers.terminators"] = { get_terminator_defs = function() return "defs" end },
			["hotstrings.engine.word_reset"] = { cascade_max_arrows = function() return 3 end },
		}, function() ports = StudioPorts.ports() end)
		helpers.assert_eq(ports.section_enabled("g", "s"), true)
		helpers.assert_eq(ports.parse("/a"), "parsed /a")
		helpers.assert_eq(ports.terminators.defs(), "defs")
		helpers.assert_eq(ports.cascade_max_arrows(), 3)
	end)
end)

return helpers
