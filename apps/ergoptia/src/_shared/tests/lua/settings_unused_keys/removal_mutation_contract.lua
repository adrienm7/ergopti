--- _shared/tests/lua/settings_unused_keys/removal_mutation_contract.lua

--- ==============================================================================
--- MODULE: Unused Configuration Keys Removal Contract
--- DESCRIPTION:
--- Compares the exact bytes, counts and refusals of a cleanup of hand-written
--- sources: what each selection cuts and which forged or stale selection is
--- refused. The transaction around it is in
--- unused_keys_transaction_mutation_contract.lua.
--- ==============================================================================

local MODULE = "settings.engine.migration.unused_keys"
local CODEC = "core.text.engine.toml_codec"
local LOGGER = "core.logger.engine.logger"
local PATH = "/virtual/unused_keys_mutation/config.toml"
local BOM = string.char(0xEF, 0xBB, 0xBF)
local LOST = "the whole-root preview lost its exact source, record or unread ownership"
local SILENT = { warn = function() end }

--- Loads the engine with a silent logger, and other collaborators.
--- @param collaborators table|nil Replacement modules by name.
--- @return table engine
local function load_engine(collaborators)
	local logger = {}
	for _, level in ipairs({ "start", "success", "warn", "error" }) do logger[level] = function() end end
	local replaced = { [MODULE] = false, [LOGGER] = logger }
	for name, value in pairs(collaborators or {}) do replaced[name] = value end
	local saved = {}
	for name, value in pairs(replaced) do
		saved[name] = package.loaded[name] or false
		package.loaded[name] = value or nil
	end
	local ok, module = pcall(require, MODULE)
	for name, value in pairs(saved) do package.loaded[name] = value or nil end
	assert(ok, module)
	return module
end

-- Assigned at registration; readers() reports through it.
local Outdated

local function readers(marks, reports)
	return function(_, mark)
		for _, path in ipairs(marks or {}) do mark((table.unpack or unpack)(path)) end
		for _, path in ipairs(reports or {}) do Outdated.report(path, "retired", SILENT) end
	end
end

local function leaf(section, key, kind) return { section = section, key = key, value = "1", kind = kind or "leaf",
	path = { section, key } } end
local function member(section, key, ...) return { section = section, key = "member", value = "1", kind = "leaf",
	path = { section, key, ... }, inline = { section = section, key = key } } end

--- A whole-root entry naming a table array.
	local function array(...)
		local path = { ... }
		return { section = table.concat(path, ".", 1, #path - 1), key = path[#path], value = "", kind = "leaf", path = path }
	end

local function register_cut_records(helpers, Engine)
	helpers.describe("unused keys removal: cut records", function()
		for _, case in ipairs({
			{ "cuts listed records and counts them, never an absent one",
				"[a]\nx = 1\ny = [\n 1 ]\nz = 3 # kept\n", { leaf("a", "x"), leaf("a", "y"), leaf("a", "gone") },
				"[a]\nz = 3 # kept\n", 2 },
			{ "cuts an unknown section's header once none of its records is left",
				"[a]\nx = 1\n[b]\ny = 1\n", { leaf("a", "x", "section") }, "[b]\ny = 1\n", 1 },
			{ "keeps an unknown section's header while a record is left",
				"[a]\nx = 1\nz = 2\n", { leaf("a", "x", "section") }, "[a]\nz = 2\n", 1 },
			{ "keeps the header of a section a reader knows", "[a]\nx = 1\n", { leaf("a", "x") }, "[a]\n", 1 },
			{ "keeps an unknown header the cleanup emptied nothing under",
				"[a]\n[b]\ny = 1\n", { leaf("a", "x", "section"), leaf("b", "y") }, "[a]\n[b]\n", 1 },
			{ "keeps the comments of an emptied section",
				"[a] # head\n# note\nx = 1\n\n[b]\n", { leaf("a", "x", "section") }, "# note\n\n[b]\n", 1 },
			{ "keeps the byte-order mark when the first line goes",
				BOM .. "[a]\r\nx = 1\r\n# kept\r\n# twice\r\n", { leaf("a", "x", "section") }, BOM .. "# kept\r\n# twice\r\n", 1 },
			{ "leaves the byte-order mark on a kept first line",
				BOM .. "[a]\nx = 1\ny = 2\n", { leaf("a", "x") }, BOM .. "[a]\ny = 2\n", 1 },
			{ "separates a section from a key of the same letters",
				"[a]\nb.c = 1\n[a.b]\nd = 1\n", { leaf("a", "b.c") }, "[a]\n[a.b]\nd = 1\n", 1 },
			{ "cuts nothing for no key", "[a]\nx = 1\n", {}, "[a]\nx = 1\n", 0 },
		}) do
			helpers.it(case[1], function()
				helpers.assert_eq({ Engine.remove_from_source(case[2], case[3]) }, { case[4], case[5] })
			end)
		end

		helpers.it("refuses a source it cannot scan or a result that would not parse", function()
			helpers.assert_eq({ Engine.remove_from_source("[a]\nx = [\n", { leaf("a", "x") }) },
				{ nil, "unterminated TOML assignment" })
			helpers.assert_eq({ Engine.remove_from_source("[a]\nx = 1\nx = 2\n[b]\ny = 1\n", { leaf("b", "y") }) },
				{ nil, "the cleaned content would not parse" })
		end)
	end)
end

local function register_inline_members(helpers, Engine)
	helpers.describe("unused keys removal: inline table members", function()
		for _, case in ipairs({
			{ "rewrites the record in place with its indentation",
				"[a]\n\t t = { x = 1, y = 2 }\nz = 1\n", { member("a", "t", "x") }, "[a]\n\t t = { y = 2 }\nz = 1\n", 1 },
			{ "cuts several members of one record at once",
				"[a]\nt = { x = 1, y = 2, z = { w = 1 } }\n", { member("a", "t", "x"), member("a", "t", "z", "w") },
				"[a]\nt = { y = 2 }\n", 2 },
			{ "rewrites a record of several lines on its first one, with its last ending",
				"[a]\r\nt = { x = \"\"\"\r\n1\"\"\", y = 2 }\nz = 1\r\n", { member("a", "t", "x") }, "[a]\r\nt = { y = 2 }\nz = 1\r\n", 1 },
			{ "cuts the record once no member is left",
				"[a]\nt = { x = { w = 1 } }\nz = 1\n", { member("a", "t", "x", "w") }, "[a]\nz = 1\n", 1 },
			{ "leaves the record's exact bytes when the member is already gone",
				"[a]\nt = {x=1}\n", { member("a", "t", "y") }, "[a]\nt = {x=1}\n", 0 },
			{ "cuts the record itself when it is listed too",
				"[a]\nt = { x = 1, y = 2 }\n", { member("a", "t", "x"), leaf("a", "t") }, "[a]\n", 1 },
			{ "keeps a rewritten record's unknown header",
				"[a]\nt = { x = 1, y = 2 }\nz = 1\n", { member("a", "t", "x"), leaf("a", "z", "section") },
				"[a]\nt = { y = 2 }\n", 2 },
			{ "cuts an unknown header whose rewritten record went whole",
				"[a]\nt = { x = 1 }\nz = 1\n", { member("a", "t", "x"), leaf("a", "z", "section") }, "", 2 },
			{ "rewrites members of two records",
				"[a]\nt = { x = 1, y = 2 }\nu = { x = 3, y = 4 }\n", { member("a", "t", "x"), member("a", "u", "y") },
				"[a]\nt = { y = 2 }\nu = { x = 3 }\n", 2 },
		}) do
			helpers.it(case[1], function()
				helpers.assert_eq({ Engine.remove_from_source(case[2], case[3]) }, { case[4], case[5] })
			end)
		end

		helpers.it("refuses a source whose members cannot be read", function()
			helpers.assert_eq({ Engine.remove_from_source("[a]\nt = { x = 1, y = 2 }\nk = 1\nk = 2\n", { member("a", "t", "x") }) },
				{ nil, "the source would not parse" })
		end)

		helpers.it("copies the value and prunes only the parents it emptied", function()
			local value = { a = { b = { c = 1 }, d = false }, e = { f = { g = 1 } }, s = "text" }
			local reduced, cut = Engine.without_members(value, { "sec", "rec" }, {
				{ "sec", "rec", "a", "b", "c" }, { "sec", "rec", "e", "f", "g" }, { "sec", "rec", "a", "gone" },
				{ "sec", "rec", "s", "deep" }, { "sec", "rec", "s", "deep", "er" }, { "sec", "rec", "none", "x", "y" } })
			helpers.assert_eq({ reduced, cut }, { { a = { d = false }, s = "text" }, 2 })
			helpers.assert_eq(value.a.b.c, 1, "the decoded document is not edited")
			reduced, cut = Engine.without_members(value, { "rec" }, { { "rec", "a", "d" }, { "rec", "s" } })
			helpers.assert_eq({ reduced, cut }, { { a = { b = { c = 1 } }, e = { f = { g = 1 } } }, 2 })
		end)
	end)
end

local function register_array_cuts(helpers, Engine)
		local SOURCE = BOM .. "[[a.rows]]\nk = [\n 1 ]\n[a.rows.sub]\nj = 1\n[a]\nx = 1\n[[a.rows]]\nk = 2\n[[a.rows.inner]]\nk = 3\n"
			.. "[[a.rowsy]]\nk = 4\n[[b.c.rows]]\nk = 5\n[b.c]\ny = 0x10\n"
			.. '["q x"]\nz = 1\n[z]\n[[z.rows]]\nk = 6\n'

		helpers.it("cuts every generation of each array and nothing else", function()
			helpers.assert_eq({ Engine.remove_from_source(SOURCE, { array("a", "rows"), array("b", "c", "rows") }) },
				{ BOM .. "[a]\nx = 1\n[[a.rowsy]]\nk = 4\n[b.c]\ny = 0x10\n"
					.. '["q x"]\nz = 1\n[z]\n[[z.rows]]\nk = 6\n', 2 })
			helpers.assert_eq({ Engine.remove_from_source("# top\n[a]\n[[a.rows]]\nk = 1\n", { array("a", "rows") }) }, { "# top\n[a]\n", 1 })
			helpers.assert_eq({ Engine.remove_from_source(BOM .. "# top\n[a]\n[[a.rows]]\nk = 1\n", { array("a", "rows") }) },
				{ BOM .. "# top\n[a]\n", 1 }, "a kept first line already carries the mark")
		end)

		helpers.it("cuts arrays, leaves and members of one selection together", function()
			helpers.assert_eq({ Engine.remove_from_source("[a]\nx = 1\nt = { u = 1, v = 2 }\n[[a.rows]]\nk = 1\n",
				{ leaf("a", "x"), array("a", "rows"), member("a", "t", "u") }) }, { "[a]\nt = { v = 2 }\n", 3 })
		end)

		helpers.it("treats an entry that names no current outermost array as a record", function()
			for _, entry in ipairs({
				array("a", "rows", "inner"), array("a", "gone"), array("rows"),
				{ section = "a", key = "other", value = "", kind = "leaf", path = { "a", "rows" } },
				{ section = "a", key = "rows", value = "", kind = "leaf" },
			}) do
				if #(entry.path or { 1, 2 }) >= 2 then
					helpers.assert_eq({ Engine.remove_from_source(SOURCE, { entry }) }, { SOURCE, 0 })
				else
					helpers.assert_eq({ Engine.remove_from_source(SOURCE, { entry }) },
						{ nil, "a whole-root request needs its private native preview" })
				end
			end
			local inline = array("a", "rows")
			inline.inline = { section = "a", key = "rows" }
			helpers.assert_eq({ Engine.remove_from_source(SOURCE, { inline }) }, { SOURCE, 0 })
		end)

		helpers.it("passes on why the rest of the selection was refused", function()
			helpers.assert_eq({ Engine.remove_from_source("[a]\n[[a.rows]]\nk = 1\n", { array("a", "rows"), leaf("solo", "") }) },
				{ nil, "a whole-root request needs its private native preview" })
		end)
end

local function register_array_refusals(helpers, Codec)
		--- Removes a.rows, and one more entry, through a codec misreading one of
		--- the two documents.
		local function misread(position, change, other)
			local decodes = 0
			local codec = setmetatable({ decode = function(text)
				decodes = decodes + 1
				if decodes ~= position then return Codec.decode(text) end
				return change(Codec.decode(text))
			end }, { __index = Codec })
			local source = "[[a.rows]]\nk = 1\n[a]\nx = 1\nn = nan\nlist = [1, 2]\nt = { u = 1 }\n"
			return { load_engine({ [CODEC] = codec }).remove_from_source(source, { array("a", "rows"), other }) }
		end

		helpers.it("refuses a document it cannot read before or after the cut", function()
			local refusal = { nil, "the table-array cleanup candidate would not parse" }
			for position = 1, 2 do
				helpers.assert_eq(misread(position, function() return nil end), refusal)
				helpers.assert_eq(misread(position, function() error("decoder failure") end), refusal)
				helpers.assert_eq(misread(position, function() return nil end, leaf("a", "x")), refusal)
			end
		end)

		helpers.it("refuses an array the document does not hold", function()
			local refusal = { nil, "a selected table array is no longer in the source" }
			helpers.assert_eq(misread(1, function(document) document.a.rows = nil; return document end), refusal)
			helpers.assert_eq(misread(1, function(document) document.a = nil; return document end), refusal)
			helpers.assert_eq(misread(1, function(document) document.a = 5; return document end), refusal)
		end)

		helpers.it("refuses a cut that changes any other typed value", function()
			local refusal = { nil, "the table-array cleanup candidate changes another typed value" }
			helpers.assert_eq(misread(3, function(document) return document end),
				{ "[a]\nx = 1\nn = nan\nlist = [1, 2]\nt = { u = 1 }\n", 1 })
			for name, change in pairs({
				type = function(document) document.a.x = "1" end, value = function(document) document.a.x = 2 end,
				lost = function(document) document.a.x = nil end, lost_table = function(document) document.a.t = nil end,
				invented = function(document) document.a.y = false end, nested = function(document) document.a.t.u = 2 end,
				from_nan = function(document) document.a.n = 1 end, to_nan = function(document) document.a.x = 0 / 0 end,
				list = function(document) document.a.list[2] = nil end,
				kept = function(document) document.a.rows = { { k = 1 } } end,
			}) do
				helpers.assert_eq(misread(2, function(document) change(document); return document end), refusal, name)
			end
			if math.type then
				helpers.assert_eq(misread(2, function(document) document.a.x = 1.0; return document end), refusal)
			end
		end)
end

local function register_whole_roots(helpers, Engine, offered)
		local SOURCE = "gone.a = 1\ngone.b = { x = 1 }\n[live]\nx = 1\ny = 2\n[tail]\nz = 0x10\n"
		local collect = readers({ { "live", "x" }, { "tail", "z" } })

		helpers.it("cuts a root with the other entries of its preview", function()
			local keys = offered(Engine, SOURCE, collect)
			helpers.assert_eq(#keys, 2)
			helpers.assert_eq({ Engine.remove_from_source(SOURCE, keys) }, { "[live]\nx = 1\n[tail]\nz = 0x10\n", 2 })
			helpers.assert_eq({ Engine.remove_from_source(SOURCE, { keys[1] }) },
				{ SOURCE:gsub("^gone[^\n]*\ngone[^\n]*\n", ""), 1 })
			local two = "one.a = 1\ntwo.a = 1\n[live]\nx = 1\n"
			helpers.assert_eq({ Engine.remove_from_source(two, offered(Engine, two, collect)) }, { "[live]\nx = 1\n", 2 })
		end)

		helpers.it("refuses a root entry that is not its exact private preview", function()
			for name, change in pairs({
				section = function(entry) entry.section = "live" end, key = function(entry) entry.key = "a" end,
				kind = function(entry) entry.kind = "leaf" end, value = function(entry) entry.value = "{}" end,
				path = function(entry) entry.path = { "gone" } end, extra = function(entry) entry.inline = false end,
				missing = function(entry) entry.value = nil end, metatable = function(entry) setmetatable(entry, {}) end,
				path_metatable = function(entry) setmetatable(entry.path, {}) end,
				path_name = function(entry) entry.path[1] = "live" end, path_longer = function(entry) entry.path[2] = "a" end,
				path_empty = function(entry) entry.path[1] = nil end, path_field = function(entry) entry.path.a = 1 end,
			}) do
				local entry = offered(Engine, SOURCE, collect)[1]
				change(entry)
				helpers.assert_eq({ Engine.remove_from_source(SOURCE, { entry }) }, { nil, LOST }, name)
			end
			local entry = offered(Engine, SOURCE, collect)[1]
			helpers.assert_eq({ Engine.remove_from_source(SOURCE, { entry, entry }) }, { nil, LOST }, "listed twice")
			helpers.assert_eq({ Engine.remove_from_source(SOURCE .. "# later\n", { entry }) }, { nil, LOST }, "another source")
			helpers.assert_eq(select(2, Engine.remove_from_source(SOURCE, { entry })), 1, "the untouched preview still removes")
		end)

		helpers.it("passes on a refusal of the root cut or of what follows it", function()
			local RootCleanup = require("core.text.engine.toml_codec.cleanup_roots")
			local keys, original = offered(Engine, SOURCE, collect), RootCleanup.render
			for _, case in ipairs({ { nil, "root refused", "root refused" },
				{ "[live]\ny = 2\nx = 1\nx = 1\n", 1, "the cleaned content would not parse" } }) do
				RootCleanup.render = function() return case[1], case[2] end
				local ok, content, detail = pcall(Engine.remove_from_source, SOURCE, keys)
				RootCleanup.render = original
				helpers.assert_eq({ ok, content, detail }, { true, nil, case[3] })
			end
		end)

		helpers.it("keeps nothing alive of an abandoned preview", function()
			local held = setmetatable({}, { __mode = "v" })
			do
				local collector = readers({ { "live", "x" }, { "tail", "z" } })
				held[1] = collector
				helpers.assert_eq(#offered(Engine, SOURCE, collector), 2)
			end
			for _ = 1, 4 do collectgarbage("collect") end
			helpers.assert_nil(held[1], "the reader of a dropped preview is released")
		end)

		helpers.it("refuses a hand-made root request", function()
			for _, entry in ipairs({ { section = "gone", key = "", value = "", kind = "section", path = { "gone", "a" } },
				{ section = "gone", key = "a", value = "", kind = "section", path = { "gone" } } }) do
				helpers.assert_eq({ Engine.remove_from_source(SOURCE, { entry }) },
					{ nil, "a whole-root request needs its private native preview" })
			end
			helpers.assert_eq({ Engine.remove_from_source(SOURCE, { { section = "live", key = "y", value = "2", kind = "leaf" } }) },
				{ (SOURCE:gsub("y = 2\n", "")), 1 }, "a record needs no path of its own")
		end)
end

return function(helpers)
	local Codec = require(CODEC)
	Outdated = require("settings.engine.migration.outdated")
	local Engine = load_engine()

	--- The keys one engine offers for a source, whole roots included.
	local function offered(engine, source, collect, path)
		local scan = engine.find({ path = path or PATH, collect = collect, whole_unread_roots = true,
			read = function() return source, "ok" end })
		helpers.assert_eq(scan.status, "ok")
		return scan.keys
	end

	--- The text of an error raised at a line of this contract.
	local function raised_here(action)
		local message = tostring(helpers.assert_throws(action))
		local text = message:match("removal_mutation_contract%.lua:%d+: (.*)$")
		helpers.assert_not_nil(text, "the error names the caller: " .. message)
		return text
	end

	helpers.describe("unused keys removal: cut records", function()
		register_cut_records(helpers, Engine)
	end)
	helpers.describe("unused keys removal: inline table members", function()
		register_inline_members(helpers, Engine)
	end)
	helpers.describe("unused keys removal: whole table arrays", function()
		register_array_cuts(helpers, Engine)
		register_array_refusals(helpers, Codec)
	end)
	helpers.describe("unused keys removal: whole roots", function()
		register_whole_roots(helpers, Engine, offered)
	end)
end
