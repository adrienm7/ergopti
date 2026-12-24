--- _shared/tests/lua/core_text/toml_source_support_contract.lua

--- ==============================================================================
--- MODULE: TOML Source Support Contract
--- DESCRIPTION:
--- Pins the small owners under the codec: toml_codec/bom.lua,
--- toml_codec/source_memo.lua (which texts are built again and what a caller
--- receives), toml_codec/source_open.lua (which stream admits a source) and the
--- toml_codec entry point.
--- ==============================================================================

local M = {}

local OPEN_MODULE = "core.text.engine.toml_codec.source_open"
local NATIVE_MODULE = "core.fs.engine.regular_file_reader"
local LOADER_MODULE = "core.lifecycle.engine.literal_module_loader"

--- Loads a private source_open while loader and native reader are stand-ins,
--- runs use, then restores the module cache and package.searchpath.
--- @param doubles table { loader = table|nil, native = table|nil, searchpath = function|nil }.
--- @param use function use(module).
local function with_source_open(doubles, use)
	local names = { OPEN_MODULE, NATIVE_MODULE, LOADER_MODULE }
	local saved, saved_searchpath = {}, package.searchpath
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	package.loaded[OPEN_MODULE] = nil
	package.loaded[NATIVE_MODULE] = doubles.native
	package.loaded[LOADER_MODULE] = doubles.loader
	if doubles.searchpath then package.searchpath = doubles.searchpath end
	local ok, failure = pcall(function()
		local module = require(OPEN_MODULE)
		package.searchpath = saved_searchpath
		use(module)
	end)
	package.searchpath = saved_searchpath
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	assert(ok, failure)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	local Bom = require("core.text.engine.toml_codec.bom")
	local SourceMemo = require("core.text.engine.toml_codec.source_memo")

	--- A memo and a build function counting its runs per text.
	local function counted(capacity)
		local memo, builds = SourceMemo.new(capacity), {}
		local function fetch(content, variant)
			return memo.fetch(content, variant or false, function()
				builds[content] = (builds[content] or 0) + 1
				return { text = content, variant = variant or false }
			end)
		end
		return fetch, builds, memo
	end

	helpers.describe("TOML source support", function()
		helpers.it("(toml-source-support) removes one BOM, only from the start", function()
			local mark = "\239\187\191"
			local rows = {
				{ mark .. "a = 1", "a = 1" }, { mark, "" }, { mark .. mark .. "a", mark .. "a" },
				{ "a" .. mark, "a" .. mark }, { " " .. mark, " " .. mark }, { "\239\187", "\239\187" },
				{ "\239\187\190x", "\239\187\190x" }, { "abcd", "abcd" }, { "", "" },
			}
			for _, row in ipairs(rows) do helpers.assert_eq(Bom.strip_prefix(row[1]), row[2]) end
			local other = {}
			helpers.assert_true(Bom.strip_prefix(other) == other, "a non-text passes through")
			helpers.assert_eq(Bom.strip_prefix(5), 5)
			helpers.assert_nil(Bom.strip_prefix(nil))
		end)

		helpers.it("(toml-source-support) a memo capacity is a positive integer", function()
			for _, capacity in ipairs({ 0, -1, 1.5, "2", false }) do
				local ok, failure = pcall(SourceMemo.new, capacity)
				helpers.assert_eq(ok, false, tostring(capacity))
				helpers.assert_contains(tostring(failure), "capacity must be a positive integer")
			end
			local ok, failure = pcall(SourceMemo.new)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "capacity must be a positive integer")
			helpers.assert_eq(type(SourceMemo.new(1).fetch), "function")
		end)

		helpers.it("(toml-source-support) a text and variant are built once", function()
			local fetch, builds = counted(8)
			helpers.assert_eq(fetch("a"), { text = "a", variant = false })
			helpers.assert_eq(fetch("a"), { text = "a", variant = false })
			helpers.assert_eq(builds.a, 1)
			helpers.assert_eq(fetch("b").text, "b", "another text is its own entry")
			helpers.assert_eq(fetch("a", "other").variant, "other", "another variant is its own entry")
			helpers.assert_eq(fetch("a").variant, false)
			helpers.assert_eq(fetch("a", "other").variant, "other")
			helpers.assert_eq(builds.a, 2)
			helpers.assert_eq(builds.b, 1)
		end)

		helpers.it("(toml-source-support) keeps the newest texts, up to its capacity", function()
			local fetch, builds = counted(2)
			fetch("a"); fetch("b")
			fetch("a") -- now newer than b
			fetch("c") -- drops b
			fetch("a"); fetch("c")
			helpers.assert_eq(builds, { a = 1, b = 1, c = 1 })
			fetch("b") -- drops a
			helpers.assert_eq(builds.b, 2)
			fetch("c")
			helpers.assert_eq(builds.c, 1)
			fetch("a")
			helpers.assert_eq(builds.a, 2)

			local one, single = counted(1)
			one("a"); one("a"); one("b"); one("a")
			helpers.assert_eq(single, { a = 2, b = 1 })
		end)

		helpers.it("(toml-source-support) a refusal returns its detail and is built again", function()
			local memo, runs = SourceMemo.new(1), 0
			memo.fetch("kept", false, function() return "value" end)
			local function refuse() runs = runs + 1; return nil, "line 3" end
			for _ = 1, 2 do
				local value, detail = memo.fetch("bad", false, refuse)
				helpers.assert_nil(value)
				helpers.assert_eq(detail, "line 3")
			end
			helpers.assert_eq(runs, 2)
			helpers.assert_eq(memo.fetch("kept", false, function() return "rebuilt" end), "value",
				"a refusal takes no slot")
		end)

		helpers.it("(toml-source-support) false is a result, not a refusal", function()
			local memo, runs = SourceMemo.new(1), 0
			local function build() runs = runs + 1; return false, "ignored" end
			helpers.assert_eq(memo.fetch("a", false, build), false)
			helpers.assert_eq(memo.fetch("a", false, build), false)
			helpers.assert_eq(runs, 1)
			helpers.assert_eq(select("#", memo.fetch("a", false, build)), 1)
		end)

		helpers.it("(toml-source-support) every caller gets its own copy of the whole graph", function()
			local memo = SourceMemo.new(1)
			local shared, key = { "s" }, { "k" }
			local built = { left = shared, right = shared, receipts = { [key] = "r" }, key = key }
			built.self = built
			local function build() return built end
			local first = memo.fetch("a", false, build)
			local second = memo.fetch("a", false, build)
			for _, copy in ipairs({ first, second }) do
				helpers.assert_true(copy ~= built and copy.left ~= shared and copy.key ~= key, "a private copy")
				helpers.assert_true(copy.left == copy.right, "shared tables stay shared")
				helpers.assert_true(copy.self == copy, "a cycle stays a cycle")
				helpers.assert_eq(copy.receipts[copy.key], "r", "a receipt keyed by a table names the copy's table")
				helpers.assert_eq(copy.left, { "s" })
				helpers.assert_eq(copy.key, { "k" })
			end
			helpers.assert_true(first ~= second and first.left ~= second.left)
			first.left[1] = "changed"
			helpers.assert_eq(second.left[1], "s")
			helpers.assert_eq(memo.fetch("a", false, build).left[1], "s")
		end)

		helpers.it("(toml-source-support) a driver's native reader admits the source", function()
			local asked, opened = nil, nil
			with_source_open({
				loader = { searchpath = function(name, path) asked = { name, path }; return "/x.lua" end },
				native = { open_source = function(path) opened = path; return nil, "refused", 40 end },
			}, function(SourceOpen)
				local stream, detail, errno = SourceOpen.open("/c/config.toml")
				helpers.assert_nil(stream)
				helpers.assert_eq(detail, "refused")
				helpers.assert_eq(errno, 40)
				helpers.assert_eq(opened, "/c/config.toml")
			end)
			helpers.assert_eq(asked, { NATIVE_MODULE, package.path })
		end)

		helpers.it("(toml-source-support) a driver without one reads a stdio stream", function()
			local file = os.tmpname()
			local handle = assert(io.open(file, "wb"))
			assert(handle:write("a = 1\n"))
			assert(handle:close())
			local asked = nil
			local ok, failure = pcall(with_source_open, {
				searchpath = function(name) asked = name; return nil end,
				native = { open_source = function() error("the native reader must not be used") end },
			}, function(SourceOpen)
				local stream = SourceOpen.open(file)
				helpers.assert_eq(stream:read("*a"), "a = 1\n")
				stream:close()
				local missing, detail, errno = SourceOpen.open(file .. ".absent")
				helpers.assert_nil(missing)
				helpers.assert_contains(detail, file .. ".absent")
				helpers.assert_eq(errno, 2, "errno 2 proves absence")
				helpers.assert_nil(io.open(file .. ".absent", "r"), "reading never creates the source")
			end)
			os.remove(file)
			assert(ok, failure)
			helpers.assert_eq(asked, NATIVE_MODULE)
		end)

		helpers.it("(toml-source-support) the toml_codec entry point is the codec", function()
			helpers.assert_true(require("core.text.engine.toml_codec") == require("core.text.engine.toml_codec.codec"))
		end)
	end)
end

return M
