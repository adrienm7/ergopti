--- tests/unit/metrics/engine/context_tracker/test_fresh_sample_leftovers.lua

--- ==============================================================================
--- MODULE: Fresh Permission Sample, What It Leaves Behind (macOS)
--- DESCRIPTION:
--- Without these, an application or a window the last sample could not read is
--- still told as known by the receipts that follow, a lost password check is
--- logged as read, or a subscriber that left stays in memory.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sample = require("tests.support.metrics.engine.physical_sample_world")
local Log = require("tests.support.metrics.engine.captured_log")
local text_field = require("tests.support.metrics.context_tracker_fixture").text_field

local ACTIVATED = 1
local PID = 42

--- Brings the sampled application to the front, its focused field readable.
local function activate(s)
	local field = text_field("abc")
	hs.axuielement.applicationElement = function()
		return { attributeValue = function() return field end }
	end
	s.tracker.app_watcher_cb("Notes", ACTIVATED, hs.application.frontmostApplication())
	helpers.assert_eq(s.last().fields_complete, true, "everything was read")
end

--- Reads the field again, then the window when asked, as their own events do.
local function read_again(s, window)
	s.tracker.update_ax_observer(PID)
	if window then s.tracker.update_private_status() end
	return s.last()
end

helpers.describe("fresh sample: what it could not read", function()
	helpers.it("stays unknown for the receipts that follow", function()
		local cases = {
			{ "the application is gone", "front", function() return nil end, true },
			{ "the title cannot be read", "title", function() error("window gone") end, false },
			{ "the application has no process", "pid", function() return 0 end, true },
		}
		for _, case in ipairs(cases) do
			Sample.run(function(s)
				activate(s)
				s.answers[case[2]] = case[3]
				helpers.assert_eq(s.take(), true, case[1])
				s.answers[case[2]] = nil
				local record = read_again(s, case[4])
				helpers.assert_eq({ record.stage, record.fields_complete, record.app }, { "incomplete", false }, case[1])
				helpers.assert_eq(s.failures, {}, case[1])
			end)
		end
	end)

	helpers.it("says which half of the password check was lost", function()
		local lost = "AX secure-field classification incomplete (role_read=%s, subrole_read=false); suppressing input."
		for read, line in pairs({ role = lost:format("false"), subrole = lost:format("true") }) do
			Sample.run(function(s)
				local lines = Log.record("debug")
				s.on_read = function(name) if name == read then s.state.active_app_start = 2 end end
				helpers.assert_eq(s.take(), false, read)
				helpers.assert_eq(lines, { line }, read)
			end)
		end
	end)

	helpers.it("checks no password field when nothing has the focus", function()
		Sample.run(function(s)
			local lines = Log.record("debug")
			s.answers.focus = function() return nil end
			helpers.assert_eq(s.take(), true)
			helpers.assert_eq({ lines, s.last().fields_complete }, { {}, false })
		end)
	end)
end)

helpers.describe("fresh sample: the subscriber", function()
	helpers.it("is told that the context moved, not that its own decision failed", function()
		Sample.run(function(s)
			s.permit = function() s.state.active_app_start = 2 end
			helpers.assert_eq(s.take(), false)
			helpers.assert_eq(s.failures, { "Invalid or unordered native context clock" })
		end)
	end)

	helpers.it("is refused by name for an empty budget, whoever is already bound", function()
		Sample.run(function(s)
			local function noop() return true end
			local ok, failure = pcall(s.tracker.bind_physical_context_observer, {}, 0, noop, noop, noop)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("Invalid physical context receipt budget", 1, true) ~= nil,
				tostring(failure))
		end)
	end)

	helpers.it("leaves nothing in memory once it is gone", function()
		Sample.run(function(s)
			s.tracker.unbind_physical_context_observer(s.owner, s.token)
			local owners = setmetatable({}, { __mode = "k" })
			local function visit()
				local owner = {}
				owners[owner] = true
				local function noop() return true end
				local bound, token = s.tracker.bind_physical_context_observer(owner, 8, noop, noop, noop)
				helpers.assert_eq(bound, true)
				s.tracker.update_private_status()
				helpers.assert_eq(s.tracker.unbind_physical_context_observer(owner, token), true)
			end
			visit()
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(next(owners))
		end)
	end)
end)
