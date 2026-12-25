--- tests/support/platform/synthetic_input_records_world.lua

--- ==============================================================================
--- MODULE: Synthetic Input Records World
--- DESCRIPTION:
--- Loads the real synthetic input adapter over the native fixture for one test
--- body, then gives the module cache and the `hs` global back. It adds what the
--- shared fixture does not model: the native mouse and wheel constructors with
--- refusals, and which log lines the adapter itself wrote.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.synthetic_input_fixture")

local ADAPTER = "platform.input.synthetic_input"

local OWNED_MODULES = {
	ADAPTER,
	"platform.input.unicode_carrier",
	"diagnostics.adapters.event_provenance",
	"core.events.timer_scheduler",
	"core.fs.adapters.storage",
	"core.logger.engine.logger",
	"core.logger.engine.keystroke_integrity",
}

--- Native identifiers the shared fixture leaves out.
M.STATE_ID = 204
M.CLICK_STATE = 205
M.SCROLL_WHEEL = 29

--- The key every tag reservation is persisted under.
M.RESERVATION_KEY = "ergopti.synthetic_input.next_tag_sequence_v2"

--- Runs a test body against a freshly loaded adapter.
--- @param options table|nil Native fixture options, plus `prepare(fixture)` run before the load.
--- @param body function function(synthetic, fixture, provenance).
function M.run(options, body)
	options = options or {}
	helpers.with_stub_scope(OWNED_MODULES, function()
		local fixture = Fixture.make(options)
		fixture.lines = {}
		for _, level in ipairs({ "debug", "warn", "error", "success" }) do
			local write = fixture.logger[level]
			fixture.logger[level] = function(channel, ...)
				fixture.lines[#fixture.lines + 1] = { level = level, channel = channel }
				write(channel, ...)
			end
		end
		if options.prepare then options.prepare(fixture) end
		local synthetic, provenance = fixture.load()
		body(synthetic, fixture, provenance)
	end)
end

--- Fires every pending timer until only recurring owners remain.
--- @param fixture table Native fixture.
function M.settle(fixture)
	for _ = 1, 200 do
		local due = nil
		for index, entry in ipairs(fixture.timers) do
			if not entry.recurring then due = index break end
		end
		if due == nil then return end
		local entry = table.remove(fixture.timers, due)
		if not entry.stopped then entry.callback() end
	end
	error("the pending timers never settled")
end

--- Counts the log lines the adapter itself wrote at one level.
--- @param fixture table Native fixture.
--- @param level string Log level.
--- @return integer count
function M.logged(fixture, level)
	local count = 0
	for _, line in ipairs(fixture.lines) do
		if line.level == level and line.channel == ADAPTER then count = count + 1 end
	end
	return count
end

--- Reads the tag Quartz carries for an event.
--- @param event table Native event.
--- @return integer tag
function M.tag_of(event)
	return event.properties[Fixture.USER_DATA]
end

--- Replaces the native mouse and wheel constructors with recording ones.
--- `spec.construct(event)`, `spec.set(event, property, value)` and
--- `spec.post(event)` may raise or answer in place of the event itself.
--- @param fixture table Native fixture, before its load.
--- @param spec table|nil Native refusals.
--- @return table built Every event constructed, in order.
function M.install_mouse(fixture, spec)
	spec = spec or {}
	local built = {}
	local function construct(event)
		event.properties = {}
		event.posts = 0
		function event:setProperty(property, value)
			if spec.set then
				local answered, result = spec.set(self, property, value)
				if answered then return result end
			end
			self.properties[property] = value
			return self
		end
		function event:post()
			self.posts = self.posts + 1
			if spec.post then
				local answered, result = spec.post(self)
				if answered then return result end
			end
			return self
		end
		built[#built + 1] = event
		if spec.construct then
			local answered, result = spec.construct(event)
			if answered then return result end
		end
		return event
	end
	local event_api = fixture.eventtap.event
	event_api.properties.eventSourceStateID = M.STATE_ID
	event_api.properties.mouseEventClickState = M.CLICK_STATE
	event_api.types.scrollWheel = M.SCROLL_WHEEL
	event_api.newMouseEvent = function(event_type, position, modifiers)
		return construct({ type = event_type, position = position, modifiers = modifiers })
	end
	event_api.newScrollEvent = function(offsets, modifiers, unit)
		return construct({ type = M.SCROLL_WHEEL, offsets = offsets, modifiers = modifiers, unit = unit })
	end
	return built
end

return M
