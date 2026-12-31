--- tests/unit/updater/engine/test_release_installer_default_ports.lua

--- ==============================================================================
--- MODULE: Chosen Release Installer Default Ports (macOS)
--- DESCRIPTION:
--- Without a test seam the installer reaches the shell runner, the shared timer
--- scheduler and the process environment, forwarding every value and answer.
--- The staging script is admitted only with its own code-signature exit.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The application's file name comes from the products manifest.
local APP_NAME = require("core.text._generated.repo_paths").products["app.file_stem"]
local Fixture = require("tests.unit.updater.engine.release_installer_fixture")

helpers.describe("release installer: the production ports", function()
	helpers.it("forwards each port to its adapter and returns the adapter's answer", function()
		helpers.with_stub_scope({ "updater.engine.release_installer", "core.process.adapters.shell_runner",
			"core.events.timer_scheduler" }, function()
			local calls = {}
			local function port(name)
				return function(...)
					calls[#calls + 1] = { name, ... }
					return name .. " answer"
				end
			end
			local shell_runner = package.loaded["core.process.adapters.shell_runner"]
			package.loaded["core.process.adapters.shell_runner"] = { run = port("run"), spawn = port("spawn") }
			package.loaded["core.events.timer_scheduler"] = { every = port("every"), cancel = port("cancel") }
			local Installer = require("updater.engine.release_installer")
			helpers.assert_eq(Installer._run("sh", 1), "run answer")
			helpers.assert_eq(Installer._spawn("sh", 2), "spawn answer")
			helpers.assert_eq(Installer._every(3, 4), "every answer")
			helpers.assert_eq(Installer._cancel("poll"), "cancel answer")
			helpers.assert_eq(calls, { { "run", "sh", 1 }, { "spawn", "sh", 2 }, { "every", 3, 4 },
				{ "cancel", "poll" } })
			helpers.assert_true(Installer._getenv == os.getenv)
			package.loaded["core.process.adapters.shell_runner"] = shell_runner
		end)
	end)

	for label, script in pairs({ no_verification = "exit 27\n",
		longer_exit = "codesign --verify \"$1\" || exit 270\n" }) do
		helpers.it("refuses a staging script with another signature exit (" .. label .. ")", function()
			local ok, err = pcall(Fixture.with_installer, { files = { ["release_stage.sh"] = script } },
				function() end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("names no code-signature exit", 1, true) ~= nil, tostring(err))
		end)
	end

	helpers.it("refuses a request its encoder reports as failed, and says so", function()
		Fixture.with_installer({}, function(Installer, world, lines)
			local Codec = require("core.fs.adapters.json_codec")
			local encode = Codec.encode
			Codec.encode = function() return "payload", "half encoded" end
			local ok, started = pcall(Installer.stage, Fixture.asset(), print)
			Codec.encode = encode
			helpers.assert_eq({ ok, started, #world.spawns }, { true, false, 0 })
			Fixture.logged(lines, "error", { "Cannot encode the chosen release download request." })
		end)
	end)

	helpers.it("arms only the staged app itself and logs beside its stage", function()
		Fixture.with_installer({}, function(Installer)
			local logs = {}
			Installer._run = function(_, args)
				logs[#logs + 1] = args[#args]
				return true
			end
			helpers.assert_eq({ Installer.arm_swap("/x/app/Copy" .. APP_NAME .. ".app", print) }, { false, "no verified app" })
			helpers.assert_eq(Installer.arm_swap("/x/app/" .. APP_NAME .. ".app/y/app/" .. APP_NAME .. ".app", print), true)
			helpers.assert_eq(logs, { "/x/app/" .. APP_NAME .. ".app/y/swap.log" })
		end)
	end)
end)
