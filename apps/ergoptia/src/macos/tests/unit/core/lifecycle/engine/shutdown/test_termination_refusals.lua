--- tests/unit/core/lifecycle/engine/shutdown/test_termination_refusals.lua

--- ==============================================================================
--- MODULE: Controlled Termination Refusals
--- DESCRIPTION:
--- Pins every request the coordinator refuses while the driver is still whole: an
--- incomplete initialization, invalid arguments, a publication that must not be
--- interrupted, and a lease fence that is not proven.
---
--- FEATURES & RATIONALE:
--- 1. Before the fence nothing has been dismantled, so a refusal must leave the
---    driver running, name its reason and compensate its caller exactly once.
--- 2. A publication still being released keeps the coordinator: a second request
---    admitted over it would write into a file being replaced.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.lifecycle.termination_world")

helpers.describe("termination refusals: initialization", function()
	local absent = {}
	local cases = {}
	for _, name in ipairs({ "request_lease", "drain_input", "teardown", "begin_drain", "finalize_teardown", "reload",
		"exit", "fatal_exit", "mark_reload", "clear_reload", "schedule" }) do
		cases[#cases + 1] = { name, absent, "dependency '" .. name .. "' must be a function" }
	end
	for _, value in ipairs({ absent, "70", 0, 256, 1.5 }) do
		cases[#cases + 1] = { "fatal_exit_code", value, "fatal_exit_code must be an integer from 1 to 255" }
	end
	for _, name in ipairs({ "capture_publication_admission", "capture_pause", "record_stage", "report_update_quit" }) do
		cases[#cases + 1] = { name, "no function", "must be a function" }
	end
	for _, name in ipairs({ "user_exit_deadline_seconds", "reload_deadline_seconds" }) do
		for _, value in ipairs({ absent, "12", 0, -1, math.huge }) do
			cases[#cases + 1] = { name, value, name .. " must be a positive number" }
		end
	end
	for _, case in ipairs(cases) do
		helpers.it("refuses " .. case[1] .. " = " .. (case[2] == absent and "none" or tostring(case[2])), function()
			World.run({ init = false }, function(coordinator, world)
				local healthy = world.deps[case[1]]
				world.deps[case[1]] = case[2] ~= absent and case[2] or nil
				helpers.assert_eq(coordinator.init(world.deps), false)
				World.assert_log(world, "error M.init(): ")
				helpers.assert_contains(world.log[1], case[3])
				helpers.assert_eq(coordinator.is_initialized(), false)
				world.deps[case[1]] = healthy
				helpers.assert_eq(coordinator.init(world.deps), true, "a refused init can be corrected")
			end)
		end)
	end

	helpers.it("accepts the bounds of its numbers, and refuses a second init", function()
		for _, code in ipairs({ 1, 255 }) do
			World.run({ init = false }, function(coordinator, world)
				world.deps.fatal_exit_code = code
				world.deps.user_exit_deadline_seconds, world.deps.reload_deadline_seconds = 0.5, 0.5
				helpers.assert_eq(coordinator.init(world.deps), true)
				helpers.assert_eq(coordinator.init({}), false)
				World.assert_log(world, "success ", "warn M.init() called more than once")
				coordinator.request_reload("menu")
				helpers.assert_eq(world.take()[2], "schedule(0.5)", "the first capabilities stay")
			end)
		end
		World.run({ init = false }, function(coordinator, world)
			helpers.assert_eq(coordinator.init("deps"), false)
			World.assert_log(world, "dependency table is required")
		end)
	end)

	helpers.it("refuses every request before it, and answers its queries without a transition", function()
		World.run({ init = false }, function(coordinator, world)
			helpers.assert_eq({ coordinator.is_initialized(), coordinator.terminal_in_progress(),
				coordinator.retry_deadline_cleanup(), coordinator.pending_stage() }, { false, false, true, "none" })
			helpers.assert_nil(coordinator.pending_kind())
			helpers.assert_nil(coordinator.pending_reason())
			helpers.assert_eq(world.log, {}, "the quiet queries never log")
			helpers.assert_eq(coordinator.is_pending(), false)
			helpers.assert_eq(coordinator.request_reload("menu"), false)
			helpers.assert_eq(coordinator.request_reload_owned("menu", function() end), false)
			helpers.assert_eq(coordinator.request_exit("quit"), false)
			helpers.assert_eq(coordinator.request_user_exit("quit"), false)
			World.assert_log(world, "'is_pending' called before M.init()", "'request_reload' called before M.init()",
				"'request_reload' called", "'request_exit' called", "'request_user_exit' called")
			helpers.assert_contains(world.log[1], "controlled termination unavailable")
		end)
	end)
end)

helpers.describe("termination refusals: arguments", function()
	for _, case in ipairs({
		{ "a reload without a reason", function(c) return c.request_reload(nil) end, "Controlled reload requires a non-empty reason" },
		{ "a reload with an empty reason", function(c) return c.request_reload("") end, "Controlled reload requires a non-empty reason" },
		{ "an exit with a numeric reason", function(c) return c.request_exit(3) end, "Controlled exit requires a non-empty reason" },
		{ "a user exit without a reason", function(c) return c.request_user_exit(nil) end, "Controlled user exit requires a non-empty reason" },
		{ "a user exit with an empty reason", function(c) return c.request_user_exit("") end, "Controlled user exit requires a non-empty reason" },
		{ "an owned reload without its callback", function(c) return c.request_reload_owned("menu", "abort") end, "requires an abort callback" },
		{ "a text status", function(c) return c.request_exit("quit", "0") end, "integer from 0 to 255" },
		{ "a negative status", function(c) return c.request_exit("quit", -1) end, "integer from 0 to 255" },
		{ "a status past 255", function(c) return c.request_exit("quit", 256) end, "integer from 0 to 255" },
		{ "a fractional status", function(c) return c.request_exit("quit", 0.5) end, "integer from 0 to 255" },
		{ "an abort callback that is none", function(c) return c.request_exit("quit", 0, "abort") end, "must be a function when provided" },
	}) do
		helpers.it("refuses " .. case[1], function()
			World.run(nil, function(coordinator, world)
				helpers.assert_eq(case[2](coordinator), false)
				helpers.assert_eq(world.take(), {})
				World.assert_log(world, case[3])
				helpers.assert_eq(coordinator.is_pending(), false)
			end)
		end)
	end
end)

helpers.describe("termination refusals: the lease fence", function()
	local ABORTED = { "exit:accepted", "exit:lease_fence_requested", "request_lease(quit)", "exit:aborted" }
	for _, case in ipairs({
		{ "is rejected", function() return false end, "lease request was rejected" },
		{ "answers something other than true", function() return "sent" end, "lease request was rejected" },
		{ "raises", function() error("no guardian") end, "lease request raised: " },
	}) do
		helpers.it("keeps the driver when the request " .. case[1], function()
			World.run(nil, function(coordinator, world)
				local compensated = 0
				world.on.request_lease = case[2]
				helpers.assert_eq(coordinator.request_exit("quit", 0, function() compensated = compensated + 1 end), false)
				helpers.assert_eq(world.take(), ABORTED)
				World.assert_log(world, "requested", "error Controlled exit aborted: " .. case[3])
				helpers.assert_eq(compensated, 0, "the refusal itself tells the caller")
				helpers.assert_eq(coordinator.is_pending(), false)
				world.lease(true)
				helpers.assert_eq(world.take(), {}, "a late fence belongs to no transition")
			end)
		end)
	end

	helpers.it("compensates the caller once, with the exact detail, when the fence is refused later", function()
		for _, answer in ipairs({ false, "stopped" }) do
			World.run(nil, function(coordinator, world)
				local details = {}
				helpers.assert_eq(coordinator.request_reload_owned("reset", function(detail) details[#details + 1] = detail end), true)
				world.take()
				world.lease(answer, "guardian lost")
				helpers.assert_eq(world.take(), { "reload:lease_fence_refused", "reload:aborted" })
				helpers.assert_eq(details, { "exact Karabiner revocation was not proven: guardian lost" })
				helpers.assert_eq(world.timers[1].stops, 1)
				World.assert_log(world, "requested", "Controlled reload aborted: exact Karabiner revocation was not proven: guardian lost.")
			end)
		end
	end)

	helpers.it("logs a compensation that raises", function()
		World.run(nil, function(coordinator, world)
			coordinator.request_exit("quit", 0, function() error("caller gone") end)
			world.lease(false)
			World.assert_log(world, "requested", "aborted", "error Controlled exit abort callback failed: ")
			helpers.assert_contains(world.log[3], "caller gone")
			helpers.assert_eq(coordinator.is_pending(), false)
		end)
	end)

	helpers.it("keeps a refusal whose own log line fails", function()
		World.run(nil, function(coordinator, world)
			coordinator.request_exit("quit")
			world.on.log = function() error("sink closed") end
			world.lease(false)
			helpers.assert_eq(coordinator.is_pending(), false)
		end)
	end)
end)

helpers.describe("termination refusals: a refused fence without an owner", function()
	helpers.it("reloads natively an unowned reload whose fence is refused", function()
		World.run(nil, function(coordinator, world)
			coordinator.request_reload("menu", "argument")
			world.take()
			world.lease(false, "guardian lost")
			helpers.assert_eq(world.take(), { "reload:lease_fence_refused", "reload:reload_fence_refused", "mark_reload(false)",
				"reload:hs_reload_called", "reload(argument)" })
			World.assert_log(world, "requested", "error Controlled reload: the exact Karabiner revocation was not proven (guardian lost)")
			helpers.assert_eq(world.timers[1].stops, 1)
			helpers.assert_eq(coordinator.is_pending(), false)
		end)
	end)

	helpers.it("answers the refusal of a fence that settled inside its own request", function()
		for _, answer in ipairs({ function() return true end, function() return false end, function() error("late") end }) do
			World.run(nil, function(coordinator, world)
				local compensated = 0
				world.on.request_lease = function(_, settle) settle(false, "refused"); return answer() end
				helpers.assert_eq(coordinator.request_exit("quit", 0, function() compensated = compensated + 1 end), false)
				helpers.assert_eq(compensated, 1)
				World.assert_log(world, "requested", "aborted: exact Karabiner revocation was not proven: refused")
			end)
		end
	end)
end)

helpers.describe("termination refusals: publication admission", function()
	for _, case in ipairs({
		{ "raises", function() error("no owner") end },
		{ "returns nothing", function() return nil end },
		{ "returns text", function() return "token" end },
		{ "returns a token without a guard", function() return { abort = function() error("not a capability") end } end },
		{ "returns a token without a release", function() return { current = function() return true end } end },
	}) do
		helpers.it("refuses every request, owning nothing, when the capture " .. case[1], function()
			World.run({ admission = case[2] }, function(coordinator, world)
				helpers.assert_eq(coordinator.request_reload("menu"), false)
				helpers.assert_eq(coordinator.request_exit("quit"), false)
				helpers.assert_eq(coordinator.request_user_exit("quit"), false)
				helpers.assert_eq(world.take(), {})
				helpers.assert_eq(coordinator.is_pending(), false)
			end)
		end)
	end

	for _, case in ipairs({
		{ "refuses", function() return false end }, { "answers something else", function() return "live" end },
		{ "raises", function() error("guard broken") end }, { "raises true", function() error(true) end },
	}) do
		helpers.it("releases a captured token at once when its guard " .. case[1], function()
			local token, kinds = World.token(), {}
			token.current = case[2]
			World.run({ admission = function(kind) kinds[#kinds + 1] = kind; return token end }, function(coordinator, world)
				helpers.assert_eq(coordinator.request_reload("menu"), false)
				helpers.assert_eq(token.aborts, 1)
				helpers.assert_eq(world.take(), {})
				helpers.assert_eq(coordinator.terminal_in_progress(), false)
				helpers.assert_eq(coordinator.request_user_exit("quit"), false)
				helpers.assert_eq(kinds, { "reload", "exit" })
			end)
		end)
	end

	helpers.it("owns the driver until the release of a refused admission succeeds", function()
		for _, refusal in ipairs({ function() return false end, function() return "done" end, function() error("busy") end,
			function() error(true) end }) do
			local token = World.token()
			token.live, token.on_abort = false, refusal
			World.run({ admission = function() return token end }, function(coordinator, world)
				helpers.assert_eq(coordinator.request_exit("quit"), false)
				helpers.assert_eq({ coordinator.is_pending(), coordinator.terminal_in_progress(), coordinator.pending_kind(),
					coordinator.pending_stage() }, { true, true, "admission-abort", "hotstring-publication-admission-abort" })
				helpers.assert_eq(coordinator.request_exit("again"), false)
				helpers.assert_eq(token.aborts, 2, "a new request retries the release and captures nothing")
				token.on_abort, token.live = nil, true
				helpers.assert_eq(coordinator.request_exit("again"), true)
				helpers.assert_eq(token.aborts, 3)
				helpers.assert_eq(world.take()[1], "exit:accepted")
			end)
		end
	end)
end)

helpers.describe("termination refusals: a revoked publication", function()
	helpers.it("refuses a request made from inside the release", function()
		local token = World.token()
		World.run({ admission = function() return token end }, function(coordinator, world)
			local nested
			token.live = false
			token.on_abort = function()
				token.on_abort = nil
				nested = { coordinator.request_reload("nested"), coordinator.pending_kind() }
				return true
			end
			helpers.assert_eq(coordinator.request_exit("quit"), false)
			helpers.assert_eq(nested, { false, "admission-abort" })
			helpers.assert_eq(token.aborts, 1)
			helpers.assert_eq(coordinator.is_pending(), false)
			helpers.assert_eq(world.take(), {})
		end)
	end)

	helpers.it("compensates the caller only once the publication is released", function()
		local token = World.token()
		World.run({ admission = function() return token end }, function(coordinator, world)
			local details = {}
			coordinator.request_reload_owned("reset", function(detail) details[#details + 1] = detail end)
			token.releases = false
			world.lease(false, "guardian lost")
			helpers.assert_eq(details, {})
			token.releases = true
			token.live = false
			helpers.assert_eq(coordinator.request_exit("quit"), false)
			helpers.assert_eq(details, { "exact Karabiner revocation was not proven: guardian lost" })
			helpers.assert_eq(coordinator.is_pending(), false)
		end)
	end)

	helpers.it("aborts a request whose admission is revoked before the fence", function()
		local token = World.token()
		World.run({ admission = function() return token end }, function(coordinator, world)
			local details = {}
			world.on.record_stage = function(_, stage) if stage == "accepted" then token.live = false end end
			helpers.assert_eq(coordinator.request_exit("quit", 0, function(detail) details[#details + 1] = detail end), false)
			helpers.assert_eq(world.take(), { "exit:accepted", "exit:aborted" })
			helpers.assert_eq(details, { "hotstring publication admission revoked before fence" })
			helpers.assert_eq(token.aborts, 1)
		end)
	end)

	helpers.it("refuses to join a transition whose admission is no longer current", function()
		local token = World.token()
		World.run({ admission = function() return token end }, function(coordinator, world)
			coordinator.request_reload("menu")
			token.live = false
			world.take()
			helpers.assert_eq(coordinator.request_exit("quit"), false)
			helpers.assert_eq(coordinator.request_user_exit("quit"), false)
			helpers.assert_eq(coordinator.pending_kind(), "reload")
			helpers.assert_eq(world.take(), {})
		end)
	end)
end)

return true
