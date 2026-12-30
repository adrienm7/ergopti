--- tests/support/metrics/engine/physical_sample_world.lua

--- One fresh physical permission sample over the real context tracker: every
--- native read is named and written down, and a case may act during any of them.
local M = {}
local helpers = require("tests.helpers")
local fixture = require("tests.support.metrics.context_tracker_fixture")

local CLOCK = "shortcuts.adapters.physical_observation_clock"
local PID = 42

--- Wraps one native reader: written down, then answered by the case or by itself.
local function reader(sample, name, answer)
	return function(...)
		sample.reads[#sample.reads + 1] = name
		if sample.on_read then sample.on_read(name) end
		local override = sample.answers[name]
		if override then return override(...) end
		return answer(...)
	end
end

--- Installs the native objects one sample reads.
local function install_native(sample, world)
	local app = { name = reader(sample, "name", function() return "Notes" end),
		bundleID = reader(sample, "bundle", function() return "id.Notes" end),
		path = reader(sample, "path", function() return "/Applications/Notes.app" end),
		pid = reader(sample, "pid", function() return PID end) }
	local owner = { pid = reader(sample, "window pid", function() return PID end) }
	local window = { application = reader(sample, "window application", function() return owner end),
		title = reader(sample, "title", function() return "Draft" end), isFullScreen = function() return false end }
	local field = fixture.text_field("never read")
	local attributes = { AXRole = "role", AXSubrole = "subrole" }
	local target = { attributeValue = function(_, name)
		return reader(sample, attributes[name] or name, function() return field:attributeValue(name) end)()
	end }
	local application = { attributeValue = reader(sample, "focus", function() return target end) }
	hs.application.frontmostApplication = reader(sample, "front", function() return app end)
	hs.window.focusedWindow = reader(sample, "window", function() return window end)
	hs.axuielement.applicationElementForPID = reader(sample, "application element", function() return application end)
	local state = world.state
	state.active_app_name, state.active_app_bundle, state.active_app_path = "Notes", "id.Notes", "/Applications/Notes.app"
	state.active_app_pid, state.active_app_start, state.disabled_apps = PID, 1, {}
	state.is_private_window, state.is_secure_field, state.foreground_refresh_pending = false, false, false
	state.private_filter_enabled, state.secure_field_filter_enabled = true, true
	state.system_auth_filter_enabled = true
end

--- Runs a scenario over a bound tracker. `sample.take()` asks for one sample.
--- @param scenario function Receives the sample controls.
function M.run(scenario)
	helpers.with_stub_scope({ CLOCK }, function()
		fixture.with_tracker(function(world)
			local sample = { reads = {}, answers = {}, records = {}, failures = {}, owner = {}, state = world.state }
			local at = 0
			package.loaded[CLOCK] = { now = function()
				at = at + 1
				if sample.on_clock then sample.on_clock() end
				return at
			end }
			package.loaded["metrics.engine.context_tracker"] = nil
			local tracker = require("metrics.engine.context_tracker")
			sample.pause = function() return false end
			assert(tracker.init(world.state, world.manager, function() return sample.pause() end))
			install_native(sample, world)
			sample.tracker = tracker
			sample.permit = function() return true end
			--- Binds a subscriber, correlated unless told otherwise.
			function sample.bind(port)
				local bound
				bound, sample.token, sample.scope = tracker[port or "bind_physical_correlated_context_observer"](sample.owner, 64,
					function(record)
						sample.records[#sample.records + 1] = record
						if sample.on_receipt then sample.on_receipt(record) end
						return true
					end, function(reason) sample.failures[#sample.failures + 1] = reason end,
					function() return sample.permit() end)
				return bound
			end
			assert(sample.bind())
			sample.records = {}
			function sample.take() return tracker.sample_physical_context(sample.owner, sample.token) end
			--- The last receipt of the sample.
			function sample.last() return sample.records[#sample.records] end
			scenario(sample)
		end)
	end)
end

return M
