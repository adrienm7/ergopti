--- tests/unit/metrics/engine/physical/test_transport_verdicts.lua

--- ==============================================================================
--- MODULE: Physical Transport Verdicts
--- DESCRIPTION:
--- The transport against a scripted receiver and task: what it reports for each
--- refused frame, what a stop answers at each moment of its life, and which
--- error reaches the caller unchanged.
--- ==============================================================================

local helpers = require("tests.helpers")
local Protocol = require("metrics.engine.capture.physical_protocol")
local Transport = require("metrics.engine.capture.physical_transport")

local FRAME_LIMIT = 8
local FRAMES = {
	opened = { kind = "opened", incarnation = "i", lease = "7", coverage = "complete" },
	batch = { kind = "batch" }, page = { kind = "baseline" },
	lost = { version = 1, kind = "lost", incarnation = "i", lease = "7", coverage = "complete", reason = "overflow" },
}

--- A transport over scripted ports. Each port of `world` may be replaced.
local function scripted()
	local world = { errors = {}, reasons = {}, writes = {}, receipts = {}, receiver_stops = 0, settled = 0,
		terminations = 0, active = true, delivered = 0, decoded = 0 }
	world.receiver = {
		stop = function() world.receiver_stops = world.receiver_stops + 1 end,
		active = function() return world.active end,
		open = function() end,
		baseline = function() return "10" end,
		deliver = function() world.delivered = world.delivered + 1; return "1" end,
	}
	world.task = {
		onSettled = function(settle) world.settle = settle; return true end,
		start = function() return true end,
		set_input = function(bytes) world.writes[#world.writes + 1] = bytes; return true end,
		terminate = function() world.terminations = world.terminations + 1; return true, "asked" end,
	}
	world.options = { receiver = world.receiver, frame_limit = FRAME_LIMIT,
		spawn = function(_, _, exited, chunk) world.exited, world.chunk = exited, chunk; return world.task end,
		decode = function(line) world.decoded = world.decoded + 1; return FRAMES[line], nil end,
		encode = function(receipt) world.receipts[#world.receipts + 1] = receipt; return "receipt" end,
		on_error = function(text, reason) world.errors[#world.errors + 1], world.reasons[#world.reasons + 1] = text, reason end,
		on_settled = function() world.settled = world.settled + 1 end,
	}
	world.begin = function()
		world.transport = Transport.new(world.options)
		return world.transport.start("/fixture/capture", {})
	end
	--- Feeds one chunk to a stream that was opened first.
	world.feed = function(text)
		helpers.assert_true(world.begin())
		world.chunk(nil, "opened\n")
		return world.chunk(nil, text)
	end
	world.reported = function(fragment)
		helpers.assert_eq(#world.errors, 1, fragment)
		helpers.assert_contains(world.errors[1], fragment)
	end
	return world
end

helpers.describe("physical transport construction", function()
	helpers.it("names a missing port, a missing receiver and an unusable limit", function()
		for _, name in ipairs({ "spawn", "decode", "encode", "on_error", "on_settled" }) do
			local world = scripted()
			world.options[name] = nil
			local ok, failure = pcall(Transport.new, world.options)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(failure, "Missing physical transport callback: " .. name)
		end
		local world = scripted()
		world.options.receiver = nil
		helpers.assert_contains(select(2, pcall(Transport.new, world.options)), "Missing physical receiver")
		for _, limit in ipairs({ 0, 1.5, "8" }) do
			world = scripted()
			world.options.frame_limit = limit
			helpers.assert_contains(select(2, pcall(Transport.new, world.options)), "Invalid physical frame limit")
		end
		for _, limit in ipairs({ 1, 3 }) do
			world = scripted()
			world.options.frame_limit = limit
			helpers.assert_type(Transport.new(world.options), "table")
		end
	end)

	helpers.it("names what the native task refused", function()
		for _, case in ipairs({ { "onSettled", "settlement observer refused" }, { "start", "Physical task start failed" } }) do
			local world = scripted()
			world.task[case[1]] = function() return false end
			helpers.assert_eq(world.begin(), false)
			world.reported(case[2])
		end
		local world = scripted()
		world.begin()
		helpers.assert_contains(select(2, pcall(world.transport.start, "/fixture/capture", {})), "cannot restart")
	end)
end)

helpers.describe("physical transport frames", function()
	helpers.it("acknowledges the opening, a page and a batch under the opened identity", function()
		local world = scripted()
		helpers.assert_eq(world.feed("page\nbatch\n"), true)
		helpers.assert_eq(world.receipts, {
			{ version = 1, incarnation = "i", lease = "7", ack = "0" },
			{ version = 1, incarnation = "i", lease = "7", baseline_ack = "10" },
			{ version = 1, incarnation = "i", lease = "7", ack = "1" } })
		helpers.assert_eq(world.writes, { "receipt\n", "receipt\n", "receipt\n" })
	end)

	helpers.it("rebuilds a frame that arrives one byte at a time", function()
		local world = scripted()
		world.begin()
		for byte in ("opened\nbatch\n"):gmatch(".") do helpers.assert_eq(world.chunk(nil, byte), true) end
		helpers.assert_eq({ #world.writes, world.delivered, #world.errors }, { 2, 1, 0 })
	end)

	helpers.it("accepts a frame of exactly the limit and refuses one byte more", function()
		for length, errors in pairs({ [FRAME_LIMIT] = 0, [FRAME_LIMIT + 1] = 1 }) do
			local world = scripted()
			world.options.decode = function() return FRAMES.opened, nil end
			world.begin()
			world.chunk(nil, string.rep("x", length) .. "\n")
			helpers.assert_eq(#world.errors, errors, tostring(length))
			if errors == 1 then world.reported("Physical frame exceeds limit") end
		end
	end)

	helpers.it("names a chunk, a document and a receipt it cannot use", function()
		local world = scripted()
		world.feed(nil)
		world.reported("Invalid physical stream chunk")
		for _, case in ipairs({ { "Invalid physical JSON frame", "text" }, { "Invalid physical JSON frame", nil },
			{ "partial document", FRAMES.opened, "partial document" } }) do
			world = scripted()
			world.options.decode = function() return case[2], case[3] end
			world.begin()
			world.chunk(nil, "opened\n")
			world.reported(case[1])
		end
		for _, receipt in ipairs({ "", "two\nlines", 5 }) do
			world = scripted()
			world.options.encode = function() return receipt end
			world.begin()
			world.chunk(nil, "opened\n")
			world.reported("Invalid physical acknowledgement encoding")
			helpers.assert_eq(world.writes, {})
		end
	end)

	helpers.it("hands on a producer's loss as a loss, not as a batch", function()
		local world = scripted()
		world.feed("lost\n")
		world.reported("Physical stream lost: overflow")
		helpers.assert_eq({ Protocol.is_loss(world.reasons[1]), world.delivered }, { true, 0 })
	end)
end)

helpers.describe("physical transport commits", function()
	helpers.it("acknowledges nothing the receiver did not commit", function()
		local world = scripted()
		world.receiver.deliver = function() return nil end
		world.feed("batch\n")
		world.reported("Missing committed physical sequence")
		helpers.assert_eq(#world.writes, 1)
	end)

	helpers.it("acknowledges nothing once revoked, by a stop or by the receiver", function()
		local revocations = { function(world) world.transport.stop() end, function(world) world.active = false end }
		for _, revoke in ipairs(revocations) do
			local world = scripted()
			world.receiver.deliver = function() revoke(world); return "1" end
			world.feed("batch\n")
			world.reported("Physical transport was revoked")
			helpers.assert_eq({ #world.receipts, #world.writes }, { 1, 1 }, "revoked while delivering")
			world = scripted()
			world.options.encode = function(receipt)
				if receipt.ack == "1" then revoke(world) end
				return "receipt"
			end
			world.feed("batch\n")
			world.reported("Physical transport was revoked")
			helpers.assert_eq(#world.writes, 1, "revoked while encoding")
		end
	end)

	helpers.it("reports a chunk that reenters the delivery once, by its cause", function()
		local world = scripted()
		world.receiver.deliver = function() world.nested = world.chunk(nil, "batch\n"); return "1" end
		world.feed("batch\n")
		world.reported("Reentrant physical stream callback")
		helpers.assert_eq({ world.nested, #world.writes }, { true, 1 })
	end)
end)

helpers.describe("physical transport stop", function()
	helpers.it("settles at once when nothing was started, and once only", function()
		local world = scripted()
		local transport = Transport.new(world.options)
		helpers.assert_eq({ transport.stop() }, { true, "settled" })
		helpers.assert_eq({ transport.stop() }, { true, "settled" })
		helpers.assert_eq({ world.settled, world.receiver_stops, transport.isSettled() }, { 1, 2, true })
	end)

	helpers.it("answers pending while the task is being created", function()
		local world = scripted()
		world.options.spawn = function() world.answer = { world.transport.stop() }; return world.task end
		helpers.assert_eq(world.begin(), false)
		helpers.assert_eq(world.answer, { false, "pending" })
	end)

	helpers.it("answers what the native task said, and ignores what follows a stop", function()
		local world = scripted()
		world.begin()
		helpers.assert_eq({ world.transport.stop() }, { true, "asked" })
		helpers.assert_eq(world.chunk(nil, "opened\n"), true)
		world.exited(0)
		world.settle()
		world.exited(1)
		helpers.assert_eq({ world.decoded, #world.errors, world.settled }, { 0, 0, 1 })
		local stops = world.receiver_stops
		world.settle()
		helpers.assert_eq({ world.receiver_stops, world.settled }, { stops, 1 })
		helpers.assert_eq({ world.transport.stop() }, { true, "settled" })
	end)

	helpers.it("answers what a task that ends at once said, outside any callback", function()
		local world = scripted()
		world.task.terminate = function() world.settle(); return true, "closed" end
		world.begin()
		helpers.assert_eq({ world.transport.stop() }, { true, "closed" })
	end)

	helpers.it("is still pending inside a delivery, whatever the task already did", function()
		for _, ends_at_once in ipairs({ true, false }) do
			local world = scripted()
			if ends_at_once then world.task.terminate = function() world.settle(); return true, "closed" end end
			world.receiver.deliver = function()
				world.first, world.second = { world.transport.stop() }, { world.transport.stop() }
				world.during = { world.transport.isSettled(), world.settled }
				return "1"
			end
			world.feed("batch\n")
			local expected = ends_at_once and { false, "pending" } or { true, "asked" }
			helpers.assert_eq({ world.first, world.second }, { expected, expected })
			helpers.assert_eq(world.during, { false, 0 })
			helpers.assert_eq({ world.transport.isSettled(), world.settled }, { ends_at_once, ends_at_once and 1 or 0 })
		end
	end)
end)

helpers.describe("physical transport failures", function()
	helpers.it("reports an unexpected exit before it calls itself settled", function()
		local world = scripted()
		world.task.terminate = function() world.settle(); return true, "closed" end
		world.options.on_error = function(text)
			world.errors[1] = text
			world.during = { world.transport.isSettled(), world.settled, world.transport.stop() }
		end
		world.begin()
		world.exited(9)
		world.reported("Physical stream exited before shutdown: 9")
		helpers.assert_eq(world.during, { false, 0, false, "pending" })
		helpers.assert_eq({ world.transport.isSettled(), world.settled }, { true, 1 })
	end)

	helpers.it("still reports an error that has no text, then raises why", function()
		local world = scripted()
		local wordless = setmetatable({}, { __tostring = function() error("no text", 0) end })
		world.receiver.deliver = function() error(wordless, 0) end
		local ok, failure = pcall(world.feed, "batch\n")
		helpers.assert_eq({ ok, failure }, { false, "no text" })
		helpers.assert_eq(world.errors, { "Physical callback diagnostic unavailable" })
		helpers.assert_true(rawequal(world.reasons[1], wordless))
		helpers.assert_eq(world.terminations, 1)
	end)

	helpers.it("raises a native refusal and an observer's error unchanged", function()
		local world = scripted()
		world.task.terminate = function() error("native refusal", 0) end
		helpers.assert_eq({ pcall(world.feed, "unknown\n") }, { false, "native refusal" })
		helpers.assert_eq(#world.errors, 1)
		world = scripted()
		world.task.terminate = function() world.settle(); return true end
		world.options.on_settled = function() error("observer refusal", 0) end
		world.begin()
		helpers.assert_eq({ pcall(world.exited, 9) }, { false, "observer refusal" })
		world = scripted()
		world.options.on_settled = function() error("observer refusal", 0) end
		world.receiver.deliver = function() world.settle(); return "1" end
		helpers.assert_eq({ pcall(world.feed, "batch\n") }, { false, "observer refusal" })
	end)
end)
