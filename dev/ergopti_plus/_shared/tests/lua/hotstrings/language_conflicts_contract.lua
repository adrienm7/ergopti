--- _shared/tests/lua/hotstrings/language_conflicts_contract.lua

--- ==============================================================================
--- MODULE: Hotstring Language Conflicts Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/hotstrings/language_conflicts_vectors.json
--- against `hotstrings.engine.language_conflicts`, which the Windows twin
--- (windows/hotstrings/engine/catalogue/language_conflicts.ahk) replays too, so
--- the three drivers read the same « Je tape aussi en » settings and drop the
--- same entries. It also pins the shared TOML reader on the tag: an entry's
--- `conflicts` array is carried, and the members written after it survive.
--- Both Lua drivers register it with their own paths; each replays the
--- vectors' `match` cases through its own matcher in its own test.
--- ==============================================================================

local M = {}

--- Reads a whole file.
local function read_all(path)
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- A stable rendering of a list, a nil or a string-keyed table of lists.
local function render(value)
	if value == nil or value == (require("core.text.engine.json").null) then return "nil" end
	if type(value) ~= "table" then return tostring(value) end
	if #value > 0 or next(value) == nil then return "[" .. table.concat(value, ",") .. "]" end
	local keys = {}
	for key in pairs(value) do keys[#keys + 1] = key end
	table.sort(keys)
	local parts = {}
	for _, key in ipairs(keys) do parts[#parts + 1] = key .. "=" .. render(value[key]) end
	return "{" .. table.concat(parts, ";") .. "}"
end

--- Drops JSON nulls to Lua nils.
local function nilify(value)
	if value == require("core.text.engine.json").null then return nil end
	return value
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
--- @param shared function Resolves a path under _shared.
function M.register(helpers, shared)
	local Json = require("core.text.engine.json")
	local Conflicts = require("hotstrings.engine.language_conflicts")
	local Reader = require("core.text.engine.toml_codec.reader")
	local default_for = require("menu.engine.manifest_reader").default_for
	local vectors = Json.decode(read_all(shared("tests/corpus/hotstrings/language_conflicts_vectors.json")))

	helpers.describe("hotstring language conflicts (shared vectors)", function()
		helpers.it("resolves the stored lists (language-conflicts-resolve)", function()
			for _, case in ipairs(vectors.resolve) do
				local reported = {}
				local settings = Conflicts.resolve({ hotstrings = case.hotstrings }, default_for,
					function(segments) reported[#reported + 1] = table.concat(segments, ".") end)
				helpers.assert_eq(render(settings.languages), render(case.expected.languages), case.name)
				helpers.assert_eq(render(settings.apps), render(case.expected.apps), case.name)
				helpers.assert_eq(render(settings.disabled), render(case.expected.disabled), case.name)
				helpers.assert_eq(render(reported), render(case.expected.outdated), case.name .. " (outdated)")
			end
		end)

		helpers.it("finds the list in force for an application (language-conflicts-languages-for)", function()
			for _, case in ipairs(vectors.languages_for) do
				local list, overridden = Conflicts.languages_for(case.settings, case.platform, nilify(case.app))
				helpers.assert_eq(render(list), render(case.expected.languages), case.name)
				helpers.assert_eq(overridden, case.expected.overridden, case.name)
			end
		end)

		helpers.it("blocks a tagged entry for the languages in force (language-conflicts-blocked)", function()
			for _, case in ipairs(vectors.blocked) do
				local blocked = Conflicts.blocked(nilify(case.conflicts), Conflicts.blocked_set(case.languages))
				helpers.assert_eq(blocked, case.expected, case.name)
			end
		end)

		helpers.it("checks an entry's tag (language-conflicts-check-tag)", function()
			for _, case in ipairs(vectors.check_tag) do
				local known, unknown = Conflicts.check_tag(nilify(case.conflicts))
				helpers.assert_eq(render(known), render(nilify(case.expected.known)), case.name)
				helpers.assert_eq(render(unknown), render(case.expected.unknown), case.name)
			end
		end)

		helpers.it("writes and reads a disabled entry's key (language-conflicts-entry-key)", function()
			for _, case in ipairs(vectors.entry_key) do
				helpers.assert_eq(Conflicts.entry_key(case.group, case.section, case.trigger), case.key, case.key)
				local group, section, trigger = Conflicts.parse_entry_key(case.key)
				helpers.assert_eq(group .. "|" .. section .. "|" .. trigger,
					case.group .. "|" .. case.section .. "|" .. case.trigger, case.key)
			end
			for _, key in ipairs(vectors.malformed_keys) do
				helpers.assert_eq(Conflicts.parse_entry_key(key), nil, "malformed " .. key)
			end
		end)

		helpers.it("switches a language, an application and an entry (language-conflicts-menu)", function()
			for _, case in ipairs(vectors.toggled) do
				helpers.assert_eq(render(Conflicts.toggled(case.list, case.code)), render(case.expected), case.code)
			end
			for _, case in ipairs(vectors.apps_with) do
				helpers.assert_eq(render(Conflicts.apps_with(case.settings, case.platform, case.app, nilify(case.list))),
					render(case.expected), case.name)
			end
			for _, case in ipairs(vectors.disabled_with) do
				helpers.assert_eq(render(Conflicts.disabled_with(case.settings, case.key, case.disabled)),
					render(case.expected), case.key)
			end
		end)

		helpers.it("offers the manifest's languages", function()
			helpers.assert_eq(render(Conflicts.LANGUAGES), "[de,en,es,fr,it]")
		end)

		helpers.it("reads an entry's conflicts tag and every member after it", function()
			local document, committed = Reader.parse_text(table.concat({
				"[_meta]",
				"sections_order = [\"accents\"]",
				"[[accents]]",
				"\"diner\" = { output = \"dîner\", conflicts = [\"de\", \"en\"], final_result = true, is_word = true }",
				"\"cote\" = { output = \"côte\", is_word = true }",
			}, "\n"))
			helpers.assert_eq(committed, true)
			local entries = document.sections.accents.entries
			helpers.assert_eq(render(entries[1].conflicts), "[de,en]")
			helpers.assert_eq(entries[1].final_result, true, "a member after the array survives")
			helpers.assert_eq(entries[1].is_word, true, "every member after the array survives")
			helpers.assert_eq(entries[2].conflicts, nil, "an untagged entry has no tag")
		end)
	end)
end

return M
