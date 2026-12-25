--- tests/support/ai/models_mutation/switcher_resumable.lua

--- ==============================================================================
--- MODULE: Resumable Requirements Steps
--- DESCRIPTION:
--- The steps the resumable-requirements tests share: dispatch one restart, publish
--- PAUSED and RESUMED around the pause owner, and deliver a replay timer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.switcher_fixture")

local M = {}

M.DISPATCH = 'check_requirements("m", {is_current=<function>, port=9, requirement_owner=<owner>})'
M.JOIN = "pause_requirements(<owner>)"

--- Builds a switcher whose active model is the one the restart names.
--- @param options table|nil Fixture options.
--- @return table fx
function M.ready(options)
	options = options or {}
	options.state = { llm_model = "m" }
	return Fixture.ready(options)
end

--- Dispatches one resumable check and records its terminals.
--- @param fx table Fixture instance.
--- @param answer any Result of both terminal callbacks, true by default.
--- @return table seen Terminal texts, in order.
--- @return any accepted Result of the dispatch.
function M.dispatch(fx, answer)
	local seen = {}
	local accepted = fx.switcher.dispatch_resumable_requirements("m",
		Fixture.recorder(seen, "ok", answer), Fixture.recorder(seen, "cancel", answer), { port = 9 })
	return seen, accepted
end

--- Publishes PAUSED around the pause owner, like the coordinator.
function M.pause(fx)
	local settled = fx.owner.pause()
	fx.paused, fx.running = true, false
	return settled
end

--- Runs the pause owner's resume step while PAUSED is still published.
function M.resume(fx)
	fx.epoch = fx.epoch + 1
	return fx.owner.resume()
end

--- Publishes RESUMED.
function M.publish_resumed(fx) fx.paused, fx.running = false, true end

--- Delivers one replay timer the way the scheduler does: stopped first.
function M.deliver(handle)
	handle.timer = nil
	handle.fire()
end

--- Builds a switcher whose parked intent waits on its replay timer.
--- @return table fx
--- @return table seen Terminals of the intent.
function M.waiting_replay()
	local fx = M.ready()
	local seen = M.dispatch(fx)
	M.pause(fx)
	helpers.assert_eq(M.resume(fx), true)
	M.publish_resumed(fx)
	fx.clear()
	return fx, seen
end

return M
