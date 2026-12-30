--- _shared/tests/lua/settings_unused_keys/detection_mutation_contract.lua

--- ==============================================================================
--- MODULE: Unused Configuration Keys Detection Contract
--- DESCRIPTION:
--- Compares the complete entries the shared engine offers for hand-written
--- sources, the marks that keep a path, the reads one check makes, and the
--- texts the dialog shows. Every file is virtual; the drivers' real readers and
--- files are replayed by unused_keys_contract.lua.
--- ==============================================================================

local helpers, Engine, Catalogue, Outdated, Codec, Scanner, Writer

local PATH = "/virtual/unused_keys_mutation/config.toml"
local SILENT = { warn = function() end }

--- A collector marking `marks` and reporting `reports` as outdated.
local function readers(marks, reports)
	return function(_, mark)
		for _, path in ipairs(marks or {}) do mark((table.unpack or unpack)(path)) end
		for _, path in ipairs(reports or {}) do Outdated.report(path, "retired", SILENT) end
	end
end

--- The keys offered for one source, whole roots included.
local function whole(source, collect)
	local scan = Engine.find({ path = PATH, collect = collect, whole_unread_roots = true,
		read = function() return source, "ok" end })
	helpers.assert_eq(scan.status, "ok")
	return scan.keys
end

--- The text of an error raised at a line of this contract.
local function raised_here(action)
	local message = tostring(helpers.assert_throws(action))
	local text = message:match("detection_mutation_contract%.lua:%d+: (.*)$")
	helpers.assert_not_nil(text, "the error names the caller: " .. message)
	return text
end

local function consumption_cases()
	helpers.it("covers the marked path, everything below it and every table above it", function()
		local consumption = Engine.new_consumption()
		helpers.assert_eq(consumption.touches({}), false, "nothing is consumed yet")
		consumption.mark("a", "b", "c")
		consumption.mark("a", "d")
		for _, path in ipairs({ { "a", "b", "c" }, { "a", "b", "c", "x", "y" }, { "a", "b" }, { "a" }, { "a", "d" }, {} }) do
			helpers.assert_eq(consumption.touches(path), true, table.concat(path, "."))
		end
		for _, path in ipairs({ { "b" }, { "a", "c" }, { "a", "b", "d" }, { "a", "bc" } }) do
			helpers.assert_eq(consumption.touches(path), false, table.concat(path, "."))
		end
		helpers.assert_eq(Engine.new_consumption().touches({ "a" }), false, "each check owns its marks")
	end)

	helpers.it("consumes nothing below the segment a refused mark stopped at", function()
		local consumption = Engine.new_consumption()
		helpers.assert_throws(function() consumption.mark("a", 5) end)
		helpers.assert_eq(consumption.touches({ "a" }), false)
	end)

	helpers.it("raises at the reader that marks no path", function()
		local mark = Engine.new_consumption().mark
		helpers.assert_eq(raised_here(function() mark() end), "config_unused_keys: a mark needs at least one segment")
		for _, segments in ipairs({ { "" }, { "a", 5 }, { "a", "" }, { false, "a" } }) do
			helpers.assert_eq(raised_here(function() mark(segments[1], segments[2]) end),
				"config_unused_keys: mark segments must be non-empty strings")
		end
	end)
end

local function offered_record_cases()
	helpers.it("describes each record with its value and what its section still holds", function()
		local source = "[old]\nx = 'a' # note\ny.z = 0x10\n[live]\nkept = 1\nstale = [\n 1,\n 2 ]\n[live.sub]\ngone = true\n"
		helpers.assert_eq(Engine.find_in_source(source, readers({ { "live", "kept" } })), { status = "ok", keys = {
			{ section = "old", key = "x", value = "'a' # note", kind = "section", path = { "old", "x" } },
			{ section = "old", key = "y.z", value = "0x10", kind = "section", path = { "old", "y", "z" } },
			{ section = "live", key = "stale", value = "[ 1, 2 ]", kind = "leaf", path = { "live", "stale" } },
			{ section = "live.sub", key = "gone", value = "true", kind = "section", path = { "live", "sub", "gone" } },
		} })
	end)

	helpers.it("offers a record its owner reports as outdated even when another reader takes it", function()
		local keys = Engine.find_in_source("[a]\nx = 1\ny = 2\n", readers({ { "a" } }, { { "a", "x" }, { "a", "z" } })).keys
		helpers.assert_eq(keys, { { section = "a", key = "x", value = "1", kind = "leaf", path = { "a", "x" } } })
	end)

	helpers.it("offers each outdated member of an inline table alone, sorted by path", function()
		local source = '[shortcuts]\nkeys = { zed = "z", at_hash = false, live = 1, nested = { old = [1], kept = 2 }, "a b" = 3 }\n'
			.. 'plain = 1\nkeysmith = 4\n[other]\nkeys = { zed = 5 }\n'
		local keys = Engine.find_in_source(source, readers({ { "shortcuts" }, { "other" } }, {
			{ "shortcuts", "keys", "zed" }, { "shortcuts", "keys", "nested", "old" }, { "shortcuts", "keys", "at_hash" },
			{ "shortcuts", "keys", "absent" }, "shortcuts.keys.a b", "shortcuts.keys.live.deeper",
			{ "shortcuts", "keysmith" }, { "shortcuts", "keys", "a b" }, { "other", "keys", "zed" },
		})).keys
		local record = { section = "shortcuts", key = "keys" }
		helpers.assert_eq(keys, {
			{ section = "shortcuts.keys", key = "at_hash", value = "false", kind = "leaf",
				path = { "shortcuts", "keys", "at_hash" }, inline = record },
			{ section = "shortcuts.keys.nested", key = "old", value = "[1]", kind = "leaf",
				path = { "shortcuts", "keys", "nested", "old" }, inline = record },
			{ section = "shortcuts.keys", key = "zed", value = '"z"', kind = "leaf",
				path = { "shortcuts", "keys", "zed" }, inline = record },
			{ section = "shortcuts", key = "keysmith", value = "4", kind = "leaf", path = { "shortcuts", "keysmith" } },
			{ section = "other.keys", key = "zed", value = "5", kind = "leaf", path = { "other", "keys", "zed" },
				inline = { section = "other", key = "keys" } },
		})
	end)

	helpers.it("offers a wholly outdated inline table as its record, not as members", function()
		local keys = Engine.find_in_source("[a]\nt = { x = 1 }\n",
			readers({ { "a" } }, { { "a", "t" }, { "a", "t", "x" } })).keys
		helpers.assert_eq(keys, { { section = "a", key = "t", value = "{ x = 1 }", kind = "leaf", path = { "a", "t" } } })
	end)

	helpers.it("never offers metadata, even an outdated member of it", function()
		local source = "[_meta]\nschema = 1\nmap = { x = 1 }\n[a._b]\nk = 1\n"
		helpers.assert_eq(Engine.find_in_source(source, readers({}, { { "_meta", "schema" }, { "_meta", "map", "x" } })).keys,
			{ { section = "a._b", key = "k", value = "1", kind = "section", path = { "a", "_b", "k" } } })
	end)
end

local function offered_source_cases()
	helpers.it("hands the readers the decoded document and its shapes, once", function()
		local calls = {}
		local scan = Engine.find_in_source("[a]\nlist = []\n", function(...)
			calls[#calls + 1] = select("#", ...)
			local document, mark, shapes = ...
			helpers.assert_eq(document, { a = { list = {} } })
			helpers.assert_eq(shapes.arrays[document.a.list], true)
			mark("a")
		end)
		helpers.assert_eq({ calls, scan }, { { 3 }, { status = "ok", keys = {} } })
	end)

	helpers.it("offers nothing of a malformed source and needs the driver's readers", function()
		helpers.assert_eq(Engine.find_in_source("[a\n", readers()), { status = "malformed", keys = {} })
		helpers.assert_eq(raised_here(function() local scan = Engine.find_in_source("", nil); return scan end),
			"config_unused_keys: a collector of the driver's readers is required")
		local original = Engine.scan_records
		helpers.assert_true(rawequal(original, Scanner.scan_records), "cleanup and writes share one scanner")
		Engine.scan_records = function() return nil, "unterminated" end
		local ok, scan = pcall(Engine.find_in_source, "[a]\nk = 1\n", readers())
		Engine.scan_records = original
		helpers.assert_eq({ ok, scan }, { true, { status = "malformed", keys = {} } })
	end)

	helpers.it("offers an invalid saved model row alone, and its list no more", function()
		local source = "[llm.models]\nstale = 1\nuser_models = [{ backend = 5, name = \"x\" }, { backend = \"b\", name = \"y\" }]\n"
		local keys = Engine.find_in_source(source, readers({}, { "llm.models.user_models.1" })).keys
		helpers.assert_eq(#keys, 2)
		helpers.assert_eq({ keys[1].kind, keys[1].section, keys[1].key, keys[1].value },
			{ "saved_model_record", "llm.models.user_models", "1", '{ backend = 5, name = "x" }' })
		helpers.assert_eq(keys[2], { section = "llm.models", key = "stale", value = "1", kind = "leaf",
			path = { "llm", "models", "stale" } })
		keys = Engine.find_in_source(source, readers({}, {})).keys
		helpers.assert_eq({ #keys, keys[2].key }, { 2, "user_models" }, "an unread list is one record")
		keys = Engine.find_in_source(source, readers({}, { "llm.models.user_models.2" })).keys
		helpers.assert_eq({ #keys, keys[2].key }, { 2, "user_models" }, "a valid row is never offered alone")
	end)
end

local function root_and_array_cases()
	helpers.it("offers an unread root whole and none of its records", function()
		local source = 'solo = 1\ndotted.a = 0x10\ndotted.b = []\nread.a = 1\n_private = 1\nupdater.old = 1\n'
			.. "[[rows]]\nk = 1\n[[rows]]\nk = 2\n[plain]\nk = 1\n"
		helpers.assert_eq(whole(source, readers({ { "read", "z" } })), {
			{ section = "rows", key = "", value = "[{ k = 1 }, { k = 2 }]", kind = "section", path = { "rows" } },
			{ section = "solo", key = "", value = "1", kind = "section", path = { "solo" } },
			{ section = "dotted", key = "", value = "{ a = 0x10, b = [] }", kind = "section", path = { "dotted" } },
			{ section = "plain", key = "k", value = "1", kind = "section", path = { "plain", "k" } },
		})
	end)

	helpers.it("never offers a root whose name is empty", function()
		helpers.assert_eq(whole('"" = 1\n', readers()), {})
	end)

	helpers.it("offers the records of the other tables beside an offered root", function()
		local keys = whole("gone.a = 1\n[gone.sub]\nk = 1\nmap = { x = 1 }\n[live]\na = 1\nb = 2\n",
			readers({ { "live", "a" } }, { "gone.sub.map.x" }))
		helpers.assert_eq(keys, {
			{ section = "gone", key = "", value = "{ a = 1, sub = { k = 1, map = { x = 1 } } }", kind = "section",
				path = { "gone" } },
			{ section = "live", key = "b", value = "2", kind = "leaf", path = { "live", "b" } },
		})
	end)

	helpers.it("offers an unread table array below a read root as one entry", function()
		local source = "[live]\na = 1\n[[live.rows]]\nk = 1\n[[live.rows.inner]]\nj = 1\n[[live.rows]]\nk = 2\n"
			.. "[[live.deep.rows]]\nk = 3\n[[live.read_rows]]\nk = 4\n[[_meta.rows]]\nk = 5\n[[updater.rows]]\nk = 6\n"
		local collect = readers({ { "live", "a" }, { "live", "read_rows" } })
		helpers.assert_eq(whole(source, collect), {
			{ section = "live", key = "rows", value = "[{ inner = [{ j = 1 }], k = 1 }, { k = 2 }]", kind = "leaf",
				path = { "live", "rows" } },
			{ section = "live.deep", key = "rows", value = "[{ k = 3 }]", kind = "section",
				path = { "live", "deep", "rows" } },
		})
		helpers.assert_eq(Engine.find_in_source(source, collect), { status = "ok", keys = {} },
			"the source-only check never offers an array")
	end)

	helpers.it("leaves an array to the root offered with it", function()
		local source = "[[gone.rows]]\nk = 1\n"
		helpers.assert_eq(whole(source, readers()), { { section = "gone", key = "", value = "{ rows = [{ k = 1 }] }",
			kind = "section", path = { "gone" } } })
		local scan, document = Scanner.scan_records(source), Codec.decode(source)
		local consumption = Engine.new_consumption()
		helpers.assert_eq(Engine.unread_table_arrays(scan, document, consumption, { gone = true }), {})
		helpers.assert_eq(Engine.unread_table_arrays(scan, document, consumption, {}), { { section = "gone", key = "rows",
			value = "[{ k = 1 }]", kind = "section", path = { "gone", "rows" } } })
		scan = Scanner.scan_records("[[top]]\nk = 1\n[[ \"a b\" . c ]]\nk = 1\n")
		helpers.assert_eq(Engine.unread_table_arrays(scan, { top = { { k = 1 } } }, consumption, {}), {},
			"a root array and a quoted array are not offered here")
	end)

	helpers.it("offers an array nested below a longer path than its outer array only once", function()
		local source = "[[a.b.c]]\nk = 1\n[[a.b.c.d.e]]\nk = 2\n[[a.bb]]\nk = 3\n"
		local keys = whole(source, readers({ { "a", "live" } }))
		helpers.assert_eq(#keys, 2)
		helpers.assert_eq({ keys[1].path, keys[2].path }, { { "a", "b", "c" }, { "a", "bb" } })
		keys = whole("[[a.bc]]\nk = 1\n[[ab.c]]\nk = 2\n", readers({ { "a", "live" }, { "ab", "live" } }))
		helpers.assert_eq(#keys, 2, "two paths of the same letters are two arrays")
		keys = whole("[[rows]]\nk = 1\n[[rows.inner]]\nj = 1\n", readers({ { "rows", "k" } }))
		helpers.assert_eq(keys, {}, "an array inside a read root array belongs to it")
	end)
end

local function file_check_cases()
	helpers.it("reads the path once and answers the exact source it judged", function()
		local source, reads = "[a]\nk = 1\n", {}
		local scan = Engine.find({ path = PATH, collect = readers(),
			read = function(...) reads[#reads + 1] = { ... }; return source, "ok" end })
		helpers.assert_eq(scan, { status = "ok", source = source, keys = {
			{ section = "a", key = "k", value = "1", kind = "section", path = { "a", "k" } } } })
		helpers.assert_eq(reads, { { PATH } })
		scan = Engine.find({ path = PATH, collect = readers(), read = function() return "[a\n", "ok" end })
		helpers.assert_eq(scan, { status = "malformed", keys = {}, source = "[a\n" })
	end)

	helpers.it("reads through the shared classified reader by default", function()
		local original, calls = Writer.read_classified, {}
		Writer.read_classified = function(...) calls[#calls + 1] = { ... }; return "[a]\nk = 1\n", "ok" end
		local adapter = { name = "adapter" }
		local ok, scan = pcall(Engine.find, { path = PATH, collect = readers(), file_adapter = adapter, read = "not callable" })
		Writer.read_classified = original
		helpers.assert_eq({ ok, #scan.keys, calls }, { true, 1, { { PATH, adapter } } })
		helpers.assert_true(rawequal(calls[1][2], adapter))
	end)

	helpers.it("tells an absent file from one that cannot be read", function()
		local function find(content, status)
			return Engine.find({ path = PATH, collect = readers(), read = function() return content, status end })
		end
		helpers.assert_eq(find(nil, "absent"), { status = "ok", keys = {} })
		helpers.assert_eq(find(nil, "error"), { status = "unreadable", keys = {} })
		helpers.assert_eq(find("[a]\nk = 1\n", "error"), { status = "unreadable", keys = {} })
		helpers.assert_eq(find(nil, "ok"), { status = "unreadable", keys = {} })
	end)

	helpers.it("never reads a file whose writes are refused for the session", function()
		local path = "/virtual/unused_keys_mutation/refused.toml"
		Writer.refuse_writes(path, "newer schema")
		helpers.assert_eq(Engine.find({ path = path, collect = readers(), read = function() error("must not be read") end }),
			{ status = "unsupported", keys = {} })
	end)

	helpers.it("raises at a caller without a path or a plain whole-root choice", function()
		for _, options in ipairs({ false, "path", {}, { path = "" }, { path = 5 } }) do
			helpers.assert_eq(raised_here(function() local scan = Engine.find(options); return scan end),
				"config_unused_keys.find needs a path")
		end
		helpers.assert_eq(raised_here(function()
			local scan = Engine.find({ path = PATH, collect = readers(), whole_unread_roots = "yes",
				read = function() return "", "ok" end })
			return scan
		end), "whole unread roots need explicit native Boolean intent")
		local keys = Engine.find({ path = PATH, collect = readers(), whole_unread_roots = false,
			read = function() return "solo = 1\n", "ok" end }).keys
		helpers.assert_eq(keys, {}, "a root is offered only on request")
	end)
end

local function dialog_text_cases()
	helpers.it("fills every placeholder literally, in order", function()
		helpers.assert_eq(Engine.fill("a {1}{1} b {2} {3}", "%1", 5), "a %1%1 b 5 {3}")
		helpers.assert_eq(Engine.fill("{1}", nil), "nil")
		helpers.assert_eq(Engine.fill("{1}!", "{1}"), "{1}!", "a value is never filled again")
		helpers.assert_eq(Engine.fill("plain"), "plain")
		helpers.assert_eq(Engine.fill(5, "x"), "5")
		helpers.assert_eq(Engine.fill("", "x"), "")
	end)

	helpers.it("lists up to the limit and counts the rest", function()
		helpers.assert_eq(Engine.DISPLAY_LIMIT, 30)
		local keys, lines = {}, {}
		for index = 1, 30 do
			keys[index] = { section = "s", key = "k" .. index, value = "v" }
			lines[index] = "[s] k" .. index .. " = v"
		end
		local function get_text(key) return key .. " {1}" end
		helpers.assert_eq(Engine.describe(keys, get_text), table.concat(lines, "\n"))
		keys[31], keys[32] = keys[1], keys[2]
		lines[31] = "dialog.unused_keys.more 2"
		helpers.assert_eq(Engine.describe(keys, get_text), table.concat(lines, "\n"))
		helpers.assert_eq(Engine.describe({}, get_text), "")
	end)

	helpers.it("names the backup beside the file, whatever its name", function()
		for path, backup in pairs({ ["/x.d/config.toml"] = "/x.d/config.backup-S.toml", ["config.toml"] = "config.backup-S.toml",
			["/x.d/config"] = "/x.d/config.backup-S", ["/x/a.b.toml"] = "/x/a.b.backup-S.toml", ["/x/.toml"] = "/x/.toml.backup-S",
			["/x/"] = "/x/.backup-S" }) do
			helpers.assert_eq(Engine.backup_path(path, "S"), backup)
			-- The copy of a file of the hotstrings folder must not be loaded beside it.
			helpers.assert_eq(Catalogue.is_category_file(Engine.backup_path(path, "20260922-041500")), false, path)
		end
		helpers.assert_eq(Engine.STAMP_FORMAT, "%Y%m%d-%H%M%S")
	end)
end

return function(shared_helpers)
	helpers = shared_helpers
	Engine = require("settings.engine.migration.unused_keys")
	Catalogue = require("hotstrings.engine.catalogue.files")
	Outdated = require("settings.engine.migration.outdated")
	Codec = require("core.text.engine.toml_codec")
	Scanner = require("core.text.engine.toml_codec.record_scanner")
	Writer = require("core.text.engine.toml_codec.writer")
	helpers.describe("unused keys detection: consumption marks", consumption_cases)
	helpers.describe("unused keys detection: offered records", function()
		offered_record_cases()
		offered_source_cases()
	end)
	helpers.describe("unused keys detection: whole roots and arrays", root_and_array_cases)
	helpers.describe("unused keys detection: checking a file", file_check_cases)
	helpers.describe("unused keys detection: dialog text", dialog_text_cases)
end
