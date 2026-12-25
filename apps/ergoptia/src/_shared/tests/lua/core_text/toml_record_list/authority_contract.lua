--- _shared/tests/lua/core_text/toml_record_list/authority_contract.lua

--- ==============================================================================
--- MODULE: Saved Model Record List Authority Contract
--- DESCRIPTION:
--- Pins which desired rows a minted operation accepts, how a row finds the record
--- it came from, and that no copied or changed operation keeps its authority.
--- ==============================================================================

local M = {}
local Builders = require("tests.lua.core_text.toml_record_list.builders")
local LeafRows = require("core.text.engine.toml_codec.leaf_rows")
local Records = require("core.text.engine.toml_codec.record_list")
local block, cell, fresh, rows_of, pick = Builders.block, Builders.cell, Builders.fresh, Builders.rows_of, Builders.pick
local renamed, edit, save, HEADER = Builders.renamed, Builders.edit, Builders.save, Builders.HEADER

local REPORT = "llm.models.user_models."

--- Registers when an operation is minted and for which lists.
--- @param helpers table Existing registered test helper.
local function register_preparation(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local refuses = Builders.refuses(helpers)

	it("mints a row naming the list only when the list exists", function()
		local desired = { fresh("n", "N") }
		eq(Records.prepare("[llm]\nx = 1\n", desired, "reclist-absent"), nil, "an absent list belongs to the ordinary writer")
		local row = Records.prepare("llm.models.user_models = []\n", desired, "reclist-minted")
		eq(row, { section = "llm.models", key = "user_models", value = desired, record_list = {} })
		eq(rawequal(row.value, desired), true, "the row carries the caller's own list")
	end)

	it("refuses a missing destination", function()
		for _, path in ipairs({ "", 3, false }) do
			refuses("saved model destination identity is missing", "destination " .. tostring(path), Records.prepare, block("a"), {}, path)
		end
	end)

	it("leaves an obsolete value to the ordinary writer unless that would lose content", function()
		local message = "Obsolete user model list 'llm.models.user_models' requires manual source cleanup before replacement"
		local wanted = { fresh("n", "N") }
		eq(Records.prepare("llm.models.user_models = {}\n", wanted, "reclist-obsolete"), nil, "an empty table holds nothing")
		eq(Records.prepare("llm.models.user_models = 3\n", {}, "reclist-obsolete"), nil, "nothing replaces the scalar")
		eq(Records.prepare("llm.models.user_models = { a = 1 }\n", {}, "reclist-obsolete"), nil, "nothing replaces the table")
		refuses(message, "replacing a scalar", Records.prepare, "llm.models.user_models = 3\n", wanted, "reclist-obsolete")
		refuses(message, "replacing a filled table", Records.prepare, "llm.models.user_models = { a = 1 }\n", wanted, "reclist-obsolete")
	end)

	it("accepts only a plain dense list of admissible rows", function()
		local good, holed = fresh("n", "N"), { nil, fresh("n", "N") }
		holed[5] = good
		local plain, invalid, dense = "saved model candidate needs a plain list", "saved model candidate has an invalid record",
			"saved model candidate is not dense"
		for _, case in ipairs({
			{ "a string", "text", plain }, { "a number", 3, plain }, { "a list with a metatable", setmetatable({}, {}), plain },
			{ "a named entry", { extra = good }, invalid }, { "index zero", { [0] = good }, invalid },
			{ "a fractional index", { [1.5] = good }, invalid }, { "an inadmissible row", { fresh("", "N") }, invalid },
			{ "a list starting at two", { [2] = good }, dense }, { "two holes", holed, dense },
		}) do
			refuses(case[3], case[1], Records.prepare, block("a"), case[2], "reclist-list")
		end
	end)
end

--- Registers how a desired row finds its record.
--- @param helpers table Existing registered test helper.
local function register_matching(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local refuses = Builders.refuses(helpers)

	it("refuses rows that do not match exactly one admitted record", function()
		local source = block("a", "extra = 1\n") .. HEADER .. "backend = 'x'\nname = ''\n" .. block("b") .. block("b")
		local rows, capture = rows_of(source), Records.capture(source)
		local repaired = LeafRows.clone_value(capture.rows[2])
		repaired.name = "repaired"
		local forged = pick(rows, 1)
		forged[1].extra = 2
		local minted = fresh("n", "N")
		minted.extra = 1
		for _, case in ipairs({
			{ "a repaired invalid record", { repaired }, "saved model origin is not an admitted current record" },
			{ "a row equal to two records", { fresh("b", "B") }, "saved model identity is ambiguous" },
			{ "one record used twice", pick(rows, 1, 1), "saved model record is duplicated" },
			{ "a changed foreign field", forged, "saved model edit cannot replace unowned fields" },
			{ "a new row with a foreign field", { minted }, "a new saved model record cannot mint unowned fields" },
			{ "swapped records", pick(rows, 2, 1), "saved model source records cannot be reordered" },
			{ "a new row before a kept record", { fresh("n", "N"), pick(rows, 1)[1] }, "saved model source records cannot be reordered" },
			{ "a renamed row of an unknown source", renamed(rows_of(block("z")), 1, "Q"), "saved model source origin is stale" },
		}) do
			refuses(case[3], case[1], Records.prepare, source, case[2], "reclist-identity")
		end
		eq(edit(source, pick(rows, 2, 3), "reclist-identity"), HEADER .. "backend = 'x'\nname = ''\n" .. block("b") .. block("b"),
			"origins tell identical records apart")
	end)

	it("matches a row without origin by its whole content", function()
		local source = block("a") .. HEADER .. "backend = 'a'\nname = 'B'\n" .. HEADER .. "backend = 'b'\nname = 'A'\n"
			.. block("a", "extra = 1\n") .. HEADER .. "backend = ''\nname = 'N'\n"
		local tagged = fresh("a", "A")
		tagged.extra = 1
		eq(edit(source, { fresh("a", "A"), tagged, fresh("n", "N") }, "reclist-content"), block("a") .. block("a", "extra = 1\n")
			.. HEADER .. "backend = ''\nname = 'N'\n" .. HEADER .. 'backend = "n"\nname = "N"\n',
			"each row keeps the record holding the same fields")
	end)

	it("treats a row decoded from another list as new", function()
		local other = {
			"[other]\nbackend = 'n'\nname = 'N'\n",
			"[[llm.models.other_list]]\nbackend = 'n'\nname = 'N'\n",
			"[llm.models.user_models.first]\nbackend = 'n'\nname = 'N'\n",
			block("z") .. "[[llm.models.user_models.sub]]\nbackend = 'n'\nname = 'N'\n",
		}
		local function document(index) return (LeafRows.decode_source(other[index])) end
		local found = { document(1).other, document(2).llm.models.other_list[1],
			document(3).llm.models.user_models.first, document(4).llm.models.user_models[1].sub[1] }
		for index, row in ipairs(found) do
			eq(edit(block("a"), { rows_of(block("a"))[1], row }, "reclist-foreign"),
				block("a") .. HEADER .. 'backend = "n"\nname = "N"\n', "row of foreign list " .. index)
		end
	end)

	it("follows an origin across changes that leave every record alone", function()
		local list = block("a") .. block("b")
		local rows = renamed(rows_of("x = 1\n" .. list), 2, "Z")
		eq(edit("x = 2\n[more]\n" .. list, rows, "reclist-drift"), "x = 2\n[more]\n" .. block("a") .. HEADER .. "backend = 'b'\nname = \"Z\"\n")
		for label, source in pairs({
			["another spelling"] = "llm.models.user_models = [" .. cell("a") .. "," .. cell("b") .. "]\n",
			["one more record"] = list .. block("c"), ["no first record"] = block("b"), ["no last record"] = block("a"),
			["a changed neighbour"] = block("a", "# note\n") .. block("b"),
			["a changed last record"] = block("a") .. block("b", "# note\n"),
		}) do
			refuses("saved model source origin is stale", label, Records.prepare, source, rows, "reclist-drift")
		end
		local commented = block("a", "# note\n") .. block("b")
		eq(edit(commented, rows_of(list), "reclist-drift"), commented, "unchanged rows are still found by content")
	end)
end

--- Registers what finding a row's record costs and what its old source may be.
--- @param helpers table Existing registered test helper.
local function register_origins(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local refuses = Builders.refuses(helpers)

	--- Prepares an operation and lists the sources it had to read again.
	local function captured_by(source, desired, path)
		local capture, read = Records.capture, {}
		Records.capture = function(content) read[#read + 1] = content; return capture(content) end
		local okay, detail = pcall(Records.prepare, source, desired, path)
		Records.capture = capture
		assert(okay, detail)
		return read
	end

	it("reads an older source again only for a row no acknowledged save explains", function()
		local source, path = block("a") .. block("b"), "reclist-reads"
		local rows = rows_of(source)
		eq(captured_by(source, rows, path), { source }, "rows of the current source")
		local encoded = save(source, renamed(pick(rows, 1, 2), 1, "one"), path)
		eq(captured_by(encoded, renamed(pick(rows, 1, 2), 1, "two"), path), { encoded }, "rows an acknowledged save explains")
		local later = source .. "[zone]\n"
		eq(captured_by(later, pick(rows, 2), path), { later, source }, "a row of a source changed outside")
	end)

	it("refuses a row of a source whose list has no sure place", function()
		-- The decoder reads two records, the scanner places one.
		local source = block("a", "# old\n")
		local row = LeafRows.decode_source(source).llm.models.user_models[1]
		row.name = "Z"
		Builders.misread(source, source .. block("b"), function()
			refuses("saved model source origin is stale", "an unaddressable origin", Records.prepare, block("a"), { row }, "reclist-unplaced")
		end)
	end)
end

--- Registers the identity, source and destination of a minted row.
--- @param helpers table Existing registered test helper.
local function register_authority(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local refuses = Builders.refuses(helpers)

	it("recognises its own row and leaves ordinary rows alone", function()
		local source = block("a")
		local row = Records.prepare(source, rows_of(source), "reclist-own")
		eq(Records.authentic(row), true)
		eq(Records.authentic(row, source, "reclist-own"), true)
		eq(Records.authentic({ section = "llm.models", key = "user_models", value = {} }), false)
		refuses("assertion failed!", "applying an ordinary row", Records.apply, { value = {} }, source, source)
	end)

	it("refuses every single change of a minted row", function()
		local source = block("a")
		local unowned = "saved model row capability is unowned or changed"
		for _, case in ipairs({
			{ "section", function(row) row.section = "llm" end, unowned },
			{ "key", function(row) row.key = "other" end, unowned },
			{ "delete", function(row) row.delete = false end, unowned },
			{ "equal copy of the rows", function(row) row.value = LeafRows.clone_value(row.value) end, unowned },
			{ "equal token", function(row) row.record_list = {} end, unowned },
			{ "removed token", function(row) row.record_list = nil end, unowned },
			{ "token metatable", function(row) setmetatable(row.record_list, {}) end, unowned },
			{ "row metatable", function(row) setmetatable(row, {}) end, "saved model operation needs a plain row" },
			{ "edited row", function(row) row.value[1].name = "later" end, "saved model desired rows changed after preparation" },
		}) do
			local row = Records.prepare(source, rows_of(source), "reclist-changed")
			case[2](row)
			refuses(case[3], case[1], Records.authentic, row)
		end
		refuses("saved model operation needs a plain row", "a string", Records.authentic, "row")
		refuses("saved model operation needs a plain row", "a number", Records.authentic, 3)
		refuses(unowned, "a forged token", Records.authentic, { record_list = {} })
	end)

	it("binds a row to its source and destination", function()
		local source = block("a")
		local row = Records.prepare(source, rows_of(source), "reclist-bound")
		refuses("saved model operation belongs to another source", "another source", Records.authentic, row, source .. "\n")
		refuses("saved model operation belongs to another destination", "another destination", Records.authentic, row, nil, "elsewhere")
		refuses("saved model operation belongs to another source", "applying to another source", Records.apply, row, source .. "\n", source)
	end)

	it("releases an abandoned row and an abandoned cleanup entry", function()
		-- A receipt table holding its keys would keep every preview alive for
		-- the whole session.
		local held = setmetatable({}, { __mode = "k" })
		local source = HEADER .. "backend = 'x'\nname = ''\n"
		local function abandon()
			held[Records.prepare(source, {}, "reclist-abandoned")] = true
			held[Records.cleanup_entries(source, { [REPORT .. "1"] = true })[1]] = true
		end
		abandon()
		collectgarbage()
		collectgarbage()
		eq(next(held), nil)
	end)
end

--- Registers the cases of this file against one runner's helpers.
--- @param helpers table Existing registered test helper.
function M.register(helpers)
	helpers.describe("saved model record list preparation", function()
		register_preparation(helpers)
		register_matching(helpers)
		register_origins(helpers)
	end)
	helpers.describe("saved model record list authority", function()
		register_authority(helpers)
	end)
end

return M
