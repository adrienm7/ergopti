--- tests/unit/diagnostics/engine/test_capture_consumer_stream.lua

--- While capturing, the consumer must keep only presses its context owner and
--- aggregator accept, retain the raw stream, and settle leaving nothing open.
local helpers = require("tests.helpers")
local world_of = require("tests.support.diagnostics.hs274_capture_world")
local CONFIG = world_of.CONFIG

local BOOT, STOP_POLL = 0.02, 0.02

local function started(options, callback)
	world_of.scope(options or {}, function(world)
		world.on_target()
		world_of.timer(world, BOOT).fire()
		callback(world)
	end)
end

local function settle(world)
	world.transport.on_settled()
	world_of.timer(world, 0).fire()
	return assert(world_of.result(world), "no result was published")
end

local function errors_of(result) return table.concat(result.errors, "\n") end

local function press(overrides)
	local value = { capture = "c1", device = "d1", keycode = 11, app = "ObservedApp", timestamp = 5 }
	for key, item in pairs(overrides or {}) do value[key] = item end
	return value
end

local function frame_line(world)
	return world.transport.decode("{\"frame\":1}")
end

helpers.describe("native capture consumer receiving", function()
	helpers.it("wires the transport to the receiver and records the run's facts", function()
		started({}, function(world)
			helpers.assert_eq(world.transport.receiver, "receiver")
			helpers.assert_eq(world.transport.frame_limit, CONFIG.frame_limit)
			helpers.assert_eq(world.delivery.batch_limit, CONFIG.batch_limit)
			helpers.assert_eq(world.transport.encode(), "encoded")
			local result = settle(world)
			helpers.assert_eq(result.clock, CONFIG.clock)
			helpers.assert_eq(result.clock_samples, {})
			helpers.assert_eq(result.capture_started_ns, "1000")
			helpers.assert_eq(result.context_observations, {})
			helpers.assert_eq(result.context_source, "native app/window/AX")
			helpers.assert_eq(result.context_probe, {})
		end)
	end)

	helpers.it("admits only fixture coverage", function()
		started({}, function(world)
			local frame = { coverage = "fixture_only", incarnation = "i1", lease = "l1" }
			helpers.assert_eq(world.delivery.admit(frame), "i1/l1")
			local ok, detail = pcall(world.delivery.admit, { coverage = "production", incarnation = "i", lease = "l" })
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find("Unexpected native coverage", 1, true) ~= nil)
			helpers.assert_eq(settle(world).opened, frame)
		end)
	end)

	helpers.it("resolves the context at the converted native time, never from the future", function()
		started({}, function(world)
			helpers.assert_eq(world.delivery.context(300, "d1"), "resolved 600")
			helpers.assert_eq(world.delivery.context(500, "d2"), "resolved 1000")
			local ok, detail = pcall(world.delivery.context, 501, "d3")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find("later than its delivery", 1, true) ~= nil)
			local result = settle(world)
			helpers.assert_eq(result.contexts, { { timestamp = 300, device = "d1" }, { timestamp = 500, device = "d2" },
				{ timestamp = 501, device = "d3" } })
			helpers.assert_eq(result.clock_samples, { { original_ns = "600", observed_ns = "1000" },
				{ original_ns = "1000", observed_ns = "1000" } })
		end)
	end)

	helpers.it("maps only declared keyboard usages", function()
		started({}, function(world)
			helpers.assert_eq(world.delivery.keycode(7, 4), 0)
			helpers.assert_eq(world.delivery.keycode(7, 5), 11)
			for _, unmapped in ipairs({ { 7, 6 }, { 8, 4 }, { 12, 5 } }) do
				local keycode, reason = world.delivery.keycode(unmapped[1], unmapped[2])
				helpers.assert_eq({ keycode, reason }, { nil, "unmapped_usage" })
			end
		end)
	end)
end)

helpers.describe("native capture consumer presses", function()
	helpers.it("counts a press once the aggregator accepted it", function()
		started({}, function(world)
			helpers.assert_eq(world.delivery.emit(press()), true)
			local entry = { action = "physical_press", capture = "c1", device = "d1", keycode = 11,
				app = "ObservedApp", timestamp = 5 }
			helpers.assert_eq(world.walked, { entry })
			world.state.agg_batch.kc_ngram = { a = { keycode = 11, count = 2 }, b = { keycode = 11, count = 3 },
				c = { keycode = 0, count = 1 } }
			local result = settle(world)
			helpers.assert_eq(result.presses, { entry })
			helpers.assert_eq(result.counts, { ["11"] = 5, ["0"] = 1 })
		end)
	end)

	helpers.it("refuses a press without an initialized aggregator, or revoked by it", function()
		started({}, function(world)
			world.state.initialized = false
			local ok, detail = pcall(world.delivery.emit, press())
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find("aggregator is not initialized", 1, true) ~= nil)
			helpers.assert_eq(world.walked, {})
		end)
		started({ revoked = true }, function(world)
			local ok, detail = pcall(world.delivery.emit, press())
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find("aggregation was revoked", 1, true) ~= nil)
			helpers.assert_eq(settle(world).presses, {})
		end)
	end)

	helpers.it("refuses to overwrite a capture output", function()
		for _, path in ipairs({ CONFIG.stream, CONFIG.diagnostics }) do
			world_of.scope({}, function(world)
				world.existing[path] = "file"
				world.on_target()
				world_of.timer(world, BOOT).fire()
				helpers.assert_true(errors_of(world_of.result(world)):find("Capture outputs already exist", 1, true) ~= nil)
				helpers.assert_eq(world.transport, nil)
				helpers.assert_eq(next(world.files), nil)
			end)
		end
	end)
end)

local function spawn(world)
	local seen = {}
	local returned = world.transport.spawn("/private/cli", { "a" }, function(...) seen.done = { ... } end,
		function(...) seen.chunk = { ... } return "chunk answer" end)
	return returned, seen
end

helpers.describe("native capture consumer stream", function()
	helpers.it("retains the raw stream and the child's diagnostics as they arrive", function()
		started({}, function(world)
			local returned, seen = spawn(world)
			helpers.assert_eq(returned, "native task")
			helpers.assert_eq(world.spawned.executable, "/private/cli")
			helpers.assert_eq(world.spawned.arguments, { "a" })
			helpers.assert_eq(frame_line(world), { line = "{\"frame\":1}" })
			helpers.assert_eq(world.files[CONFIG.stream].flushed, "{\"frame\":1}\n")
			helpers.assert_eq(world.spawned.chunk("task", "out", "warn "), "chunk answer")
			helpers.assert_eq(seen.chunk, { "task", "out", "warn " })
			world.spawned.chunk("task", "out", "")
			world.spawned.chunk("task", "out", nil)
			world.spawned.done(3, "rest", "last")
			helpers.assert_eq(seen.done, { 3, "rest", "last" })
			helpers.assert_eq(world.files[CONFIG.diagnostics].flushed, "warn last")
			local result = settle(world)
			helpers.assert_eq(result.exit, 3)
			helpers.assert_eq(result.errors, {})
		end)
	end)

	helpers.it("writes nothing for an empty diagnostic", function()
		started({ write_refused = CONFIG.diagnostics }, function(world)
			local _, seen = spawn(world)
			helpers.assert_eq(world.spawned.chunk("task", "out", ""), "chunk answer")
			helpers.assert_eq(world.spawned.chunk("task", "out", nil), "chunk answer")
			world.spawned.done(0, "", "")
			helpers.assert_eq(seen.done[1], 0)
			helpers.assert_eq(settle(world).errors, {})
		end)
		started({ flush_refused = CONFIG.diagnostics }, function(world)
			spawn(world)
			world.spawned.chunk("task", "out", "warn")
			local errors = settle(world).errors
			helpers.assert_eq(#errors, 1)
			helpers.assert_true(errors[1]:find("independent flush refusal", 1, true) ~= nil)
		end)
	end)

	helpers.it("records a diagnostics file that cannot be written or flushed", function()
		for _, fault in ipairs({ "write_refused", "flush_refused" }) do
			local reason = fault == "write_refused" and "independent write refusal" or "independent flush refusal"
			started({ [fault] = CONFIG.diagnostics }, function(world)
				local _, seen = spawn(world)
				helpers.assert_eq(world.spawned.chunk("task", "out", "warn"), true)
				helpers.assert_eq(seen.chunk, nil, "An unretained chunk is not consumed")
				helpers.assert_eq(world.transport_stops, 1)
				world.spawned.done(0, "", "warn")
				helpers.assert_eq(seen.done[1], 0)
				local result = settle(world)
				helpers.assert_eq(#result.errors, 2)
				helpers.assert_true(result.errors[1]:find(reason, 1, true) ~= nil)
				helpers.assert_true(result.errors[2]:find(reason, 1, true) ~= nil)
			end)
		end
	end)

	helpers.it("refuses a stream line it cannot keep", function()
		for _, fault in ipairs({ "write_refused", "flush_refused" }) do
			started({ [fault] = CONFIG.stream }, function(world)
				helpers.assert_eq(pcall(frame_line, world), false, fault)
			end)
		end
	end)
end)

helpers.describe("native capture consumer errors", function()
	helpers.it("records transport and context errors", function()
		started({}, function(world)
			world.transport.on_error("independent transport error")
			world.context.failed("independent context error")
			helpers.assert_eq(world.transport_stops, 1)
			helpers.assert_eq(settle(world).errors, { "independent transport error", "independent context error" })
		end)
		started({ context_fails_at_start = true }, function(world)
			helpers.assert_eq(world.transport_stops, 0)
			helpers.assert_eq(settle(world).errors, { "independent context failure" })
		end)
	end)
end)

helpers.describe("native capture consumer ending", function()
	helpers.it("stops on request", function()
		started({}, function(world)
			local poll = world_of.timer(world, STOP_POLL)
			poll.fire()
			world.existing[CONFIG.stop] = "directory"
			poll.fire()
			helpers.assert_eq(world.transport_stops, 0)
			world.existing[CONFIG.stop] = "file"
			poll.fire()
			helpers.assert_eq(world.transport_stops, 1)
			helpers.assert_eq(settle(world).stop_requested, true)
		end)
	end)

	helpers.it("releases every native owner and publishes on a later callback", function()
		started({}, function(world)
			local poll = world_of.timer(world, STOP_POLL)
			world.transport.on_settled()
			helpers.assert_eq(world_of.result(world), nil)
			helpers.assert_eq(world.probe.stops, 1)
			helpers.assert_eq(world.context.stops, 1)
			helpers.assert_eq(world.deleted, 1)
			helpers.assert_eq(poll.stops, 1)
			helpers.assert_true(world.files[CONFIG.stream].closed and world.files[CONFIG.diagnostics].closed)
			world_of.timer(world, 0).fire()
			local result = world_of.result(world)
			helpers.assert_eq({ result.settled, result.context_stopped, result.errors, result.error_count },
				{ true, true, {}, 0 })
		end)
	end)

	helpers.it("says when the context did not stop or a file did not close", function()
		started({ context_stop_fails = true }, function(world)
			local result = settle(world)
			helpers.assert_eq(result.context_stopped, false)
			helpers.assert_true(errors_of(result):find("independent context refusal", 1, true) ~= nil)
		end)
		for _, path in ipairs({ CONFIG.stream, CONFIG.diagnostics }) do
			started({ close_refused = path }, function(world)
				helpers.assert_eq(pcall(world.transport.on_settled), false)
				helpers.assert_eq(world_of.result(world), nil)
			end)
		end
	end)

	helpers.it("refuses a capture that does not start", function()
		started({ start_refused = true }, function(world)
			local ok, detail = pcall(world.probe.complete)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find("Native capture did not start", 1, true) ~= nil)
		end)
	end)

	helpers.it("keeps what the context looked like when its probe fails", function()
		started({}, function(world)
			world.probe.failed("independent probe failure")
			helpers.assert_eq(world.transport_stops, 1)
			local result = settle(world)
			helpers.assert_eq(result.context_failure, "inspection")
			helpers.assert_eq(result.errors, { "independent probe failure" })
		end)
	end)

	helpers.it("names the result it could not publish", function()
		world_of.scope({ unwritable = CONFIG.result }, function(world)
			local ok, detail = pcall(world.target_failed, "independent target failure")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find("Cannot publish native consumer result", 1, true) ~= nil)
		end)
	end)
end)
