--- tests/unit/updater/engine/test_release_swap_script_successor.lua

--- ==============================================================================
--- MODULE: Release Swap Successor Handling (macOS)
--- DESCRIPTION:
--- The boot report the swap waits for, the folder it leaves behind, and the
--- processes of a build that did not start that it stops before restoring.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The application's file name comes from the products manifest.
local APP_NAME = require("core.text._generated.repo_paths").products["app.file_stem"]
local World = require("tests.unit.updater.engine.release_swap_world")

local swap, printed = World.swap, World.printed

--- Starts one detached shell program; returns its pid.
local function start(program)
	local pipe = assert(io.popen("sh -c '" .. program .. "' >/dev/null 2>&1 & echo $!"))
	local pid = assert(pipe:read("*l"))
	pipe:close()
	return pid
end

--- Whether a process still runs (an unreaped zombie does not).
local function alive(pid)
	return World.sh("kill -0 " .. pid .. " && ! grep -q '^State:.*Z' /proc/" .. pid .. "/status 2>/dev/null") == 0
end

--- Runs a case while one long sleeper lives.
local function with_sleeper(case)
	local pid = start("sleep 30")
	local ok, err = pcall(case, pid)
	World.sh("kill " .. pid)
	if not ok then error(err, 0) end
end

helpers.describe("release swap: the boot report", function()
	helpers.it("says it installed, saw a healthy start and leaves no report folder", function()
		with_sleeper(function(pid)
			swap({ report = pid }, function(result, world)
				helpers.assert_eq(result.status, 0, result.output)
				printed(result, "Installed.")
				printed(result, "The installed app reported a healthy start.")
				printed(result, "The superseded app " .. world.previous .. " is removed.")
				helpers.assert_eq(result.leftovers, "")
			end)
		end)
	end)

	helpers.it("keeps a healthy build whose report folder cannot be removed", function()
		with_sleeper(function(pid)
			swap({ report = pid, before_report = function(world) return "chmod 500 '" .. world.tmp .. "'" end },
				function(result, world)
					World.sh("chmod 700 '" .. world.tmp .. "'")
					helpers.assert_eq({ result.status, result.app, result.previous }, { 0, "chosen" }, result.output)
					printed(result, "The installed app reported a healthy start.")
				end)
		end)
	end)

	helpers.it("waits for a report longer than a busy loop would last", function()
		with_sleeper(function(pid)
			-- An inherited counter must not shorten the wait.
			swap({ report = pid, report_after = 2, limits = {}, env = "ready_ticks=100000" }, function(result)
				helpers.assert_eq(result.status, 0, result.output)
				printed(result, "The installed app reported a healthy start.")
			end)
		end)
	end)

	for label, case in pairs({
		silent = { opts = {}, why = "no boot report" },
		unopened = { opts = { open_refused = true }, why = "the app could not be opened" },
		invalid = { opts = { report = "12x" }, why = "an invalid boot report" },
		gone = { opts = { report = "999999999" }, why = "it quit during the probation" },
	}) do
		helpers.it("restores the previous app, says why and leaves no report folder (" .. label .. ")", function()
			swap(case.opts, function(result, world)
				helpers.assert_eq(result.status, 9, result.output)
				helpers.assert_true(result.output:find("The installed app did not start (" .. case.why
					.. "): the previous one is back and the new one is at " .. world.app .. ".failed-", 1, true) ~= nil,
					result.output)
				helpers.assert_eq(result.app, "installed")
				helpers.assert_eq(result.leftovers, "")
			end)
		end)
	end

	helpers.it("leaves no report folder for a build the user quit", function()
		swap({ report = "quit" }, function(result)
			helpers.assert_eq(result.status, 0, result.output)
			helpers.assert_eq(result.leftovers, "")
		end)
	end)
end)

helpers.describe("release swap: stopping a build that did not start", function()
	helpers.it("stops the app's own processes, gives each time to leave, then kills", function()
		local marker = os.tmpname()
		os.remove(marker)
		local polite = start('trap "sleep 0.5; : >' .. marker .. '; exit 0" TERM; while :; do sleep 0.05; done')
		local stubborn = start('trap "" TERM; while :; do sleep 0.05; done')
		local renaming, foreign = start("sleep 30"), start("sleep 30")
		World.sh("sleep 0.3")
		local ok, err = pcall(swap, { ps = function(world)
			local inside = world.app .. "/Contents/MacOS/"
			return table.concat({
				"echo '" .. polite .. " " .. inside .. APP_NAME .. "'",
				"echo '" .. stubborn .. " " .. inside .. "helper --flag'",
				"echo '" .. renaming .. " " .. inside .. APP_NAME .. " --release-rename lock x'",
				"echo '" .. foreign .. " /Applications/Other.app/Contents/MacOS/Other'",
			}, "\n")
		end }, function(result)
			helpers.assert_eq(result.status, 9, result.output)
			helpers.assert_true(World.read(marker) ~= nil, "a process is given time to leave")
			helpers.assert_eq({ alive(polite), alive(stubborn) }, { false, false })
			helpers.assert_eq({ alive(renaming), alive(foreign) }, { true, true })
		end)
		World.sh("kill -9 " .. table.concat({ polite, stubborn, renaming, foreign }, " "))
		os.remove(marker)
		if not ok then error(err, 0) end
	end)

	helpers.it("stops the reported process that quit its probation, not a listed one", function()
		with_sleeper(function(listed)
			swap({ report = "999999999", ps = function(world)
				return "echo '" .. listed .. " " .. world.app .. "/Contents/MacOS/" .. APP_NAME .. "'"
			end }, function(result)
				helpers.assert_eq(result.status, 9, result.output)
				helpers.assert_true(alive(listed), "a reported pid replaces the process listing")
			end)
		end)
	end)
end)

helpers.describe("release swap: a build removed while the previous one returns", function()
	helpers.it("names no earlier failed build once the one it moved aside is gone", function()
		local rename = require("tests.support.updater.release_swap_ports").command()
		swap({ report = "999999999", moves = { { refuse = true,
			from = function(world) return world.previous end,
			to = function(world)
				return "'" .. world.app .. "') " .. rename .. ' "$@" || exit 1; rm -rf \'' .. world.app
					.. "'.failed-*; exit 0 ;; never"
			end } } }, function(result)
			helpers.assert_eq({ result.status, result.app }, { 9, "installed" }, result.output)
			helpers.assert_nil(result.output:find("earlier failed build", 1, true), result.output)
		end)
	end)
end)

helpers.describe("release swap: the marks its native probe reads", function()
	helpers.it("lets the native swap probe cut the script at its marks", function()
		local quote = require("core.text.engine.utils").shell_quote
		local support = helpers.driver_root() .. "tests/support/updater"
		local status, output = World.sh("printf '%s' " .. quote(require("updater.engine.release_installer").SWAP_SCRIPT)
			.. " | PYTHONPATH=" .. quote(support) .. " python3 -B -c "
			.. quote("import sys, release_swap_physical_probe as probe; probe.copy_mutant(sys.stdin.read())"))
		helpers.assert_eq(status, 0, output)
	end)
end)
