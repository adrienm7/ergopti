--- _shared/tests/lua/core_text/toml_record_list_edits_contract.lua

--- ==============================================================================
--- MODULE: Saved Model Record List Edits Contract
--- DESCRIPTION:
--- Pins _shared/core/text/engine/toml_codec/record_list.lua on both Lua runners:
--- the exact bytes each capture, edit, removal, undo and cleanup produces for
--- every physical spelling of the list, and the exact refusal a caller receives.
--- The general admission rules live in user_model_records_contract.lua.
--- ==============================================================================

local M = {}
local LeafRows = require("core.text.engine.toml_codec.leaf_rows")
local Records = require("core.text.engine.toml_codec.record_list")

local BOM = string.char(0xEF, 0xBB, 0xBF)
local HEADER = "[[llm.models.user_models]]\n"
local REPORT = "llm.models.user_models."

--- Spells one array-of-tables record whose name is the capital of its backend.
--- @param letter string Lower-case backend.
--- @param extra string|nil Further complete lines.
--- @return string
local function block(letter, extra)
	return HEADER .. "backend = '" .. letter .. "'\nname = '" .. letter:upper() .. "'\n" .. (extra or "")
end

--- Spells one inline record the same way.
--- @param letter string Lower-case backend.
--- @return string
local function cell(letter)
	return "{backend='" .. letter .. "',name='" .. letter:upper() .. "'}"
end

--- Builds a row no source ever held.
--- @param backend string
--- @param name string
--- @return table
local function fresh(backend, name)
	return { backend = backend, name = name }
end

--- Reads the admitted rows the way a native owner does: detached, with origins.
--- @param source string
--- @return table
local function rows_of(source)
	local capture, rows = Records.capture(source), {}
	for index, element in ipairs(capture.elements) do
		if element.valid then rows[#rows + 1] = LeafRows.clone_value(capture.rows[index]) end
	end
	return rows
end

--- Selects rows by position, detached from the originals.
--- @param rows table
--- @param positions table
--- @return table
local function pick_list(rows, positions)
	local picked = {}
	for index, position in ipairs(positions) do picked[index] = LeafRows.clone_value(rows[position]) end
	return picked
end

--- Selects rows by position given as arguments.
--- @param rows table
--- @param ... number
--- @return table
local function pick(rows, ...)
	return pick_list(rows, { ... })
end

--- Renames one row in place and returns the list, to keep cases on one line.
--- @param rows table
--- @param position number
--- @param name string
--- @return table
local function renamed(rows, position, name)
	rows[position].name = name
	return rows
end

--- Prepares and applies one edit without acknowledging it.
--- @param source string
--- @param desired table
--- @param path string
--- @return string encoded
--- @return table operation
local function edit(source, desired, path)
	local operation = Records.prepare(source, desired, path)
	return Records.apply(operation, source, source), operation
end

--- Runs one complete acknowledged save.
--- @param source string
--- @param desired table
--- @param path string
--- @return string encoded
local function save(source, desired, path)
	local encoded, operation = edit(source, desired, path)
	Records.acknowledge(operation, encoded)
	return encoded
end

--- Drops metatables and evidence so a capture compares as positions and bytes.
--- @param source string
--- @return table
local function physical(source)
	local capture = Records.capture(source)
	local out = { kind = capture.kind, before = source:sub(1, capture.first - 1),
		list = source:sub(capture.first, capture.last), trailing = capture.trailing, elements = {} }
	for index, element in ipairs(capture.elements) do
		local fields = {}
		for name, span in pairs(element.fields) do fields[name] = source:sub(span.first, span.last) end
		out.elements[index] = { before = source:sub(1, element.first - 1), raw = element.raw,
			span = source:sub(element.first, element.last), valid = element.valid, fields = fields }
	end
	return out
end

--- Registers every case against one runner's helpers.
--- @param helpers table Existing registered test helper.
function M.register(helpers)
	local it, eq = helpers.it, helpers.assert_eq

	--- Requires one exact refusal; only the runtime's own position is dropped.
	--- @param message string Exact text the caller receives.
	--- @param label string What is refused.
	--- @param action function
	--- @param ... any Arguments of the action.
	local function refuses(message, label, action, ...)
		local okay, detail = pcall(action, ...)
		eq(okay, false, label .. " must be refused")
		eq((tostring(detail):gsub("^.-%.lua:%d+: ", "")), message, label)
	end

	--- Requires a capture whose elements are the given consecutive fragments.
	--- @param source string
	--- @param expected table Kind, list bytes, and each element's bytes and fields.
	local function captures(source, expected)
		local actual = physical(source)
		eq(actual.kind, expected.kind, "list spelling of " .. source)
		eq(actual.before, expected.before, "bytes before the list")
		eq(actual.list, expected.list, "bytes of the list")
		eq(actual.trailing, expected.trailing, "bytes after the last element")
		eq(#actual.elements, #expected.elements, "number of physical elements")
		for index, element in ipairs(expected.elements) do
			local found = actual.elements[index]
			eq(found.before, element.before, "bytes before element " .. index)
			eq(found.raw, element.raw, "bytes of element " .. index)
			eq(found.span, element.raw, "span of element " .. index)
			eq(found.valid, element.valid, "admission of element " .. index)
			eq(found.fields, element.fields, "string tokens of element " .. index)
		end
	end

	helpers.describe("saved model record list capture", function()
		it("answers nothing when the file holds no list", function()
			for _, source in ipairs({ "", "llm = 1\n", "[llm]\nmodels = 1\n", "[llm.models]\nother = []\n",
				"[[llm.models.other]]\nbackend = 'a'\nname = 'A'\n" }) do
				eq(Records.capture(source), nil, "no list in " .. source)
			end
		end)

		it("reports a value of another kind as obsolete with that value", function()
			for source, rows in pairs({ ["llm.models.user_models = {}\n"] = {}, ["llm.models.user_models = 3\n"] = 3,
				["llm.models.user_models = false\n"] = false, ["[llm.models.user_models]\nold = 'x'\n"] = { old = "x" } }) do
				eq(Records.capture(source), { obsolete = true, rows = rows }, "obsolete value of " .. source)
			end
		end)

		it("refuses a source it cannot read or address", function()
			refuses("saved model source is not valid TOML", "an unclosed array", Records.capture, "a = [\n")
			-- The inline-table reader works on one line, a multiline string beside
			-- the list pushes the parent over several.
			refuses("saved model inline parent has no canonical source span", "a parent spread over two lines", Records.capture,
				'llm = { note = """a\nb""", models = { user_models = [' .. cell("a") .. "] } }\n")
		end)

		it("passes over a line without a value that the decoder ignores", function()
			local tokens = { backend = "'a'", name = "'A'" }
			local before = "stray\n[zone]\nstray\n[llm.models]\nuser_models = "
			captures(before .. "[" .. cell("a") .. "]\nstray\n", { kind = "array", before = before, list = "[" .. cell("a") .. "]",
				trailing = "", elements = { { before = before .. "[", raw = cell("a"), valid = true, fields = tokens } } })
			captures("stray\n" .. block("a", "stray\n"), { kind = "aot", before = "stray\n", list = block("a", "stray\n"),
				elements = { { before = "stray\n", raw = block("a", "stray\n"), valid = true, fields = tokens } } })
		end)

		it("passes over a line without a value under the headers that lead to the list", function()
			for _, before in ipairs({ "[llm.models]\nstray\nuser_models = ", "[llm]\nstray\n[llm.models]\nuser_models = ",
				"[llm]\nstray\nmodels.user_models = " }) do
				local source = before .. "[" .. cell("a") .. "]\n"
				captures(source, { kind = "array", before = before, list = "[" .. cell("a") .. "]", trailing = "", elements = {
					{ before = before .. "[", raw = cell("a"), valid = true, fields = { backend = "'a'", name = "'A'" } } } })
				eq(edit(source, renamed(rows_of(source), 1, "Z"), "reclist-stray"), (source:gsub("'A'", '"Z"')),
					"the list stays editable and the line stays")
			end
		end)

		it("refuses a list the decoder and the line scanner place differently", function()
			-- A lone carriage return ends a line for the scanner only, so the bytes
			-- it finds are not the bytes that were decoded: writing there would
			-- damage the file.
			local header, address = "[llm.models]\n", "saved model list cannot be physically addressed"
			local list, span = "\r\"user_models\" = [" .. cell("a") .. "]\n", "saved model owned string span is missing"
			for source, message in pairs({
				["[[llm.models.user_models]]\r" .. HEADER] = "saved model array record census differs from the canonical decoder",
				[header .. "[\ruser_models = []\n"] = address, [header .. "user_models = [1, 2]" .. list] = address,
				[header .. "user_models = [{ backend = 'a' }]" .. list] = span, [header .. "user_models = [{ name = 'A' }]" .. list] = span,
				[header .. "\"user_models\" =\ruser_models = [1]\n"] = "saved model array has no canonical source spans",
				["llm = {}\r\r\n" .. header .. "user_models = [1]\n"] = "saved model inline parent cannot address the list",
			}) do
				refuses(message, source, Records.capture, source)
			end
		end)

		it("returns the source, the decoded rows and their kind evidence", function()
			local source = "[llm.models]\nuser_models = [" .. cell("a") .. ", 3]\n"
			local capture = Records.capture(source)
			eq(capture.source, source)
			eq(capture.rows, { { backend = "a", name = "A" }, 3 })
			eq(capture.shapes.arrays[capture.rows], true, "evidence names the returned rows")
		end)

		it("bounds array-of-tables records after a BOM with CRLF line ends", function()
			local first = "[[llm.models.user_models]]\r\nbackend = 'a' # note\r\nname = \"A\"\r\nx.name = 'dotted'\r\n"
				.. "[llm.models.user_models.sub]\r\nbackend = 'child'\r\n\r\n"
			local second = "[[ 'llm'.models.\"user_models\" ]]\r\n\"name\" = ''\r\nbackend = 4\r\n"
			local third = "[[llm.models.user_models]]\r\nname = \"\"\"\r\nC\"\"\"\r\nbackend = 'c'"
			captures(BOM .. first .. second .. "[llm.models.user_models2]\r\nname = 'foreign'\r\n" .. third, {
				kind = "aot", before = BOM,
				list = first .. second .. "[llm.models.user_models2]\r\nname = 'foreign'\r\n" .. third,
				elements = {
					{ before = BOM, raw = first, valid = true, fields = { backend = "'a'", name = '"A"' } },
					{ before = BOM .. first, raw = second, valid = false, fields = { name = "''" } },
					{ before = BOM .. first .. second .. "[llm.models.user_models2]\r\nname = 'foreign'\r\n", raw = third,
						valid = true, fields = { name = '"""\r\nC"""', backend = "'c'" } },
				},
			})
		end)

		it("ends the last record at the first header that is not its child", function()
			for _, foreign in ipairs({ "[llm]\nx = 1\n", "[[llm.models.zone]]\nx = 1\n", "[zone]\nx = 1\n[later]\ny = 2\n" }) do
				local source = "a = 1\n" .. block("a") .. foreign
				captures(source, { kind = "aot", before = "a = 1\n", list = block("a"), elements = {
					{ before = "a = 1\n", raw = block("a"), valid = true, fields = { backend = "'a'", name = "'A'" } } } })
			end
		end)

		it("does not count a BOM before a first line that is not the record", function()
			local source = BOM .. "# note\n" .. block("a")
			captures(source, { kind = "aot", before = BOM .. "# note\n", list = block("a"), elements = {
				{ before = BOM .. "# note\n", raw = block("a"), valid = true, fields = { backend = "'a'", name = "'A'" } } } })
		end)

		it("addresses a plain array through headers, dotted keys and inline parents", function()
			local tokens = { backend = "'a'", name = "'A'" }
			for _, case in ipairs({
				{ "z = [9]\n[llm.models]\nother = [1]\nuser_models = ", " # keep\n" },
				{ BOM .. "[llm]\r\nmodels.other = [1]\r\n'models' . \"user_models\"=", "\r\n[llm.other]\r\nuser_models = [7]\r\n" },
				{ "llm.models.user_models =\t", "" },
				{ "[llm]\nmodels = { other = [1], user_models = ", ", after = [2] } # keep\r\n" },
				{ "llm = { user_models = [1], models.other = [1], models.user_models = ", " }\n" },
				{ "  llm = { a = 1, models = { user_models2 = [1], user_models = ", " }, b = [3] }" },
			}) do
				local before, after = case[1], case[2]
				captures(before .. "[" .. cell("a") .. " , 3 ]" .. after, { kind = "array", before = before,
					list = "[" .. cell("a") .. " , 3 ]", trailing = "", elements = {
						{ before = before .. "[", raw = cell("a") .. " ", valid = true, fields = tokens },
						{ before = before .. "[" .. cell("a") .. " ,", raw = " 3 ", valid = false, fields = {} },
					} })
			end
		end)

		it("keeps the comments of a multi-line array with the element they precede", function()
			local before, first = "[llm.models]\r\nuser_models = ", "\r\n\t# one ]\r\n\t{ name = '''A''', backend = \"a\" }"
			local second, trailing = " # after one\r\n\t{ backend = 'b', name = 5 }", " # after two\r\n"
			captures(before .. "[" .. first .. "," .. second .. "," .. trailing .. "]\r\n", { kind = "array", before = before,
				list = "[" .. first .. "," .. second .. "," .. trailing .. "]", trailing = trailing, elements = {
					{ before = before .. "[", raw = first, valid = true, fields = { name = "'''A'''", backend = '"a"' } },
					{ before = before .. "[" .. first .. ",", raw = second, valid = false, fields = { backend = "'b'" } },
				} })
		end)

		it("captures an empty array with its inner bytes", function()
			captures("[llm.models]\nuser_models = [ # none\n]\n", { kind = "array", before = "[llm.models]\nuser_models = ",
				list = "[ # none\n]", trailing = " # none\n", elements = {} })
		end)
	end)

	helpers.describe("saved model record list preparation", function()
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
	end)

	helpers.describe("saved model record list authority", function()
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
	end)

	helpers.describe("saved model record list edits", function()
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
	end)

	helpers.describe("saved model record list undo", function()
		local moved = "acknowledged model inverse moved past its current source anchor"
		local reordered = "saved model source records cannot be reordered"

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
			end
		end)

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
	end)

	helpers.describe("saved model record cleanup", function()
		local bad, typed = HEADER .. "backend = 'x' # note\nname = ''\n", HEADER .. "name = 1.50\nday = 2026-10-05\nlist = []\n"
		local source = "x = 1\n" .. bad .. block("a") .. typed .. "[tail]\n"
		local both = { [REPORT .. "1"] = true, [REPORT .. "3"] = true }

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
			local other = { { kind = "leaf", path = { "llm", "models", "other" } }, { kind = "leaf" }, { kind = "leaf", path = "llm" } }
			eq(Records.cleanup_selection(source, other), false, "nothing selected belongs to the list")
			for _, entry in ipairs(other) do entries[#entries + 1] = entry end
			eq(Records.cleanup_selection(source, entries, "file"), true)
		end)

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
	end)
end

return M
