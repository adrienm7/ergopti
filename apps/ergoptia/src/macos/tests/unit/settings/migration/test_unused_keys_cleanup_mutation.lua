--- tests/unit/settings/migration/test_unused_keys_cleanup_mutation.lua

--- ==============================================================================
--- MODULE: Unused Configuration Keys Mutation Guards
--- DESCRIPTION:
--- Reader collection, scan options, warned names and menu wiring of
--- settings/ui/menu/unused_keys_cleanup.lua over recording ports.
--- ==============================================================================

local helpers = require("tests.helpers")

local READERS = { "settings.engine.overrides", "settings.engine.preferences.preferences",
	"shortcuts.engine.tap_keys", "shortcuts.engine.keyboard_shortcuts", "shortcuts.engine.sequences.config" }

local MODULES = { "settings.ui.menu.unused_keys_cleanup", "settings.engine.migration.unused_keys",
	"settings.engine.migration.outdated", "onboarding.ui", "core.fs.adapters.file_system",
	"settings.ui.menu.paths", "settings.ui.cleanup", table.unpack(READERS) }

--- Runs a scenario against a fresh module over recording ports.
--- @param scenario function fn(module, world)
local function with_module(scenario)
	helpers.with_fresh_modules(MODULES, function()
		local world = { marks = {}, finds = {}, reported = {}, already = {}, adopted = {}, opened = {},
			scan = { status = "ok", keys = {} }, adopt_result = true }
		for _, name in ipairs(READERS) do
			package.loaded[name] = { mark_config_reads = function(...)
				world.marks[#world.marks + 1] = { name, table.pack(...) }
			end }
		end
		package.loaded["onboarding.ui"] = { config_values = function(...)
			world.marks[#world.marks + 1] = { "onboarding.ui", table.pack(...) }
		end }
		package.loaded["settings.engine.preferences.preferences"].adopt_cleanup = function(...)
			world.adopted[#world.adopted + 1] = table.pack(...)
			return world.adopt_result
		end
		package.loaded["settings.engine.migration.unused_keys"] = { find = function(options)
			world.finds[#world.finds + 1] = options
			return world.scan
		end }
		package.loaded["settings.engine.migration.outdated"] = {
			collect_reports = function(fn) fn(); return world.already end,
			report = function(path, reason) world.reported[#world.reported + 1] = { path, reason } end,
		}
		package.loaded["core.fs.adapters.file_system"] = { default_adapter = true }
		package.loaded["settings.ui.menu.paths"] = { get = function(key) return "/resolved/" .. key end }
		package.loaded["settings.ui.cleanup"] = { open = function(options)
			world.opened[#world.opened + 1] = options
			return "opened"
		end }
		scenario(require("settings.ui.menu.unused_keys_cleanup"), world)
	end)
end

helpers.describe("unused keys collection", function()
	helpers.it("runs every macOS reader over the decoded file", function()
		with_module(function(M, world)
			local decoded, mark, shapes = { d = 1 }, function() end, { s = 1 }
			M.collect(decoded, mark, shapes)
			local order = {}
			for _, entry in ipairs(world.marks) do order[#order + 1] = entry[1] end
			helpers.assert_eq(order, { "settings.engine.overrides", "settings.engine.preferences.preferences",
				"shortcuts.engine.tap_keys", "shortcuts.engine.keyboard_shortcuts",
				"shortcuts.engine.sequences.config", "onboarding.ui" })
			for _, entry in ipairs(world.marks) do
				local args = entry[2]
				helpers.assert_true(args[1] == decoded and args[2] == mark, entry[1])
				if entry[1] == "settings.engine.preferences.preferences" then
					helpers.assert_true(args[3] == shapes)
					helpers.assert_eq(args.n, 3)
				else
					helpers.assert_eq(args.n, 2)
				end
			end
		end)
	end)

	helpers.it("scans with whole unread roots and the chosen file adapter", function()
		with_module(function(M, world)
			local adapter = { own = true }
			helpers.assert_true(M.find("/p", adapter) == world.scan)
			helpers.assert_true(M.find("/q") == world.scan)
			local first, second = world.finds[1], world.finds[2]
			helpers.assert_eq(first.path, "/p")
			helpers.assert_true(first.collect == M.collect)
			helpers.assert_eq(first.whole_unread_roots, true)
			helpers.assert_true(first.file_adapter == adapter)
			helpers.assert_eq(second.path, "/q")
			helpers.assert_true(second.file_adapter == package.loaded["core.fs.adapters.file_system"])
		end)
	end)
end)

helpers.describe("unused keys warnings", function()
	helpers.it("names each entry no owner already reported, and counts them", function()
		with_module(function(M, world)
			local a, b, c = { path = { "s", "a" } }, { path = { "s", "b" } }, { path = { "top" } }
			world.scan = { status = "ok", keys = { a, b, c } }
			world.already = { ["s.b"] = true }
			local adapter = { own = true }
			helpers.assert_eq(M.warn_unused("/p", adapter), 2)
			helpers.assert_eq(world.reported, {
				{ { "s", "a" }, "no reader of this build uses it" },
				{ { "top" }, "no reader of this build uses it" },
			})
			helpers.assert_true(world.finds[1].file_adapter == adapter)
			helpers.assert_eq(world.finds[1].path, "/p")
		end)
	end)

	helpers.it("names nothing for an unreadable file", function()
		with_module(function(M, world)
			world.scan = { status = "error", keys = { { path = { "a" } } } }
			helpers.assert_eq(M.warn_unused("/p"), 0)
			helpers.assert_eq(world.reported, {})
		end)
	end)
end)

helpers.describe("unused keys menu action", function()
	helpers.it("opens the cleanup page on the resolved config file", function()
		for _, deps in ipairs({ false, "junk" }) do
			with_module(function(M, world)
				helpers.assert_eq(M.run_from_menu(deps or nil), "opened")
				local options = world.opened[1]
				helpers.assert_eq(options.path, "/resolved/ConfigTomlPath")
				helpers.assert_true(options.collect == M.collect)
				helpers.assert_eq(options.whole_unread_roots, true)
				helpers.assert_true(options.file_adapter == package.loaded["core.fs.adapters.file_system"])
				helpers.assert_eq(options.on_removed({ previous = "old", content = "new" }), true)
				helpers.assert_eq(world.adopted, { table.pack("/resolved/ConfigTomlPath", "old", "new") })
			end)
		end
	end)

	helpers.it("prefers the injected seams", function()
		with_module(function(M, world)
			local adapter, adopted = { mine = true }, {}
			local host = { open = function(options) return options end }
			local options = M.run_from_menu({ path = "/given", host = host, file_adapter = adapter,
				preferences = { adopt_cleanup = function(...) adopted[#adopted + 1] = { ... }; return true end } })
			helpers.assert_eq(options.path, "/given")
			helpers.assert_true(options.file_adapter == adapter)
			options.on_removed({ previous = "p", content = "c" })
			helpers.assert_eq(adopted, { { "/given", "p", "c" } })
			helpers.assert_eq(world.adopted, {})
			helpers.assert_eq(world.opened, {})
		end)
	end)

	helpers.it("raises when the preference baseline is not adopted", function()
		for _, answer in ipairs({ false, "yes" }) do
			with_module(function(M, world)
				M.run_from_menu()
				world.adopt_result = answer
				local ok, err = pcall(world.opened[1].on_removed, { previous = "p", content = "c" })
				helpers.assert_eq(ok, false)
				helpers.assert_eq(err, "Preference baseline adoption refused after configuration cleanup")
			end)
		end
	end)
end)
