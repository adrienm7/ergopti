--- tests/unit/hotstrings/engine/dynamic/test_scope_menu.lua

--- ==============================================================================
--- MODULE: Dynamic Bulk Selection From The Menu (Linux)
--- DESCRIPTION:
--- The menu's request: the file it writes and backs up, the refusal it logs,
--- the retry of a pending restoration before a new selection, and the pending
--- answer the daemon's Quit asks for.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local World = require("tests.support.hotstrings.dynamic_scope_world")
local Codec = require("core.text.engine.toml_codec")

--- Runs `body(Scope, world, dynamic, config, path, directory)` with a fresh module.
local function with_menu(body)
	World.in_folder(function(directory)
		local world = {}
		local config, preferences, dynamic = World.owners(world)
		local path = directory .. "/config.toml"
		World.write(path, "[hotstrings]\nenabled = false\n")
		local previous = package.loaded["hotstrings.engine.dynamic.scope"]
		package.loaded["hotstrings.engine.dynamic.scope"] = nil
		local ok, failure = pcall(Seams.with_modules, {
			["settings.engine.paths"] = { config = function(name) return directory .. "/" .. name end },
			["hotstrings.engine.matcher.preferences"] = preferences,
			["hotstrings.engine.catalogue.config"] = config,
		}, function()
			body(require("hotstrings.engine.dynamic.scope"), world, dynamic, config, path, directory)
		end)
		package.loaded["hotstrings.engine.dynamic.scope"] = previous
		if not ok then error(failure, 0) end
	end)
end

--- The backups a selection left in a folder.
local function backups(directory)
	local names = {}
	local uv = require("luv")
	local handle = assert(uv.fs_scandir(directory))
	while true do
		local name = uv.fs_scandir_next(handle)
		if not name then break end
		if name:find("%.bak$") then names[#names + 1] = name end
	end
	table.sort(names)
	return names
end

helpers.describe("dynamic bulk selection from the menu", function()
	helpers.it("writes config.toml through the daemon's owners and backs it up", function()
		with_menu(function(Scope, world, dynamic, _, path, directory)
			local lines = Seams.logs(function() helpers.assert_eq({ Scope.apply(true, dynamic) }, { true }) end)
			helpers.assert_eq(Seams.level(lines, "error"), {})
			helpers.assert_eq(Codec.decode(World.read(path)).hotstrings.dynamic.enabled, true)
			helpers.assert_eq(World.count(world, "config.acquire"), 1, "the catalogue's own owner")
			helpers.assert_eq({ Scope.apply(false, dynamic) }, { true })
			local names = backups(directory)
			helpers.assert_eq(#names, 2, "each selection keeps its own backup")
			local stamp = "^config%.toml%.dynamic%-%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d%-"
			helpers.assert_true(names[1]:match(stamp .. "[12]%.bak$") ~= nil, names[1])
			helpers.assert_true(names[2]:match(stamp .. "[12]%.bak$") ~= nil, names[2])
		end)
	end)

	helpers.it("uses the configuration owner it is given", function()
		with_menu(function(Scope, world, dynamic, config)
			local asked = 0
			local given = {}
			for key, value in pairs(config) do given[key] = value end
			given.acquire = function() asked = asked + 1; return false end
			local committed, detail
			local lines = Seams.logs(function() committed, detail = Scope.apply(true, dynamic, given) end)
			helpers.assert_eq(Seams.tags(function() Scope.apply(true, dynamic, given) end),
				{ "hotstrings.engine.dynamic.scope" })
			helpers.assert_eq(asked, 2)
			helpers.assert_eq({ committed, detail }, { false, "hotstring configuration is already owned" })
			helpers.assert_eq(World.count(world, "config.acquire"), 0)
			helpers.assert_eq(Seams.level(lines, "error"),
				{ "Dynamic bulk selection refused: hotstring configuration is already owned." })
		end)
	end)

	helpers.it("refuses a posture that is no boolean", function()
		with_menu(function(Scope, world, dynamic)
			local lines = Seams.logs(function()
				helpers.assert_eq({ Scope.apply("on", dynamic) }, { false, "invalid dynamic bulk posture" })
			end)
			helpers.assert_eq({ world.calls, lines }, { {}, {} })
		end)
	end)

	helpers.it("finishes a pending restoration before the next selection", function()
		with_menu(function(Scope, world, dynamic)
			local Registry = require("settings.engine.scope.registry")
			local function listed()
				for _, name in ipairs(Registry.pending_names()) do
					if name == "dynamic_hotstrings_scope" then return true end
				end
				return false
			end
			helpers.assert_eq(listed(), false)
			world.adopted, world.preferences_restored = false, false
			Seams.logs(function() Scope.apply(true, dynamic) end)
			helpers.assert_eq(listed(), true, "Quit waits for the restoration")
			helpers.assert_eq({ Scope.apply(true, dynamic) }, { false, "dynamic rollback is pending" })
			helpers.assert_eq({ Scope.apply("on", dynamic) }, { false, "invalid dynamic bulk posture" })
			world.adopted, world.preferences_restored = true, true
			helpers.assert_eq({ Scope.apply(true, dynamic) }, { true })
			helpers.assert_eq(listed(), false)
		end)
	end)
end)
