--- tests/unit/menu/engine/test_manifest_reader_core_mut.lua

--- ==============================================================================
--- MODULE: Features Manifest Reader Behaviour
--- DESCRIPTION:
--- Loads hand-written generated manifests, and records what each accessor asks
--- of the defaults owner and of the platform hooks, in order.
--- ==============================================================================

local helpers = require("tests.helpers")

local calls = {}
local DEFAULTS_NAME = "settings.engine.publication.defaults"

--- An assertion message, whole: the interpreter may put a position before it.
local function assert_message(err, text)
	helpers.assert_true(err == text or err:sub(-#text - 2) == ": " .. text, err)
end


--- A defaults owner that records its calls and answers a tagged value.
local function fake_defaults()
	local function record(name)
		return function(...)
			calls[#calls + 1] = { name, ... }
			return name .. "!"
		end
	end
	return {
		new = function(manifest)
			calls[#calls + 1] = { "new", manifest.version }
			return {
				default_for = record("default_for"), recommended_for = record("recommended_for"),
				has_default = record("has_default"), document_defaults = record("document_defaults"),
				scopes = record("scopes"), operation = record("operation"),
				scope_operations = record("scope_operations"), scope_inventory = record("scope_inventory"),
				scope_plan = record("scope_plan"), direct_scope_operations = record("direct_scope_operations"),
				direct_scope_plan = record("direct_scope_plan"),
			}
		end,
	}
end

--- Loads a fresh reader core over the fake defaults owner, then restores.
local function load_core()
	local saved_defaults, saved_core = package.loaded[DEFAULTS_NAME], package.loaded["menu.engine.manifest_reader_core"]
	package.loaded[DEFAULTS_NAME], package.loaded["menu.engine.manifest_reader_core"] = fake_defaults(), nil
	local core = require("menu.engine.manifest_reader_core")
	package.loaded[DEFAULTS_NAME], package.loaded["menu.engine.manifest_reader_core"] = saved_defaults, saved_core
	return core
end

local Core = load_core()

local MANIFEST = [[
return {
	version = "9.9.9",
	features = {
		{ path = "a.one", section = "a", default = 1 },
		{ path = "b.two", section = "b", default = 2 },
		{ path = "a.three", section = "a", default = 3 },
	},
	scopes = { main = { name = "main" } },
	unavailable = {
		{ path = "x", reason_key = "why.x" },
		{ path = "y", reason_key = "" },
		{ path = "z" },
		{ path = "w", reason_key = 4 },
		{ path = "v", reason_key = "why.v" },
	},
}
]]

local function write(text)
	local path = os.tmpname()
	local file = assert(io.open(path, "w"))
	file:write(text)
	file:close()
	return path
end

local function logger()
	return { done = function(log, fmt, ...) calls[#calls + 1] = { "log", log, string.format(fmt, ...) } end }
end

--- Builds a reader over `text`; `hooks` adds resolve_path and resolve_scope.
local function build(text, hooks)
	calls = {}
	local path = write(text or MANIFEST)
	local ports = { logger = logger(), log = "reader", manifest_path = path }
	if hooks then
		ports.resolve_path = function(reader, p) calls[#calls + 1] = { "path", reader, p } end
		ports.resolve_scope = function(reader, scope, direct) calls[#calls + 1] = { "scope", reader, scope, direct } end
	end
	local reader = Core.new(ports)
	os.remove(path)
	return reader
end

local function refused(ports)
	local ok, err = pcall(Core.new, ports)
	helpers.assert_eq(ok, false)
	return tostring(err)
end





-- ===============================
-- ===============================
-- ======= 1/ Construction =======
-- ===============================
-- ===============================

helpers.describe("manifest reader core: construction", function()

	helpers.it("requires a logger, a namespace and a path", function()
		local need = "a manifest reader needs a logger, a log namespace and a manifest path"
		assert_message(refused(nil), need)
		helpers.assert_contains(refused({ log = "l", manifest_path = "p" }), need)
		helpers.assert_contains(refused({ logger = {}, manifest_path = "p" }), need)
		helpers.assert_contains(refused({ logger = {}, log = "l" }), need)
		helpers.assert_contains(refused({ logger = "x", log = "l", manifest_path = "p" }), need)
	end)

	helpers.it("requires hooks to be functions", function()
		local base = { logger = logger(), log = "l", manifest_path = "p" }
		base.resolve_path = true
		assert_message(refused(base), "resolve_path must be a function")
		base.resolve_path, base.resolve_scope = nil, "x"
		assert_message(refused(base), "resolve_scope must be a function")
	end)

	helpers.it("fails fast on a missing, raising or malformed manifest", function()
		local err = refused({ logger = logger(), log = "l", manifest_path = "/nonexistent/m.lua" })
		helpers.assert_contains(err, ": [manifest_reader] cannot load generated manifest (")
		helpers.assert_contains(err, "o such file or directory) — run `npm run build:manifest`.")
		for _, text in ipairs({ "error('boom')", "return 5", "return { features = 'x' }", "return {}" }) do
			local path = write(text)
			err = refused({ logger = logger(), log = "l", manifest_path = path })
			helpers.assert_contains(err, ": [manifest_reader] generated manifest did not return a valid table: ", text)
			os.remove(path)
		end
	end)

	helpers.it("logs the version and count once and builds its defaults owner", function()
		build()
		helpers.assert_eq(calls, { { "new", "9.9.9" }, { "log", "reader", "Features manifest loaded (v9.9.9, 3 feature(s))." } })
	end)

	helpers.it("says whether it resolves platform defaults", function()
		helpers.assert_eq(build().resolves_platform_defaults, false)
		helpers.assert_eq(build(nil, true).resolves_platform_defaults, true)
		local path = write(MANIFEST)
		helpers.assert_eq(Core.new({ logger = logger(), log = "l", manifest_path = path,
			resolve_path = function() end }).resolves_platform_defaults, true)
		helpers.assert_eq(Core.new({ logger = logger(), log = "l", manifest_path = path,
			resolve_scope = function() end }).resolves_platform_defaults, true)
		os.remove(path)
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ Accessors =========
-- ==============================
-- ==============================

--- Expected calls of one accessor, with the hook call before the owner call.
local CASES = {
	{ "features", {}, { "path", nil } },
	{ "find_entry_by_path", { "b.two" }, { "path", "b.two" } },
	{ "default_for", { "p" }, { "path", "p" }, { "default_for", "p" } },
	{ "recommended_for", { "p" }, { "path", "p" }, { "recommended_for", "p" } },
	{ "document_defaults", {}, { "path", nil }, { "document_defaults" } },
	{ "sparse_operation", { "p", 4 }, { "path", "p" }, { "operation", "p", 4 } },
	{ "scope_operations", { "s", "clear", "paths", "owners" }, { "scope", "s" },
		{ "scope_operations", "s", "clear", "paths", "owners" } },
	{ "scope_plan", { "s", "clear", "paths", "owners" }, { "scope", "s" },
		{ "scope_plan", "s", "clear", "paths", "owners" } },
	{ "direct_scope_operations", { "s", "clear", "paths", "owners" }, { "scope", "s", true },
		{ "direct_scope_operations", "s", "clear", "paths", "owners" } },
	{ "direct_scope_plan", { "s", "clear", "paths", "owners" }, { "scope", "s", true },
		{ "direct_scope_plan", "s", "clear", "paths", "owners" } },
}

helpers.describe("manifest reader core: accessors", function()
	helpers.it("reads metadata without any hook", function()
		local reader = build(nil, true)
		calls = {}
		helpers.assert_eq(reader.version(), "9.9.9")
		helpers.assert_eq(reader.find_declared_entry_by_path("b.two").default, 2)
		helpers.assert_nil(reader.find_declared_entry_by_path("nope"))
		local section = reader.declared_section_entries("a")
		helpers.assert_eq(#section, 2)
		helpers.assert_eq({ section[1].path, section[2].path }, { "a.one", "a.three" })
		helpers.assert_eq(reader.declared_section_entries("none"), {})
		helpers.assert_eq(reader.scope_declaration("main"), { name = "main" })
		helpers.assert_eq(reader.has_default("a.one"), "has_default!")
		helpers.assert_eq(reader.scopes(), "scopes!")
		helpers.assert_eq(reader.scope_inventory("s", "p", "o"), "scope_inventory!")
		helpers.assert_eq(calls, { { "has_default", "a.one" }, { "scopes" }, { "scope_inventory", "s", "p", "o" } })
	end)

	helpers.it("refuses an unknown scope", function()
		local ok, err = pcall(build().scope_declaration, "other")
		helpers.assert_eq(ok, false)
		assert_message(err, "unknown configuration scope")
	end)

	helpers.it("resolves before reading, with the exact arguments", function()
		for _, case in ipairs(CASES) do
			local reader = build(nil, true)
			calls = {}
			local unpack_args = table.unpack or unpack
			local result = reader[case[1]](unpack_args(case[2]))
			local expected = {}
			local hook = case[3]
			if hook[1] == "path" then expected[1] = { "path", reader, hook[2] }
			else expected[1] = { "scope", reader, hook[2], hook[3] } end
			expected[2] = case[4]
			helpers.assert_eq(#calls, #expected, case[1])
			for index, call in ipairs(expected) do
				helpers.assert_eq(calls[index][1], call[1], case[1])
				if call[1] == "path" or call[1] == "scope" then
					helpers.assert_true(calls[index][2] == reader, case[1])
					helpers.assert_eq(calls[index][3], call[3], case[1])
					helpers.assert_eq(calls[index][4], call[4], case[1])
				else
					helpers.assert_eq(calls[index], call, case[1])
					helpers.assert_eq(result, call[1] .. "!", case[1])
				end
			end
		end
	end)

	helpers.it("answers the manifest rows and entries without hooks", function()
		local reader = build()
		helpers.assert_eq(#reader.features(), 3)
		helpers.assert_eq(reader.find_entry_by_path("a.three").default, 3)
		helpers.assert_eq(reader.default_for("p"), "default_for!")
		helpers.assert_eq(reader.scope_plan("s", "m"), "scope_plan!")
		helpers.assert_eq(reader.direct_scope_plan("s", "m"), "direct_scope_plan!")
	end)

	helpers.it("splits the absences by whether they explain themselves", function()
		local reader = build()
		helpers.assert_eq(#reader.unavailable(), 5)
		local explained, silent = reader.coverage_gaps()
		local function paths(list)
			local out = {}
			for index, entry in ipairs(list) do out[index] = entry.path end
			return out
		end
		helpers.assert_eq(paths(explained), { "x", "v" })
		helpers.assert_eq(paths(silent), { "y", "z", "w" })
		local bare = build("return { version = '1', features = {} }")
		helpers.assert_eq(bare.unavailable(), {})
		helpers.assert_eq({ bare.coverage_gaps() }, { {}, {} })
	end)
end)
