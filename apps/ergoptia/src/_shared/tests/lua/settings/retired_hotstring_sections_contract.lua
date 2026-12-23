--- _shared/tests/lua/settings/retired_hotstring_sections_contract.lua

--- ==============================================================================
--- MODULE: Retired Hotstring Sections Contract
--- DESCRIPTION:
--- The hotstring catalogue of 2026-12-04 retired ten sections a macOS and Linux
--- config.toml still holds as [hotstrings.modules.<group>] switches. Config
--- v27 hands each switch to the sections its entries moved into; this contract
--- replays the shipped registry on a file holding every retired switch and
--- judges the result with the shared retired-choice rule against the shipped
--- catalogue, so a retired key the registry forgets stays an outdated entry and
--- fails here.
---
--- USAGE (one call per driver suite):
---   require("tests.lua.settings.retired_hotstring_sections_contract").register(helpers,
---       { driver = "hs", shared = helpers.shared })
--- ==============================================================================

local M = {}

local Engine          = require("settings.engine.migration.migrate")
local TomlCodec       = require("core.text.engine.toml_codec")
local ChoiceCatalogue = require("hotstrings.engine.choice_catalogue")

-- The section switches the field report of macOS 1.1.2 named as outdated.
local RETIRED = {
	autocorrection        = { "abbreviations", "names", "technical_terms" },
	french_autocorrection = { "accents", "errors", "minus", "names", "typographic_apostrophe" },
	french_magickey       = { "text_expansion", "text_expansion_auto" },
}

--- Reads one file whole.
--- @param path string Absolute path.
--- @return string content
local function read(path)
	local handle = assert(io.open(path, "rb"))
	local content = assert(handle:read("*a"))
	assert(handle:close())
	return content
end

--- The sections every shipped catalogue category declares, by the category id
--- the Lua drivers publish: the file stem at the root, <language>_<stem> in a
--- language pack.
--- @param shared function Shared-tree path resolver.
--- @return table sections `{ [id] = { [section] = true } }`
local function shipped_sections(shared)
	local index = TomlCodec.decode(read(shared("hotstrings/data/catalogue/_index.toml")))
	local files = {}
	for _, stem in ipairs(index.menu.categories_order) do
		files[stem] = "hotstrings/data/catalogue/" .. stem .. ".toml"
	end
	for _, language in ipairs(index.languages.order) do
		for _, stem in ipairs(index.languages[language].categories_order) do
			files[language .. "_" .. stem] = "hotstrings/data/catalogue/" .. language .. "/" .. stem .. ".toml"
		end
	end
	local sections = {}
	for id, relative in pairs(files) do
		sections[id] = {}
		for name, value in pairs(TomlCodec.decode(read(shared(relative)))) do
			if name ~= "_meta" and type(value) == "table" then sections[id][name] = true end
		end
	end
	return sections
end

--- The section choices of a decoded config the shared rule calls retired.
--- @param document table Decoded config.toml.
--- @param sections table Shipped sections by category id.
--- @return table retired Sorted dotted names.
local function retired_choices(document, sections)
	local lookup = function(id) return sections[id] and { sections = sections[id] } or nil end
	local retired = {}
	for id, choices in pairs(document.hotstrings and document.hotstrings.modules or {}) do
		for name in pairs(choices) do
			if ChoiceCatalogue.is_retired(true, lookup, id, name) then retired[#retired + 1] = id .. "." .. name end
		end
	end
	table.sort(retired)
	return retired
end

--- Registers the contract in one driver suite.
--- @param helpers table Native test harness.
--- @param opts table `{ driver = "hs"|"linux", shared = function }`.
function M.register(helpers, opts)
	assert(type(opts) == "table" and Engine.DRIVERS[opts.driver] and type(opts.shared) == "function",
		"retired_hotstring_sections_contract needs a driver id and a shared-tree resolver")
	local registry = assert(Engine.load_registry(opts.shared(Engine.REGISTRY_PATH)))
	local sections = shipped_sections(opts.shared)
	local lines = { "[_meta]", "schema_version = 26", "" }
	local expected_retired = {}
	for _, id in ipairs({ "autocorrection", "french_autocorrection", "french_magickey" }) do
		lines[#lines + 1] = "[hotstrings.modules." .. id .. "]"
		for _, name in ipairs(RETIRED[id]) do
			lines[#lines + 1] = name .. " = false"
			expected_retired[#expected_retired + 1] = id .. "." .. name
		end
		-- An explicit successor choice that must survive the fan-out.
		if id == "french_autocorrection" then lines[#lines + 1] = "circumflex = true" end
		lines[#lines + 1] = ""
	end
	local source = table.concat(lines, "\n")
	table.sort(expected_retired)

	helpers.describe("retired hotstring sections fan out (hotstring-sections-successors-2026-12-08)", function()
		helpers.it("the shared rule calls every field-reported switch retired before the migration", function()
			helpers.assert_eq(retired_choices(TomlCodec.decode(source), sections), expected_retired)
		end)

		helpers.it("v27 leaves no outdated section switch, keeps an explicit successor and spreads an off switch", function()
			local plan = Engine.plan(source, registry, opts.driver)
			helpers.assert_eq(plan.outcome, "migrated", tostring(plan.detail))
			local document = TomlCodec.decode(plan.candidate)
			helpers.assert_eq(retired_choices(document, sections), {},
				"a migrated config.toml names no section the shared rule reports as outdated")
			local french = document.hotstrings.modules.french_autocorrection
			helpers.assert_eq(french.circumflex, true, "the explicit successor choice wins")
			for _, successor in ipairs({ "diaeresis", "ligature_oe", "circumflex_ambiguous", "foreign_words" }) do
				helpers.assert_eq(french[successor], false, "the off accents switch reaches " .. successor)
			end
			helpers.assert_eq(Engine.plan(plan.candidate, registry, opts.driver).outcome, "current")
		end)
	end)
end

return M
