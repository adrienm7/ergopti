--- tests/support/core/ui/tooltip_prediction_scenarios.lua

--- ==============================================================================
--- MODULE: Prediction Tooltip Scenarios
--- DESCRIPTION:
--- The starting points and expectations the prediction tooltip tests share: some
--- predictions already on screen with recording callbacks, one key press judged
--- as a whole, and the reading of what was drawn or released.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_interaction_world")

local M = {}

-- The order the owner makes its taps in.
M.MOUSE, M.FLAGS, M.KEYBOARD = 1, 2, 3
M.DISMISSAL = "LLM tooltip dismissal"
M.THREE = { { nw = "one" }, { nw = "two" }, { nw = "three" } }

--- Runs a scenario on an owner nothing was asked of yet.
--- @param callback function Receives the owner and the world.
function M.with_owner(callback) World.run(World.LLM, callback) end

--- Runs a scenario on `count` shown predictions, with nothing recorded yet.
--- @param options table { count?, index?, shortcut?, nav_mods? }
function M.with_count(options, callback)
	World.run(World.LLM, function(owner, world)
		world.accept_answer, world.cancel_answer, world.navigate_answer = true, true, true
		owner.set_accept_callback(function(...) world.note("accept", ...); return world.accept_answer end)
		owner.set_navigate_callback(function(...) world.note("navigate", ...); return world.navigate_answer end)
		owner.set_cancel_callback(function() world.note("cancel"); return world.cancel_answer end)
		local predictions = {}
		for index = 1, options.count or 3 do predictions[index] = { nw = "word" .. index } end
		helpers.assert_eq(owner.show_predictions(predictions, options.index or 1, true, nil, options.shortcut, nil,
			options.nav_mods), true)
		if options.enter_validates ~= nil then owner.set_enter_validates(options.enter_validates) end
		world.take()
		world.logs = {}
		callback(owner, world)
	end)
end

--- Whether a dismissal reported this reason.
function M.reported(world, reason)
	for _, record in ipairs(world.logs) do if record.level == "debug" and record[1] == reason then return true end end
	return false
end

--- Presses one key and asserts what the application gets, then runs the queue.
--- @param expected table { consumed, label?, events, reason? }
function M.assert_key(world, event, expected)
	helpers.assert_eq(table.pack(world.taps[M.KEYBOARD].fn(event)), table.pack(expected.consumed, nil))
	helpers.assert_eq(world.take(), {}, "nothing happens inside the event tap")
	helpers.assert_eq(world.drain(), expected.label and { expected.label } or {})
	helpers.assert_eq(world.take(), expected.events or {})
	if expected.reason then helpers.assert_eq(M.reported(world, expected.reason), true, expected.reason) end
	helpers.assert_eq(world.logged("error"), {})
end

--- What a key that dismisses gives.
function M.dismissed(reason) return { consumed = false, label = M.DISMISSAL, events = { "cancel", "hide" }, reason = reason } end
--- What a key that accepts a row gives.
function M.accepted(label, index) return { consumed = true, label = label, events = { { "accept", index } } } end
--- What a key that moves to a row gives.
function M.moved(label, index) return { consumed = true, label = label, events = { "render", { "navigate", index } } } end

--- Runs a scenario on an owner with recording callbacks and nothing shown.
function M.with_callbacks(callback)
	World.run(World.LLM, function(owner, world)
		owner.set_navigate_callback(function(index) world.note("navigate", index); return true end)
		owner.set_cancel_callback(function() world.note("cancel"); return true end)
		callback(owner, world)
	end)
end

--- Shows three predictions, for a session when one is given.
function M.show(owner, session, guard) return owner.show_predictions(M.THREE, 1, true, "Model", nil, nil, nil, nil, nil, 3, session, guard) end

--- Runs a scenario on three shown predictions, with nothing recorded yet.
function M.with_shown(callback)
	M.with_callbacks(function(owner, world)
		helpers.assert_eq(M.show(owner), true)
		world.take()
		world.logs = {}
		callback(owner, world)
	end)
end

--- Asserts that nothing native is left running.
function M.assert_released(world)
	helpers.assert_eq({ #world.listening(), #world.armed() }, { 0, 0 })
	for _, watcher in ipairs(world.contexts) do helpers.assert_eq(watcher.stopped >= 1, true, watcher.kind) end
end

--- Shows predictions with named options.
function M.paint(owner, predictions, options)
	options = options or {}
	return owner.show_predictions(predictions, options.index, options.enabled ~= false, options.info, options.shortcut,
		options.indent, options.nav_mods, options.tint, options.loading, options.reserved, options.session, options.guard)
end

--- The plain text of a styled block.
function M.text_of(block)
	if block == nil then return nil end
	local parts = {}
	for index, piece in ipairs(block.pieces) do parts[index] = piece[1] end
	return table.concat(parts)
end

return M
