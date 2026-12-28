--- tests/unit/updater/engine/test_release_swap_script_refusals.lua

--- ==============================================================================
--- MODULE: Release Swap Script Refusals (macOS)
--- DESCRIPTION:
--- What the swap script says and keeps when it may not arm, when the launcher
--- never quits, and when a rename is refused or the app path is taken back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.release_swap_world")

local swap, printed, renames = World.swap, World.printed, World.renames

local function app(world) return world.app end
local function staged(world) return world.staged end
local function previous(world) return world.previous end
local function to_previous(world) return "'" .. world.previous .. "'" end
local function to_app(world) return "'" .. world.app .. "'" end
local function to_failed(world) return "'" .. world.app .. ".failed-'*" end

--- A rename of the script, named by its source and destination.
local function move(from, to, refuse, occupy)
	return { from = from, to = to, refuse = refuse, occupy = occupy }
end

local function occupied(world)
	return "The replacement path is occupied: the previous app remains at " .. world.previous .. "."
end

helpers.describe("release swap: before arming", function()
	helpers.it("replaces nothing across filesystems", function()
		swap({ devices = 'case "$*" in *stage*) echo 11 ;; *) echo 22 ;; esac' }, function(result)
			helpers.assert_eq(result.status, 1, result.output)
			printed(result, "The verified app is not on the installation filesystem: nothing was replaced.")
			helpers.assert_eq(result.app, "installed")
			helpers.assert_eq(result.receipt, "")
		end)
	end)

	helpers.it("refuses a launcher whose rename receipt differs", function()
		swap({ receipt = "--release-rename-v0" }, function(result)
			helpers.assert_eq(result.status, 1, result.output)
			printed(result, "The native release rename receipt is invalid.")
			helpers.assert_eq(result.receipt, "")
		end)
	end)

	helpers.it("gives up on a launcher that never quits", function()
		local pipe = assert(io.popen("sleep 30 >/dev/null 2>&1 & echo $!"))
		local pid = pipe:read("*l")
		pipe:close()
		local ok, err = pcall(swap, { pid = pid, limits = { ['"%$waited" %-gt 1200'] = '"$waited" -gt 3' } },
			function(result)
				helpers.assert_eq(result.status, 3, result.output)
				helpers.assert_true(result.output:match("%a+ did not quit: nothing was replaced%.") ~= nil, result.output)
				helpers.assert_eq(result.app, "installed")
			end)
		World.sh("kill " .. pid)
		if not ok then error(err, 0) end
	end)

	helpers.it("waits a launcher out for longer than a busy loop would last", function()
		local producer = assert(io.popen([[sleep 2 >/dev/null 2>&1 & p=$!; echo "$p"; wait "$p"]]))
		local pid = producer:read("*l")
		-- An inherited counter must not shorten the wait.
		local ok, err = pcall(swap, { pid = pid, capable = false, env = "waited=100000" }, function(result)
			helpers.assert_eq(result.status, 0, result.output)
			helpers.assert_eq(result.app, "chosen")
		end)
		producer:close()
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("release swap: a path taken back or a refused rename", function()
	helpers.it("retains both apps when the path is taken after the move aside", function()
		swap({ moves = { move(app, to_previous) } }, function(result, world)
			helpers.assert_eq(result.status, 8, result.output)
			printed(result, occupied(world))
			helpers.assert_eq(result.previous, "installed")
			helpers.assert_eq(result.opened, "")
			helpers.assert_eq(result.moves, renames({ world.app, world.previous }), "nothing is renamed after it")
		end)
	end)

	helpers.it("renames nothing more once a refused publication leaves the path taken", function()
		swap({ moves = { move(staged, to_app, true, true) } }, function(result, world)
			helpers.assert_eq(result.status, 8, result.output)
			printed(result, occupied(world))
			helpers.assert_eq(result.moves, renames({ world.app, world.previous }, { world.staged, world.app }))
		end)
	end)

	helpers.it("restores the previous app after a refused publication, or names it", function()
		swap({ moves = { move(staged, to_app, true) } }, function(result)
			helpers.assert_eq(result.status, 6, result.output)
			printed(result, "The verified app could not be moved in: the previous one is back.")
		end)
		swap({ moves = { move(staged, to_app, true), move(previous, to_app, true) } }, function(result, world)
			helpers.assert_eq(result.status, 8, result.output)
			printed(result, "The previous app could not be restored: it remains at " .. world.previous .. ".")
			helpers.assert_eq(result.opened, "")
		end)
	end)

	helpers.it("keeps a failed build where it is when its name is taken", function()
		swap({ before_report = function(world) return "mkdir '" .. world.app .. ".failed-'$PPID" end },
			function(result, world)
				helpers.assert_eq(result.status, 10, result.output)
				helpers.assert_true(result.output:find(" is occupied: the previous app remains at "
					.. world.previous .. ".", 1, true) ~= nil, result.output)
				helpers.assert_eq(result.app, "chosen")
				helpers.assert_eq(result.previous, "installed")
				helpers.assert_eq(result.moves, renames({ world.app, world.previous }, { world.staged, world.app }))
			end)
	end)

	helpers.it("says when the failed build cannot be moved aside", function()
		swap({ moves = { move(app, to_failed, true) } }, function(result, world)
			helpers.assert_eq(result.status, 10, result.output)
			printed(result, "The installed app did not start (no boot report) and could not be moved aside: "
				.. "the previous app remains at " .. world.previous .. ".")
			helpers.assert_eq(result.app, "chosen")
			helpers.assert_eq(result.previous, "installed")
		end)
	end)

	helpers.it("retains both builds when the path is taken after the failed one left", function()
		swap({ moves = { move(app, to_failed) } }, function(result, world)
			helpers.assert_eq(result.status, 8, result.output)
			printed(result, occupied(world))
			helpers.assert_eq(result.previous, "installed")
		end)
	end)

	helpers.it("names both copies when the previous app cannot be restored", function()
		swap({ moves = { move(previous, to_app, true) } }, function(result, world)
			helpers.assert_eq(result.status, 8, result.output)
			helpers.assert_true(result.output:find("The previous app could not be restored: it remains at "
				.. world.previous .. ", the new one at " .. world.app .. ".failed-", 1, true) ~= nil, result.output)
			helpers.assert_eq(result.previous, "installed")
		end)
	end)
end)
