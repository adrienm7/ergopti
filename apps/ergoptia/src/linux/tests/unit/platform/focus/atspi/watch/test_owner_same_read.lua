--- tests/unit/platform/focus/atspi/watch/test_owner_same_read.lua

--- ==============================================================================
--- MODULE: Focus Watch Owner Ended Between Two Frames
--- DESCRIPTION:
--- One read of the pipe may hold several frames, and a frame may end the watcher
--- from inside its own callback. The frames read with it change nothing any more:
--- nothing is asked of the worker, no field is held, no authority is claimed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Owner = require("tests.support.platform.atspi_watch.owner")

local assert_eq = helpers.assert_eq

--- A watcher that `ending` ends while its first frame is read, « ready » and
--- the frames of `more` following in the same read.
local function ended(ending, more)
	local state
	state = Owner.new({ on_session_left = function() ending(state) end })
	assert(state.watch.start())
	state.send("session_left")
	state.send("ready")
	for _, frame in ipairs(more or {}) do state.send(frame[1], frame[2]) end
	state.chunks = { table.concat(state.chunks) }
	state.logged(function() state.watch.pump() end)
	return state
end

local function stops(state) state.watch.stop() end

--- The pipe refuses one request: the watcher failed.
local function fails(state)
	state.pipe_full = true
	state.watch.invalidate()
	state.pipe_full = false
end

helpers.describe("focus watch owner: ended by a frame, « ready » read with it", function()
	helpers.it("claims no authority over the focus", function()
		assert_eq(ended(stops).watch.authority(), "unavailable", "stopped")
		assert_eq(ended(fails).watch.authority(), "unavailable", "failed")
	end)

	helpers.it("asks nothing of its worker", function()
		local stopped = ended(stops)
		assert_eq({ stopped.watch.announce_paste(3), #stopped.pastes }, { false, 0 })
		local failed = ended(fails)
		local asked = #failed.requests
		assert_eq({ failed.watch.barrier() == nil, #failed.requests }, { true, asked })
	end)

	helpers.it("holds no field that a frame after them named", function()
		assert_eq(ended(fails, { { "snapshot", { request = 1 } } }).watch.snapshot(), nil)
	end)
end)

helpers.describe("focus watch owner: stopped by a frame while its worker still ends", function()
	helpers.it("reads no more of the pipe", function()
		local state = ended(stops)
		assert_eq({ state.reads, #state.chunks }, { 1, 0 })
	end)

	helpers.it("raises nothing when the worker had already ended", function()
		local state
		state = Owner.new({ on_session_left = function() state.settled = true; state.watch.stop() end })
		assert(state.watch.start())
		state.send("session_left")
		assert_eq(state.watch.pump(), false)
		assert_eq(state.reads, 1)
	end)

	helpers.it("waits no longer for an answer", function()
		local state = Owner.new()
		state.open()
		state.on_wait = function() state.watch.stop() end
		assert_eq({ state.watch.barrier(), #state.waits }, { nil, 1 })
	end)

	helpers.it("leaves the pipe of the watcher started in its place", function()
		local state, next_pipe
		state = Owner.new({ on_session_left = function()
			state.settled = true
			state.watch.stop()
			assert(state.watch.start())
			state.sequence, state.running, next_pipe = 0, true, true
			state.send("ready")
		end })
		assert(state.watch.start())
		state.send("session_left")
		state.send("heartbeat")
		state.chunks = { table.concat(state.chunks) }
		state.watch.pump()
		assert_eq({ next_pipe, #state.chunks }, { true, 1 }, "the new worker's first frame waits for its own read")
		assert_eq(state.watch.pump(), true)
	end)
end)

helpers.describe("focus watch owner: an answer that came too late", function()
	--- An open watcher whose listener asks again as soon as the field is lost.
	local function asking_again(ask, fields)
		local state, nested = Owner.new(), false
		state.watch.on_change(function(field)
			if field or not state.late or nested then return end
			nested = true
			state.answer = function(number)
				fields.request = number
				state.send("snapshot", fields)
			end
			ask(state.watch)
		end)
		state.open()
		state.late = true
		return state.watch
	end

	helpers.it("stays refused, though the listener told of it got one", function()
		assert_eq(asking_again(function(watch) watch.barrier() end, {}).barrier(), nil)
		assert_eq(asking_again(function(watch) watch.selection_length() end, { selected = 4 }).selection_length(), nil)
	end)
end)
