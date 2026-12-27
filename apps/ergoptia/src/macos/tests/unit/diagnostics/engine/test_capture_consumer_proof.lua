--- tests/unit/diagnostics/engine/test_capture_consumer_proof.lua

--- The capture consumer proves physical presses on a real Mac: every refusal
--- must reach the published result, and nothing native may be left running.
local helpers = require("tests.helpers")
local world_of = require("tests.support.diagnostics.hs274_capture_world")
local CONFIG = world_of.CONFIG

local BOOT, STOP_POLL, PERMISSION = 0.02, 0.02, 0.1

local function scope(options, callback)
	world_of.scope(options or {}, callback)
end

--- Answers the target request and lets the focus settle, which starts the run.
local function boot(world)
	world.on_target()
	local timer = world_of.timer(world, BOOT)
	timer.fire()
	return timer
end

local function errors_of(world)
	local result = assert(world_of.result(world), "no result was published")
	return table.concat(result.errors, "\n"), result
end

local function reports(world, fragment)
	local text = errors_of(world)
	helpers.assert_true(text:find(fragment, 1, true) ~= nil, text)
end

--- Runs the transport settlement and the deferred publication.
local function settle(world)
	world.transport.on_settled()
	world_of.timer(world, 0).fire()
	return world_of.result(world)
end

helpers.describe("native capture consumer start", function()
	helpers.it("waits for the target window before it runs", function()
		scope({}, function(world)
			helpers.assert_eq(world.requested, "public")
			helpers.assert_eq(world.transport, nil)
			local packaged = world_of.DRIVER .. "/?.lua;" .. world_of.DRIVER .. "/?/init.lua;"
			helpers.assert_eq(world.package_path:sub(1, #packaged), packaged)
			local shared = world_of.DRIVER:gsub("[^/]+$", "_shared")
			helpers.assert_true(world.package_path:find(
				packaged .. shared .. "/?.lua;" .. shared .. "/?/init.lua;", 1, true) == 1)
			local timer = boot(world)
			helpers.assert_eq(timer.stops, 1)
			helpers.assert_eq(world.context.started, true)
			timer.fire()
			helpers.assert_eq(world.context.limit, 8)
			helpers.assert_eq(world.probe.starts, 1)
			helpers.assert_eq(world.started, nil, "Capture waits for the context probe")
			helpers.assert_true(world.probe_view ~= nil)
			timer.fire()
			helpers.assert_eq(world.probe.starts, 1)
			world.probe.complete()
			helpers.assert_eq(world.started, { CONFIG.cli, { "--hs274-capture", "25" } })
			helpers.assert_eq(world.resets, { "batch", "ngram" })
			helpers.assert_eq({ world.state.initialized, world.state.device_id }, { true, "hs274-native-fixture" })
		end)
	end)

	helpers.it("keeps waiting until the window has the focus on a text field", function()
		for _, unsettled in ipairs({ { window_absent = true }, { focus = "none" }, { focus = 8 }, { role = "AXButton" },
			{ role = "none" } }) do
			scope({ window_absent = unsettled.window_absent }, function(world)
				world.focus, world.role = unsettled.focus, unsettled.role or "AXTextField"
				world.on_target()
				local timer = world_of.timer(world, BOOT)
				world.now = 1000 + 2000000000 - 1
				timer.fire()
				helpers.assert_eq(world_of.result(world), nil)
				helpers.assert_eq(world.transport, nil)
				world.now = 1000 + 2000000000
				timer.fire()
				reports(world, unsettled.window_absent and "did not appear" or "did not settle before its deadline")
				helpers.assert_eq(world.transport, nil)
				helpers.assert_eq(timer.stops, 1)
				helpers.assert_eq(world.deleted, 1)
			end)
		end
	end)

	helpers.it("records what it saw of the focus", function()
		scope({}, function(world)
			world.focus = 8
			world.on_target()
			local timer = world_of.timer(world, BOOT)
			timer.fire()
			world.now = world.now + 2000000000
			timer.fire()
			local _, result = errors_of(world)
			helpers.assert_eq(result.field_focus, { source = "native AX", accessibility = true, value = false,
				fixture_id = 7, focused_id = 8, role = "AXTextField", expected_pid = 42, frontmost_pid = 99 })
			helpers.assert_eq(result.runtime, "native Hammerspoon")
			helpers.assert_eq(result.coverage, "fixture_only")
			helpers.assert_eq(result.error_count, #result.errors)
		end)
	end)

	helpers.it("refuses a boot timer it cannot have or stop", function()
		scope({ no_timer = BOOT }, function(world)
			world.on_target()
			reports(world, "Native fixture boot timer was refused")
		end)
		scope({ stop_refused = BOOT }, function(world)
			boot(world)
			local first = world_of.result(world).errors[1]
			helpers.assert_true(first:find("Native focus timer did not stop", 1, true) ~= nil, first)
			helpers.assert_eq(world.transport, nil)
		end)
	end)
end)

helpers.describe("native capture consumer failures", function()
	helpers.it("publishes a failure of the target itself and releases what it holds", function()
		scope({}, function(world)
			boot(world)
			world.target_failed("independent target failure")
			helpers.assert_eq(world_of.result(world).errors, { "independent target failure" })
			helpers.assert_eq(world.transport_stops, 1)
			helpers.assert_eq(world.context.stops, 1)
			helpers.assert_eq(world.deleted, 1)
			helpers.assert_eq(world.owner.window, nil)
		end)
	end)

	helpers.it("ignores the focus timer once failed, and adds no error of its own", function()
		scope({ window_absent = true }, function(world)
			world.on_target()
			local timer = world_of.timer(world, BOOT)
			world.target_failed("independent target failure")
			world.now = world.now + 2000000000
			timer.fire()
			helpers.assert_eq(world_of.result(world).errors, { "independent target failure" })
			helpers.assert_eq(timer.stops, 1)
		end)
		scope({}, function(world)
			world.target_failed("independent target failure")
			helpers.assert_eq(world_of.result(world).errors, { "independent target failure" })
		end)
	end)

	helpers.it("adds a focus timer that will not stop to the failure", function()
		scope({ window_absent = true, stop_refused = BOOT }, function(world)
			world.on_target()
			world.target_failed("independent target failure")
			local errors = world_of.result(world).errors
			helpers.assert_eq(#errors, 2)
			helpers.assert_true(errors[2]:find("Native focus timer did not stop", 1, true) ~= nil)
		end)
	end)

	helpers.it("keeps the accepted focus and the unreadable element's reason", function()
		scope({}, function(world)
			boot(world)
			helpers.assert_eq(settle(world).field_focus.value, true)
		end)
		scope({}, function(world)
			world.role = "none"
			world.on_target()
			local timer = world_of.timer(world, BOOT)
			timer.fire()
			world.now = world.now + 2000000000
			timer.fire()
			helpers.assert_eq(world_of.result(world).field_focus.element_error, "no element")
		end)
	end)
end)

helpers.describe("native capture consumer cleanup", function()
	helpers.it("publishes a start that fails at once", function()
		scope({ target_refused = true }, function(world)
			reports(world, "independent target module refusal")
		end)
	end)

	helpers.it("settles a run that failed before its probe or its stop poll existed", function()
		for _, fault in ipairs({ { probe_refused = true }, { no_poll = true } }) do
			scope(fault, function(world)
				boot(world)
				helpers.assert_eq(#world_of.result(world).errors, 1)
				local result = settle(world)
				helpers.assert_eq(result.settled, true)
				helpers.assert_eq(#result.errors, 1)
			end)
		end
	end)

	helpers.it("names every cleanup refusal", function()
		for _, case in ipairs({
			{ { delete = "raises" }, "window cleanup failed" },
			{ { delete = "refuses" }, "window cleanup failed" },
			{ { context_stop_fails = true }, "independent context refusal" },
		}) do
			scope(case[1], function(world)
				boot(world)
				world.target_failed("independent target failure")
				reports(world, case[2])
				if case[1].delete then helpers.assert_true(world.owner.window ~= nil, "A live window is kept") end
			end)
		end
	end)
end)

helpers.describe("native capture consumer permission", function()
	helpers.it("asks for accessibility once and starts when granted", function()
		scope({ accessibility = false }, function(world)
			helpers.assert_eq(world.written[1], { path = CONFIG.permission_request, value = { requested = true } })
			helpers.assert_eq(world.prompted, { true })
			local timer = world_of.timer(world, PERMISSION)
			timer.fire()
			helpers.assert_eq(world.requested, nil)
			world.existing[CONFIG.permission_ready] = "file"
			timer.fire()
			helpers.assert_eq(world_of.result(world), nil)
			world.accessibility = true
			timer.fire()
			helpers.assert_eq(timer.stops, 1)
			helpers.assert_eq(world.requested, "public")
			timer.fire()
			helpers.assert_eq(timer.stops, 1)
		end)
	end)

	helpers.it("does not start before the approval is signaled, even if already granted", function()
		scope({ accessibility = false }, function(world)
			world.accessibility = true
			world_of.timer(world, PERMISSION).fire()
			helpers.assert_eq(world.requested, nil)
		end)
	end)

	helpers.it("fails when permission is not granted in two seconds after the approval", function()
		scope({ accessibility = false }, function(world)
			local timer = world_of.timer(world, PERMISSION)
			world.existing[CONFIG.permission_ready] = "file"
			timer.fire()
			world.now = world.now + 2000000000 - 1
			timer.fire()
			helpers.assert_eq(world_of.result(world), nil)
			world.now = world.now + 1
			timer.fire()
			reports(world, "permission was not granted")
			helpers.assert_eq(timer.stops, 1)
			timer.fire()
			local _, result = errors_of(world)
			helpers.assert_eq(#result.errors, 1)
		end)
	end)

	helpers.it("fails when stopped, when the request cannot be published or the timer is refused", function()
		scope({ accessibility = false }, function(world)
			world.existing[CONFIG.stop] = "file"
			world_of.timer(world, PERMISSION).fire()
			reports(world, "Stopped while awaiting native accessibility permission")
		end)
		scope({ accessibility = false, unwritable = CONFIG.permission_request }, function(world)
			reports(world, "Cannot publish permission request")
			helpers.assert_eq(world.prompted, {})
		end)
		scope({ accessibility = false, no_timer = PERMISSION }, function(world)
			reports(world, "Native permission timer was refused")
		end)
		scope({ accessibility = false, stop_refused = PERMISSION }, function(world)
			local timer = world_of.timer(world, PERMISSION)
			world.existing[CONFIG.permission_ready] = "file"
			timer.fire()
			world.accessibility = true
			timer.fire()
			local errors = world_of.result(world).errors
			helpers.assert_true(errors[1]:find("Native permission timer did not stop", 1, true) ~= nil)
			helpers.assert_eq(#errors, 2)
			helpers.assert_true(errors[2]:find("Native permission timer did not stop", 1, true) ~= nil)
			helpers.assert_eq(world.requested, nil)
		end)
	end)

	helpers.it("raises when the result itself cannot be published", function()
		scope({ unwritable = CONFIG.result }, function(world)
			helpers.assert_eq(pcall(world.target_failed, "independent target failure"), false)
		end)
	end)
end)
