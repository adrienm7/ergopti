--- tests/unit/keyboard/engine/lifecycle_resources/test_boundary_journal.lua

--- ==============================================================================
--- MODULE: Journal Of The Remap Boundaries
--- DESCRIPTION:
--- A report from a user's Mac holds only the log. Each boundary of the remap
--- opens with one start line and closes with one success line, written once the
--- controller has confirmed and never for a request it refused; the boot names
--- the runtime it chose, or that the integration is off.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

-- The state each boundary is asked in.
local function active(engine, world) fixture.activate(engine, world) end
local function paused(engine, world)
	fixture.activate(engine, world)
	engine.pause()
	world.phase, world.script_paused = "paused", false
end

-- { name, prepared by, request, controller port, start line, success line }.
local BOUNDARIES = {
	{ "stop", active, function(engine) engine.stop_lease() end, "lease.stop", "by user request", "stopped by user request" },
	{ "pause", active, function(engine) engine.pause() end, "lease.pause", "Pausing", "remapping paused" },
	{ "resume", paused, function(engine) engine.resume() end, "lease.resume_prepared", "Resuming", "remapping resumed" },
	{ "revoke", active, function(engine) engine.revoke("quit") end, "lease.stop", "Revoking", "revocation requested" },
}

--- Runs one boundary and lists its start and success lines, in order.
--- @param boundary table A row of BOUNDARIES.
--- @param answer function fn(done) What the controller does with the request.
--- @return table lines
local function journal(boundary, answer)
	local lines = {}
	fixture.with_running(nil, function(engine, world)
		boundary[2](engine, world)
		world.forget()
		world.on[boundary[4]] = function(...)
			local arguments = table.pack(...)
			return answer(arguments[arguments.n], world)
		end
		boundary[3](engine)
		for _, line in ipairs(world.log) do
			local wanted = line.level == "start" and boundary[5] or line.level == "success" and boundary[6]
			if wanted and line.text:find(wanted, 1, true) then lines[#lines + 1] = line.level end
		end
	end)
	return lines
end

helpers.describe("the journal of a remap boundary", function()
	helpers.it("closes what it opened once the controller confirmed", function()
		for _, boundary in ipairs(BOUNDARIES) do
			local lines = journal(boundary, function(done, world)
				if boundary[1] == "resume" then world.phase = "active" end
				done(true, "confirmed")
				return true
			end)
			helpers.assert_eq(lines, { "start", "success" }, boundary[1])
		end
	end)

	helpers.it("claims no success for a request the controller refused", function()
		for _, boundary in ipairs(BOUNDARIES) do
			local lines = journal(boundary, function(done) done(false, "refused"); return false end)
			-- Without a lease a resume goes on, so that the script is never stuck in pause.
			local expected = boundary[1] == "resume" and { "start", "success" } or { "start" }
			helpers.assert_eq(lines, expected, boundary[1])
		end
	end)
end)

helpers.describe("the journal of a boot", function()
	helpers.it("names the runtime it chose, or that the integration is off", function()
		local cases = {
			{ {}, 0, 0, 1 },
			{ { runtime = "owned" }, 1, 0, 1 },
			{ { enabled = false }, 0, 1, 0 },
		}
		for index, case in ipairs(cases) do
			fixture.with_running(function(world)
				for name, value in pairs(case[1]) do world.settings[name] = value end
			end, function(_, world)
				helpers.assert_eq(world.logged("info", "own Karabiner runtime is selected"), case[2], index)
				helpers.assert_eq(world.logged("info", "does not use Karabiner"), case[3], index)
				helpers.assert_eq(world.logged("info", "Integration enabled"), case[4], index)
			end)
		end
	end)

	helpers.it("names the reload that restarts the owned runtime", function()
		fixture.with_running(function(world) world.settings.runtime = "owned" end, function(_, world)
			local restart = world.last("activation_rule.new")[1].reload
			world.on["hs.reload"] = function() world.reported = world.logged("info", "Reloading") end
			restart()
			helpers.assert_eq(world.reported, 1, "written before the reload ends the log")
		end)
	end)

	helpers.it("names the user's file that held no earlier rule", function()
		fixture.with_running(function(world)
			world.settings.runtime = "owned"
			world.answer("rules.remove_managed_rules", true, "nothing-marked", 0)
		end, function(engine, world)
			world.forget()
			helpers.assert_eq(engine._owned.retire_shared_rules(), true)
			helpers.assert_eq(world.logged("debug", "/home/.config/karabiner/karabiner.json", "nothing-marked"), 1)
		end)
	end)
end)
