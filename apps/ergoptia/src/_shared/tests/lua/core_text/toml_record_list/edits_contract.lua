--- _shared/tests/lua/core_text/toml_record_list/edits_contract.lua

--- ==============================================================================
--- MODULE: Saved Model Record List Edits Contract
--- DESCRIPTION:
--- Pins the exact bytes of a rename, a removal and an addition around records the
--- application cannot read, and every collision with another update.
--- ==============================================================================

local M = {}
local Builders = require("tests.lua.core_text.toml_record_list.builders")
local Records = require("core.text.engine.toml_codec.record_list")
local block, cell, fresh, rows_of, pick_list = Builders.block, Builders.cell, Builders.fresh, Builders.rows_of, Builders.pick_list
local renamed, edit, HEADER = Builders.renamed, Builders.edit, Builders.HEADER

local BOM = string.char(0xEF, 0xBB, 0xBF)

--- Registers edits of string tokens and of array-of-tables records.
--- @param helpers table Existing registered test helper.
local function register_tables(helpers)
	local it, eq = helpers.it, helpers.assert_eq

	it("replaces only the changed string tokens of an array-of-tables record", function()
		local source = BOM .. "[[llm.models.user_models]]\r\nname = 'A' # n\r\nbackend = 'a' # b\r\nextra = [1, 2]\r\n"
			.. "[[llm.models.user_models]]\r\nname = 7\r\n[[llm.models.user_models]]\r\nbackend = 'b'\r\nname = 'B'\r\n[z]\r\nk = 1\r\n"
		local rows = rows_of(source)
		rows[1].name, rows[1].backend, rows[2].backend = 'say "A"', "longer backend", "bb"
		eq(edit(source, rows, "reclist-aot-tokens"), BOM .. "[[llm.models.user_models]]\r\nname = \"say \\\"A\\\"\" # n\r\n"
			.. "backend = \"longer backend\" # b\r\nextra = [1, 2]\r\n[[llm.models.user_models]]\r\nname = 7\r\n"
			.. "[[llm.models.user_models]]\r\nbackend = \"bb\"\r\nname = 'B'\r\n[z]\r\nk = 1\r\n")
	end)

	it("replaces only the changed string tokens in every array spelling", function()
		for _, case in ipairs({ { "[llm.models]\r\nuser_models = ", " # keep\r\n" }, { "llm.models.user_models=", "" },
			{ "[llm]\nmodels = { user_models = ", ", other = 1 }\n" }, { "llm = { models = { a = 1, user_models = ", " } }\n" } }) do
			local source = case[1] .. "[" .. cell("a") .. ", false, { name = 'B', backend = 'b', extra = {} } ]" .. case[2]
			local rows = rows_of(source)
			rows[1].backend, rows[2].name, rows[2].backend = "aa", "BB", "bb"
			eq(edit(source, rows, "reclist-array-tokens"), case[1] .. "[{backend=\"aa\",name='A'}, false, "
				.. "{ name = \"BB\", backend = \"bb\", extra = {} } ]" .. case[2])
		end
	end)

	it("removes and appends array-of-tables records between opaque ones", function()
		local bad, foreign = HEADER .. "name = ''\n", "[zone]\nk = 1\n"
		local n = HEADER .. 'backend = "n"\nname = "N"\n'
		local m = HEADER .. 'backend = "m"\nname = "say \\"M\\""\n'
		local added = { fresh("n", "N"), fresh("m", 'say "M"') }
		for index, case in ipairs({
			{ block("a") .. bad .. foreign .. block("b") .. foreign:upper(), { 2 }, {}, bad .. foreign .. block("b") .. foreign:upper() },
			{ block("a") .. bad .. foreign .. block("b") .. "[tail]\n", { 1 }, added, block("a") .. bad .. foreign .. n .. m .. "[tail]\n" },
			{ "x = 1\n" .. bad .. block("a") .. bad, {}, added, "x = 1\n" .. bad .. bad .. n .. m },
			{ "x = 1\n" .. block("a"):sub(1, -2), { 1 }, added, "x = 1\n" .. block("a") .. n .. m },
			{ "x = 1\n" .. block("a"):sub(1, -2), {}, added, "x = 1\n" .. n .. m },
			{ "x = 1\n" .. block("a") .. foreign, {}, {}, "x = 1\n" .. foreign },
			{ "x = 1\n" .. block("a"):sub(1, -2), { 1 }, {}, "x = 1\n" .. block("a"):sub(1, -2) },
		}) do
			local desired = pick_list(rows_of(case[1]), case[2])
			for _, row in ipairs(case[3]) do desired[#desired + 1] = row end
			eq(edit(case[1], desired, "reclist-aot-members"), case[4], "array-of-tables case " .. index)
		end
	end)

	it("(toml-line-breaks) appends to a CRLF file with CRLF lines", function()
		local n = HEADER .. 'backend = "n"\nname = "N"\n'
		for _, source in ipairs({ block("a"), (block("a"):gsub("\n$", "")) }) do
			local crlf = source:gsub("\n", "\r\n")
			eq(edit(crlf, { rows_of(crlf)[1], fresh("n", "N") }, "reclist-crlf"), ((block("a") .. n):gsub("\n", "\r\n")))
		end
	end)

	it("appends after an opaque last record whose line is not ended", function()
		local bad = HEADER .. "backend = 'x'\nname = ''"
		local n = HEADER .. 'backend = "n"\nname = "N"\n'
		for index, case in ipairs({
			{ bad, {}, bad .. "\n" .. n }, { block("a") .. bad, { 1 }, block("a") .. bad .. "\n" .. n },
			{ block("a") .. bad, {}, bad .. "\n" .. n },
		}) do
			local desired = pick_list(rows_of(case[1]), case[2])
			desired[#desired + 1] = fresh("n", "N")
			eq(edit(case[1], desired, "reclist-opaque-end"), case[3], "unended opaque record " .. index)
		end
		eq(edit(bad, {}, "reclist-opaque-end"), bad, "nothing follows, so the record keeps its exact end")
		eq(edit(block("a") .. bad, {}, "reclist-opaque-end"), bad, "a removal before it adds no line end")
		local returned = bad .. "\r[zone]\n"
		eq(edit(returned, {}, "reclist-opaque-end"), returned, "a line ended by a lone carriage return is left alone")
	end)
end

--- Registers edits of plain arrays and collisions with another update.
--- @param helpers table Existing registered test helper.
local function register_arrays(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local refuses = Builders.refuses(helpers)

	it("removes and appends plain array elements between opaque ones", function()
		local before, after = "[llm]\nmodels.user_models = ", " # keep\n"
		local n, m = '{ backend = "n", name = "N" }', '{ backend = "m", name = "say \\"M\\"" }'
		local added = { fresh("n", "N"), fresh("m", 'say "M"') }
		for index, case in ipairs({
			{ "[]", {}, added, "[" .. n .. "," .. m .. "]" },
			{ "[ # none\n]", {}, { added[1] }, "[" .. n .. ", # none\n]" },
			{ "[" .. cell("a") .. ", 3, " .. cell("b") .. "]", { 1 }, added, "[" .. cell("a") .. ", 3," .. n .. "," .. m .. "]" },
			{ "[" .. cell("a") .. ", 3, " .. cell("b") .. "]", { 2 }, {}, "[ 3, " .. cell("b") .. "]" },
			{ "[\n" .. cell("a") .. ",\n" .. cell("b") .. ", # two\n]", { 1 }, {}, "[\n" .. cell("a") .. ", # two\n]" },
			{ "[\n" .. cell("a") .. ", # one\n]", { 1 }, { added[1] }, "[\n" .. cell("a") .. "," .. n .. ", # one\n]" },
			{ "[\n" .. cell("a") .. ", # one\n]", {}, {}, "[ # one\n]" },
			{ "[" .. cell("a") .. "]", {}, {}, "[]" },
		}) do
			local source = before .. case[1] .. after
			local desired = pick_list(rows_of(source), case[2])
			for _, row in ipairs(case[3]) do desired[#desired + 1] = row end
			eq(edit(source, desired, "reclist-array-members"), before .. case[4] .. after, "plain array case " .. index)
		end
	end)

	it("edits the candidate of another update that left the list alone", function()
		for _, list in ipairs({ block("a"), "llm.models.user_models = [ " .. cell("a") .. " , ]\n" }) do
			local source = "x = 1\n" .. list
			local operation = Records.prepare(source, renamed(rows_of(source), 1, "Z"), "reclist-candidate")
			eq(Records.apply(operation, source, "x = 1\ny = 'longer'\n" .. list .. "[z]\n"),
				"x = 1\ny = 'longer'\n" .. list:gsub("'A'", '"Z"') .. "[z]\n")
		end
	end)

	it("refuses the candidate of another update that touched the list", function()
		local array = "llm.models.user_models = [" .. cell("a") .. ", # one\n]\n"
		local gone, owner = "saved model list disappeared during another update", "another update collides with the saved model source owner"
		local record = "another update changed a saved model physical record"
		for _, case in ipairs({
			{ "a deleted list", block("a"), "x = 1\n", gone },
			{ "a deleted empty array", "llm.models.user_models = []\n", "x = 1\n", gone },
			{ "a value of another kind", block("a"), "llm.models.user_models = {}\n", owner },
			{ "another spelling", block("a"), array, owner },
			{ "one more record", block("a"), block("a") .. block("b"), owner },
			{ "one record less", block("a") .. block("b"), block("a"), owner },
			{ "a changed record", block("a") .. block("b"), block("a") .. block("b", "# note\n"), record },
			{ "changed bytes after the last element", array, (array:gsub("one", "two")), "another update changed saved model array trivia" },
		}) do
			local operation = Records.prepare(case[2], rows_of(case[2]), "reclist-collision")
			refuses(case[4], case[1], Records.apply, operation, case[2], case[3])
		end
	end)
end

--- Registers the last check before a changed text is handed out.
--- @param helpers table Existing registered test helper.
local function register_last_check(helpers)
	local it = helpers.it
	local refuses = Builders.refuses(helpers)

	it("refuses its own result when the decoder does not read the wanted fields in it", function()
		for _, row in ipairs({ fresh("a", "wanted"), fresh("wanted", "A") }) do
			local source, rows = block("a"), rows_of(block("a"))
			rows[1].backend, rows[1].name = row.backend, row.name
			local written = edit(source, rows, "reclist-last-check")
			Builders.misread(written, source, function()
				refuses("saved model candidate differs from its requested owned fields or source kinds", "an edit read back as the old text",
					edit, source, rows, "reclist-last-check")
			end)
		end
	end)

	it("refuses its own result when no list, or no array, is read in it", function()
		local source = block("a")
		local rows = rows_of(source)
		rows[1].name = "wanted"
		local written = edit(source, rows, "reclist-census")
		for _, read in ipairs({ "x = 1\n", "llm.models.user_models = 3\n" }) do
			Builders.misread(written, read, function()
				refuses("saved model candidate record census differs", "a result read as " .. read, edit, source, rows, "reclist-census")
			end)
		end
	end)

	it("refuses its own result when an addition changes how an earlier record reads", function()
		local wanted, added = fresh("n", "N"), HEADER .. 'backend = "n"\nname = "N"\n'
		local known = block("b")
		Builders.misread(known .. added, block("b", "x = '1'\n") .. added, function()
			refuses("saved model candidate differs from its requested owned fields or source kinds", "a new field of a kept record", edit, known,
				{ rows_of(known)[1], wanted }, "reclist-last-check")
		end)
		local opaque = HEADER .. "backend = 'a'\nname = ''\n"
		Builders.misread(opaque .. added, block("a") .. added, function()
			refuses("saved model candidate changed an opaque invalid record", "an invalid record that turns valid", edit, opaque, { wanted },
				"reclist-last-check")
		end)
	end)
end

--- Registers the cases of this file against one runner's helpers.
--- @param helpers table Existing registered test helper.
function M.register(helpers)
	helpers.describe("saved model record list edits", function()
		register_tables(helpers)
		register_arrays(helpers)
		register_last_check(helpers)
	end)
end

return M
