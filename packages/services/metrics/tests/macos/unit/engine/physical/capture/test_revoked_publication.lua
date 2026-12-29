--- tests/unit/metrics/engine/physical/capture/test_revoked_publication.lua

--- ==============================================================================
--- MODULE: Who May Still Read A Key Once The Capture Is Revoked (macOS)
--- DESCRIPTION:
--- A key press, a hold, a media key or a position may leave the capture only
--- while the accounting admits this very stream. Otherwise a key would be counted
--- twice, or shown to an editor that is no longer entitled to it.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_capture = require("tests.support.layouts.physical_capture_fixture").run

local SPACE, UNMAPPED = 44, 53
local PRESSED, RELEASED = "1", "0"

--- Starts a capture up to its completed baseline, with a media port that knows one key.
local function capturing(capture, observed, controls)
	observed.media = {}
	controls.dependencies.media = {
		resolve = function() return "media.play_pause" end,
		is_known = function() return true end,
		emit = function() observed.media[#observed.media + 1] = "press"; return true end,
		emit_release = function(release)
			observed.media[#observed.media + 1] = "release " .. release.media_id
			return true
		end,
	}
	capture.init(controls.dependencies)
	capture.start(controls.options)
	controls.verified()
	controls.open()
end

--- Sends one key event of the stream.
local function send(observed, controls, sequence, usage, value)
	controls.frames.batch = { version = 1, kind = "batch", coverage = "complete",
		incarnation = "production-fixture", lease = "7", records = { {
			sequence = tostring(sequence), device = "41", timestamp = tostring(sequence * 10), has_page = true,
			has_usage = true, page = 7, usage = usage, value = value, has_cookie = true, cookie = usage } } }
	observed.tasks[3].chunk(nil, "batch\n")
end

--- Makes the accounting admit the stream of someone else.
local function admit_another(controls)
	controls.mode.admitted_capture = function() return "another-lease/1" end
end

helpers.describe("a media key", function()
	helpers.it("is counted with its hold while the stream is admitted", function()
		with_capture(function(capture, observed, controls)
			capturing(capture, observed, controls)
			send(observed, controls, 1, UNMAPPED, PRESSED)
			send(observed, controls, 2, UNMAPPED, RELEASED)
			helpers.assert_eq(observed.media, { "press", "release media.play_pause" })
			helpers.assert_eq({ capture.status().state, observed.errors }, { "capturing", {} })
		end)
	end)
end)

helpers.describe("a key whose stream the accounting no longer admits", function()
	helpers.it("is not counted, and the refusal is reported", function()
		for _, case in ipairs({
			{ UNMAPPED, PRESSED, "Physical capture publication was revoked" },
			{ UNMAPPED, RELEASED, "Physical release publication was revoked" },
			{ SPACE, PRESSED, "Physical capture publication was revoked" },
			{ SPACE, RELEASED, "Physical capture publication was revoked" },
		}) do
			with_capture(function(capture, observed, controls)
				capturing(capture, observed, controls)
				if case[2] == RELEASED then send(observed, controls, 1, case[1], PRESSED) end
				local before = { #observed.media, #observed.credits, #observed.releases }
				admit_another(controls)
				send(observed, controls, case[2] == RELEASED and 2 or 1, case[1], case[2])
				helpers.assert_eq({ #observed.media, #observed.credits, #observed.releases }, before)
				helpers.assert_eq({ capture.status().state, #observed.errors }, { "failed", 1 })
				helpers.assert_true(observed.errors[1]:find(case[3], 1, true) ~= nil, observed.errors[1])
			end)
		end
	end)
end)

helpers.describe("a baseline whose observer lost the accounting", function()
	helpers.it("does not open the count", function()
		with_capture(function(capture, observed, controls)
			controls.dependencies.baseline_ready = function() admit_another(controls); return true end
			capturing(capture, observed, controls)
			helpers.assert_eq({ capture.status().state, #observed.errors }, { "failed", 1 })
			helpers.assert_true(observed.errors[1]:find("Physical baseline completion was revoked", 1, true) ~= nil,
				observed.errors[1])
		end)
	end)
end)

helpers.describe("an editor that asks for a position", function()
	helpers.it("gets nothing when its own page is already stale", function()
		with_capture(function(capture, observed, controls)
			capturing(capture, observed, controls)
			local function receive() end
			helpers.assert_nil(capture.capture_position(function() return false end, receive))
			helpers.assert_eq(type(capture.capture_position(function() return true end, receive)), "table")
		end)
	end)

	helpers.it("is not even asked for its page once the stream is revoked", function()
		with_capture(function(capture, observed, controls)
			controls.dependencies.emit = function() admit_another(controls); return true end
			capturing(capture, observed, controls)
			local asked, received = 0, 0
			capture.capture_position(function() asked = asked + 1; return true end,
				function() received = received + 1 end)
			send(observed, controls, 1, SPACE, PRESSED)
			helpers.assert_eq({ asked, received }, { 1, 0 })
		end)
	end)

	helpers.it("leaves nothing in memory once its request is canceled and forgotten", function()
		with_capture(function(capture, observed, controls)
			capturing(capture, observed, controls)
			local kept = setmetatable({}, { __mode = "k" })
			do
				local token = capture.capture_position(function() return true end, function() end)
				kept[token] = true
				helpers.assert_eq(capture.cancel_position(token), true)
			end
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(next(kept))
		end)
	end)
end)
