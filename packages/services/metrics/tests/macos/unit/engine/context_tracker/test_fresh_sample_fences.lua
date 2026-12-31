--- tests/unit/metrics/engine/context_tracker/test_fresh_sample_fences.lua

--- ==============================================================================
--- MODULE: Fresh Permission Sample, What Changes Under It (macOS)
--- DESCRIPTION:
--- Without these, a permission read for one application is granted to the one that
--- came to the front meanwhile, or a pause that begins during the reading lets
--- the physical keys through.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sample = require("tests.support.metrics.engine.physical_sample_world")

--- The native reads of one healthy sample, in order.
local READS = { "front", "name", "bundle", "path", "pid", "window", "window application", "window pid", "title",
	"application element", "focus", "role", "subrole" }
--- Every part of the shared state the answer depends on, and another value for it.
local STATE = { is_enabled = false, active_app_name = "Mail", active_app_bundle = "id.Mail",
	active_app_path = "/Mail.app", active_app_pid = 43, active_app_start = 2, private_filter_enabled = false,
	secure_field_filter_enabled = false, system_auth_filter_enabled = false, disabled_apps = {},
	is_private_window = true, is_secure_field = true, foreground_refresh_pending = true, ax_observer = {} }

--- Changes something during one read, and checks that the sample stops there without an answer.
local function assert_stops_at(index, change, label)
	Sample.run(function(s)
		s.on_read = function(name) if name == READS[index] then change(s) end end
		helpers.assert_eq(s.take(), false, label)
		helpers.assert_eq(s.reads, { table.unpack(READS, 1, index) }, label .. ", and nothing is read after it")
		for _, record in ipairs(s.records) do helpers.assert_eq(record.allowed, false, label) end
	end)
end

helpers.describe("fresh sample: healthy", function()
	helpers.it("allows the application, window and field it read itself", function()
		Sample.run(function(s)
			helpers.assert_eq(s.take(), true)
			helpers.assert_eq(s.reads, READS)
			local record = s.last()
			helpers.assert_eq({ record.source, record.stage, record.allowed, record.correlated, record.private,
				record.secure }, { "fresh_lease_sample", "complete", true, true, false, false })
			helpers.assert_eq(record.app, { name = "Notes", bundle_id = "id.Notes", path = "/Applications/Notes.app",
				pid = 42 })
			helpers.assert_eq(s.failures, {})
			helpers.assert_eq(s.take(), true, "and again")
		end)
	end)

	helpers.it("answers only the exact correlated subscriber", function()
		Sample.run(function(s)
			helpers.assert_eq(s.tracker.sample_physical_context({}, s.token), false)
			helpers.assert_eq(s.tracker.sample_physical_context(s.owner, {}), false)
			s.tracker.unbind_physical_context_observer(s.owner, s.token)
			helpers.assert_eq(s.take(), false)
			helpers.assert_eq(s.bind("bind_physical_context_observer"), true)
			helpers.assert_eq(s.take(), false, "a subscriber that asked for no correlation")
			helpers.assert_eq(s.reads, {})
		end)
	end)
end)

helpers.describe("fresh sample: a change during a read", function()
	helpers.it("ends it, whatever changed", function()
		for name, value in pairs(STATE) do
			assert_stops_at(3, function(s) s.state[name] = value end, name)
		end
	end)

	helpers.it("ends it, whichever read it was", function()
		for index, read in ipairs(READS) do
			assert_stops_at(index, function(s) s.state.active_app_start = 2 end, read)
		end
	end)

	helpers.it("ends it when macOS replaces the port it reads through", function()
		for index, read in ipairs(READS) do
			assert_stops_at(index, function() hs.window.focusedWindow = function() end end, read)
		end
	end)

	helpers.it("ends it when the subscriber leaves", function()
		for index, read in ipairs(READS) do
			assert_stops_at(index, function(s) s.tracker.unbind_physical_context_observer(s.owner, s.token) end, read)
		end
	end)

	helpers.it("ends it when a pause begins or cannot be read any more", function()
		for _, pause in ipairs({ function() return true end, function() return "no" end,
			function() error(false, 0) end }) do
			for index, read in ipairs(READS) do
				Sample.run(function(s)
					s.on_read = function(name) if name == READS[index] then s.pause = pause end end
					helpers.assert_eq(s.take(), false, read)
					helpers.assert_eq(#s.reads, index, read)
					helpers.assert_eq(s.failures, { "Physical context sample pause changed" }, read)
				end)
			end
		end
	end)
end)

helpers.describe("fresh sample: a change at the last moment", function()
	helpers.it("is caught while the time is read, the decision made or the receipt given", function()
		local cases = {
			{ "on_clock", "Invalid or unordered native context clock" },
			{ "on_receipt", "Physical context subscriber refused receipt" },
		}
		for _, case in ipairs(cases) do
			Sample.run(function(s)
				local calls = 0
				s[case[1]] = function()
					calls = calls + 1
					if calls == 2 then s.state.active_app_start = 2 end
				end
				helpers.assert_eq(s.take(), false, case[1])
				helpers.assert_eq(s.failures, { case[2] }, case[1])
			end)
		end
		Sample.run(function(s)
			s.permit = function() s.state.active_app_start = 2; return true end
			helpers.assert_eq(s.take(), false)
			for _, record in ipairs(s.records) do helpers.assert_eq(record.allowed, false) end
		end)
	end)

	helpers.it("leaves the next ordinary receipt free of the sample's own checks", function()
		Sample.run(function(s)
			helpers.assert_eq(s.take(), true)
			s.pause = function() return true end
			s.tracker.update_private_status()
			helpers.assert_eq(s.failures, {})
			helpers.assert_eq(s.last().source, "private")
		end)
	end)
end)

helpers.describe("fresh sample: a pause port that acts", function()
	--- Runs one sample whose pause port acts at its nth question; returns how many were asked.
	local function ask(nth, act)
		local questions, taken, failures = 0, nil, nil
		Sample.run(function(s)
			s.pause = function()
				questions = questions + 1
				if questions == nth then return act(s) end
				return false
			end
			taken, failures = s.take(), s.failures
		end)
		return questions, taken, failures
	end

	helpers.it("ends the sample at any of its questions, up to the last one", function()
		local total, healthy = ask(0, function() end)
		helpers.assert_eq(healthy, true)
		for name, act in pairs({
			["another start"] = function(s) s.state.active_app_start = 2; return false end,
			["another port"] = function() hs.window.focusedWindow = function() end; return false end,
			["a pause"] = function() return true end,
		}) do
			for nth = name == "a pause" and 2 or 1, total do
				if name ~= "another port" or nth > 1 then
					local _, taken = ask(nth, act)
					helpers.assert_eq(taken, false, name .. " at question " .. nth .. " of " .. total)
				end
			end
		end
	end)

	helpers.it("allows nothing once it has begun a pause before the receipt", function()
		Sample.run(function(s)
			local clocks, questions = 0, 0
			s.on_clock = function() clocks = clocks + 1 end
			s.pause = function()
				if clocks == 2 then questions = questions + 1 end
				return questions >= 2
			end
			helpers.assert_eq(s.take(), false)
			for _, record in ipairs(s.records) do helpers.assert_eq(record.allowed, false) end
		end)
	end)

	helpers.it("is not blamed for a change it made at its first question", function()
		local _, taken, failures = ask(1, function(s) s.state.active_app_start = 2; return false end)
		helpers.assert_eq({ taken, failures }, { false, {} })
	end)
end)

helpers.describe("fresh sample: what fails around it", function()
	helpers.it("ends when the private words change the state while they are read", function()
		Sample.run(function(s)
			local i18n = package.loaded["core.i18n.engine.i18n"]
			local get = i18n.get
			i18n.get = function(...) s.state.active_app_start = 2; return get(...) end
			helpers.assert_eq(s.take(), false)
			i18n.get = get
		end)
	end)

	helpers.it("hands over the failure of the native ports without claiming it", function()
		Sample.run(function(s)
			hs.window.focusedWindow = nil
			local ok, failure = pcall(s.take)
			helpers.assert_eq(ok, false)
			helpers.assert_true(failure:find("Physical native context API unavailable", 1, true) ~= nil, failure)
			helpers.assert_nil(failure:find("context_tracker", 1, true), failure)
		end)
	end)

	helpers.it("does not keep the window of the sample before", function()
		Sample.run(function(s)
			helpers.assert_eq(s.take(), true)
			s.answers.title = function() error("window gone") end
			helpers.assert_eq(s.take(), true)
			helpers.assert_eq({ s.last().stage, s.last().allowed, s.last().fields_complete },
				{ "incomplete", false, false })
		end)
	end)
end)

helpers.describe("fresh sample: subscribers it cannot serve", function()
	helpers.it("are refused by name before anything is read", function()
		Sample.run(function(s)
			s.tracker.unbind_physical_context_observer(s.owner, s.token)
			local bind = s.tracker.bind_physical_correlated_context_observer
			local function noop() return true end
			for index, case in ipairs({ { nil, 8, noop, noop, noop }, { {}, 8, nil, noop, noop }, { {}, 8, noop, nil, noop },
				{ {}, 8, noop, noop, nil }, { {}, 32.0, noop, noop, noop }, { {}, 0, noop, noop, noop },
				{ {}, "8", noop, noop, noop } }) do
				local ok, failure = pcall(bind, case[1], case[2], case[3], case[4], case[5])
				helpers.assert_eq(ok, false, tostring(index))
				local expected = index <= 4 and "Invalid physical context subscriber"
					or "Invalid physical context receipt budget"
				helpers.assert_true(failure:find(expected, 1, true) ~= nil, failure)
			end
		end)
	end)

	helpers.it("leave their place at once when they refuse the first receipt", function()
		Sample.run(function(s)
			s.tracker.unbind_physical_context_observer(s.owner, s.token)
			local bind, owner, token = s.tracker.bind_physical_context_observer, {}, nil
			local function noop() return true end
			local bound, reason, scope = bind(owner, 8, function(_, identity) token = identity; return false end, noop, noop)
			helpers.assert_eq({ bound, reason }, { false, "Physical context subscriber refused receipt" })
			helpers.assert_eq({ scope.current(owner, token), scope.retired(owner, token) }, { false, true })
			helpers.assert_eq(s.tracker.unbind_physical_context_observer(owner, token), false)
			helpers.assert_eq(bind({}, 8, noop, noop, noop), true)
		end)
	end)
end)
