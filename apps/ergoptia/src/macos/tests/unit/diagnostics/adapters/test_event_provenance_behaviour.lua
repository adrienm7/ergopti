--- tests/unit/diagnostics/adapters/test_event_provenance_behaviour.lua

--- ==============================================================================
--- MODULE: Event Provenance — classification and deferred diagnostics
--- DESCRIPTION:
--- Pins the exact ownership calls, the metadata of an owned event, the replay
--- downgrade, the load-time refusals and the one-shot deferred diagnostics.
--- ==============================================================================

local helpers = require("tests.helpers")

local USER_DATA = 301
local SOURCE_PID = 302
local CURRENT_PID = 7001
local OWNED_TAG = 9001
local LOG = "diagnostics.adapters.event_provenance"

local OWNED = {
	"core.logger.engine.logger",
	"platform.input.synthetic_input",
	"diagnostics.adapters.event_provenance",
}

--- A complete native surface; `timer_mode` is "queued", "sync", "nil" or "throw".
local function native(state)
	return {
		eventtap = { event = { properties = {
			eventSourceUserData = USER_DATA,
			eventSourceUnixProcessID = SOURCE_PID,
		} } },
		processInfo = { processID = tostring(CURRENT_PID) },
		timer = { doAfter = function(delay, callback)
			state.delays[#state.delays + 1] = delay
			if state.timer_mode == "throw" then error("no timer") end
			if state.timer_mode == "nil" then return nil end
			if state.timer_mode == "sync" then
				callback()
			else
				state.callbacks[#state.callbacks + 1] = callback
			end
			return {}
		end },
	}
end

--- Runs `body` with a freshly loaded adapter over recording doubles.
local function with_adapter(body)
	local previous_hs = _G.hs
	local ok, err = pcall(helpers.with_fresh_modules, OWNED, function()
		local state = { delays = {}, callbacks = {}, logs = {}, claims = {}, fences = {},
			timer_mode = "queued", metadata = { owner = "unit" }, duplicate = false }
		local logger = helpers.make_logger_stub()
		logger.error = function(...)
			if state.log_fails then error("sink down") end
			state.logs[#state.logs + 1] = { ... }
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["platform.input.synthetic_input"] = {
			claim_tag = function(tag, consumer)
				state.claims[#state.claims + 1] = { tag, consumer }
				if state.claim_throws then error("claim exploded") end
				if tag ~= OWNED_TAG then return nil, false end
				local copy = {}
				for key, value in pairs(state.metadata) do copy[key] = value end
				return copy, state.duplicate
			end,
			claim_physical_fence = function(event)
				state.fences[#state.fences + 1] = event
				if state.fence_throws then error("fence exploded") end
				return state.fence
			end,
		}
		_G.hs = native(state)
		body(require(LOG), state)
	end)
	_G.hs = previous_hs
	if not ok then error(err, 0) end
end

--- An event answering both properties; `throws[property]` makes that read raise.
local function event_of(tag, pid, throws)
	local event = { reads = {} }
	function event.getProperty(self, property)
		assert(self == event, "the accessor must receive its own event")
		event.reads[#event.reads + 1] = property
		if throws and throws[property] then error("read " .. property .. " failed") end
		if property == USER_DATA then return tag end
		if property == SOURCE_PID then return pid end
	end
	return event
end

--- The diagnostic field and detail of one captured log call.
local function assert_log(entry, field, detail)
	helpers.assert_eq({ entry[1], entry[2], entry[3] },
		{ LOG, "Cannot read Quartz event %s - %s.", field })
	helpers.assert_contains(entry[4], detail)
end

helpers.describe("event provenance: load-time native contract", function()
	helpers.it("refuses each missing native member by name", function()
		local cases = {
			{ "hs.eventtap.event is unavailable", function(n) n.eventtap.event = nil end },
			{ "hs.eventtap.event.properties is unavailable", function(n) n.eventtap.event.properties = nil end },
			{ "eventSourceUserData is unavailable",
				function(n) n.eventtap.event.properties.eventSourceUserData = nil end },
			{ "eventSourceUnixProcessID is unavailable",
				function(n) n.eventtap.event.properties.eventSourceUnixProcessID = nil end },
			{ "hs.processInfo.processID is unavailable", function(n) n.processInfo = nil end },
			{ "hs.timer.doAfter is unavailable", function(n) n.timer = {} end },
		}
		for _, case in ipairs(cases) do
			local previous_hs = _G.hs
			local surface = native({})
			case[2](surface)
			_G.hs = surface
			local ok, err = pcall(helpers.with_fresh_modules, OWNED, function()
				package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
				package.loaded["platform.input.synthetic_input"] = {}
				require(LOG)
			end)
			_G.hs = previous_hs
			helpers.assert_eq(ok, false, case[1])
			helpers.assert_contains(tostring(err), case[1])
		end
	end)
end)

helpers.describe("event provenance: classification", function()
	helpers.it("publishes the three statuses", function()
		with_adapter(function(adapter)
			helpers.assert_eq({ adapter.STATUS_OWNED, adapter.STATUS_FOREIGN, adapter.STATUS_UNREADABLE },
				{ "owned", "foreign", "unreadable" })
		end)
	end)

	helpers.it("claims an owned tag for the consumer and annotates PID and duplicate", function()
		with_adapter(function(adapter, state)
			local event = event_of(OWNED_TAG, CURRENT_PID)
			local metadata, status = adapter.classify(event, "keymap")
			helpers.assert_eq(status, "owned")
			helpers.assert_eq(metadata, { owner = "unit", duplicate = false,
				source_pid = CURRENT_PID, pid_matches = true })
			helpers.assert_eq(state.claims, { { OWNED_TAG, "keymap" } })
			helpers.assert_eq(event.reads, { USER_DATA, SOURCE_PID })

			state.duplicate = true
			local other = adapter.classify(event_of(OWNED_TAG, CURRENT_PID + 1), "keymap")
			helpers.assert_eq(other, { owner = "unit", duplicate = true,
				source_pid = CURRENT_PID + 1, pid_matches = false })
		end)
	end)

	helpers.it("drops a non-numeric or unreadable PID without losing ownership", function()
		with_adapter(function(adapter, state)
			local text, status = adapter.classify(event_of(OWNED_TAG, "7001"), "a")
			helpers.assert_eq(status, "owned")
			helpers.assert_eq(text, { owner = "unit", duplicate = false })
			local broken, broken_status = adapter.classify(
				event_of(OWNED_TAG, CURRENT_PID, { [SOURCE_PID] = true }), "a")
			helpers.assert_eq(broken_status, "owned")
			helpers.assert_eq(broken, { owner = "unit", duplicate = false })
			state.callbacks[1]()
			assert_log(state.logs[1], "PID", "read 302 failed")
		end)
	end)

	helpers.it("leaves untagged and unknown events foreign without reading the PID", function()
		with_adapter(function(adapter, state)
			local untagged = event_of("9001", CURRENT_PID)
			helpers.assert_eq({ adapter.classify(untagged, "a") }, { nil, "foreign" })
			helpers.assert_eq(#state.claims, 0, "a non-numeric tag is never claimed")
			local unknown = event_of(1, CURRENT_PID)
			helpers.assert_eq({ adapter.classify(unknown, "a") }, { nil, "foreign" })
			helpers.assert_eq(unknown.reads, { USER_DATA })
			helpers.assert_eq(#state.delays, 0)
		end)
	end)

	helpers.it("answers ownership without a consumer slot", function()
		with_adapter(function(adapter, state)
			helpers.assert_eq({ adapter.is_owned(event_of(OWNED_TAG, CURRENT_PID)) }, { true, "owned" })
			helpers.assert_eq({ adapter.is_owned(event_of(0)) }, { false, "foreign" })
			helpers.assert_eq({ adapter.is_owned(nil) }, { false, "unreadable" })
			helpers.assert_eq(state.claims[1], { OWNED_TAG })
		end)
	end)

	helpers.it("refuses an empty or non-string consumer before reading", function()
		with_adapter(function(adapter)
			for _, invalid in ipairs({ "", 3, false }) do
				local event = event_of(OWNED_TAG)
				local ok, err = pcall(adapter.classify, event, invalid)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, "consumer_id must be a non-empty string")
				helpers.assert_eq(#event.reads, 0)
			end
		end)
	end)
end)

helpers.describe("event provenance: fenced classification", function()
	helpers.it("returns an owned event unfenced with replay false", function()
		with_adapter(function(adapter, state)
			state.metadata = { owner = "unit", physical_replay = "yes" }
			local metadata, status, fence, replay = adapter.classify_with_fence(
				event_of(OWNED_TAG, CURRENT_PID), "k")
			helpers.assert_eq(metadata.owner, "unit")
			helpers.assert_eq({ status, fence, replay }, { "owned", nil, false })
			helpers.assert_eq(#state.fences, 0)
		end)
	end)

	helpers.it("presents a physical replay as an unfenced foreign original", function()
		with_adapter(function(adapter, state)
			state.metadata = { physical_replay = true }
			local metadata, status, fence, replay = adapter.classify_with_fence(
				event_of(OWNED_TAG, CURRENT_PID), "k")
			helpers.assert_nil(metadata)
			helpers.assert_eq({ status, replay }, { "foreign", true })
			helpers.assert_nil(fence)
			helpers.assert_eq(#state.fences, 0)
		end)
	end)

	helpers.it("fences the event itself and hands the fence back with replay false", function()
		with_adapter(function(adapter, state)
			state.fence = { token = 1 }
			local event = event_of(0)
			local metadata, status, fence, replay = adapter.classify_with_fence(event, "k")
			helpers.assert_nil(metadata)
			helpers.assert_eq({ status, replay }, { "foreign", false })
			helpers.assert_true(fence == state.fence)
			helpers.assert_true(#state.fences == 1 and state.fences[1] == event)
		end)
	end)

	helpers.it("downgrades and reports a refused fence", function()
		with_adapter(function(adapter, state)
			state.fence_throws = true
			local metadata, status, fence, replay = adapter.classify_with_fence(event_of(0), "k")
			helpers.assert_nil(metadata)
			helpers.assert_nil(fence)
			helpers.assert_eq({ status, replay }, { "unreadable", false })
			state.callbacks[1]()
			assert_log(state.logs[1], "adapter", "fence exploded")
			helpers.assert_contains(state.logs[1][4], "stack traceback")
		end)
	end)

	helpers.it("turns a classification failure into a fenced unreadable event", function()
		with_adapter(function(adapter, state)
			state.claim_throws = true
			state.fence = { token = 2 }
			local metadata, status, fence, replay = adapter.classify_with_fence(event_of(OWNED_TAG), "k")
			helpers.assert_nil(metadata)
			helpers.assert_eq({ status, replay }, { "unreadable", false })
			helpers.assert_true(fence == state.fence)
			state.callbacks[1]()
			assert_log(state.logs[1], "adapter", "claim exploded")
			helpers.assert_contains(state.logs[1][4], "stack traceback")
		end)
	end)
end)

helpers.describe("event provenance: deferred one-shot diagnostics", function()
	helpers.it("names a missing or absent accessor", function()
		for _, broken in ipairs({ {}, false }) do
			with_adapter(function(adapter, state)
				local event = broken or nil
				helpers.assert_eq({ adapter.classify(event, "a") }, { nil, "unreadable" })
				helpers.assert_eq(state.delays, { 0 })
				helpers.assert_eq(#state.logs, 0, "nothing is logged inside the eventtap")
				state.callbacks[1]()
				assert_log(state.logs[1], "user-data", "event.getProperty is unavailable")
			end)
		end
	end)

	helpers.it("batches the three classes on one timer and latches each once", function()
		with_adapter(function(adapter, state)
			state.fence_throws = true
			adapter.classify(event_of(OWNED_TAG, 1, { [SOURCE_PID] = true }), "a")
			adapter.classify_with_fence(event_of(nil, 1, { [USER_DATA] = true }), "a")
			helpers.assert_eq(#state.delays, 1)
			state.callbacks[1]()
			helpers.assert_eq(#state.logs, 3)
			assert_log(state.logs[1], "PID", "read 302 failed")
			assert_log(state.logs[2], "user-data", "read 301 failed")
			assert_log(state.logs[3], "adapter", "fence exploded")

			adapter.classify(event_of(OWNED_TAG, 1, { [SOURCE_PID] = true }), "a")
			adapter.classify_with_fence(event_of(nil, 1, { [USER_DATA] = true }), "a")
			helpers.assert_eq(#state.delays, 1, "a reported class is never rescheduled")
		end)
	end)

	helpers.it("schedules a new class again once the first timer fired", function()
		with_adapter(function(adapter, state)
			adapter.classify(nil, "a")
			state.callbacks[1]()
			adapter.classify(event_of(OWNED_TAG, 1, { [SOURCE_PID] = true }), "a")
			helpers.assert_eq(#state.delays, 2)
			state.callbacks[2]()
			helpers.assert_eq(#state.logs, 2, "the fired batch is not replayed")
			assert_log(state.logs[2], "PID", "read 302 failed")
		end)
	end)
end)

helpers.describe("event provenance: deferral failures", function()
	helpers.it("keeps no handle for a timer that already ran", function()
		with_adapter(function(adapter, state)
			state.timer_mode = "sync"
			adapter.classify(nil, "a")
			adapter.classify(event_of(OWNED_TAG, 1, { [SOURCE_PID] = true }), "a")
			helpers.assert_eq(#state.delays, 2)
			helpers.assert_eq(#state.logs, 2)
		end)
	end)

	helpers.it("rolls back a refused deferral, dropping its stale batch", function()
		for _, mode in ipairs({ "nil", "throw" }) do
			with_adapter(function(adapter, state)
				state.timer_mode = mode
				adapter.classify(nil, "a")
				helpers.assert_eq(#state.logs, 0, "no synchronous fallback I/O")
				state.timer_mode = "queued"
				adapter.classify(event_of(OWNED_TAG, 1, { [SOURCE_PID] = true }), "a")
				state.callbacks[1]()
				helpers.assert_eq(#state.logs, 1)
				assert_log(state.logs[1], "PID", "read 302 failed")
				adapter.classify(nil, "a")
				helpers.assert_eq(#state.delays, 3, "the refused class may report again")
			end)
		end
	end)

	helpers.it("releases the latch of a class whose log write failed", function()
		with_adapter(function(adapter, state)
			adapter.classify(nil, "a")
			state.log_fails = true
			state.callbacks[1]()
			state.log_fails = false
			adapter.classify(nil, "a")
			helpers.assert_eq(#state.delays, 2)
			state.callbacks[2]()
			assert_log(state.logs[1], "user-data", "event.getProperty is unavailable")
		end)
	end)
end)
