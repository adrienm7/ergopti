--- _shared/tests/lua/core_text/toml_batch_refusals_contract.lua

--- ==============================================================================
--- MODULE: TOML Batch Refusals Contract
--- DESCRIPTION:
--- The batches the shared TOML writer must turn down before a byte moves, with
--- the exact reason its caller receives. A refusal without its reason leaves a
--- user with "not saved"; one given too late, or not at all, loses a setting.
---
--- FEATURES & RATIONALE:
--- 1. Cases are rows of (label, source, updates, reason). A refused batch yields
---    false and the reason, never candidate bytes nor a source precondition.
--- 2. A refusal a case twin causes also names the setting to the user, so the
---    named setting is part of the case.
--- 3. The admissions of a registered configuration are played by a journal, which
---    refuses one step at a time.
--- ==============================================================================

local M = {}

local WRITER = "core.text.engine.toml_codec.writer"
local LEAF_ROWS = "core.text.engine.toml_codec.leaf_rows"
local CODEC = "core.text.engine.toml_codec.codec"
local MIGRATE = "settings.engine.migration.migrate"
local Fixture = require("tests.lua.core_text.toml_writer_publication_contract")
local Shapes = require("tests.lua.core_text.toml_batch_shapes_contract")
local pack, set, del, literal, prepare = Fixture.pack, Shapes.set, Shapes.del, Shapes.literal, Shapes.prepare
local PATH = Fixture.TARGET

local AMBIGUOUS_DOCUMENT = "the batch cannot address the destination without ambiguous TOML keys"
local INVALID_SOURCE = "the existing destination is not valid TOML"
local ARRAY_ELEMENT = "the batch cannot address an array-of-table element"
local INLINE_OVERLAP = "the batch replaces an inline parent and its child"
local NO_INLINE_PARENT = "the inline scalar has no exact existing parent"
local BAD_VALUE = "value must contain only TOML scalars, dense arrays, or dictionaries"

--- The refusal of a key held where no line of its own can be edited.
local function held_elsewhere(path, section)
	return "the batch cannot address " .. path .. ": an inline table or a root-level entry holds it; write it under a ["
		.. section .. "] header"
end

--- The refusal of a batch that replaces a value and writes inside it.
local function replaced_and_inside(outer, inner)
	return "the batch replaces " .. outer .. " and also writes " .. inner .. " inside it"
end

local function refused(reason) return { count = 4, false, reason } end

--- Runs body with one module function replaced, then restores it.
local function with_function(owner, name, replacement, body)
	local original = owner[name]
	owner[name] = replacement(original)
	local called, detail = pcall(body)
	owner[name] = original
	if not called then error(detail, 0) end
end





-- ================================
-- ================================
-- ======= 1/ Invalid Calls =======
-- ================================
-- ================================

local function register_calls(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)

	it("batch refusals turn down an invalid call before reading the file", function()
		local shared = { 1 }
		local cyclic = {}
		cyclic.self = cyclic
		local reads = 0
		local function call(path, updates)
			local reported = {}
			local result = pack(Writer.prepare_batch(path, updates, {
				read_with_status = function() reads = reads + 1; return "", "ok" end,
			}, nil, function(...) reported[#reported + 1] = pack(...) end))
			return result, reported
		end
		for _, case in ipairs({ { "", {}, "Invalid path." }, { 7, {}, "Invalid path." }, { "/p", "rows", "updates must be a table." }, { "/p", nil, "updates must be a table." } }) do
			local result, reported = call(case[1], case[2])
			eq(result, refused(case[3])); eq(reported, { { count = 1, "validation" } }, "the caller learns the category once")
		end
		local ROW = "row must be a table"
		local SECTION, KEY = "section must be a non-empty string", "key must be a non-empty string"
		local LITERAL, DELETE = "literal_key capability must be Boolean", "delete must be true when present"
		for index, case in ipairs({
			{ "row", ROW }, { { key = "x", value = 1 }, SECTION }, { set("", "x", 1), SECTION },
			{ { section = "a", value = 1 }, KEY }, { set("a", "", 1), KEY }, { set("a", 1, 1), KEY },
			{ { section = "a", key = "x", value = 1, literal_key = 1 }, LITERAL }, { { section = "a", key = "x", value = 1, literal_key = "true" }, LITERAL },
			{ { section = "a", key = "x", value = 1, delete = false }, DELETE }, { { section = "a", key = "x", delete = 1 }, DELETE },
			{ { section = "a", key = "x", value = 1, delete = true }, "delete and value are mutually exclusive" },
			{ { section = "a", key = "x", value = false, delete = true }, "delete and value are mutually exclusive" },
			{ { section = "a", key = "x" }, BAD_VALUE }, { set("a", "x", print), BAD_VALUE }, { set("a", "x", cyclic), BAD_VALUE },
			{ set("a", "x", { [0] = 1 }), BAD_VALUE }, { set("a", "x", { [-1] = 1 }), BAD_VALUE }, { set("a", "x", { 1, [2.5] = 1 }), BAD_VALUE },
			{ set("a", "x", { 1, nil, 3 }), BAD_VALUE }, { set("a", "x", { [2] = 1 }), BAD_VALUE }, { set("a", "x", { 1, k = 2 }), BAD_VALUE },
			{ set("a", "x", { [true] = 1 }), BAD_VALUE }, { set("a", "x", { k = { print } }), BAD_VALUE },
			{ set("a..b", "x", 1), "section is not a valid table path" }, { set("a.", "x", 1), "section is not a valid table path" },
		}) do
			local result, reported = call("/p", { case[1] })
			eq(result, refused("Invalid update row at index 1: " .. case[2]), "row " .. index)
			eq(reported, { { count = 1, "preparation" } }, "row " .. index)
		end
		eq(call("/p", { set("a", "x", 1), set("a", "y", 1), "row" }), refused("Invalid update row at index 3: " .. ROW), "the row is numbered")
		for _, twin in ipairs({ set("a", "x", 2), set("A", "X", 2), set('"a"', "x", 2), del("a", "x") }) do
			eq(call("/p", { set("a", "x", 1), twin }), refused("Invalid update row at index 2: logical key is duplicated"))
		end
		eq(reads, 0, "an invalid batch never reads the file")
		eq(prepare(Writer, "", { set("a", "x", { shared, shared, { k = shared } }) })[3], "\n[a]\nx = [[1], [1], { k = [1] }]\n",
			"a value used twice is no cycle")
	end)

	it("batch refusals turn down a capability its row does not own", function()
		for _, case in ipairs({
			{ { section = "a", key = "x", value = "v", intent = "other" }, "keyboard assignment intent requires an exact nondelete ordinary action row" },
			{ { section = "a", key = "x", value = true, personal_choice = true }, "personal choice intent needs an exact nondelete canonical Boolean true leaf" },
			{ { section = "a", key = "x", value = 1, record_list = {} }, "saved model row capability is unowned or changed" },
		}) do
			local result = prepare(Writer, "", { case[1] })
			eq({ result[1], result[3], result[4] }, { false }, "no candidate")
			helpers.assert_contains(result[2], "Invalid update row at index 1: "); helpers.assert_contains(result[2], case[2])
		end
		local result = prepare(Writer, "", { { section = "a", key = "x", value = 1, source_shape = {} } })
		eq({ result[1], result[3], result[4] }, { false }); helpers.assert_contains(result[2], "unowned TOML source-shape capability")
	end)

	it("batch refusals keep a file fenced for the session unread", function()
		Fixture.with_writer({}, function(writer)
			writer.refuse_writes(PATH, "a newer version wrote it")
			local reads = 0
			eq(pack(writer.prepare_batch(PATH:gsub("/", "//"), { set("a", "x", 1) }, { read_with_status = function() reads = reads + 1; return "", "ok" end })),
				refused("configuration writes remain refused for this session"))
			eq(reads, 0)
		end)
	end)

	it("batch refusals log an invalid call when no caller owns the diagnostic", function()
		Fixture.with_writer({}, function(writer, env)
			for _, case in ipairs({
				{ "", {}, "batch_write: invalid path." }, { PATH, 1, "batch_write: updates must be a table." },
				{ PATH, { 1 }, "batch_write: Invalid update row at index 1: row must be a table." },
			}) do
				writer.prepare_batch(case[1], case[2])
				eq(env.take_levels(), "error"); eq(env.last_text, case[3])
			end
			writer.prepare_batch(PATH, {}, { read_with_status = function() return nil, "error", "locked" end })
			eq(env.take_levels(), "error"); eq(env.last_text, "batch_write: refusing unreadable destination '" .. PATH .. "' — locked.")
		end)
	end)
end





-- ==================================
-- ==================================
-- ======= 2/ Refused Sources =======
-- ==================================
-- ==================================

local function register_sources(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)

	it("batch refusals keep a file that cannot be read or has changed", function()
		local reported = {}
		eq(pack(Writer.prepare_batch("/p", { set("a", "x", 1) }, { read_with_status = function() return nil, "error", "locked" end }, nil,
			function(...) reported[#reported + 1] = pack(...) end)), refused("locked"))
		eq(reported, { { count = 1, "read" } })
		local CHANGED = "source changed before preparing the batch"
		for index, case in ipairs({
			{ "[a]\n", { status = "ok", content = "[b]\n" } }, { "[a]\n", { status = "absent" } }, { nil, { status = "ok", content = "" } },
			{ "[a]\n", "ok" }, { "[a]\n", true }, { "[a]\n", { content = "[a]\n" } },
		}) do
			eq(prepare(Writer, case[1], { set("a", "x", 1) }, { expected = case[2] }), refused(CHANGED), "stale " .. index)
		end
		eq(prepare(Writer, "[a]\n", { set("a", "x", 1) }, { expected = { status = "ok", content = "[a]\n" } })[3], "[a]\nx = 1\n")
		eq(prepare(Writer, nil, { set("a", "x", 1) }, { expected = { status = "absent" } })[3], "\n[a]\nx = 1\n")
		eq(prepare(Writer, nil, { set("a", "x", 1) }, { expected = { status = "absent", content = "[a]\n" } })[1], true, "an absent file has no bytes to compare")
	end)

	it("batch refusals name why a document cannot take the batch", function()
		local X = { set("a", "x", 2) }
		for _, case in ipairs({
			{ "a value that never closes", "[a]\nx = [1\n", X, INVALID_SOURCE },
			{ "a missing value", "[a]\nx =\n", X, INVALID_SOURCE },
			{ "a repeated key", '[a]\nx = 1\n"x" = 2\n', X, INVALID_SOURCE },
			{ "an element of an array of tables", "[[a]]\nx = 1\n", X, ARRAY_ELEMENT },
			{ "an element of another case", "[[A]]\nx = 1\n", X, ARRAY_ELEMENT },
			{ "a table below an element", "[[a]]\n[a.b]\nx = 1\n", { set("a.b", "x", 2) }, ARRAY_ELEMENT },
			{ "a new table below an element", "[[a.b]]\nx = 1\n", { set("c", "x", 1), set("a.b.c", "x", 2) }, ARRAY_ELEMENT },
			{ "a scalar where a table is needed", "a = 1\n", X, AMBIGUOUS_DOCUMENT },
			{ "a list where a table is needed", "a = [{ x = 1 }]\n", X, AMBIGUOUS_DOCUMENT },
			{ "a table inside an inline scalar", "a = { x = 1 }\n", { set("a.x", "y", 3) }, AMBIGUOUS_DOCUMENT },
			{ "a table inside an inline list", "a = { x = [1] }\n", { set("a.x", "y", 3) }, AMBIGUOUS_DOCUMENT },
			{ "a missing table on the way", "a = { x = 1 }\n", { set("a.b", "y", 3) }, AMBIGUOUS_DOCUMENT },
			{ "a dotted key inside an inline table", "a = { x = 1 }\n", { set("a", "y.z", "s") }, AMBIGUOUS_DOCUMENT },
			{ "an empty part in a dotted key", "[a]\n", { set("a", "x..y", 2) }, AMBIGUOUS_DOCUMENT },
			{ "a new table inside an inline table", "a = { x = 1 }\n", { set("a", "y", { 1 }) }, AMBIGUOUS_DOCUMENT },
			{ "a new infinity inside an inline table", "a = { x = 1 }\n", { set("a", "y", math.huge) }, AMBIGUOUS_DOCUMENT },
			{ "no number inside an inline table", "a = { x = 1 }\n", { set("a", "y", 0 / 0) }, AMBIGUOUS_DOCUMENT },
			{ "a member whose twin exists", "a = { X = 1 }\n", X, AMBIGUOUS_DOCUMENT },
			{ "a member below a dotted one", "[a]\nc = { n.o = 1 }\n", { set("a.c.n", "x", 2) }, NO_INLINE_PARENT },
			{ "another kind of member", "a = { x = 1 }\n", { set("a", "x", "s") }, held_elsewhere("a.x", "a") },
			{ "a member becoming a list", "a = { x = 1 }\n", { set("a", "x", { 1 }) }, held_elsewhere("a.x", "a") },
			{ "a member becoming infinite", "a = { x = 1 }\n", { set("a", "x", math.huge) }, held_elsewhere("a.x", "a") },
			{ "a member becoming no number", "a = { x = 1 }\n", { set("a", "x", 0 / 0) }, held_elsewhere("a.x", "a") },
			{ "an infinite member", "a = { x = inf }\n", { del("a", "x") }, held_elsewhere("a.x", "a") },
			{ "a member that is no number", "a = { x = nan }\n", { del("a", "x") }, held_elsewhere("a.x", "a") },
			{ "a list member", "a = { x = [1] }\n", { del("a", "x") }, held_elsewhere("a.x", "a") },
			{ "a table member", "a = { x = { y = 1 } }\n", { del("a", "x") }, held_elsewhere("a.x", "a") },
			{ "a list on a root dotted line", "a.x = [1]\n", X, held_elsewhere("a.x", "a") },
			{ "a root dotted line becoming a list", "a.x = 1\n", { set("a", "x", { 1 }) }, held_elsewhere("a.x", "a") },
			{ "a root dotted line becoming infinite", "a.x = 1\n", { set("a", "x", -math.huge) }, held_elsewhere("a.x", "a") },
			{ "a root dotted line becoming no number", "a.x = 1\n", { set("a", "x", 0 / 0) }, held_elsewhere("a.x", "a") },
			{ "an infinite root dotted line", "a.x = inf\n", { del("a", "x") }, held_elsewhere("a.x", "a") },
			{ "a root dotted line that is no number", "a.x = nan\n", { del("a", "x") }, held_elsewhere("a.x", "a") },
			{ "another kind on a section dotted line", "[p]\na.x = 1\n", { set("p.a", "x", "s") }, held_elsewhere("p.a.x", "p.a") },
			{ "a table its dotted lines spell", "[a]\nb.c = 1\n", { set("a", "b", "s") }, held_elsewhere("a.b", "a") },
			{ "a quoted dot without the literal request", '[a]\n"b.c" = 1\n', { set("a", "b.c", 2) }, held_elsewhere('a."b.c"', "a") },
			{ "a quoted leading dot without the literal request", '[a]\n".b" = 1\n', { set("a", ".b", 2) }, held_elsewhere('a.".b"', "a") },
			{ "an inline table on a root dotted line", "a.b = { x = 1 }\n", { set("a.b", "x", 2) }, held_elsewhere("a.b.x", "a.b") },
			{ "an inline table on a section dotted line", "[p]\nq.a = { x = 1 }\n", { set("p.q.a", "x", 2) }, held_elsewhere("p.q.a.x", "p.q.a") },
			{ "an inline table on a quoted line", '[p]\n"a" = { x = 1 }\n', { set("p.a", "x", 2) }, held_elsewhere("p.a.x", "p.a") },
			{ "digits a double cannot prove", "a.b = { x = 0x20000000000000 }\n", { set("a.b", "x", 2 ^ 53) }, held_elsewhere("a.b.x", "a.b") },
			{ "a leading dot at the root", 'a.".x" = 1\n', { literal("a", ".x", 2) }, held_elsewhere('a.".x"', "a") },
			{ "a literal dot at the root", 'a."b.c" = 1\n', { literal("a", "b.c", 2) }, held_elsewhere('a."b.c"', "a") },
		}) do
			eq(prepare(Writer, case[2], case[3]), refused(case[4]), case[1])
		end
	end)

	it("batch refusals name the two rows that fight for one value", function()
		for _, case in ipairs({
			{ "an inline parent and its member", "[a]\nc={n={x=1}}\n", { set("a.c.n", "x", 2), set("a.c", "n", { x = 3 }) }, INLINE_OVERLAP },
			{ "the member second", "[a]\nc={n={x=1}}\n", { set("a.c", "n", { x = 3 }), set("a.c.n", "x", 2) }, INLINE_OVERLAP },
			{ "in another case", "[a]\nc={x=1}\n", { set("a.c", "x", 2), set("a.c.X", "y", 3) }, INLINE_OVERLAP },
			{ "the parent in another case", "a={n={x=1}}\n", { set("a.n", "x", 2), set("a", "N", { 1 }) }, INLINE_OVERLAP },
			{ "a new member and its own member", "[a]\nc={}\n", { set("a.c", "x", 2), set("a.c.x", "y", 3) }, INLINE_OVERLAP },
			{ "a root dotted value", "a.x=1\n", { set("a", "x", 2), set("a.x", "y", 3) }, replaced_and_inside("a.x", "a.x.y") },
			{ "a root dotted value in another case", "a.x=1\n", { set("a.X.z", "y", 3), del("a", "x") }, replaced_and_inside("a.x", "a.X.z.y") },
			{ "a section dotted value", "[p]\na.x=1\n", { set("p.a", "x", 2), set("p.a.x", "y", 3) }, replaced_and_inside("p.a.x", "p.a.x.y") },
			{ "a value under its header", "[a.b]\nx=1\n", { set("a", "b", 1), set("a.b", "x", 2) }, replaced_and_inside("a.b", "a.b.x") },
			{ "a value under its header in another case", "[a.b]\nx=1\n", { set("a.B.c", "x", 2), del("a", "b") }, replaced_and_inside("a.b", "a.B.c.x") },
		}) do
			eq(prepare(Writer, case[2], case[3]), refused(case[4]), case[1])
		end
	end)

	it("batch refusals name the setting a case twin makes ambiguous", function()
		local TABLE, KEY = "ambiguous batch table identity", "ambiguous batch key identity"
		local INLINE, SECTION = "ambiguous inline scalar case identity", "ambiguous section scalar case identity"
		local notices = {}
		Fixture.with_writer({ text = { ["dialog.config_save.case_twin"] = "{1}" } }, function(writer)
			writer.set_case_twin_reporter(function(message) notices[#notices + 1] = message end)
			local function refusal(source, rows)
				notices = {}
				return pack(writer.prepare_batch(PATH, rows, { read_with_status = function() return source, "ok" end }, nil, nil, function() end))
			end
			local X = { set("a", "x", 3) }
			for _, case in ipairs({
				{ "[A]\nx=1\n[a]\ny=1\n", X, TABLE, "a" }, { "[a]\n[A]\n", X, TABLE, "A" },
				{ "[a]\nx=1\nX=2\n", X, KEY, "a.X" }, { '[a]\nX=1\n"x"=2\n', X, KEY, "a.x" },
				{ "a={x=1,X=2}\n", X, INLINE, "a.x" }, { "a={x=1}\nA={x=2}\n", X, INLINE, "a.x" }, { "a={x=1,X=2}\n", { del("a", "x") }, INLINE, "a.x" },
				{ "[p]\na.x=1\na.X=2\n", { set("p.a", "x", 3) }, SECTION, "p.a.x" }, { "[p]\na.x=1\nA.x=2\n", { set("p.a", "x", 3) }, SECTION, "p.a.x" },
			}) do
				eq(refusal(case[1], case[2]), refused(case[3]), case[1]); eq(notices, { case[4] }, case[1])
			end
			-- The spelling alone differs here: no twin exists, so none is named.
			for _, case in ipairs({
				{ "[p]\nA={x=1}\n", { set("p.a", "x", 3) }, "the section inline scalar has no exact case identity" },
				{ "[P]\na={x=1}\n", { set("p.a", "x", 3) }, "the section inline scalar has no exact case identity" },
				{ "[p]\nA.x=1\n", { set("p.a", "x", 3) }, "the section scalar has no exact case identity" },
				{ "[p]\na.X=1\n", { set("p.a", "x", 3) }, "the section scalar has no exact case identity" },
			}) do
				eq(refusal(case[1], case[2]), refused(case[3]), case[1]); eq(notices, {}, case[1])
			end
			eq(refusal("[a]\nx=1\n[b]\ny=1\nY=2\n", X)[1], true, "a twin elsewhere is no obstacle"); eq(notices, {})
		end)
	end)

	it("batch refusals protect the saved model list from its neighbours", function()
		local Records = require("core.text.engine.toml_codec.record_list")
		local source = '[llm.models]\nuser_models = [{ backend = "b", name = "n" }]\n'
		local COLLISION = "another batch row collides with saved model record ownership"
		for _, row in ipairs({ set("llm", "models", { x = 1 }), set("LLM", "Models", 1), set("llm.models.user_models", "x", 1), set("llm.models.USER_MODELS.x", "y", 1) }) do
			local model = assert(Records.prepare(source, {}, "/controlled/batch.toml"))
			eq(prepare(Writer, source, { model, row }), refused(COLLISION), row.section .. " " .. row.key)
			model = assert(Records.prepare(source, {}, "/controlled/batch.toml"))
			eq(prepare(Writer, source, { row, model }), refused(COLLISION), "in either order")
		end
		for _, case in ipairs({
			{ source, "/elsewhere.toml", "saved model operation belongs to another destination" },
			{ source .. "\n", "/controlled/batch.toml", "saved model operation belongs to another source" },
		}) do
			local model = assert(Records.prepare(source, {}, case[2]))
			local result = prepare(Writer, case[1], { model })
			eq({ result[1], result[3], result[4] }, { false }); helpers.assert_contains(result[2], case[3])
			local collision = prepare(Writer, case[1], { model, set("llm", "models", 1) })
			helpers.assert_contains(collision[2], case[3], "the list's own proof is judged first")
		end
		local model = assert(Records.prepare(source, {}, "/controlled/batch.toml"))
		with_function(Records, "apply", function() return function() error("controlled list failure", 0) end end, function()
			eq(prepare(Writer, source, { model }), refused("controlled list failure"))
		end)
	end)
end





-- =====================================
-- =====================================
-- ======= 3/ Refused Candidates =======
-- =====================================
-- =====================================

local function register_candidates(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)
	local LeafRows, Codec = require(LEAF_ROWS), require(CODEC)

	it("batch refusals never acknowledge a value the encoder got wrong", function()
		local SCALAR = "the root scalar candidate differs from the requested value"
		local NUMBER = "the numeric scalar candidate differs from the requested value"
		local negative_zero = tonumber("-0.0")
		local function wrong(text) return function() return function() return text end end end
		for _, case in ipairs({
			{ "another number", "a.x=1\n", 2, "3", SCALAR }, { "text for a number", "a.x=1\n", 2, '"2"', SCALAR },
			{ "a lost sign", "a.x=1\n", negative_zero, "0", SCALAR }, { "an invented sign", "a.x=1\n", 0, "-0.0", SCALAR },
			{ "another text", 'a.x="r"\n', "s", '"t"', SCALAR }, { "inline", "a={x=1}\n", 2, "3", SCALAR },
			{ "under a header", "[a]\nx=1\n", 2, "3", NUMBER }, { "under a header, text", "[a]\nx=1\n", 2, '"2"', NUMBER },
			{ "under a header of another case", "[A]\nx=1\n", 2, "3", NUMBER }, { "a new key there", "[A]\n", 2, "3", NUMBER },
			{ "under a header, a lost sign", "[a]\nx=1\n", negative_zero, "0", NUMBER }, { "a new table", "", 2, "3", NUMBER },
			{ "digits a double cannot tell apart", "[a]\nx=1\n", 9223372036854775808, "9223372036854775809", NUMBER },
		}) do
			with_function(LeafRows, "value_literal", wrong(case[4]), function()
				eq(prepare(Writer, case[2], { set("a", "x", case[3]) }), refused(case[5]), case[1])
			end)
			eq(prepare(Writer, case[2], { set("a", "x", case[3]) })[1], true, "the honest encoder is accepted")
		end
	end)

	it("batch refusals turn an encoder failure into a reason", function()
		local NUMBER = "the numeric scalar cannot be encoded exactly"
		local function failing() return function() error("controlled encoder failure") end end
		with_function(LeafRows, "value_literal", failing, function()
			eq(prepare(Writer, "[a]\nx=1\n", { set("a", "x", 2) }), refused(NUMBER))
			eq(prepare(Writer, 'a.x="r"\n', { set("a", "x", "s") }), refused("the root scalar cannot be encoded exactly"))
			eq(prepare(Writer, "a.x=1\n", { del("a", "x") })[3], "", "a removal encodes nothing")
		end)
		with_function(LeafRows, "value_literal", function() return function() return 2 end end, function()
			eq(prepare(Writer, "[a]\nx=1\n", { set("a", "x", 2) }), refused(NUMBER), "a literal is text")
		end)
		with_function(Codec, "encode_value", failing, function()
			eq(prepare(Writer, 'a={x="r"}\n', { set("a", "x", "s") }), refused("the inline scalar cannot be encoded exactly"))
		end)
	end)

	it("batch refusals look for the requested value in the candidate itself", function()
		local SCALAR = "the root scalar candidate differs from the requested value"
		local NUMBER = "the numeric scalar candidate differs from the requested value"
		local dotted, header = 'a.x = "r"\n', "[a]\nx = 1\n"
		for _, case in ipairs({
			{ "a value that is gone", dotted, set("a", "x", "s"), { a = {} }, SCALAR }, { "a table that is gone", dotted, set("a", "x", "s"), {}, SCALAR },
			{ "a value that is still there", dotted, del("a", "x"), { a = { x = "r" } }, SCALAR },
			{ "a number that is gone", header, set("a", "x", 2), { a = {} }, NUMBER }, { "a number whose table is gone", header, set("a", "x", 2), {}, NUMBER },
			{ "a number without its digits", header, set("a", "x", 2), { a = { x = 2 } }, NUMBER },
		}) do
			with_function(LeafRows, "decode_source", function(original)
				return function(content)
					if content == case[2] then return original(content) end
					return case[4], { arrays = {}, numbers = {}, strings = {} }
				end
			end, function() eq(prepare(Writer, case[2], { case[3] }), refused(case[5]), case[1]) end)
		end
	end)

	it("batch refusals need the decoder's evidence of the source and of the candidate", function()
		local source, rows = "[a]\nx=1\n", { set("a", "x", 2) }
		for _, broken in ipairs({
			function() error("controlled decoder failure") end, function() return nil end, function() return {} end, function() return {}, {} end,
			function() return "document", { numbers = {}, arrays = {} } end,
		}) do
			with_function(LeafRows, "decode_source", function() return broken end, function()
				eq(prepare(Writer, source, rows), refused(INVALID_SOURCE))
			end)
			with_function(LeafRows, "decode_source", function(original)
				return function(content) return (content == source and original or broken)(content) end
			end, function() eq(prepare(Writer, source, rows), refused(AMBIGUOUS_DOCUMENT)) end)
		end
		with_function(require("core.text.engine.toml_codec.record_scanner"), "scan_records", function()
			return function() return nil, "controlled scanner refusal" end
		end, function() eq(prepare(Writer, source, rows), refused("controlled scanner refusal")) end)
	end)
end





-- ======================================
-- ======================================
-- ======= 4/ Registered Journals =======
-- ======================================
-- ======================================

local function register_journals(helpers)
	local it, eq = helpers.it, helpers.assert_eq
	local SOURCE, CANDIDATE, ROWS = "[a]\nx = 1\n", "[a]\nx = 2\n", { set("a", "x", 2) }
	local READER = "configuration preparation reader admission refused"
	local PREPARED = "configuration candidate schema admission refused"

	--- Prepares through a journal and hands the result to body while it is live.
	local function with_journal(journal, body, source)
		local reads = 0
		local adapter = { read_with_status = function()
			reads = reads + 1
			if journal.on_read then journal.on_read() end
			return source or SOURCE, "ok"
		end }
		Fixture.with_writer({ journal = journal }, function(writer)
			if journal.before then journal.before() end
			body(pack(writer.prepare_batch(PATH, ROWS, adapter)), writer, adapter, function() return reads end)
		end)
	end
	local function replace_journal() package.loaded[MIGRATE] = {} end

	it("batch refusals follow each admission of a registered configuration", function()
		for index, case in ipairs({
			{ function(journal) journal.refuse.read = true end, READER, 0 },
			{ function(journal) journal.before = replace_journal end, READER, 0 },
			{ function(journal) journal.closed.read = false end, "configuration preparation source admission refused", 1 },
			{ function(journal) journal.closed.read = 1 end, "configuration preparation source admission refused", 1 },
			{ function(journal) journal.on_read = replace_journal end, "configuration preparation source admission refused", 1 },
			{ function(journal) journal.refuse.prepare = true end, "configuration source schema admission refused", 1 },
			{ function(journal) journal.closed.prepare = false end, PREPARED, 1 },
			{ function(journal)
				journal.on_capture = function() if #journal.calls == 2 then journal.refuse.prepare = true end end
			end, PREPARED, 1 },
		}) do
			local journal = Fixture.open_journal()
			case[1](journal)
			with_journal(journal, function(result, _, _, reads)
				eq(result, refused(case[2]), "admission " .. index); eq(reads(), case[3], "admission " .. index)
			end)
		end
	end)

	it("batch refusals check the source and the candidate admissions separately", function()
		for closed = 1, 2 do
			local journal = Fixture.open_journal()
			local capture, captures = journal.capture, 0
			journal.capture = function(...)
				captures = captures + 1
				local own, admission, snapshot = captures, capture(...)
				return function() return own ~= closed and admission() end, snapshot
			end
			with_journal(journal, function(result) eq(result, refused(PREPARED), "capture " .. closed) end)
		end
		-- One capture may cover the file and the other none: what exists still decides.
		for only = 1, 2 do
			for _, open in ipairs({ true, false }) do
				local journal = Fixture.open_journal()
				local captures = 0
				journal.capture = function()
					captures = captures + 1
					if captures ~= only then return nil end
					return function() return open end
				end
				with_journal(journal, function(result)
					if open then eq({ result[1], result[3] }, { true, CANDIDATE }) else eq(result, refused(PREPARED)) end
				end)
			end
		end
	end)

	it("batch refusals ask no admission for a file without a registered schema", function()
		Fixture.with_writer({}, function(writer)
			replace_journal()
			local result = Shapes.prepare(writer, SOURCE, ROWS, { path = PATH })
			eq(result, { count = 4, true, nil, CANDIDATE, { status = "ok", content = SOURCE } })
			eq(writer.preparation_admission(PATH, result[4], CANDIDATE), nil, "a plain file carries no receipt")
		end)
	end)

	it("batch refusals bind a prepared candidate to its own snapshot", function()
		local journal = Fixture.open_journal()
		with_journal(journal, function(result, writer, adapter)
			eq(result, { count = 4, true, nil, CANDIDATE, { status = "ok", content = SOURCE } })
			eq(journal.calls, {
				{ path = PATH, status = "ok", content = SOURCE, operation = "prepare", adapter = adapter },
				{ path = PATH, status = "ok", content = SOURCE, candidate = CANDIDATE, operation = "prepare", adapter = adapter },
			}, "the source is judged alone, then with its candidate")
			local snapshot = result[4]
			local admission = writer.preparation_admission(PATH, snapshot, CANDIDATE)
			helpers.assert_type(admission, "function"); eq(admission(), true)
			eq(writer.preparation_admission(PATH .. "2", snapshot, CANDIDATE), false, "another destination")
			eq(writer.preparation_admission(PATH, snapshot, SOURCE), false, "other bytes")
			eq(writer.preparation_admission(PATH, { status = "ok", content = SOURCE }, CANDIDATE), false, "a copied snapshot")
			snapshot.content = CANDIDATE; eq(admission(), false, "an edited snapshot")
			snapshot.content, snapshot.status = SOURCE, "absent"; eq(admission(), false, "an edited status")
			snapshot.status = "ok"; eq(admission(), true)
			journal.closed.prepare = false; eq(admission(), false, "an admission withdrawn after the preparation")
		end)
		for closed = 1, 2 do
			local answers = { true, true }
			local captures = 0
			journal = Fixture.open_journal()
			journal.capture = function()
				captures = captures + 1
				local own = captures
				return function() return answers[own] end
			end
			with_journal(journal, function(result, writer)
				local admission = writer.preparation_admission(PATH, result[4], CANDIDATE)
				answers[closed] = false
				eq(admission(), false, "either admission can be withdrawn")
			end)
		end
	end)
end





-- ===============================
-- ===============================
-- ======= 5/ Registration =======
-- ===============================
-- ===============================

--- Registers the contract.
--- @param helpers table Driver test API.
function M.register(helpers)
	helpers.describe("toml batch refusals: the batches a file must not take", function()
		register_calls(helpers)
		register_sources(helpers)
		register_candidates(helpers)
		register_journals(helpers)
	end)
end

return M
