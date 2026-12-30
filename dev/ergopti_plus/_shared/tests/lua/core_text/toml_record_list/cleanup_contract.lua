--- _shared/tests/lua/core_text/toml_record_list/cleanup_contract.lua

--- ==============================================================================
--- MODULE: Saved Model Record Cleanup Contract
--- DESCRIPTION:
--- Pins which invalid records are offered for removal, that only an untouched entry
--- of the previewed source is accepted, and the exact bytes a cleanup leaves.
--- ==============================================================================

local M = {}
local Builders = require("tests.lua.core_text.toml_record_list.builders")
local Records = require("core.text.engine.toml_codec.record_list")
local block, cell, HEADER = Builders.block, Builders.cell, Builders.HEADER

local REPORT = "llm.models.user_models."

local bad, typed = HEADER .. "backend = 'x' # note\nname = ''\n", HEADER .. "name = 1.50\nday = 2026-10-05\nlist = []\n"
local source = "x = 1\n" .. bad .. block("a") .. typed .. "[tail]\n"
local both = { [REPORT .. "1"] = true, [REPORT .. "3"] = true }

--- Registers the offered entries and their admission.
--- @param helpers table Existing registered test helper.
local function register_offers(helpers)
	local it, eq = helpers.it, helpers.assert_eq

	it("offers each reported invalid record with its exact address and value", function()
		local entries, reported = Records.cleanup_entries(source, both, "file")
		eq(reported, true)
		eq(entries, {
			{ section = "llm.models.user_models", key = "1", kind = "saved_model_record",
				path = { "llm", "models", "user_models", "1" }, value = '{ backend = "x", name = "" }', source_record = {} },
			{ section = "llm.models.user_models", key = "3", kind = "saved_model_record",
				path = { "llm", "models", "user_models", "3" }, value = "{ day = 2026-10-05, list = [], name = 1.50 }", source_record = {} },
		})
		entries, reported = Records.cleanup_entries(source, { [REPORT .. "2"] = true, [REPORT .. "3"] = true })
		eq(reported, true)
		eq(#entries, 1, "an admitted record is never offered")
		eq(entries[1].key, "3")
	end)

	it("offers nothing without a report on a numbered record of a real list", function()
		for _, path in ipairs({ "llm.models.user_models", REPORT, REPORT .. "0", REPORT .. "01", REPORT .. "1x", REPORT .. "x1",
			"llm.models.user_models_1", "other.models.user_models.1" }) do
			local entries, reported = Records.cleanup_entries(source, { [path] = true })
			eq(entries, {}, "report " .. path)
			eq(reported, false, "report " .. path)
		end
		for _, content in ipairs({ "x = 1\n", "llm.models.user_models = { a = 1 }\n" }) do
			local entries, reported = Records.cleanup_entries(content, both)
			eq(entries, {}, "no list in " .. content)
			eq(reported, false, "no list in " .. content)
		end
		local entries, reported = Records.cleanup_entries(source, { [REPORT .. "10"] = true, other = true })
		eq(entries, {}, "a report past the end names no record")
		eq(reported, true)
	end)

	it("admits its own entries beside unrelated ones", function()
		local entries = Records.cleanup_entries(source, both, "file")
		eq(Records.cleanup_selection(source, entries), true)
		eq(Records.cleanup_selection(source, entries, "file"), true)
		eq(Records.cleanup_selection(source, {}), false)
		eq(Records.cleanup_selection("x = 1\n", { { kind = "leaf" } }), false, "a file without a list has nothing to check")
		local other = { { kind = "leaf", path = { "llm", "models", "other" } }, { kind = "leaf" }, { kind = "leaf", path = "llm" } }
		eq(Records.cleanup_selection(source, other), false, "nothing selected belongs to the list")
		eq(Records.cleanup_selection(source, { { kind = "leaf", path = { "llm" } } }), false, "a parent may go when no record is selected")
		for _, entry in ipairs(other) do entries[#entries + 1] = entry end
		eq(Records.cleanup_selection(source, entries, "file"), true)
	end)
end

--- Registers every refused selection.
--- @param helpers table Existing registered test helper.
local function register_refusals(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local refuses = Builders.refuses(helpers)

	it("refuses stale, foreign and consumed entries", function()
		local message = "saved model cleanup capability is unowned, stale or withdrawn"
		local entries = Records.cleanup_entries(source, both, "file")
		refuses(message, "another source", Records.cleanup_selection, source .. "\n", entries)
		refuses(message, "another file", Records.cleanup_selection, source, entries, "elsewhere")
		refuses(message, "an unowned kind", Records.cleanup_selection, source, { { kind = "saved_model_record" } })
		refuses(message, "an unowned token", Records.cleanup_selection, source, { { kind = "leaf", source_record = {} } })
		Records.consume_cleanup({ { kind = "leaf" }, entries[1] })
		refuses(message, "a consumed entry", Records.cleanup_selection, source, { entries[1] })
		eq(Records.cleanup_selection(source, { entries[2] }), true, "the other entry stays usable")
	end)

	it("refuses every single change of an entry", function()
		for label, change in pairs({
			section = function(entry) entry.section = "llm.models" end,
			key = function(entry) entry.key = "3" end,
			kind = function(entry) entry.kind = "leaf" end,
			value = function(entry) entry.value = "" end,
			token = function(entry) entry.source_record = {} end,
			["kind and token"] = function(entry) entry.kind, entry.source_record = "leaf", nil end,
			["token metatable"] = function(entry) setmetatable(entry.source_record, {}) end,
			["entry metatable"] = function(entry) setmetatable(entry, {}) end,
			["path metatable"] = function(entry) setmetatable(entry.path, {}) end,
			["equal path"] = function(entry) entry.path = { "llm", "models", "user_models", "1" } end,
			["path root"] = function(entry) entry.path[1] = "other" end,
			["path group"] = function(entry) entry.path[2] = "other" end,
			["path list"] = function(entry) entry.path[3] = "other" end,
			["path record"] = function(entry) entry.path[4] = "3" end,
			["shorter path"] = function(entry) entry.path[4] = nil end,
			["longer path"] = function(entry) entry.path[5] = "name" end,
		}) do
			local entries = Records.cleanup_entries(source, both)
			change(entries[1])
			refuses("saved model cleanup row changed", label, Records.cleanup_selection, source, entries)
		end
		local entries = Records.cleanup_entries(source, both)
		refuses("saved model cleanup row was selected twice", "a repeated entry", Records.cleanup_selection, source,
			{ entries[1], entries[2], entries[1] })
	end)

	it("refuses another selection that overlaps the list", function()
		local entry = Records.cleanup_entries(source, both)[1]
		for _, path in ipairs({ { "llm" }, { "llm", "models", "user_models" }, { "llm", "models", "user_models", "3", "name" } }) do
			refuses("saved model cleanup collides with another selection", table.concat(path, "."), Records.cleanup_selection, source,
				{ entry, { kind = "leaf", path = path } })
		end
	end)
end

--- Registers the bytes a cleanup removes.
--- @param helpers table Existing registered test helper.
local function register_removals(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local refuses = Builders.refuses(helpers)

	it("removes exactly the selected records from the candidate", function()
		local entries = Records.cleanup_entries(source, both)
		local cleaned, count = Records.cleanup(source, source, entries)
		eq(cleaned, "x = 1\n" .. block("a") .. "[tail]\n")
		eq(count, 2)
		cleaned, count = Records.cleanup(source, "y = 'other'\n" .. source, { entries[2], { kind = "leaf", path = { "x" } } })
		eq(cleaned, "y = 'other'\nx = 1\n" .. bad .. block("a") .. "[tail]\n", "the other selection's bytes are kept")
		eq(count, 1, "only list records are counted")
		refuses("assertion failed!", "a cleanup selecting no record", Records.cleanup, source, source, {})
		refuses("another update changed a saved model physical record", "a cleanup over a changed record", Records.cleanup, source,
			(source:gsub("# note", "# later")), entries)
	end)

	it("removes selected records of a plain array and keeps the rest", function()
		local before = "[llm]\r\nmodels = { user_models = "
		local array = before .. "[3, " .. cell("a") .. ", {}, " .. cell("b") .. " , '' ], other = 1 }\r\n"
		local entries = Records.cleanup_entries(array, { [REPORT .. "1"] = true, [REPORT .. "3"] = true, [REPORT .. "5"] = true })
		local cleaned, count = Records.cleanup(array, array, entries)
		eq(cleaned, before .. "[ " .. cell("a") .. ", " .. cell("b") .. " ], other = 1 }\r\n")
		eq(count, 3)
		cleaned, count = Records.cleanup(array, array, { entries[2] })
		eq(cleaned, before .. "[3, " .. cell("a") .. ", " .. cell("b") .. " , '' ], other = 1 }\r\n")
		eq(count, 1)
	end)

	it("refuses a cleanup that would uncover a value of another kind", function()
		local entries = Records.cleanup_entries(HEADER, { [REPORT .. "1"] = true })
		Builders.misread("", "llm.models.user_models = 3\n", function()
			refuses("saved model empty candidate changed its source kind", "the uncovered scalar", Records.cleanup, HEADER, HEADER, entries)
		end)
	end)
end

--- Registers the cases of this file against one runner's helpers.
--- @param helpers table Existing registered test helper.
function M.register(helpers)
	helpers.describe("saved model record cleanup", function()
		register_offers(helpers)
		register_refusals(helpers)
		register_removals(helpers)
	end)
end

return M
