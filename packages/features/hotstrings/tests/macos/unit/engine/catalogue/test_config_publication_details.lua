--- tests/unit/hotstrings/engine/catalogue/test_config_publication_details.lua

--- ==============================================================================
--- MODULE: Hotstrings Config, Details of a Publication
--- DESCRIPTION:
--- Which lines of the override file a change leaves as written, what a refused
--- publication and a call before the start report, and that two different
--- categories never share one resolved answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.hotstrings.config_reader_doubles")

local NAME = "hotstrings.engine.catalogue.config"

--- Loads the configuration over one override file, recording what it says.
local function fresh(overrides, case)
	local world = { path = os.tmpname(), errors = {}, done = {} }
	local handle = assert(io.open(world.path, "w"))
	handle:write(overrides)
	handle:close()
	local ok, detail = pcall(helpers.with_fresh_modules, { NAME, "core.fs.adapters.file_system",
		"core.logger.engine.logger" }, function()
		package.loaded["core.logger.engine.logger"] = setmetatable({ error = Doubles.collect(world.errors),
			done = Doubles.collect(world.done) }, { __index = function() return function() end end })
		local stub = require("tests.support.file_system_write_stub")
		package.loaded["core.fs.adapters.file_system"] = { read_with_status = stub.read_with_status,
			write_if_unchanged = function(...)
				if world.refuse then return false end
				return stub.write_if_unchanged(...)
			end }
		local Config = require(NAME)
		function world.init()
			return Config.init({ override_path = world.path, base_delay = function() return 0.75 end,
				toml_resolver = function() return nil end })
		end
		case(Config, world)
	end)
	os.remove(world.path)
	if not ok then error(detail, 0) end
end

local function read(path)
	local handle = assert(io.open(path, "r"))
	local content = handle:read("*a")
	handle:close()
	return content
end

helpers.describe("hotstrings config: details of a publication", function()
	helpers.it("leaves an unchanged setting exactly as it was written", function()
		fresh("[rolls]\ncolor = '#abc'\npriority    =    80\n", function(Config, world)
			world.init()
			helpers.assert_eq(Config.set_override("rolls", nil, "show_tooltip", false), true)
			local content = read(world.path)
			helpers.assert_contains(content, "color = '#abc'\n")
			helpers.assert_contains(content, "priority    =    80\n")
			helpers.assert_contains(content, "show_tooltip = false")
		end)
	end)

	helpers.it("says the override file could not be committed", function()
		fresh("", function(Config, world)
			world.init()
			world.refuse = true
			helpers.assert_eq(Config.set_override("rolls", nil, "color", "#111111"), false)
			helpers.assert_contains(table.concat(world.errors, "\n"),
				"Failed to commit override file against its loaded source snapshot.")
		end)
	end)

	helpers.it("keeps the answers of two identifiers apart", function()
		fresh('[rolls.ct]\ncolor = "#123456"\n', function(Config, world)
			world.init()
			helpers.assert_eq(Config.resolve("rolls", "ct").color, "#123456")
			local other = Config.resolve("rollsct")
			helpers.assert_true(other.color ~= "#123456", "another category has its own answer")
			helpers.assert_eq(other.has_override, false)
		end)
	end)

	helpers.it("names the reading asked before the start", function()
		fresh("", function(Config, world)
			Config.get_toml_defaults("rolls")
			helpers.assert_contains(world.errors[1], "'get_toml_defaults' called before M.init()")
		end)
	end)

	helpers.it("reports the shared defaults it loaded", function()
		fresh("", function(Config, world)
			helpers.assert_contains(table.concat(world.done, "\n"), "Shared hotstring defaults loaded (delay=")
		end)
	end)
end)
