--- tests/unit/metrics/ui/wpm/test_dictionary_source_colour.lua

--- ==============================================================================
--- MODULE: Regression — a dictionary readout takes its category's colour
--- DESCRIPTION:
--- The dictionary records its corrections and completions under sections of
--- its own ([ledger] of _shared/dictionary/data/constants.toml). The readouts
--- resolved that section name as a hotstring group, so an accepted completion
--- logged « Category TOML read did not commit:
--- …/catalogue/dictionary_completion.toml » (field report 2026-12-19).
--- ==============================================================================

local helpers = require("tests.helpers")
local WPMModel = require("metrics.engine.wpm_widget_model")
local Paths = require("core.fs.engine.paths")
local TomlCodec = require("core.text.engine.toml_codec")

--- Reads a whole file, nil when it cannot be opened (the driver's read port).
local function read_file(path)
	local fh = io.open(path, "r")
	if not fh then return nil end
	local text = fh:read("*a")
	fh:close()
	return text
end

helpers.describe("wpm readouts: a dictionary source takes its category's colour", function()
	local ledger = assert(WPMModel.load_ledger(Paths.shared("dictionary/data/constants.toml"), TomlCodec.decode,
		read_file))

	helpers.it("maps the dictionary's two sections to their category and leaves a group as it is", function()
		helpers.assert_eq(WPMModel.colour_group(ledger.completion_section, ledger), ledger.category)
		helpers.assert_eq(WPMModel.colour_group(ledger.correction_section, ledger), ledger.category)
		helpers.assert_eq(WPMModel.colour_group("magickey", ledger), "magickey")
	end)

	helpers.it("refuses a ledger file without its sections", function()
		local path = os.tmpname()
		local fh = assert(io.open(path, "w"))
		fh:write("[ledger]\ncategory = \"autocorrection\"\n")
		fh:close()
		local read, err = WPMModel.load_ledger(path, TomlCodec.decode, read_file)
		os.remove(path)
		helpers.assert_nil(read)
		helpers.assert_true(tostring(err):find("correction_section", 1, true) ~= nil, tostring(err))
	end)

	helpers.it("asks the hotstring configuration for the category, never for the section", function()
		local asked = {}
		local saved = package.loaded["hotstrings.engine.catalogue.config"]
		package.loaded["hotstrings.engine.catalogue.config"] = {
			resolve = function(group) asked[#asked + 1] = group; return { color = "#123456" } end,
		}
		package.loaded["metrics.ui.wpm.shared"] = nil
		local ok, err = pcall(function()
			local Shared = require("metrics.ui.wpm.shared")
			helpers.assert_eq(Shared.resolve_group_hex(ledger.completion_section), "#123456")
		end)
		package.loaded["hotstrings.engine.catalogue.config"] = saved
		package.loaded["metrics.ui.wpm.shared"] = nil
		helpers.assert_true(ok, tostring(err))
		helpers.assert_eq(asked[1], ledger.category)
	end)
end)
