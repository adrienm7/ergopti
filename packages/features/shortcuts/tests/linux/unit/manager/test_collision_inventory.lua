--- tests/unit/shortcuts/manager/test_collision_inventory.lua

--- ==============================================================================
--- MODULE: Wrap Symbol Collision Inventory (Linux shortcuts)
--- DESCRIPTION:
--- The frame naming which keys wrap-on-type may consume is given only for an
--- unchanged configuration, and stops being current as soon as anything it was
--- built from changes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.shortcuts.manager.manager_fixture")
local Catalogue = require("tests.unit.shortcuts.manager.catalogue_double")

local ROUTES = "settings.engine.paths"
local ON = "[shortcuts]\nenabled = true\nwrap_text_if_selected = true\n"

--- A persisted manager whose configuration route answers the fixture file.
local function with_inventory(content, body, options)
	options = options or {}
	Fixture.with_config(content, function(path)
		Fixture.with({ init = false, prepare = function(world)
			Catalogue.prepare(world)
			local real = require(ROUTES)
			local routes = {}
			for name, value in pairs(real) do routes[name] = value end
			routes.config = function() return world.route end
			world.route, world.routes = path, routes
			package.loaded[ROUTES] = routes
		end }, function(world, manager)
			manager.init({ persist = options.persist ~= false, config_path = path })
			body(world, manager, path)
		end)
	end)
end

local function claimed(frame)
	local result = {}
	for _, claim in ipairs(frame.claims) do
		result[#result + 1] = table.concat({ claim.kind, claim.binding, claim.key, tostring(claim.mods.shift) }, " ")
	end
	table.sort(result)
	return result
end

local refusals = {
	["the route names another file"] = function(world) world.route = "/elsewhere/config.toml" end,
	["the file cannot be read"] = function(world, path)
		local catalogue = world.on_read
		world.on_read = function(asked)
			if asked == path then return "", "error" end
			return catalogue(asked)
		end
	end,
	["the file is broken now"] = function(_, path) Fixture.write(path, "[shortcuts\n") end,
	["the saved master differs"] = function(_, path) Fixture.write(path, "[shortcuts]\nenabled = false\n") end,
	["the saved wrap switch differs"] = function(_, path)
		Fixture.write(path, "[shortcuts]\nwrap_text_if_selected = false\nenabled = true\n")
	end,
	["the file holds an invalid value"] = function(_, path) Fixture.write(path, "[shortcuts]\nenabled = 4\n") end,
	["the catalogue file changed"] = function(world) world.catalogue = world.catalogue .. " " end,
	["the catalogue moved"] = function(world) world.catalogue_path = "/elsewhere/wrap.json" end,
}

local changes = {
	["the file changes"] = function(_, _, path) Fixture.write(path, ON .. "# edited\n") end,
	["the file is classified otherwise"] = function(world, _, path)
		local catalogue = world.on_read
		world.on_read = function(asked)
			if asked == path then return ON, "absent" end
			return catalogue(asked)
		end
	end,
	["the catalogue changes"] = function(world) world.catalogue = world.catalogue .. " " end,
	["the catalogue cannot be read"] = function(world) world.catalogue_status = "error" end,
	["the catalogue moves"] = function(world) world.catalogue_path = "/elsewhere/wrap.json" end,
	["the route changes"] = function(world) world.route = "/elsewhere/config.toml" end,
	["the shortcuts are switched"] = function(_, manager) manager.set_enabled(true) end,
	["the runtime is held"] = function(_, manager) manager.acquire_configuration({}) end,
	["a pair is edited in place"] = function(_, manager) manager.get_wrap_pairs()["("].right = "]" end,
	["a pair's left is edited"] = function(_, manager) manager.get_wrap_pairs()["("].left = "{" end,
	["a pair gains a field"] = function(_, manager) manager.get_wrap_pairs()["("].extra = true end,
	["a pair gains a metatable"] = function(_, manager) setmetatable(manager.get_wrap_pairs()["("], {}) end,
	["a pair is replaced by text"] = function(_, manager) manager.get_wrap_pairs()["("] = "()" end,
	["a pair is removed"] = function(_, manager) manager.get_wrap_pairs()["("] = nil end,
	["a pair is added"] = function(_, manager) manager.get_wrap_pairs()["<"] = { left = "<", right = ">" } end,
	["the lookup gains a metatable"] = function(_, manager) setmetatable(manager.get_wrap_pairs(), {}) end,
	["the manager is reloaded"] = function() package.loaded[Fixture.MANAGER] = {} end,
	["the manager gains a metatable"] = function(_, manager) setmetatable(manager, {}) end,
	["the route module is replaced"] = function(world)
		package.loaded[ROUTES] = { config = world.routes.config }
	end,
	["the route function is replaced"] = function(world)
		world.routes.config = function() return world.route end
	end,
	["the path module is replaced"] = function(world)
		package.loaded["core.fs.engine.paths"] = { shared = world.paths.shared }
	end,
	["the path resolver is replaced"] = function(world)
		local real = world.paths.shared
		world.paths.shared = function(...) return real(...) end
	end,
	["the writer module is replaced"] = function(world)
		package.loaded["core.text.engine.toml_codec.writer"] = { read_classified = world.writer.read_classified }
	end,
	["the reader is replaced"] = function(world)
		local real = world.writer.read_classified
		world.writer.read_classified = function(...) return real(...) end
	end,
	["the codec module is replaced"] = function()
		local real = require("core.text.engine.toml_codec")
		package.loaded["core.text.engine.toml_codec"] = { decode = real.decode }
	end,
	["the JSON module is replaced"] = function()
		local real = require("core.text.engine.json")
		package.loaded["core.text.engine.json"] = { decode = real.decode }
	end,
	["the text module is replaced"] = function()
		local real = require("core.text.engine.unicode_case")
		package.loaded["core.text.engine.unicode_case"] = { is_single_character = real.is_single_character }
	end,
}
for _, method in ipairs({ "configuration_candidate", "init", "get_wrap_pair", "is_enabled",
	"is_wrap_on_type_enabled", "configuration_admitted", "capture_collision_inventory" }) do
	changes["the manager's " .. method .. " is replaced"] = function(_, manager) manager[method] = function() end end
end

helpers.describe("shortcuts manager: the collision inventory", function()
	helpers.it("claims each one-character symbol, plain and shifted", function()
		with_inventory(ON, function(_, manager, path)
			local frame = manager.capture_collision_inventory()
			helpers.assert_eq(frame.path, path)
			helpers.assert_eq(frame.content, ON)
			helpers.assert_eq(frame.status, "ok")
			local expected = {}
			for _, symbol in ipairs({ "A", "B", "(", ")", "[", "]" }) do
				for _, shift in ipairs({ "false", "true" }) do
					expected[#expected + 1] = "logical wrap_on_type__" .. symbol .. " " .. symbol:lower() .. " " .. shift
				end
			end
			table.sort(expected)
			helpers.assert_eq(claimed(frame), expected)
			helpers.assert_eq(frame.current(), true)
			helpers.assert_eq(frame.sealed(), true)
		end)
	end)

	helpers.it("claims no symbol longer than one character", function()
		with_inventory(ON, function(world, manager)
			helpers.assert_eq(#manager.capture_collision_inventory().claims, 12)
			helpers.assert_true(world.catalogue ~= nil)
		end)
	end)

	for name, content in pairs({
		["the shortcuts are off"] = "[shortcuts]\nenabled = false\n",
		["wrap-on-type is off"] = "[shortcuts]\nenabled = true\nwrap_text_if_selected = false\n",
	}) do
		helpers.it("claims nothing when " .. name, function()
			with_inventory(content, function(_, manager)
				helpers.assert_eq(manager.capture_collision_inventory().claims, {})
			end)
		end)
	end

	helpers.it("serves an absent configuration file", function()
		with_inventory(nil, function(_, manager)
			local frame = manager.capture_collision_inventory()
			helpers.assert_eq(frame.status, "absent")
			helpers.assert_eq(frame.current(), true)
		end)
	end)

	helpers.it("answers nothing before a persisted start, or while held", function()
		Fixture.with({ init = false }, function(_, manager)
			helpers.assert_nil(manager.capture_collision_inventory())
		end)
		with_inventory(ON, function(_, manager)
			helpers.assert_nil(manager.capture_collision_inventory())
		end, { persist = false })
		with_inventory(ON, function(_, manager)
			manager.acquire_configuration({})
			helpers.assert_nil(manager.capture_collision_inventory())
		end)
	end)
end)

helpers.describe("shortcuts manager: a frame refused", function()
	for name, change in pairs(refusals) do
		helpers.it("answers nothing when " .. name, function()
			local content = name == "the file is broken now"
				and ("[shortcuts]\nenabled = " .. tostring(require("menu.engine.manifest_reader")
					.default_for("shortcuts.enabled")) .. "\nwrap_text_if_selected = "
					.. tostring(require("menu.engine.manifest_reader").default_for("shortcuts.wrap_text_if_selected")) .. "\n")
				or ON
			with_inventory(content, function(world, manager, path)
				change(world, path)
				helpers.assert_nil(manager.capture_collision_inventory())
			end)
		end)
	end
end)

helpers.describe("shortcuts manager: a frame no longer current", function()
	for name, change in pairs(changes) do
		helpers.it("is no longer current once " .. name, function()
			with_inventory(ON, function(world, manager, path)
				local frame = manager.capture_collision_inventory()
				change(world, manager, path)
				helpers.assert_eq(frame.current(), false)
			end)
		end)
	end

	for module_name, field in pairs({ ["core.text.engine.toml_codec"] = "decode",
		["core.text.engine.json"] = "decode", ["core.text.engine.unicode_case"] = "is_single_character" }) do
		helpers.it("is unsealed once " .. module_name .. "." .. field .. " is replaced", function()
			with_inventory(ON, function(_, manager)
				local frame = manager.capture_collision_inventory()
				local shared = require(module_name)
				local real = shared[field]
				shared[field] = function(...) return real(...) end
				local sealed, current = frame.sealed(), frame.current()
				shared[field] = real
				helpers.assert_eq({ sealed, current }, { false, false })
			end)
		end)
	end

	helpers.it("answers nothing when the file changes while it is captured", function()
		with_inventory(ON, function(world, manager, path)
			local catalogue, reads = world.on_read, 0
			world.on_read = function(asked)
				if asked ~= path then return catalogue(asked) end
				reads = reads + 1
				return reads == 1 and ON or ON .. "# edited\n", "ok"
			end
			helpers.assert_nil(manager.capture_collision_inventory())
		end)
	end)
end)
