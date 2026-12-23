--- tests/unit/updater/engine/install/test_owned_smoke_deadline.lua

--- ==============================================================================
--- MODULE: Owned Install Child Deadlines (Linux)
--- DESCRIPTION:
--- Runs the actual async installer over a real standalone tree whose updated
--- wrapper answers `--help` slowly, or whose ownership owner (the previous
--- installation's install/ownership.sh, which hashes the whole new payload)
--- is slow. Both children used to run through os.execute on the event loop:
--- no timer fired while they waited and the install deadline was observed only
--- after they returned. The ownership owner took 9 s on a real installed tree,
--- with the daemon's keyboard grabbed. Now the event loop keeps ticking, the
--- deadline kills the child's process group, and the previous installation is
--- restored. The archive reader factory is modeled, and so is the installer's
--- clock: it passes the deadline when the child runs and the loop has turned,
--- never after a time, so a slow host sees the same order of events.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local Installer = require("updater.engine.installer")
local Fixture = require("tests.support.updater.engine.installer_native_fixture")
local Budget = require("updater.engine.install_budget")
local NativeTimer = require("core.timing.engine.native_timer")

-- Turns of the event loop seen while a child runs, before the test lets go.
local TICKS_WHILE_RUNNING = 5
-- Only ends an install that would never answer.
local HANG_MS = 60000
local BUDGET_MS = 1000
-- What a slow child runs: it reports itself, then outlives any deadline.
local NEVER_ENDS = 'echo $$ > "%s"\nsleep 120\n'
-- A child that ends once the loop has turned, and fails if it never does.
local ENDS_ON_A_TICK = 'echo $$ > "%s"\nturns=0\nwhile [ ! -e "%s" ]; do\n'
	.. '\tturns=$((turns + 1))\n\t[ $turns -lt 600 ] || exit 1\n\tsleep 0.05\ndone\n'

local function exists(path) return uv.fs_stat(path) ~= nil end

--- Runs one async install over a wrapper and an ownership owner.
--- @param options table { smoke, owner } Shell templates run before the updated
---   wrapper's exit 0 and first in the ownership owner; `expires` moves the
---   clock past the deadline once the slow child has run for a few ticks.
--- @return table outcome { ok, detail, ticks, answered, child_pid, fixture }.
local function install_with(options)
	local f = Fixture.create(Installer)
	local started, released = f.root .. "/child-started", f.root .. "/loop-turned"
	local function shell(template) return template and template:format(started, released) or "" end
	if options.owner then
		local owner = f.installed .. "/linux/install/ownership.sh"
		local text = assert(Fixture.read(owner))
		local shebang, rest = text:match("^(#![^\n]*\n)(.*)$")
		Fixture.write(owner, shebang .. shell(options.owner) .. rest)
	end
	local payload = f.root .. "/payload/bin/ergopti-hotstrings"
	Fixture.write(payload, "#!/bin/sh\n" .. shell(options.smoke) .. "exit 0\n")
	assert(uv.fs_chmod(payload, 493))
	local clock_ms = 0
	local token = assert(Budget.capture({ release_install = { install_timeout_ms = BUDGET_MS } }, clock_ms))
	local reservation = {}
	local function child(done, result)
		local operation = {}
		function operation:is_settled() return true end
		function operation:request_cancel() return true end
		function operation:on_settled(listener) listener(); return true end
		done(result)
		return operation
	end
	local factory = {}
	function factory.install_current(r) assert(r == reservation); return Budget.admit(token, clock_ms) end
	function factory.install_feed(r, kind, dir, done)
		assert(r == reservation)
		if kind == "extract" then return child(done, { ok = f.ops.extract(f.archive, dir) }) end
		return child(done, { ok = true, stdout = kind == "names" and "linux/\n_shared/\nbin/\ninstall.sh\n"
			or "drwxr-xr-x linux/\n-rwxr-xr-x install.sh\n" })
	end
	function factory.finish_install(r, _, done) assert(r == reservation); return child(done, { ok = true }) end
	local outcome = { fixture = f, ticks = 0 }
	local heartbeat = assert(uv.new_timer())
	-- Armed through the owner that refreshes libuv's clock: the loop last ran in
	-- an earlier test file, and on a slow runner that was over 10 s ago, so a raw
	-- watchdog was already due and stopped the loop under the install. The
	-- install then answered during the next case and stopped that one too.
	assert(NativeTimer.start(uv, heartbeat, 10, 10, function()
		if not exists(started) or outcome.answered then return end
		outcome.ticks = outcome.ticks + 1
		if outcome.ticks < TICKS_WHILE_RUNNING then return end
		if options.expires then clock_ms = BUDGET_MS + 1
		elseif not exists(released) then Fixture.write(released, "") end
	end))
	local watchdog = assert(uv.new_timer())
	assert(NativeTimer.start(uv, watchdog, HANG_MS, 0, function() uv.stop() end))
	-- Started from a timer, as the daemon's update window does: a child run
	-- synchronously would otherwise finish before the loop could observe it.
	local starter = assert(uv.new_timer())
	local operation
	assert(NativeTimer.start(uv, starter, 30, 0, function()
		operation = assert(Installer.install_owned({ factory = factory, reservation = reservation,
			context = f.context, expected_version = "1.2.3" }, function(ok, detail)
			outcome.ok, outcome.detail, outcome.answered = ok, detail, true
			uv.stop()
		end))
	end))
	uv.run("default")
	heartbeat:stop(); heartbeat:close(); watchdog:stop(); watchdog:close(); starter:close()
	uv.run("nowait")
	outcome.settled = operation ~= nil and operation:is_settled()
	outcome.child_pid = exists(started) and tonumber((Fixture.read(started)))
	return outcome
end

--- Judges one install, then removes its tree.
--- @param outcome table install_with() result.
--- @param body function Receives the fixture.
local function judge(outcome, body)
	local ok, err = pcall(function()
		helpers.assert_true(outcome.answered, "the install answered")
		helpers.assert_true(outcome.settled, "the operation settled once")
		body(outcome.fixture)
	end)
	Fixture.remove(outcome.fixture.root)
	assert(ok, err)
end

--- The slow child ran beside the loop and the deadline ended it.
local function assert_child_killed(outcome)
	helpers.assert_true(outcome.ticks >= TICKS_WHILE_RUNNING, "the event loop turned while the child ran")
	helpers.assert_true(outcome.child_pid ~= nil, "the slow child ran")
	helpers.assert_nil(uv.kill(outcome.child_pid, 0), "the deadline killed the slow child")
	helpers.assert_eq(outcome.ok, false, "a child past the deadline fails the install")
end

helpers.describe("Owned install child deadlines", function()
	helpers.it("keeps the event loop running and kills a wrapper past the install deadline (install-owned-smoke-deadline)",
		function()
		local outcome = install_with({ smoke = NEVER_ENDS, expires = true })
		judge(outcome, function(f)
			assert_child_killed(outcome)
			helpers.assert_true(Fixture.read(f.installed .. "/old.marker") ~= nil, "the previous installation is restored")
		end)
	end)

	helpers.it("installs when the updated wrapper answers in time (install-owned-smoke-healthy)", function()
		local outcome = install_with({})
		judge(outcome, function(f)
			helpers.assert_eq(outcome.ok, true, "a healthy smoke installs: " .. tostring(outcome.detail))
			helpers.assert_true(Fixture.read(f.installed .. "/linux/new.marker") ~= nil, "the new installation is active")
		end)
	end)

	-- The owner waits for the loop to turn: run on the loop itself, it would wait
	-- for a tick it prevents, and fail.
	helpers.it("keeps the event loop running while the ownership owner hashes the payload (install-owned-ownership-loop)",
		function()
		local outcome = install_with({ owner = ENDS_ON_A_TICK })
		judge(outcome, function(f)
			helpers.assert_eq(outcome.ok, true, "a slow owner still installs: " .. tostring(outcome.detail))
			helpers.assert_true(outcome.ticks >= TICKS_WHILE_RUNNING, "the event loop turned while the owner ran")
			helpers.assert_true(Fixture.read(f.installed .. "/linux/new.marker") ~= nil, "the new installation is active")
		end)
	end)

	helpers.it("kills an ownership owner past the install deadline (install-owned-ownership-deadline)", function()
		local outcome = install_with({ owner = NEVER_ENDS, expires = true })
		judge(outcome, function(f)
			assert_child_killed(outcome)
			helpers.assert_true(Fixture.read(f.installed .. "/old.marker") ~= nil, "the previous installation is kept")
			helpers.assert_true(Fixture.read(f.installed .. "/linux/new.marker") == nil, "the candidate never activated")
		end)
	end)
end)
