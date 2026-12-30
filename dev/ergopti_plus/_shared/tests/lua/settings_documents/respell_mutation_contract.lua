--- _shared/tests/lua/settings_documents/respell_mutation_contract.lua

--- ==============================================================================
--- MODULE: Config Migration Respelling Contract
--- DESCRIPTION:
--- Compares the exact bytes the respelling writes for each hand-edited spelling
--- of an addressed table, the sources it must leave alone, the sections a
--- registry's pending ops address, and the proof that refuses a candidate which
--- would not read back as the same configuration.
--- ==============================================================================

local MODULE = "settings.engine.migration.respell"
local CODEC = "core.text.engine.toml_codec"
local SCANNER = "core.text.engine.toml_codec.record_scanner"
local Respell = require(MODULE)
local Codec = require(CODEC)
local BOM = string.char(0xEF, 0xBB, 0xBF)
local DIVERGED = "the respelled hand-edited tables would not read back as the same configuration"

local function set(names)
	local out = {}
	for _, name in ipairs(names) do out[name] = true end
	return out
end

--- Respells one source; `sources` are the sections an op reads.
local function respelled(source, tables, sources, module)
	return { (module or Respell).respell(source, { tables = set(tables), sources = set(sources or {}) }) }
end

--- Loads the module over other collaborators.
local function loaded_with(collaborators)
	local saved = { [MODULE] = package.loaded[MODULE] }
	package.loaded[MODULE] = nil
	for name, value in pairs(collaborators) do saved[name] = package.loaded[name]; package.loaded[name] = value end
	local ok, module = pcall(require, MODULE)
	for name, value in pairs(saved) do package.loaded[name] = value end
	assert(ok, module)
	return module
end


--- The sections pending ops address.
local function addressed_vectors(helpers)
	local function step(from, drivers, ops) return { from = from, drivers = set(drivers), ops = ops } end

	helpers.it("collects the plain tables each op reads and writes", function()
		local registry = { steps = { step(1, { "hs", "linux" }, {
			{ op = "rename", section = "r.from", to_section = "r.to" },
			{ op = "copy_if_absent", section = "c.from", to_section = "c.to" },
			{ op = "delete", section = "d" },
			{ op = "delete_when", section = "dw" },
			{ op = "map_value", section = "m" },
			{ op = "set_if_absent", section = "s" },
			{ op = "set_if_absent_when", section = "sw", when = { { section = "seen" },
				{ file = "other.toml", section = "elsewhere" }, { section = "seen.too" } } },
			{ op = "rebuild_map", section = "rb", key = "map" },
			{ op = "some_other_op", section = "foreign", to_section = "foreign.to" },
		}) } }
		helpers.assert_eq(Respell.addressed(registry, "linux", 1), {
			tables = set({ "r.from", "r.to", "c.from", "c.to", "d", "dw", "m", "s", "sw", "seen", "seen.too", "rb.map" }),
			sources = set({ "r.from", "c.from", "d", "dw", "m", "seen", "seen.too" }),
		})
	end)

	helpers.it("reads only the steps the file still needs, for this driver", function()
		local registry = { steps = { step(1, { "hs" }, { { op = "delete", section = "past" } }),
			step(2, { "hs" }, { { op = "delete", section = "current" } }),
			step(3, { "ahk" }, { { op = "delete", section = "windows" } }),
			step(4, { "ahk", "hs" }, { { op = "delete", section = "later" } }) } }
		helpers.assert_eq(Respell.addressed(registry, "hs", 2),
			{ tables = set({ "current", "later" }), sources = set({ "current", "later" }) })
		helpers.assert_eq(Respell.addressed(registry, "linux", 1), { tables = {}, sources = {} })
	end)

	helpers.it("names exactly the ops it respells", function()
		helpers.assert_eq(Respell.RESPELLED_OPS, set({ "rename", "copy_if_absent", "delete", "delete_when", "map_value",
			"set_if_absent", "set_if_absent_when" }))
	end)
end


--- The bytes of each respelling.
local function output_vectors(helpers)
	for _, case in ipairs({
		{ "opens dotted keys below their header and keeps the neighbours",
			"[hotstrings]\nmodules.auto.names = false\nkeep = 1 # note\n", { "hotstrings.modules.auto" },
			"[hotstrings]\nkeep = 1 # note\n\n[hotstrings.modules.auto]\nnames = false\n" },
		{ "ends a last line that had no terminator",
			"[a]\nb.c = 1\n[z]\nk = 1", { "a.b" }, "[a]\n[z]\nk = 1\n\n[a.b]\nc = 1\n" },
		{ "opens a dotted key written before any header",
			"b.c = 1\n[z]\nk = 1\n", { "b" }, "[z]\nk = 1\n\n[b]\nc = 1\n" },
		{ "opens a dotted key that is the whole file", "b.c = 1\n", { "b" }, "[b]\nc = 1\n" },
		{ "keeps the byte-order mark and the file's line ending",
			BOM .. "b.c = 1\r\n[z]\r\nk = 1", { "b" }, BOM .. "[z]\r\nk = 1\r\n\r\n[b]\r\nc = 1\r\n" },
		{ "adds no second byte-order mark",
			BOM .. "[a]\r\nb.c = 1\r\n", { "a.b" }, BOM .. "[a]\r\n\r\n[a.b]\r\nc = 1\r\n" },
		{ "opens a dotted key above the addressed section",
			"[a]\nb.c = { x = 1 }\n", { "a.b.c.d" }, "[a]\n\n[a.b.c]\nx = 1\n" },
		{ "opens a dotted key below the addressed section",
			"[a]\nb.c.d = 1\n", { "a" }, "[a]\n\n[a.b.c]\nd = 1\n" },
		{ "renders the same quoted table with its plain spelling",
			'["a"."b"]\nc = 1\n[ "x y" ]\nk = 1\n', { "a.b" }, '[ "x y" ]\nk = 1\n\n[a.b]\nc = 1\n' },
		{ "opens the header holding a needlessly quoted key, with its children",
			'[a]\n"b" = 1\nc = 2\n[a.d]\ne = 1\n[z]\n"q" = 1\n', { "a" },
			'[z]\n"q" = 1\n\n[a]\nb = 1\nc = 2\n\n[a.d]\ne = 1\n' },
		{ "cuts every header and record below the opened root",
			"[a]\nb.c = 1\nb.d.e = 2\n[a.b.f]\ng = [\n 1,\n 2 ]\n[[a.b.l]]\nm = 1\n[a.other]\nn = 1\n", { "a.b.d" },
			"[a]\n[a.other]\nn = 1\n\n[a.b]\nc = 1\nl = [{ m = 1 }]\n\n[a.b.d]\ne = 2\n\n[a.b.f]\ng = [1, 2]\n" },
		{ "rebuilds an inner root with its parent, outermost first",
			'["a"]\nb.c = 1\nd = 2\n', { "a.b" }, "[a]\nd = 2\n\n[a.b]\nc = 1\n" },
		{ "rebuilds an inner root written before its parent",
			'[a.b]\nc.d = 1\n[a]\n"q" = 1\n', { "a" }, "[a]\nq = 1\n\n[a.b.c]\nd = 1\n" },
		{ "ends its lines in a file that had no terminator at all", "b.c = 1", { "b" }, "[b]\nc = 1\n" },
		{ "opens two unrelated roots",
			"[y]\nb.c = 1\n[x]\nd.e = 2\n", { "y.b", "x.d" }, "[y]\n[x]\n\n[y.b]\nc = 1\n\n[x.d]\ne = 2\n" },
		{ "keeps the sibling whose name only starts like the root",
			"[a]\nb.c = 1\nbb = 2\n[a.bc]\nd = 3\n", { "a.b" }, "[a]\nbb = 2\n[a.bc]\nd = 3\n\n[a.b]\nc = 1\n" },
		{ "keeps every value token",
			"b.n = 0x10\nb.u = 1_000\nb.f = 1.50\nb.d = 2026-10-05T10:20:30Z\nb.e = []\nb.t = {}\n", { "b" },
			"[b]\nd = 2026-10-05T10:20:30Z\ne = []\nf = 1.50\nn = 0x10\nt = {  }\nu = 1_000\n" },
		{ "keeps a not-a-number", "b.n = nan\n", { "b" }, "[b]\nn = nan\n" },
		{ "keeps an inline value no addressed section lies in",
			"[a]\nb.c = { q = { r = 1 } }\n", { "a.b" }, "[a]\n\n[a.b]\nc = { q = { r = 1 } }\n" },
		{ "opens an inline value on the way to an addressed section",
			"[a]\nb.c = { p = { s = 2 }, q = { r = 1 } }\n", { "a.b.c.q" },
			"[a]\n\n[a.b.c]\np = { s = 2 }\n\n[a.b.c.q]\nr = 1\n" },
	}) do
		helpers.it(case[1], function() helpers.assert_eq(respelled(case[2], case[3]), { case[4] }) end)
	end

	helpers.it("opens an inline table only when an op reads a section in it", function()
		local source = "a = { b = { c = { d = 1 }, e = 2 } }\n[z]\nk = 1\n"
		helpers.assert_eq(respelled(source, { "a.b" }, {}), { source }, "a value the user wrote inline occupies its key")
		helpers.assert_eq(respelled(source, { "a.b" }, { "a.b" }),
			{ "[z]\nk = 1\n\n[a.b]\nc = { d = 1 }\ne = 2\n" })
		helpers.assert_eq(respelled(source, { "a.b" }, { "a" }),
			{ "[z]\nk = 1\n\n[a.b]\nc = { d = 1 }\ne = 2\n" })
		helpers.assert_eq(respelled("[x]\na = { b = 1 }\n", { "x.a" }, { "x.a" }), { "[x]\n\n[x.a]\nb = 1\n" })
		helpers.assert_eq(respelled("[x]\na = [{ b = 1 }]\n", { "x.a" }, { "x.a" }), { "[x]\na = [{ b = 1 }]\n" })
	end)
end


--- Sources kept or refused.
local function refusal_vectors(helpers)
	for _, case in ipairs({
		{ "an empty file", "", { "a" } },
		{ "plain headers, spaced or not", "[a.b]\nc = 1\n[ a . d ]\ne = 1\n", { "a" } },
		{ "another table's dotted keys", "[z]\nb.c = 1\nab.c = 1\n", { "a", "z.x", "z.a" } },
		{ "another table's quoted header", '["z"]\nk = 1\n', { "a" } },
		{ "a key that needs its quotes", '[a]\n"x y" = 1\n', { "a" } },
		{ "a quoted key outside any table", '"a" = 1\n', { "a" } },
		{ "an array of tables and what it holds", "[[a]]\nx.y = 1\n\"q\" = 1\n", { "a" } },
		{ "a quoted array of tables", '[["a"]]\nx = 1\n', { "a" } },
	}) do
		helpers.it("keeps " .. case[1], function() helpers.assert_eq(respelled(case[2], case[3], case[3]), { case[2] }) end)
	end

	helpers.it("refuses a file that is not TOML", function()
		helpers.assert_eq(respelled("[a\n", { "a" }), { nil, "the file is not valid TOML" })
	end)

	helpers.it("refuses a table inside an array element", function()
		helpers.assert_eq(respelled('[[a]]\nx = 1\n["a".b]\ny = 1\n', { "a.b" }),
			{ nil, "the hand-edited table [a.b] cannot be respelled" })
	end)

	helpers.it("carries the scanner's own refusal", function()
		local module = loaded_with({ [SCANNER] = { scan_records = function() return nil, "unterminated" end } })
		helpers.assert_eq(respelled("b.c = 1\n", { "b" }, {}, module), { nil, "unterminated" })
	end)
end


--- The read-back proof.
local function proof_vectors(helpers)
	local SOURCE = "b.list = []\nb.map = {}\nb.flag = false\nb.count = 1\nb.nan = nan\nb.deep = { x = 1 }\n"

	--- Respells SOURCE through a codec that reads the candidate differently.
	--- @param misread function|nil Receives and answers the second decode's results.
	local function proven(misread)
		local decodes = 0
		local codec = setmetatable({ decode_with_shapes = function(text)
			decodes = decodes + 1
			if decodes == 1 then return Codec.decode_with_shapes(text) end
			local document, shapes = Codec.decode_with_shapes(text)
			if not misread then return document, shapes end
			return misread(document, shapes)
		end }, { __index = Codec })
		local result = respelled(SOURCE, { "b" }, {}, loaded_with({ [CODEC] = codec }))
		helpers.assert_eq(decodes, 2, "the candidate is always read back")
		return result
	end

	helpers.it("accepts the candidate that reads back identically", function()
		helpers.assert_eq(proven(nil),
			{ "[b]\ncount = 1\ndeep = { x = 1 }\nflag = false\nlist = []\nmap = {  }\nnan = nan\n" })
	end)

	for name, misread in pairs({
		["does not parse"] = function() return nil end,
		["raises"] = function() error("decoder failure") end,
		["loses a key"] = function(document, shapes) document.b.flag = nil; return document, shapes end,
		["loses a table"] = function(document, shapes) document.b.deep = nil; return document, shapes end,
		["invents a key"] = function(document, shapes) document.b.extra = false; return document, shapes end,
		["invents a root"] = function(document, shapes) document.c = 1; return document, shapes end,
		["changes a type"] = function(document, shapes) document.b.count = "1"; return document, shapes end,
		["changes a value"] = function(document, shapes) document.b.count = 2; return document, shapes end,
		["changes a nested value"] = function(document, shapes) document.b.deep.x = 2; return document, shapes end,
		["changes a flag"] = function(document, shapes) document.b.flag = true; return document, shapes end,
		["reads a number for a not-a-number"] = function(document, shapes) document.b.nan = 1; return document, shapes end,
		["reads a not-a-number for a number"] = function(document, shapes) document.b.count = 0 / 0; return document, shapes end,
		["reads a map for a list"] = function(document, shapes) shapes.arrays[document.b.list] = nil; return document, shapes end,
		["reads a list for a map"] = function(document, shapes) shapes.arrays[document.b.map] = true; return document, shapes end,
	}) do
		helpers.it("refuses a candidate that " .. name, function()
			helpers.assert_eq(proven(misread), { nil, DIVERGED })
		end)
	end

	helpers.it("tells an integer from a float where the runtime does", function()
		local result = proven(function(document, shapes) document.b.count = 1.0; return document, shapes end)
		if math.type then helpers.assert_eq(result, { nil, DIVERGED })
		else helpers.assert_eq(#result, 1, "LuaJIT has one number type") end
	end)
end


--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("respelling: addressed sections", function()
		addressed_vectors(helpers)
	end)

	helpers.describe("respelling: exact output", function()
		output_vectors(helpers)
	end)

	helpers.describe("respelling: untouched and refused sources", function()
		refusal_vectors(helpers)
	end)

	helpers.describe("respelling: proof of the candidate", function()
		proof_vectors(helpers)
	end)
end
