--- tests/unit/metrics/engine/physical/test_receiver_and_stream_edges.lua

--- Releases without a hold owner, the uncounted report, editor position requests
--- and the errors the receiver and its transport hand on unchanged.
local helpers = require("tests.helpers")
local Delivery = require("metrics.engine.capture.physical_delivery")
local Transport = require("metrics.engine.capture.physical_transport")
local Frames = require("tests.support.layouts.physical_stream_frames")

local DEVICE = "41"

--- Opens a receiver whose baseline is complete; `ports` overrides its ports.
local function receiver_with(ports)
	local observed = { presses = {} }
	local dependencies = { batch_limit = 8, keycode = Frames.keycode,
		admit = function() return "fixture-capture" end,
		context = function() return { allowed = true, app = "Fixture", timestamp = "2026-09-12 12:00:00.000" } end,
		emit = function(press) observed.presses[#observed.presses + 1] = press; return true end }
	for name, port in pairs(ports or {}) do dependencies[name] = port end
	local receiver = Delivery.new(dependencies)
	local frames = Frames.new("fixture", "1", { DEVICE })
	receiver.open(frames.opened)
	receiver.baseline(frames.page)
	receiver.baseline(frames.ready)
	return receiver, observed
end

--- Builds one batch of rows, each { usage, value } on the keyboard page.
local function batch(rows)
	local records = {}
	for index, row in ipairs(rows) do
		records[index] = { sequence = tostring(index), device = DEVICE, timestamp = tostring(index * 10),
			has_page = true, has_usage = true, page = 7, usage = row[1], value = row[2], has_cookie = true,
			cookie = row[1] }
	end
	return { version = 1, kind = "batch", incarnation = "fixture", lease = "1", coverage = "fixture_only",
		records = records }
end

helpers.describe("physical receiver credits and reports", function()
	helpers.it("credits a press once, not its release or a repeated value", function()
		local receiver, observed = receiver_with()
		receiver.deliver(batch({ { 44, "1" }, { 44, "1" }, { 44, "0" } }))
		helpers.assert_eq(#observed.presses, 1)
	end)

	helpers.it("reports uncounted usages in a stable order", function()
		local receiver = receiver_with({ keycode = function() return nil, "unmapped" end })
		receiver.deliver(batch({ { 53, "1" }, { 44, "1" }, { 41, "1" } }))
		local usages = {}
		for _, row in ipairs(receiver.uncounted()) do usages[#usages + 1] = row.usage end
		helpers.assert_eq(usages, { 41, 44, 53 })
	end)

	helpers.it("frees the position request once its editor is gone after receiving", function()
		local receiver = receiver_with()
		local current, received = true, 0
		local token = receiver.capture_position(function() return current end,
			function() received = received + 1; current = false end)
		receiver.deliver(batch({ { 44, "1" } }))
		helpers.assert_eq(received, 1)
		helpers.assert_eq(receiver.position_available(), true)
		helpers.assert_eq(receiver.cancel_position(token), true)
	end)

	helpers.it("hands a sink's own error on unchanged", function()
		local marker = "sink marker"
		local receiver = receiver_with({ emit = function() error(marker, 0) end })
		local ok, failure = pcall(receiver.deliver, batch({ { 44, "1" } }))
		helpers.assert_eq(ok, false)
		helpers.assert_eq(failure, marker)
	end)

	helpers.it("names a delivery revoked by its own mapping or clock port", function()
		local receiver
		local function revoke(value) return function() receiver.stop(); return value end end
		local holds = { convert = revoke(1), context = function() return { allowed = true } end,
			emit = function() return true end }
		for index, ports in ipairs({ { keycode = revoke(49) }, { holds = holds } }) do
			receiver = receiver_with(ports)
			local ok, failure = pcall(receiver.deliver, batch({ { 44, "1" } }))
			helpers.assert_eq(ok, false, tostring(index))
			helpers.assert_true(tostring(failure):find("Physical delivery was revoked", 1, true) ~= nil,
				tostring(failure))
		end
	end)
end)

--- Builds a transport over an accepting receiver; `change` edits its ports.
local function transport_with(change)
	local observed = { errors = {}, writes = {} }
	local task = {}
	function task.onSettled(callback) observed.settle = callback; return true end
	function task.start() return true end
	function task.set_input(bytes) observed.writes[#observed.writes + 1] = bytes; return true end
	function task.terminate() return true, "pending" end
	local frames = Frames.new("fixture", "1", { DEVICE })
	local dependencies = { frame_limit = 32,
		receiver = receiver_with(),
		spawn = function(_, _, _, chunk) observed.chunk = chunk; return task end,
		decode = function() return frames.opened end,
		encode = function() return "receipt" end,
		on_error = function(message) observed.errors[#observed.errors + 1] = message end,
		on_settled = function() end }
	dependencies.receiver = { open = function() end, active = function() return true end, stop = function() end,
		baseline = function() return "1" end, deliver = function() return "1" end }
	if change then change(dependencies) end
	return Transport.new(dependencies), observed
end

--- Starts a transport, feeds one line and returns the single error it reported.
local function refused_line(change)
	local transport, observed = transport_with(change)
	helpers.assert_eq(transport.start("/fixture/capture", {}), true)
	observed.chunk(nil, "opened\n")
	helpers.assert_eq(#observed.errors, 1)
	helpers.assert_eq(#observed.writes, 0)
	return observed.errors[1]
end

helpers.describe("physical transport refusals", function()
	helpers.it("refuses a frame limit that is not a positive whole number", function()
		for _, limit in ipairs({ 0, -4, 2.5 }) do
			local ok = pcall(transport_with, function(ports) ports.frame_limit = limit end)
			helpers.assert_eq(ok, false, tostring(limit))
		end
	end)

	helpers.it("says why an acknowledgement could not be written", function()
		local cause = refused_line(function(ports) ports.encode = function() return nil, "encoder broke" end end)
		helpers.assert_true(cause:find("encoder broke", 1, true) ~= nil, cause)
		local split = refused_line(function(ports) ports.encode = function() return "two\nlines" end end)
		helpers.assert_true(split:find("acknowledgement encoding", 1, true) ~= nil, split)
	end)

	helpers.it("says that the native task was not created", function()
		local transport, observed = transport_with(function(ports) ports.spawn = function() end end)
		helpers.assert_eq(transport.start("/fixture/capture", {}), false)
		helpers.assert_true(observed.errors[1]:find("Physical task was not created", 1, true) ~= nil,
			observed.errors[1])
	end)

	helpers.it("raises the error observer's own error and accepts late output quietly", function()
		local marker = "observer marker"
		local transport, observed = transport_with(function(ports)
			ports.decode = function() return nil, "bad line" end
			ports.on_error = function() error(marker, 0) end
		end)
		transport.start("/fixture/capture", {})
		local ok, failure = pcall(observed.chunk, nil, "x\n")
		helpers.assert_eq(ok, false)
		helpers.assert_eq(failure, marker)
		helpers.assert_eq(observed.chunk(nil, "late\n"), true)
	end)
end)
