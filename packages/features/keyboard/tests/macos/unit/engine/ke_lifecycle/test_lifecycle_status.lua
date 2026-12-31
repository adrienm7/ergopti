--- tests/unit/keyboard/engine/ke_lifecycle/test_lifecycle_status.lua

--- ==============================================================================
--- MODULE: Karabiner Status Views and Explicit Actions
--- DESCRIPTION:
--- What the menu reads from the lease in every phase, what a broken controller
--- answers and how often it is logged, the exact read-only daemon probe, and
--- each way the « open Karabiner » action can end.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.ready_notification_fixture")

local LEASE = "keyboard.adapters.karabiner.lease_controller"

helpers.describe("Karabiner status follows the lease phase", function()
	helpers.it("maps every phase to the three views", function()
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			for phase, expected in pairs({
				active   = { true, true, false },
				paused   = { false, true, false },
				pausing  = { false, true, false },
				resuming = { false, true, true },
				stopping = { false, true, false },
				starting = { false, false, true },
				idle     = { false, false, false },
				failed   = { false, false, false },
			}) do
				ctx.phase = phase
				helpers.assert_eq({ lifecycle.is_remapping_active(), lifecycle.is_bridge_running(),
					lifecycle.is_priming() }, expected, phase)
				local answered, snapshot = lifecycle.status()
				helpers.assert_eq(answered, phase)
				helpers.assert_eq(snapshot, { phase = phase, token = Fixture.TOKEN })
			end
			helpers.assert_eq(ctx.lines, {})
		end)
	end)

	helpers.it("answers an empty snapshot when the controller gives none", function()
		Fixture.with_lifecycle({}, function(lifecycle)
			package.loaded[LEASE] = { status = function() return "active", "no table" end }
			local phase, snapshot = lifecycle.status()
			helpers.assert_eq(phase, "active")
			helpers.assert_eq(snapshot, {})
		end)
	end)
end)

helpers.describe("Karabiner status fails closed on a broken controller", function()
	--- Checks a failure answered twice, logged once, then logged again after a recovery.
	--- @param break_lease function Installs the broken controller.
	--- @param expected string The one error line.
	local function assert_logged_once(break_lease, expected)
		Fixture.with_lifecycle({}, function(lifecycle, ctx)
			local healthy = package.loaded[LEASE]
			for round = 1, 2 do
				break_lease()
				for _ = 1, 2 do
					local phase, snapshot = lifecycle.status()
					helpers.assert_eq(phase, "failed")
					helpers.assert_eq(snapshot, {})
				end
				helpers.assert_eq(#ctx.lines, round, "one line per failure, again after a recovery")
				helpers.assert_eq(ctx.lines[round], "error [karabiner] " .. expected)
				package.preload[LEASE] = nil
				package.loaded[LEASE] = healthy
				helpers.assert_eq(lifecycle.is_remapping_active(), true)
			end
		end)
	end

	helpers.it("when it cannot be loaded or offers no status", function()
		local expected = "Lease controller unavailable — the app's remapping is fail-closed."
		local ok, failure = pcall(assert_logged_once, function()
			package.loaded[LEASE] = nil
			package.preload[LEASE] = function() error("broken controller", 0) end
		end, expected)
		package.preload[LEASE] = nil
		helpers.assert_true(ok, tostring(failure))
		for _, controller in ipairs({ true, {} }) do
			assert_logged_once(function() package.loaded[LEASE] = controller end, expected)
		end
	end)

	helpers.it("when its status raises or names no phase", function()
		local opening = "Lease status unavailable — the app's remapping is fail-closed: "
		assert_logged_once(function()
			package.loaded[LEASE] = { status = function() error("status raised", 0) end }
		end, opening .. "status raised.")
		assert_logged_once(function()
			package.loaded[LEASE] = { status = function() return 42, {} end }
		end, opening .. "42.")
	end)
end)

helpers.describe("Karabiner daemon probe", function()
	helpers.it("escapes every character pgrep would read as a pattern", function()
		local commands = {}
		Fixture.with_lifecycle({
			paths = { CORE_SERVICE = [[/a\b.c[d]e(f)g{h}i^j$k*l+m?n|o p-q]], GRABBER = "/it's/bin" },
			hs = { execute = function(command) commands[#commands + 1] = command; return "", true end },
		}, function(lifecycle)
			helpers.assert_eq(lifecycle.is_grabber_running(), true)
		end)
		helpers.assert_eq(commands, {
			[[{ /usr/bin/pgrep -q -u root -f -x ]]
				.. [['/a\\b\.c\[d\]e\(f\)g\{h\}i\^j\$k\*l\+m\?n\|o p-q']]
				.. [[ || /usr/bin/pgrep -q -u root -f -x '/it'\''s/bin'; } 2>/dev/null]],
		})
	end)

	helpers.it("reports a daemon only on an explicit success", function()
		for _, execute in ipairs({
			function() return "", nil end,
			function() return "", false end,
			function() return "12", 1 end,
			function() error("no shell", 0) end,
		}) do
			Fixture.with_lifecycle({ hs = { execute = execute } }, function(lifecycle)
				helpers.assert_eq(lifecycle.is_grabber_running(), false)
			end)
		end
	end)
end)

helpers.describe("Opening Karabiner on request", function()
	local START = "start [karabiner] Opening Karabiner-Elements by explicit user request…"

	--- Opens the application over scripted native answers.
	--- @param launch function Answers launchOrFocus.
	--- @param execute function Answers the shell.
	--- @return table answer { opened, launched names, commands, lines }.
	local function open(launch, execute)
		local names, commands, opened, lines = {}, {}, nil, nil
		Fixture.with_lifecycle({ hs = {
			application = { launchOrFocus = function(name)
				names[#names + 1] = name
				return launch()
			end },
			execute = function(command)
				commands[#commands + 1] = command
				return execute()
			end,
		} }, function(lifecycle, ctx)
			opened, lines = lifecycle.open_gui(), ctx.lines
		end)
		return { opened, names, commands, lines }
	end

	local NAMES = { "Karabiner-Elements" }
	local COMMANDS = { "/usr/bin/open -a 'Karabiner-Elements' 2>/dev/null" }

	helpers.it("stops at the native launch when it is accepted", function()
		for _, launch in ipairs({ function() return true end, function() return nil end }) do
			helpers.assert_eq(open(launch, function() return "", nil end),
				{ true, NAMES, {}, { START, "success [karabiner] Karabiner-Elements open request accepted." } })
		end
	end)

	helpers.it("falls back to Launch Services when the native launch fails", function()
		for _, launch in ipairs({
			function() return false end,
			function() error("no such application", 0) end,
		}) do
			helpers.assert_eq(open(launch, function() return "", true end), { true, NAMES, COMMANDS, { START,
				"success [karabiner] Karabiner-Elements open request accepted through Launch Services." } })
		end
	end)

	helpers.it("answers false and logs when neither opened it", function()
		for _, execute in ipairs({
			function() return "", nil end,
			function() return "", false end,
			function() error("no shell", 0) end,
		}) do
			helpers.assert_eq(open(function() return false end, execute), { false, NAMES, COMMANDS, { START,
				"error [karabiner] Karabiner-Elements could not be opened by explicit user request." } })
		end
	end)
end)
