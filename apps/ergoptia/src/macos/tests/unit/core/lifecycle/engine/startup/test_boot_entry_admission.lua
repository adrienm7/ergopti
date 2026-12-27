--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_admission.lua

--- ==============================================================================
--- MODULE: Boot Admission Tests
--- DESCRIPTION:
--- What the entry point does before it may touch anything: the guarded re-run,
--- the log privacy, the instance admission and the legacy folder move. A refused
--- process must leave no trace beyond its refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local ADMISSION = "core.lifecycle.engine.reload.instance_admission"
local LOGGER = "core.logger.engine.logger"

--- A boot the admission refuses, with its verdicts.
local function refused(options)
	options = options or {}
	return World.booted({ modules = {
		[ADMISSION] = {
			decide = function() return "stray" end,
			may_exit_process = function() return options.may_exit == true end,
			shows_dialog = function() return options.dialog == true end,
		},
		["core.i18n.engine.i18n"] = options.i18n,
	} })
end

--- Nothing that arms input or writes a setting ran.
local function assert_no_driver(world)
	for _, what in ipairs({ "core.fs.adapters.storage.set", "shortcuts.engine.start",
		"keyboard.engine.init", "menu.ui.start", "core.fs.adapters.storage.migrate_legacy_namespace" }) do
		helpers.assert_eq(world:called(what), false, what .. " must not run")
	end
end

helpers.describe("boot entry: the guarded re-run", function()
	helpers.it("hands an unguarded start to the boot guard with its own path, and does nothing else", function()
		local world = World.booted({ unguarded = true })
		local runs = world:calls("boot_guard.run")
		helpers.assert_eq(#runs, 1)
		helpers.assert_eq(runs[1][1], world.entry)
		helpers.assert_eq(#world:calls("require"), 0, "the outer run must load no module")
		helpers.assert_eq(#world.logs, 0)
	end)
end)

helpers.describe("boot entry: log privacy", function()
	helpers.it("stops with exit 1 and a fatal report when privacy is not admitted", function()
		local world = World.booted({ modules = { [LOGGER] = {
			initialize_privacy = function() error("bad policy") end,
		} } })
		helpers.assert_eq(world.exits[1], 1)
		local report = world:calls("diagnostics.adapters.boot_fatal.report")[1]
		helpers.assert_eq(report[1], "logger_privacy")
		helpers.assert_eq(report[2], "Canonical log privacy admission refused.")
		helpers.assert_true(world:called("print"), "the refusal is also printed")
		assert_no_driver(world)
		helpers.assert_eq(world.loaded["core.fs.adapters.storage"], nil)
	end)

	helpers.it("still stops with exit 1 when the fatal reporter itself raises", function()
		local world = World.booted({
			modules = { [LOGGER] = { initialize_privacy = function() error("bad policy") end } },
			refuse = { ["diagnostics.adapters.boot_fatal"] = true },
		})
		helpers.assert_eq(world.exits[1], 1)
		assert_no_driver(world)
	end)
end)

-- The refusal line said « unknown » for a launcher that answered « not running »:
-- the two answers call for different repairs
helpers.describe("boot entry: instance admission", function()
	helpers.it("admits the packaged runtime to the decision with the logger authority", function()
		local world = World.booted()
		local decided = world:calls(ADMISSION .. ".decide")[1]
		helpers.assert_eq(decided[1], "managed")
		helpers.assert_eq(decided[2], true, "an installed app is a packaged runtime")
	end)

	helpers.it("treats a source checkout as not packaged", function()
		local world = World.booted({ modules = { ["updater.engine"] = {
			is_local_source = function() return true end,
		} } })
		helpers.assert_eq(world:calls(ADMISSION .. ".decide")[1][2], false)
	end)

	helpers.it("treats an unanswerable identity as foreign and says why", function()
		local world = World.booted({ modules = { ["updater.engine"] = {
			is_local_source = function() error("no bundle") end,
		} } })
		helpers.assert_eq(world:calls(ADMISSION .. ".decide")[1][2], false)
		helpers.assert_true(world:logged("error", "treating this Hammerspoon as foreign") ~= nil)
		helpers.assert_true(world:logged("error", "no bundle") ~= nil)
	end)

	helpers.it("exits 0 before any module starts when the stray process may be ended", function()
		local world = refused({ may_exit = true })
		helpers.assert_eq(#world.exits, 1)
		helpers.assert_eq(world.exits[1], 0)
		helpers.assert_true(world:called("core.events.timer_scheduler.cancelAll"))
		local journal = world:calls("core.logger.adapters.boot_journal.append")[1]
		helpers.assert_eq(journal[1], "WARNING")
		helpers.assert_eq(journal[2], "Stray Ergopti runtime refused before boot: pid 1234.")
		helpers.assert_true(world:logged("warn", "Refusing a second Ergopti runtime") ~= nil)
		helpers.assert_eq(#world.dialogs, 0)
		assert_no_driver(world)
	end)

	helpers.it("names the launcher as running, gone or unknown in the refusal", function()
		local function launcher_of(lookup)
			local world = World.booted({ modules = {
				[ADMISSION] = { decide = function() return "stray" end },
				["platform.focus.running_application"] = { by_bundle_id = lookup },
			} })
			local described = world:calls(ADMISSION .. ".describe")[1][1]
			helpers.assert_eq(described.pid, 1234)
			helpers.assert_eq(described.bundle_id, "fr.probe.driver")
			helpers.assert_eq(described.bundle_path, "/Applications/Probe.app")
			return described.launcher_running,
				world:calls("platform.focus.running_application.by_bundle_id")[1]
		end
		local running, asked = launcher_of(function() return {} end)
		helpers.assert_eq(running, true)
		helpers.assert_eq(asked[1], "fr.probe.launcher")
		helpers.assert_eq((launcher_of(function() return nil end)), false)
		helpers.assert_eq((launcher_of(function() error("no API") end)), "unknown")
	end)
end)

helpers.describe("boot entry: a refused foreign Hammerspoon", function()
	helpers.it("keeps a foreign Hammerspoon running without the driver, telling the user", function()
		local world = refused({ dialog = true })
		helpers.assert_eq(#world.exits, 0)
		helpers.assert_eq(#world.dialogs, 1)
		helpers.assert_eq(world.dialogs[1].title, "i18n:launcher.fatal.title")
		helpers.assert_eq(world.dialogs[1].text, "i18n:startup.native_logger_unavailable")
		helpers.assert_eq(world.dialogs[1].button, "i18n:common.ok")
		helpers.assert_true(world:called("core.i18n.engine.i18n.init"))
		helpers.assert_true(world:logged("warn", "keeps running without the driver") ~= nil)
		assert_no_driver(world)
	end)

	helpers.it("says nothing when the decision asks for no dialog", function()
		local world = refused({ dialog = false })
		helpers.assert_eq(#world.dialogs, 0)
		helpers.assert_eq(#world.exits, 0)
		assert_no_driver(world)
	end)

	helpers.it("logs a dialog that cannot be shown instead of failing", function()
		local world = refused({ dialog = true, i18n = { init = function() error("no catalogue") end } })
		helpers.assert_eq(#world.dialogs, 0)
		helpers.assert_true(world:logged("error", "refusal dialog could not be shown") ~= nil)
	end)

	helpers.it("reports timers it could not cancel and still refuses", function()
		local world = World.booted({ modules = {
			[ADMISSION] = { decide = function() return "stray" end,
				may_exit_process = function() return true end },
			["core.events.timer_scheduler"] = { cancelAll = function() error("stuck timer") end },
		} })
		helpers.assert_true(world:logged("error", "could not cancel its timers") ~= nil)
		helpers.assert_eq(world.exits[1], 0)
	end)
end)

helpers.describe("boot entry: legacy folders and settings namespace", function()
	local MIGRATION = "core.fs.adapters.legacy_folder_migration"

	helpers.it("stops the boot when a legacy folder could not be moved", function()
		local world = World.booted({ modules = { [MIGRATION] = {
			run = function() return "refused" end,
			stop_on_failure = function(outcome) return outcome == "refused" end,
		} } })
		helpers.assert_true(world:logged("error", "a legacy folder could not be moved") ~= nil)
		helpers.assert_eq(#world.exits, 0)
		assert_no_driver(world)
	end)

	helpers.it("moves the folders after the admission and before any setting is written", function()
		local world = World.booted()
		helpers.assert_true(world:position(ADMISSION .. ".decide") < world:position(MIGRATION .. ".run"))
		helpers.assert_true(world:position(MIGRATION .. ".run")
			< world:position("core.fs.adapters.storage.migrate_legacy_namespace"))
	end)

	helpers.it("reports an uncommitted settings migration and boots on", function()
		local world = World.booted({ modules = { ["core.fs.adapters.storage"] = {
			get = function() return nil end,
			migrate_legacy_namespace = function() return false end,
		} } })
		helpers.assert_true(world:logged("error", "namespace migration did not commit") ~= nil)
		helpers.assert_true(world:called("menu.ui.start"))
	end)

	helpers.it("warns when each require keeps its wrapper cost", function()
		local world = World.booted({ modules = { ["core.lifecycle.engine.direct_require"] = {
			install = function() return false end,
		} } })
		helpers.assert_true(world:logged("warn", "no rawrequire") ~= nil)
		helpers.assert_eq(World.booted():logged("warn", "no rawrequire"), nil)
	end)
end)
