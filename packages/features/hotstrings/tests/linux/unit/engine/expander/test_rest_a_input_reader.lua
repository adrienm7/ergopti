--- tests/unit/hotstrings/engine/expander/test_rest_a_input_reader.lua

--- ==============================================================================
--- MODULE: Where the keycode tables come from (Linux)
--- DESCRIPTION:
--- The reader takes its tables from the shared folder the path resolver names,
--- logs under its own name, refuses a loader or decoder that is not a module,
--- and gives no character when no table at all is known.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local ScratchPath = require("tests.lua.core.scratch_path")

local MODULE = "hotstrings.engine.input_reader"
local EVDEV = "platform.input.keycodes.evdev"
local JSON = "core.text.engine.json"
local PATHS = "core.fs.engine.paths"
local KEY_A = 30

--- Loads a private reader with one dependency replaced.
--- @return boolean ok
--- @return any reader The module, or the refusal.
--- @return table lines Logged lines.
local function load_with(dependency_name, dependency)
	local own = package.loaded[MODULE]
	local ok, result
	local lines = Seams.logs(function()
		ok, result = pcall(helpers.load_module_with_dependency, MODULE, dependency_name, dependency)
	end)
	package.loaded[MODULE] = own
	return ok, result, lines
end

--- A value that answers like a module table without being one.
local function lookalike(members)
	local proxy = newproxy(true)
	getmetatable(proxy).__index = members
	return proxy
end

helpers.describe("the source of the keycode tables (linux-input-reader)", function()
	helpers.it("reads them below the shared folder the resolver names", function()
		local dir = ScratchPath.new("rest_a_keycodes")
		local folder = dir .. "/layouts/data/keycodes"
		assert(os.execute("mkdir -p '" .. folder .. "'"))
		local fh = assert(io.open(folder .. "/evdev.json", "w"))
		fh:write('{"layouts":{"qwerty":{"unshifted":{"30":"z"},"shifted":{"30":"Z"}}}}')
		assert(fh:close())
		local real = require(PATHS)
		local ok, reader = load_with(PATHS,
			setmetatable({ shared_root = function() return dir end }, { __index = real }))
		os.execute("rm -rf '" .. dir .. "'")
		helpers.assert_true(ok, tostring(reader))
		helpers.assert_eq(reader.resolve_char(KEY_A, "qwerty", false), "z")
		helpers.assert_eq(reader.resolve_char(KEY_A, "qwerty", true), "Z")
	end)

	helpers.it("logs under its own name", function()
		local own = package.loaded[MODULE]
		local tags = Seams.tags(function() helpers.fresh_module(MODULE) end)
		package.loaded[MODULE] = own
		helpers.assert_eq(tags, { "hotstrings.engine.input_reader" })
	end)

	helpers.it("takes no tables from a loader that is not a module", function()
		local ok, problem, lines = load_with(EVDEV,
			lookalike({ load = function() return { qwerty = { unshifted = {}, shifted = {} } } end }))
		helpers.assert_true(not ok)
		helpers.assert_contains(tostring(problem), "single source")
		helpers.assert_contains(Seams.level(lines, "error")[1], "platform.input.keycodes.evdev module unavailable")
	end)

	helpers.it("takes no decoder that is not a module or cannot decode", function()
		local real = require(JSON)
		for name, broken in pairs({ lookalike = lookalike({ decode = real.decode }), empty = {} }) do
			local ok, _, lines = load_with(JSON, broken)
			helpers.assert_true(not ok, name)
			helpers.assert_contains(Seams.level(lines, "error")[1], "no JSON decoder available", name)
		end
	end)

	helpers.it("gives no character when neither the layout nor qwerty has a table", function()
		local ok, reader = load_with(EVDEV, { load = function() return {} end })
		helpers.assert_true(ok, tostring(reader))
		helpers.assert_nil(reader.resolve_char(KEY_A, "bepo", false))
	end)
end)

return helpers
