--- _shared/tests/lua/core_text/toml_source/bom_and_open_contract.lua

--- ==============================================================================
--- MODULE: TOML Source Admission Contract
--- DESCRIPTION:
--- Pins toml_codec/bom.lua, toml_codec/source_open.lua (which stream admits a
--- source) and the toml_codec entry point, on both Lua runners.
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

--- Registers the BOM removal and the entry point.
--- @param helpers table Driver test API.
local function register_text(helpers)
	local Bom = require("core.text.engine.toml_codec.bom")

	helpers.describe("TOML source support: text and entry point", function()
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

		helpers.it("(toml-source-support) the toml_codec entry point is the codec", function()
			helpers.assert_true(require("core.text.engine.toml_codec") == require("core.text.engine.toml_codec.codec"))
		end)
	end)
end

--- Registers which stream admits a source.
--- @param helpers table Driver test API.
local function register_open(helpers)
	helpers.describe("TOML source support: opening", function()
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
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	register_text(helpers)
	register_open(helpers)
end

return M
