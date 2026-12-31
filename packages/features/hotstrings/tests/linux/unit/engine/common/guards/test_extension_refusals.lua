--- tests/unit/hotstrings/engine/common/guards/test_extension_refusals.lua

--- ==============================================================================
--- MODULE: Extension Pack Refusals
--- DESCRIPTION:
--- The exact words a broken extension pack is refused with. They reach the log
--- as they stand: no source position in front, no manifest content inside.
--- ==============================================================================

local helpers = require("tests.helpers")
local Extensions = require("hotstrings.engine.extensions")

local BINDING = '[extension.hotstring_bindings.old]\ncategory = "rolls"\nfeature_section = "hotstrings.rolls"\n'
	.. 'source = "common"\n'
local WITHHELD = " (content withheld)"

--- The whole error a call raises.
local function refusal(callback, ...)
	local ok, err = pcall(callback, ...)
	helpers.assert_eq(ok, false, "the call was accepted")
	return err
end

local function none() return {} end

--- Ports over one folder of extensions holding `dirs`.
local function ports(dirs, files, manifest, errors)
	return {
		list_dirs = function() return dirs end,
		list_files = function() return files or {} end,
		read_file = function() return manifest end,
		on_error = errors and function(where, err) errors[#errors + 1] = { where, err } end or nil,
	}
end

helpers.describe("common extension refusals: the manifest", function()
	helpers.it("names what is wrong, without quoting it", function()
		for _, case in ipairs({
			{ 3, "Invalid extension manifest input" },
			{ "[broken", "Invalid extension manifest TOML" },
			{ "extension = 1", "Invalid extension metadata" },
			{ '[[extension]]\nname = "x"', "Invalid extension metadata" },
			{ "[extension]\nname = 1", "Invalid extension name" },
			{ "[extension]\ndescription = 1", "Invalid extension descriptions" },
			{ "[extension]\ndescription = { en = 1 }", "Invalid localized extension description" },
			{ "[extension]\nhotstring_bindings = 1", "Invalid extension hotstring bindings" },
			{ "[extension.hotstring_bindings]\nold = 1", "Invalid extension hotstring binding" },
			{ BINDING .. "enabled = true", "Unknown extension hotstring binding field" },
			{ (BINDING:gsub('"common"', '"package"')), "Invalid historical extension hotstring binding" },
			{ BINDING .. "sections = 1", "Invalid extension section selection" },
			{ BINDING .. "sections = []", "Invalid extension section selection" },
			{ BINDING .. "sections = [1]", "Invalid extension section selection" },
			{ BINDING .. "sections = [true]", "Invalid extension section selection" },
		}) do
			helpers.assert_eq(refusal(Extensions.parse_name, case[1]), case[2] .. WITHHELD, tostring(case[1]))
		end
	end)
end)

helpers.describe("common extension refusals: scanning", function()
	helpers.it("refuses an unaddressable pack or file, a bad root and a lost bound file", function()
		local function scan(roots, io_fns) return refusal(Extensions.scan, roots, io_fns) end
		helpers.assert_eq(scan({ "r" }, ports({ "r/a.b" })), "Extension id cannot carry a dot or a colon" .. WITHHELD)
		helpers.assert_eq(scan({ "r" }, ports({ "r/ok" }, { "f/x.old.toml" })),
			"Extension hotstring file stem cannot carry a dot or a colon" .. WITHHELD)
		helpers.assert_eq(scan({ { pack = "" } }, ports({})), "Invalid extension pack root" .. WITHHELD)
		helpers.assert_eq(scan({ "r" }, ports({ "r/ok" }, {}, BINDING)),
			"Bound extension hotstring file is missing" .. WITHHELD)
		helpers.assert_eq(scan({}, { list_dirs = none, list_files = none, on_error = 1 }),
			"Extension scan on_error must be a function")
	end)

	helpers.it("lists nothing for a folder path that has no name", function()
		local errors = {}
		helpers.assert_eq(Extensions.scan({ "r" }, ports({ "/", "" }, {}, nil, errors)), {})
		helpers.assert_eq(errors, {})
		helpers.assert_eq(Extensions.scan({ "r" }, ports({ "/", "" })), {})
	end)
end)

helpers.describe("common extension refusals: category ownership", function()
	local function owner(id)
		return { id = id, bound_files = { { path = id, stem = id, binding = { category = "rolls" } } } }
	end

	helpers.it("names the source two extensions both bind", function()
		local packs = { owner("a"), owner("b") }
		local prefix = "Two extensions bind the same historical hotstring source: "
		helpers.assert_eq(refusal(Extensions.bound_source, packs, "rolls"), prefix .. "rolls")
		helpers.assert_eq(refusal(Extensions.bound_source, packs, "rolls", "x"), prefix .. "rolls.x")
		helpers.assert_eq(refusal(Extensions.bound_source, packs, ""),
			"bound_source needs discovered packs, a category and an optional section")
	end)

	helpers.it("answers both halves of a key that is not one", function()
		helpers.assert_eq(select("#", Extensions.parse_category_key(1)), 2)
	end)
end)
