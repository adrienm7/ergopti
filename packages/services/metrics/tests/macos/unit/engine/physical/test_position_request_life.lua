--- tests/unit/metrics/engine/physical/test_position_request_life.lua

--- ==============================================================================
--- MODULE: Editor Position Request Life
--- DESCRIPTION:
--- One editor at a time may ask the receiver for the next primary press. The
--- request is given once, freed as soon as its editor is gone, and neither the
--- editor's functions nor its token outlive it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Delivery = require("metrics.engine.capture.physical_delivery")
local Frames = require("tests.support.layouts.physical_stream_frames")

local DEVICE = "41"
local KEY_USAGE, OTHER_USAGE = 44, 41

local function nothing() end
local function yes() return true end

--- An opened receiver, and a function that delivers one press and its release.
local function opened(ports)
	local dependencies = { batch_limit = 8, keycode = Frames.keycode, admit = function() return "capture" end, emit = yes,
		context = function() return { allowed = true, app = "Editor", timestamp = "2026-09-12 12:00:00.000" } end }
	for name, port in pairs(ports or {}) do dependencies[name] = port end
	local receiver = Delivery.new(dependencies)
	local frames = Frames.new("fixture", "1", { DEVICE })
	receiver.open(frames.opened)
	receiver.baseline(frames.page)
	receiver.baseline(frames.ready)
	local sequence = 0
	return receiver, function(...)
		local records = {}
		for _, usage in ipairs({ ... }) do
			for _, value in ipairs({ "1", "0" }) do
				sequence = sequence + 1
				records[#records + 1] = { sequence = tostring(sequence), device = DEVICE, timestamp = tostring(sequence * 10),
					has_page = true, has_usage = true, page = 7, usage = usage, value = value, has_cookie = true, cookie = usage }
			end
		end
		return receiver.deliver({ version = 1, kind = "batch", incarnation = "fixture", lease = "1",
			coverage = "fixture_only", records = records })
	end
end

helpers.describe("editor position request enrollment", function()
	helpers.it("takes two functions, and one editor at a time", function()
		local receiver = opened()
		for _, pair in ipairs({ { nil, nothing }, { yes, nil }, { "exact", nothing }, { yes, "receive" } }) do
			helpers.assert_nil(receiver.capture_position(pair[1], pair[2]))
		end
		local token = receiver.capture_position(yes, nothing)
		helpers.assert_type(token, "table")
		helpers.assert_nil(receiver.capture_position(yes, nothing))
	end)

	helpers.it("refuses an editor that is already gone, and leaves the place free", function()
		for _, exact in ipairs({ function() return false end, function() return 1 end, function() error("gone") end }) do
			local receiver = opened()
			helpers.assert_nil(receiver.capture_position(exact, nothing))
			helpers.assert_eq(receiver.position_available(), true)
			helpers.assert_type(receiver.capture_position(yes, nothing), "table")
		end
	end)

	helpers.it("gives no token of a receiver stopped by the editor's own answer", function()
		local receiver = opened()
		helpers.assert_nil(receiver.capture_position(function() receiver.stop(); return true end, nothing))
		helpers.assert_eq(receiver.position_available(), false)
	end)

	helpers.it("cancels by its exact token only, and says so again", function()
		local receiver = opened()
		helpers.assert_eq({ receiver.cancel_position({}), receiver.cancel_position(5) }, { false, false })
		local token = receiver.capture_position(yes, nothing)
		helpers.assert_eq({ receiver.cancel_position({}), receiver.cancel_position("token"), receiver.cancel_position() },
			{ false, false, false })
		helpers.assert_eq(receiver.position_available(), false)
		helpers.assert_eq({ receiver.cancel_position(token), receiver.cancel_position(token) }, { true, true })
		helpers.assert_eq(receiver.position_available(), true)
	end)
end)

helpers.describe("editor position request delivery", function()
	helpers.it("gives one press once, and stays the editor's until it is canceled", function()
		local receiver, press = opened()
		local received, asked = {}, 0
		local token = receiver.capture_position(function() asked = asked + 1; return true end,
			function(facts) received[#received + 1] = facts.native_code end)
		asked = 0
		press(KEY_USAGE, OTHER_USAGE)
		press(OTHER_USAGE)
		helpers.assert_eq(asked, 2, "the editor is asked before and after its one press")
		helpers.assert_eq(received, { Frames.keycode(7, KEY_USAGE, "ansi") })
		helpers.assert_eq(receiver.position_available(), false)
		helpers.assert_eq(receiver.cancel_position(token), true)
		helpers.assert_eq(receiver.position_available(), true)
	end)

	helpers.it("gives nothing to a request canceled before the press or in its own answer", function()
		local receiver, press = opened()
		local received = 0
		local function receive() received = received + 1 end
		receiver.cancel_position(receiver.capture_position(yes, receive))
		press(KEY_USAGE)
		local token
		local canceled = {}
		token = receiver.capture_position(function()
			if token then canceled[#canceled + 1] = receiver.cancel_position(token) end
			return true
		end, receive)
		press(KEY_USAGE, OTHER_USAGE)
		helpers.assert_eq({ received, canceled }, { 0, { false } }, "it is still answering")
		helpers.assert_eq(receiver.position_available(), true)
	end)

	helpers.it("gives nothing once the editor's answer stopped the receiver", function()
		local receiver, press = opened()
		local enrolled, received, asked = false, 0, 0
		receiver.capture_position(function()
			if enrolled then asked = asked + 1; receiver.stop() end
			return true
		end, function() received = received + 1 end)
		enrolled = true
		press(KEY_USAGE, OTHER_USAGE)
		helpers.assert_eq({ asked, received }, { 1, 0 })
	end)

	helpers.it("gives the press it is about, not one made while the editor answers", function()
		local receiver, press = opened()
		local received, inside = {}, nil
		receiver.capture_position(function()
			if inside == false then
				inside = true
				press(OTHER_USAGE)
			end
			return true
		end, function(facts) received[#received + 1] = facts.native_code end)
		inside = false
		press(KEY_USAGE)
		helpers.assert_eq(received, { Frames.keycode(7, KEY_USAGE, "ansi") })
	end)

	helpers.it("ignores a press that has no keycode", function()
		local receiver, press = opened({ keycode = function() return nil, "unmapped" end })
		local received = 0
		receiver.capture_position(yes, function() received = received + 1 end)
		press(KEY_USAGE)
		helpers.assert_eq({ received, receiver.position_available() }, { 0, false })
	end)
end)

helpers.describe("editor position request memory", function()
	--- Enrolls an editor whose functions and token only a weak table still names.
	local function enrolled(receiver)
		local weak = setmetatable({}, { __mode = "v" })
		local state = {}
		weak.receive = function() return state end
		weak.token = receiver.capture_position(yes, weak.receive)
		helpers.assert_type(weak.token, "table")
		return weak
	end

	local function collect()
		collectgarbage()
		collectgarbage()
	end

	helpers.it("lets go of the editor once the receiver stops or fails", function()
		for label, finish in pairs({
			stopped = function(receiver) receiver.stop() end,
			batch = function(receiver) helpers.assert_eq(pcall(receiver.deliver, {}), false) end,
			baseline = function(receiver) helpers.assert_eq(pcall(receiver.baseline, {}), false) end,
		}) do
			local receiver = opened()
			local weak = enrolled(receiver)
			finish(receiver)
			collect()
			helpers.assert_nil(weak.receive, label)
			helpers.assert_eq(receiver.active(), false)
		end
	end)

	helpers.it("remembers no token that nobody holds", function()
		local receiver = opened()
		local weak = enrolled(receiver)
		receiver.cancel_position(weak.token)
		collect()
		helpers.assert_nil(weak.token)
		helpers.assert_eq(receiver.position_available(), true)
	end)
end)
