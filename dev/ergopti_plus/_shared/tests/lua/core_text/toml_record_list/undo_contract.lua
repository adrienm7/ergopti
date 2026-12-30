--- _shared/tests/lua/core_text/toml_record_list/undo_contract.lua

--- ==============================================================================
--- MODULE: Saved Model Record List Undo Contract
--- DESCRIPTION:
--- Pins where an acknowledged removal comes back, with its exact bytes, and which
--- orders, renames and outside edits withdraw that right.
--- ==============================================================================

local M = {}
local Builders = require("tests.lua.core_text.toml_record_list.builders")
local Records = require("core.text.engine.toml_codec.record_list")
local block, cell, fresh, rows_of, pick = Builders.block, Builders.cell, Builders.fresh, Builders.rows_of, Builders.pick
local renamed, edit, save, HEADER = Builders.renamed, Builders.edit, Builders.save, Builders.HEADER

local BOM = string.char(0xEF, 0xBB, 0xBF)

local moved = "acknowledged model inverse moved past its current source anchor"
local reordered = "saved model source records cannot be reordered"

--- Registers the acknowledgement and the order of returning records.
--- @param helpers table Existing registered test helper.
local function register_order(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local refuses = Builders.refuses(helpers)

	it("acknowledges only the exact candidate of an applied row", function()
		local message = "saved model acknowledgement differs from its exact candidate"
		local encoded, operation = edit(block("a"), {}, "reclist-acknowledge")
		refuses(message, "other bytes", Records.acknowledge, operation, encoded .. "\n")
		refuses(message, "an unknown row", Records.acknowledge, {}, encoded)
		local pending = Records.prepare(block("a"), {}, "reclist-acknowledge")
		refuses(message, "a row not applied yet", Records.acknowledge, pending, encoded)
	end)

	it("puts one removed record back at its place and nowhere else", function()
		local source = block("a") .. block("b", "extra = 1.50 # kept\n") .. block("c") .. block("d")
		local rows = rows_of(source)
		local cleared = save(source, pick(rows, 1, 3, 4), "reclist-single")
		eq(cleared, block("a") .. block("c") .. block("d"))
		local n = fresh("n", "N")
		for _, case in ipairs({
			{ "after its successor", pick(rows, 1, 3, 2, 4), moved }, { "at the end", pick(rows, 1, 3, 4, 2), moved },
			{ "before its predecessor", pick(rows, 2, 1, 3, 4), reordered },
			{ "after a new record", { pick(rows, 1)[1], n, pick(rows, 2)[1] }, moved },
			{ "twice", pick(rows, 1, 2, 2, 3, 4), "saved model inverse is duplicated" },
			{ "renamed", renamed(pick(rows, 1, 2, 3, 4), 2, "Z"), "acknowledged model inverse cannot change its removed record" },
		}) do
			refuses(case[3], "restoring " .. case[1], Records.prepare, cleared, case[2], "reclist-single")
		end
		eq(edit(cleared, rows, "reclist-single"), source, "the removed bytes come back")
		eq(edit(cleared, pick(rows, 2, 3), "reclist-single"), block("b", "extra = 1.50 # kept\n") .. block("c"),
			"neighbours may leave while it returns")
		local wanted = renamed(pick(rows, 1, 2, 3, 4), 3, "Z")
		wanted[5] = n
		eq(edit(cleared, wanted, "reclist-single"), block("a") .. block("b", "extra = 1.50 # kept\n")
			.. HEADER .. "backend = 'c'\nname = \"Z\"\n" .. block("d") .. HEADER .. 'backend = "n"\nname = "N"\n')
	end)

	it("puts several removed records back in their source order", function()
		local source = "x = 1\n" .. block("a") .. block("b") .. block("c") .. block("d") .. block("e") .. block("f") .. "[tail]\n"
		local rows = rows_of(source)
		local cleared = save(source, pick(rows, 1, 4), "reclist-several")
		eq(cleared, "x = 1\n" .. block("a") .. block("d") .. "[tail]\n")
		for _, case in ipairs({
			{ "two of one gap swapped", pick(rows, 1, 3, 2, 4), moved }, { "two of the last gap swapped", pick(rows, 1, 4, 6, 5), moved },
			{ "a later gap first", pick(rows, 1, 5, 2, 4), moved }, { "a kept record after a later gap", pick(rows, 1, 5, 4), reordered },
		}) do
			refuses(case[3], case[1], Records.prepare, cleared, case[2], "reclist-several")
		end
		eq(edit(cleared, rows, "reclist-several"), source)
		eq(edit(cleared, pick(rows, 1, 3, 4, 6), "reclist-several"), "x = 1\n" .. block("a") .. block("c") .. block("d") .. block("f") .. "[tail]\n")
		local wanted = pick(rows, 1, 4, 5, 6)
		wanted[5] = fresh("n", "N")
		eq(edit(cleared, wanted, "reclist-several"), "x = 1\n" .. block("a") .. block("d") .. block("e") .. block("f")
			.. HEADER .. 'backend = "n"\nname = "N"\n[tail]\n', "a new record follows the restored ones")
	end)
end

--- Registers the anchors around opaque, new and returning records.
--- @param helpers table Existing registered test helper.
local function register_anchors(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local refuses = Builders.refuses(helpers)

	it("puts removed plain array elements back around opaque ones", function()
		local source = "llm.models.user_models = [ " .. cell("a") .. ", 3, " .. cell("b") .. " , " .. cell("c") .. ", # end\n]\n"
		local rows = rows_of(source)
		local cleared = save(source, {}, "reclist-array-undo")
		eq(cleared, "llm.models.user_models = [ 3, # end\n]\n")
		eq(edit(cleared, rows, "reclist-array-undo"), source)
		eq(edit(cleared, pick(rows, 3), "reclist-array-undo"), "llm.models.user_models = [ 3, " .. cell("c") .. ", # end\n]\n")
		refuses(moved, "swapped elements", Records.prepare, cleared, pick(rows, 3, 2), "reclist-array-undo")
	end)

	it("puts a removed record back before the record that replaced it", function()
		local source = block("a") .. block("b") .. block("c")
		local rows, n, m = rows_of(source), fresh("n", "N"), fresh("m", "M")
		local appended = HEADER .. 'backend = "n"\nname = "N"\n' .. HEADER .. 'backend = "m"\nname = "M"\n'
		local replaced = save(source, { rows[1], n, m }, "reclist-replaced")
		eq(replaced, block("a") .. appended)
		eq(edit(replaced, { rows[1], rows[2], rows[3], n, m }, "reclist-replaced"), source .. appended)
		refuses(moved, "returning behind the replacement", Records.prepare, replaced, { rows[1], n, rows[2] }, "reclist-replaced")
	end)

	it("anchors a removal made while another record returned", function()
		local x, a, y, c = "{backend='x',name='X'}", cell("a"), "{backend='y',name='Y'}", cell("c")
		local inline = function(...) return "llm.models.user_models = [" .. table.concat({ ... }, ",") .. "]\n" end
		local aot = function(...)
			local out = {}
			for index, item in ipairs({ ... }) do out[index] = block(item:match("backend='(.)'")) end
			return table.concat(out)
		end
		for spelling, list in pairs({ inline = inline, aot = aot }) do
			local path = "reclist-anchor-" .. spelling
			local source = list(x, a, y)
			local rows = rows_of(source)
			local returned = save(save(source, pick(rows, 2, 3), path), pick(rows, 1, 2), path)
			eq(returned, list(x, a), spelling .. ": X returned while Y left")
			refuses(reordered, spelling .. ": Y before X", Records.prepare, returned, pick(rows, 3, 1, 2), path)
			refuses(reordered, spelling .. ": Y between X and A", Records.prepare, returned, pick(rows, 1, 3, 2), path)
			eq(edit(returned, rows, path), source, spelling .. ": Y returns to its place")

			-- The returning record can also stand right after the leaving one.
			source, path = list(a, y, x, c), path .. "-after"
			rows = rows_of(source)
			returned = save(save(source, pick(rows, 1, 2, 4), path), pick(rows, 1, 3, 4), path)
			eq(returned, list(a, x, c), spelling .. ": X returned while its predecessor left")
			refuses(moved, spelling .. ": Y after X", Records.prepare, returned, pick(rows, 1, 3, 2, 4), path)
			eq(edit(returned, rows, path), source, spelling .. ": Y returns before X")

			-- Or right before the leaving one, whose place its anchor names.
			source, path = list(a, x, y), path .. "-before"
			rows = rows_of(source)
			returned = save(save(source, pick(rows, 1, 3), path), pick(rows, 1, 2), path)
			eq(returned, list(a, x), spelling .. ": X returned while its successor left")
			eq(edit(returned, rows, path), source, spelling .. ": Y returns after X")
		end
	end)
end

--- Registers whole lists, unended lines and one row's full life.
--- @param helpers table Existing registered test helper.
local function register_lists(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local refuses = Builders.refuses(helpers)

	it("puts the whole list back where its first record stood", function()
		local source = BOM .. block("a") .. "[zone]\nk = 1\n" .. block("b") .. "[tail]\n"
		local rows = rows_of(source)
		local operation = Records.prepare(source, {}, "reclist-whole")
		-- The other rows of the same batch can move the list before publication.
		local cleared = Records.apply(operation, source, BOM .. "top = 1\n" .. source:sub(#BOM + 1))
		Records.acknowledge(operation, cleared)
		eq(cleared, BOM .. "top = 1\n[zone]\nk = 1\n[tail]\n")
		local wanted = pick(rows, 1, 2)
		wanted[3] = fresh("n", "N")
		local inverse = Records.prepare(cleared, wanted, "reclist-whole")
		eq(Records.apply(inverse, cleared, cleared), BOM .. "top = 1\n" .. block("a") .. block("b") .. HEADER
			.. 'backend = "n"\nname = "N"\n[zone]\nk = 1\n[tail]\n')
		refuses("empty model inverse collides with another source update", "an undo over another update", Records.apply,
			inverse, cleared, cleared .. "y = 1\n")
		refuses("another update collides with the saved model source owner", "an undo over a list another update wrote",
			Records.apply, inverse, cleared, cleared .. block("a"))
		eq(Records.prepare(cleared .. "y = 1\n", {}, "reclist-whole"), nil, "an external edit withdraws the undo")
		eq(Records.prepare(cleared, {}, "reclist-whole-elsewhere"), nil, "another destination has no undo")
		eq(save(cleared, {}, "reclist-whole"), cleared, "an empty save changes nothing")
		eq(Records.prepare(cleared, rows, "reclist-whole"), nil, "only the latest acknowledged removal can be undone")
	end)

	it("ends the line of a returning record before whatever follows it", function()
		local b = block("b"):sub(1, -2)
		local source, n = block("a") .. b, fresh("n", "N")
		local appended, zone = HEADER .. 'backend = "n"\nname = "N"\n', "[zone]\nk = 1\n"
		local rows, path = rows_of(source), "reclist-unended"
		local cleared = save(source, pick(rows, 1), path)
		eq(edit(cleared, { rows[1], rows[2], n }, path), block("a") .. block("b") .. appended, "before a new record")
		eq(edit(cleared, rows, path), source, "at the end of the file its exact bytes come back")
		local replaced = save(source, { rows[1], n }, path)
		eq(edit(replaced, { rows[1], rows[2], n }, path), block("a") .. block("b") .. appended, "before its replacement")
		source = block("a") .. zone .. b
		rows = rows_of(source)
		cleared = save(source, pick(rows, 1), path)
		eq(edit(cleared, rows, path), block("a") .. block("b") .. zone, "before a foreign header")
		source = block("a") .. zone .. b
		cleared = save(source, {}, path)
		eq(cleared, zone)
		eq(edit(cleared, rows, path), block("a") .. block("b") .. zone, "before a foreign header in an emptied list")
	end)

	it("follows a row through renames, shifts, removal and return", function()
		local source, path = block("a") .. block("b", "extra = 1\n") .. block("c"), "reclist-follow"
		local rows = rows_of(source)
		local b = function(name) return HEADER .. "backend = 'b'\nname = " .. name .. "\nextra = 1\n" end
		local encoded = save(source, renamed(pick(rows, 2, 3), 1, "one"), path)
		eq(encoded, b('"one"') .. block("c"), "the record moved to the first place")
		encoded = save(encoded, renamed(pick(rows, 2, 3), 1, "two"), path)
		eq(encoded, b('"two"') .. block("c"), "the first origin still names it")
		encoded = save(encoded, pick(rows, 3), path)
		eq(encoded, block("c"))
		encoded = save(encoded, renamed(pick(rows, 2, 3), 1, "two"), path)
		eq(encoded, b('"two"') .. block("c"), "its first origin restores the bytes it had when removed")
		encoded = save(encoded, renamed(pick(rows, 2, 3), 1, "three"), path)
		eq(encoded, b('"three"') .. block("c"), "a restored record can be edited again")
		refuses("saved model source origin is stale", "the first origin at another destination", Records.prepare, encoded,
			renamed(pick(rows, 2, 3), 1, "four"), path .. "-elsewhere")
	end)
end

--- Registers how long each origin of a row stays usable.
--- @param helpers table Existing registered test helper.
local function register_origins(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local refuses = Builders.refuses(helpers)

	it("keeps every earlier origin usable through saves that used other ones", function()
		local source, path = block("a") .. block("b") .. block("c"), "reclist-aliases"
		local named = function(letter, name) return HEADER .. "backend = '" .. letter .. "'\nname = \"" .. name .. "\"\n" end
		local first = rows_of(source)
		local once = save(source, renamed(pick(first, 1, 2, 3), 1, "one"), path)
		local second = rows_of(once)
		-- A row without origin is found by content and has no origin to retain.
		local twice = save(once, { renamed(pick(second, 1), 1, "two")[1], fresh("b", "B"), second[3] }, path)
		eq(twice, named("a", "two") .. block("b") .. block("c"))
		local wanted = renamed(renamed(pick(first, 1, 2, 3), 1, "two"), 3, "last")
		local thrice = save(twice, wanted, path)
		eq(thrice, named("a", "two") .. block("b") .. named("c", "last"), "the first origins outlive a save made without them")
		local cleared = save(thrice, pick(wanted, 2), path)
		eq(cleared, block("b"))
		local restored = save(cleared, wanted, path)
		eq(restored, thrice, "each first origin restores its own record")
		eq(save(restored, renamed(pick(wanted, 1, 2, 3), 1, "again"), path), named("a", "again") .. block("b") .. named("c", "last"),
			"each restored record stays under its own origin")
	end)

	it("does not mistake an overwritten record for a removed one", function()
		local source, path = block("a") .. block("b"), "reclist-overwritten"
		local first = rows_of(source)
		local once = save(source, renamed(pick(first, 1, 2), 1, "one"), path)
		local second = rows_of(once)
		local twice = save(once, renamed(pick(first, 1, 2), 1, "two"), path)
		refuses("saved model source origin is stale", "bringing the overwritten name back as a record", Records.prepare, twice,
			{ second[1] }, path)
	end)

	it("never confuses the origins of two files whose text differs by one digit", function()
		-- Record 1 of the file ending in "1" and record 11 of the shorter file
		-- would share one identity if text and position were simply joined.
		local shorter = "llm.models.user_models = [\n# first\n" .. cell("a") .. (",3"):rep(9) .. ",\n# last\n" .. cell("a") .. "]\n# "
		local path = "reclist-joined"
		local cleared = save(shorter .. "1", {}, path)
		refuses("saved model source origin is stale", "record 11 of the shorter file", Records.prepare, cleared,
			pick(rows_of(shorter), 2), path)
	end)

	it("knows a record again whichever image has more blank lines after it", function()
		local short = block("a") .. block("b")
		for _, pair in ipairs({ { short, short .. "\n\n" }, { short .. "\r\n\n", short } }) do
			local renamed_file = pair[2]:gsub("name = 'A'", 'name = "Z"')
			eq(edit(pair[2], renamed(rows_of(pair[1]), 1, "Z"), "reclist-blank-lines"), renamed_file)
		end
	end)

	it("forgets earlier origins once the file changed outside", function()
		local source, path = block("a") .. block("b"), "reclist-forget"
		local rows = rows_of(source)
		local drifted = save(source, renamed(pick(rows, 1, 2), 1, "two"), path) .. "# outside\n"
		refuses("saved model source origin is stale", "an edit through the first origin", Records.prepare, drifted,
			renamed(pick(rows, 1, 2), 1, "three"), path)
		local kept = rows_of(drifted)
		local encoded = save(drifted, pick(kept, 1), path)
		refuses("saved model source origin is stale", "an undo through the first origin", Records.prepare, encoded,
			{ kept[1], rows[2] }, path)
		eq(edit(encoded, kept, path), drifted, "the current origin restores the record")
	end)
end

--- Registers the cases of this file against one runner's helpers.
--- @param helpers table Existing registered test helper.
function M.register(helpers)
	helpers.describe("saved model record list undo", function()
		register_order(helpers)
		register_anchors(helpers)
		register_lists(helpers)
		register_origins(helpers)
	end)
end

return M
