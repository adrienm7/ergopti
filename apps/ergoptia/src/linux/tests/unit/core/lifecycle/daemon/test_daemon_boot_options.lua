--- tests/unit/core/lifecycle/daemon/test_daemon_boot_options.lua

--- ==============================================================================
--- MODULE: The Command Line And The Refusals It Leads To
--- DESCRIPTION:
--- Each option read wherever it stands, what an unusable keyboard or catalogue
--- folder reports, and to whom.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local helper = {}

local I18N = "core.i18n.engine.i18n"

--- Boots with translations the daemon can optionally load, and maybe a tray.
function helper.reported(facts, body)
	local translations = {}
	local names = facts.adapter == false and {} or { "tray_icon", "menu_builder", "notifier" }
	facts.adapter = nil
	facts.prepare = Optional.with(names, function(world) world.optional[I18N] = translations end)
	World.run(facts, function(world)
		body(world, translations)
	end)
end

helpers.describe("an option on its own", function()
	for _, case in ipairs({
		{ "--config", "/elsewhere", function(world) return world.config_path end },
		{ "--device", "/dev/other", function(world) return world.cb.device end },
		{ "--pointer", "/dev/other", function(world) return world.called("pointer.pin")[1][1] end },
		{ "--layout", "azerty", function(world) return world.cb.layout end },
		{ "--keymap", "/map", function(world) return world.called("layout.refresh")[1][1] end },
	}) do
		helpers.it("takes the value of " .. case[1] .. " as the first and last word", function()
			World.ready({ args = { case[1], case[2] } }, function(world)
				helpers.assert_eq(case[3](world), case[2])
				helpers.assert_eq(world.logged("warn", "Unknown argument"), false)
			end)
		end)
	end

	helpers.it("takes a relative folder name as given", function()
		World.ready({ args = { "--config", "mutated" } }, function(world)
			helpers.assert_eq(world.config_path, "mutated")
		end)
	end)

	helpers.it("takes no value from a word it does not know", function()
		World.ready({ args = { "--frob", "x" } }, function(world)
			helpers.assert_true(world.logged("warn", "Unknown argument '--frob'"))
			helpers.assert_true(world.logged("warn", "Unknown argument 'x'"))
			helpers.assert_eq(world.called("layout.refresh")[1], {})
			helpers.assert_true(world.logged("info", "keymap=server config=default."))
		end)
	end)

	helpers.it("states a missing value without a source position", function()
		World.run({ args = { "--device" } }, function(world)
			helpers.assert_eq(world.crash:find("Missing value for --device", 1, true), 1, world.crash)
		end)
	end)
end)

helpers.describe("who is told of an unusable keyboard", function()
	for _, case in ipairs({
		{ "a missing program", { missing_program = "setfacl" }, "missing program setfacl" },
		{ "an unreadable device", { device_denied = true },
			"/controlled/event0 is not readable (the input group applies from the next session)" },
	}) do
		helpers.it("hands the report of " .. case[1] .. " the tray only with --tray", function()
			for _, tray in ipairs({ true, false }) do
				local facts = { args = { "--device", "/controlled/event0", "--config", "/c", tray and "--tray" or nil } }
				for key, value in pairs(case[2]) do facts[key] = value end
				helper.reported(facts, function(world, translations)
					local report, reason = unpack(world.called("access.report")[1])
					helpers.assert_true(report.i18n == translations, "the translations")
					helpers.assert_true(report.notifier == world.optional["platform.focus.application_notifier"])
					local icon = tray and world.optional["tray.adapters.menu"] or nil
					helpers.assert_true(report.tray == icon, "tray " .. tostring(tray))
					helpers.assert_eq(reason, case[3])
				end)
			end
		end)
	end

	helpers.it("logs why it may not read the device", function()
		helper.reported({ device_denied = true }, function(world)
			helpers.assert_true(world.logged("error",
				"Keyboard device /controlled/event0 exists but this session may not read it."))
		end)
	end)

	helpers.it("prints that no keyboard was found, and shows it in the tray asked for", function()
		helper.reported({ args = { "--tray" }, found_device = false }, function(world, translations)
			helpers.assert_eq(world.called("print")[1][1],
				"Error: no keyboard device detected. Specify one with --device.")
			local report, reason = unpack(world.called("access.report")[1])
			helpers.assert_true(report.i18n == translations)
			helpers.assert_true(report.tray == world.optional["tray.adapters.menu"])
			helpers.assert_eq(reason, "no keyboard device detected")
		end)
		helper.reported({ args = {}, found_device = false }, function(world)
			helpers.assert_eq(world.count("access.report"), 0, "no tray was asked for")
		end)
	end)
end)

helpers.describe("an unusable catalogue folder", function()
	helpers.it("is named without a source position", function()
		for _, case in ipairs({ { "file", nil, "Hotstring catalogue path is not a directory" },
			{ nil, "EACCES", "Hotstring catalogue directory inspection failed: EACCES" } }) do
			World.run({ args = { "--device", "/d" }, prepare = function()
				local real = require("luv")
				package.loaded.luv = setmetatable({ fs_stat = function()
					if case[1] then return { type = case[1] } end
					return nil, "refused", case[2]
				end }, { __index = real })
			end }, function(world)
				helpers.assert_eq(world.crash:find(case[3], 1, true), 1, world.crash)
			end)
		end
	end)
end)

return helper
