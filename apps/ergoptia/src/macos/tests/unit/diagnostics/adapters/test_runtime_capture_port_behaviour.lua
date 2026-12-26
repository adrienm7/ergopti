--- tests/unit/diagnostics/adapters/test_runtime_capture_port_behaviour.lua

--- ==============================================================================
--- MODULE: Owned Runtime Capture Port Edges (macOS)
--- DESCRIPTION:
--- Complements test_runtime_capture_port.lua with the exact refusal and loss
--- texts, the shared retry constants, the retried start that fails, the second
--- loss of a port that was never prepared, and the stop observer that stays.
--- ==============================================================================

local helpers = require("tests.helpers")

local TARGET = "diagnostics.adapters.runtime_capture_port"
local PIN = { requirement = "req", batch_limit = 1, frame_limit = 1, history_capacity = 1 }
local REFUSED = "still ending"

--- Loads the port over a modelled session, source and timer.
--- @param body function fn(port, world, Port).
local function with_port(body)
	local world = { errors = {}, warnings = {}, infos = {}, phases = {}, acquire = {}, acquisitions = 0, timers = {},
		cancelled = {}, commits = {}, stops = {}, prepared = 0, shutdowns = 0, start_result = true,
		launcher = "/launcher", available = true, retired = false }
	local logger = helpers.make_logger_stub()
	local function record(list) return function(_, format, ...) list[#list + 1] = string.format(format, ...) end end
	logger.error, logger.warn, logger.info = record(world.errors), record(world.warnings), record(world.infos)
	logger.start, logger.success = record(world.phases), record(world.phases)
	helpers.with_stub_scope({ TARGET, "core.logger.engine.logger", "layouts.adapters.installed_physical_source" },
		function()
			package.loaded["core.logger.engine.logger"] = logger
			package.loaded["layouts.adapters.installed_physical_source"] = { STREAM_ROLE = "--role" }
			local Port = require(TARGET)
			local manager = {
				start = function() return world.start_result, world.start_failure end,
				stop = function(observer) world.stops[#world.stops + 1] = { observer = observer } end,
				retired = function() return world.retired end,
				status = function() return { state = "admitted" } end,
			}
			local port = Port.new({
				source = {
					available = function() return world.available, "why unavailable" end,
					launcher = function() return world.launcher, "why no launcher" end,
					acquire = function()
						world.acquisitions = world.acquisitions + 1
						if world.on_acquire then world.on_acquire() end
						local answer = table.remove(world.acquire, 1) or { true }
						return table.unpack(answer, 1, 5)
					end,
					shutdown = function() world.shutdowns = world.shutdowns + 1 end,
					closed = function() return true end,
					spawn = function() end,
				},
				history = { prepare_managed_metrics = function(_, on_refused)
					world.prepared = world.prepared + 1
					world.on_refused = on_refused
					if world.refuse_prepare then return nil, "no media" end
					return manager
				end },
				timer = {
					after = function(seconds, callback)
						local handle = { seconds = seconds, callback = callback }
						world.timers[#world.timers + 1] = handle
						local commit = table.remove(world.commits, 1)
						if commit == nil then commit = true end
						return handle, commit
					end,
					cancel = function(handle) world.cancelled[#world.cancelled + 1] = handle end,
				},
			})
			world.lost = {}
			port.on_lost(function(reason) world.lost[#world.lost + 1] = reason end)
			body(port, world, Port)
		end)
end

helpers.describe("runtime capture port: shared constants and refusals", function()
	helpers.it("takes its retry cadence and refusal names from the shared sources", function()
		with_port(function(_, _, Port)
			local Owner = require("keyboard.adapters.runtime.owner")
			helpers.assert_eq(Port.ACQUIRE_RETRY_SEC, 1)
			helpers.assert_eq(Port.ACQUIRE_ATTEMPTS, 15)
			helpers.assert_eq(Port.REFUSAL, { RUNTIME_IDENTITY = Owner.REASON.IDENTITY_REFUSED,
				APP_IDENTITY = Owner.REASON.APP_IDENTITY_REFUSED })
			helpers.assert_eq(Port.PIN_FIELDS, { "requirement", "batch_limit", "frame_limit", "history_capacity" })
		end)
	end)

	helpers.it("logs why each declaration is refused", function()
		local cases = {
			{ nil, "the capture declaration is missing" },
			{ { requirement = "a\0b" }, "the pinned requirement is missing or malformed" },
			{ { requirement = "a\rb" }, "the pinned requirement is missing or malformed" },
			{ { requirement = "r", batch_limit = 0 }, "the pinned batch_limit is not a positive integer" },
			{ { requirement = "r", batch_limit = 1, frame_limit = 1 },
				"the pinned history_capacity is not a positive integer" },
		}
		for _, case in ipairs(cases) do
			with_port(function(port, world)
				helpers.assert_eq(port.start(case[1]), false)
				helpers.assert_eq(world.errors, { "Physical capture not started: " .. case[2] .. "." })
				helpers.assert_eq(world.acquisitions, 0)
			end)
		end
	end)

	helpers.it("accepts the smallest positive limits", function()
		with_port(function(port) helpers.assert_eq(port.start(PIN), true) end)
	end)

	helpers.it("refuses without a launcher, before acquiring", function()
		with_port(function(port, world)
			world.launcher = nil
			helpers.assert_eq(port.start(PIN), false)
			helpers.assert_eq(world.acquisitions, 0)
			helpers.assert_eq(world.errors, { "Physical capture not started: no launcher (why no launcher)." })
		end)
	end)

	helpers.it("retries only a literally transient refusal and opens only on a literal hold", function()
		with_port(function(port, world)
			world.acquire = { { "held", "why", "yes" } }
			helpers.assert_eq(port.start(PIN), false)
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_eq(world.prepared, 0)
			helpers.assert_eq(world.errors, { "Physical capture not started: why." })
		end)
	end)

	helpers.it("starts only a session that answers literally true", function()
		with_port(function(port, world)
			world.start_result, world.start_failure = "yes", "odd"
			helpers.assert_eq(port.start(PIN), false)
			helpers.assert_eq(world.errors, { "Physical capture session did not start (odd)." })
		end)
	end)
end)

helpers.describe("runtime capture port: logged outcomes", function()
	helpers.it("pairs the start of the session with its success", function()
		with_port(function(port, world)
			port.start(PIN)
			helpers.assert_eq(world.phases, { "Starting the physical capture session…",
				"Physical capture session started." })
		end)
	end)

	helpers.it("names a second start, an unavailable source and a refused preparation", function()
		with_port(function(port, world)
			port.start(PIN)
			port.start(PIN)
			helpers.assert_eq(world.errors, { "Physical capture not started: a managed session is single-use in one "
				.. "Lua VM; reload to restart." })
		end)
		with_port(function(port, world)
			world.available = false
			port.start(PIN)
			helpers.assert_eq(world.errors,
				{ "Physical capture not started: the installed source is unavailable (why unavailable)." })
		end)
		with_port(function(port, world)
			world.refuse_prepare = true
			port.start(PIN)
			helpers.assert_eq(world.errors,
				{ "Physical capture not started: the managed session was refused (no media)." })
		end)
	end)

	helpers.it("warns which reinstall an identity refusal names", function()
		for proof, sentence in pairs({
			runtime = "the remapping engine is offered for reinstallation.",
			app_signature = "reinstalling the application is named.",
		}) do
			with_port(function(port, world)
				world.acquire = { { false, "proof failed", false, "identity", proof } }
				port.start(PIN)
				helpers.assert_eq(world.warnings, { "Physical capture not started: proof failed; " .. sentence })
			end)
		end
	end)
end)

helpers.describe("runtime capture port: retried acquisition", function()
	helpers.it("waits the shared delay and reports the number of attempts once acquired", function()
		with_port(function(port, world)
			world.acquire = { { false, REFUSED, true }, { false, REFUSED, true } }
			helpers.assert_eq(port.start(PIN), true)
			helpers.assert_eq(world.warnings,
				{ "The native capture owner is not free yet: still ending; retrying every 1.0 s." })
			helpers.assert_eq(world.timers[1].seconds, 1)
			world.timers[1].callback()
			world.timers[2].callback()
			helpers.assert_eq(world.infos, { "The native capture owner was acquired after 3 attempts." })
			helpers.assert_eq(port.status(), { state = "admitted" }, "the acquisition is no longer pending")
			helpers.assert_eq(world.lost, {})
		end)
	end)

	helpers.it("counts the attempts in the exhausted loss, one retry short of nothing", function()
		with_port(function(port, world, Port)
			for index = 1, Port.ACQUIRE_ATTEMPTS do world.acquire[index] = { false, REFUSED, true } end
			port.start(PIN)
			for index = 1, Port.ACQUIRE_ATTEMPTS - 2 do world.timers[index].callback() end
			helpers.assert_eq(world.lost, {}, "one attempt remains")
			world.timers[Port.ACQUIRE_ATTEMPTS - 1].callback()
			helpers.assert_eq(world.lost, { "still ending after 15 attempts" })
			helpers.assert_eq(#world.timers, Port.ACQUIRE_ATTEMPTS - 1)
			helpers.assert_eq(world.errors,
				{ "The physical capture session was refused: still ending after 15 attempts." })
		end)
	end)

	helpers.it("reports a session that does not start after a retry", function()
		for _, spoil in ipairs({ { "start_result", false }, { "refuse_prepare", true } }) do
			with_port(function(port, world)
				world[spoil[1]] = spoil[2]
				world.acquire = { { false, REFUSED, true } }
				port.start(PIN)
				world.timers[1].callback()
				helpers.assert_eq(world.lost, { "the physical capture did not start" })
			end)
		end
	end)

	helpers.it("reports a retry that cannot be scheduled and drops the acquisition", function()
		with_port(function(port, world)
			world.acquire = { { false, REFUSED, true }, { false, REFUSED, true } }
			world.commits = { true, false }
			port.start(PIN)
			world.timers[1].callback()
			helpers.assert_eq(world.lost, { "the native capture owner's acquisition could not be retried" })
			helpers.assert_eq(port.status(), { state = "stopped" })
			helpers.assert_eq(world.errors[1], "The native capture owner's next acquisition could not be scheduled.")
		end)
	end)
end)

helpers.describe("runtime capture port: acquisition ownership", function()
	helpers.it("reports the loss of a later start again", function()
		with_port(function(port, world)
			local no = { false, "gone", false }
			world.acquire = { { false, REFUSED, true }, no }
			port.start(PIN)
			world.timers[1].callback()
			world.acquire = { { false, REFUSED, true }, no }
			port.start(PIN)
			world.timers[2].callback()
			helpers.assert_eq(world.lost, { "gone", "gone" })
		end)
	end)

	helpers.it("cancels the armed retry on stop, and a late firing acquires nothing", function()
		with_port(function(port, world)
			world.acquire = { { false, REFUSED, true } }
			port.start(PIN)
			port.stop()
			helpers.assert_eq(#world.cancelled, 1)
			helpers.assert_true(rawequal(world.cancelled[1], world.timers[1]))
			world.timers[1].callback()
			helpers.assert_eq(world.acquisitions, 1)
			helpers.assert_eq(world.prepared, 0)
		end)
	end)

	helpers.it("does not cancel the retry that already fired", function()
		with_port(function(port, world)
			world.acquire = { { false, REFUSED, true }, { false, "gone", false } }
			port.start(PIN)
			world.on_acquire = function() port.stop() end
			world.timers[1].callback()
			helpers.assert_eq(world.cancelled, {})
		end)
	end)

	helpers.it("refuses a second start while pending and names why", function()
		with_port(function(port, world)
			world.acquire = { { false, REFUSED, true } }
			port.start(PIN)
			helpers.assert_eq(port.start(PIN), false)
			helpers.assert_eq(world.errors,
				{ "Physical capture not started: the native owner's acquisition is already pending." })
		end)
	end)
end)

helpers.describe("runtime capture port: stop observer", function()
	helpers.it("keeps the last observer when a later stop passes none", function()
		with_port(function(port, world)
			port.start(PIN)
			local settled = {}
			port.stop(function(value) settled[#settled + 1] = value end)
			port.stop()
			helpers.assert_nil(world.stops[2].observer)
			world.stops[1].observer(true)
			helpers.assert_eq(settled, { true })
		end)
	end)

	helpers.it("releases the native owner even when the observer arrives first", function()
		with_port(function(port, world)
			port.start(PIN)
			port.stop(function() end)
			world.stops[1].observer(true)
			world.retired = true
			helpers.assert_eq(port.stop(), true)
			helpers.assert_eq(world.shutdowns, 1)
		end)
	end)

	helpers.it("does not take a truthy retirement for a settled one", function()
		with_port(function(port, world)
			port.start(PIN)
			world.retired = "yes"
			helpers.assert_eq(port.stop(), false)
			helpers.assert_eq(world.shutdowns, 0)
		end)
	end)
end)
