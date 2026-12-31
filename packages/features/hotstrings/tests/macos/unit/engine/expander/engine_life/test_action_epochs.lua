--- tests/unit/hotstrings/engine/expander/engine_life/test_action_epochs.lua

--- ==============================================================================
--- MODULE: Driver Actions Seen By The Keymap
--- DESCRIPTION:
--- When a driver action types into the application, the keymap forgets its text
--- once, resets the AI for that action only, and catches up the preview of what
--- was typed while the AI was closed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

--- A started keymap that records the action each restart acknowledges.
local function with_started(body)
	World.with(function(w)
		w.registered = {}
		local register = w.synthetic.register_action_listener
		w.synthetic.register_action_listener = function(id, fn, last)
			w.registered[#w.registered + 1] = last
			return register(id, fn, last)
		end
		assert(w.keymap.start() == true)
		body(w)
	end)
end

--- The action the keymap says it has reconciled, read at its next start.
local function acknowledged(w)
	assert(w.keymap.stop() == true)
	assert(w.keymap.start() == true)
	return w.registered[#w.registered]
end

local _actions = 0

--- A new action token, told apart from every other by comparison.
local function new_action()
	_actions = _actions + 1
	return { action = _actions }
end

--- Begins an action and types while the AI is closed.
local function type_while_closed(w, text)
	w.epoch = new_action()
	w.answers.is_runtime_available = false
	w.type(text)
	w.answers.is_runtime_available = true
	w.clear()
end

helpers.describe("keymap action listener", function()
	it("forgets the text and the AI context once for a new action", function()
		with_started(function(w)
			w.type("ab")
			w.state.llm_private_mark = "ab"
			w.epoch = new_action()
			w.clear()
			helpers.assert_eq(w.listener(w.epoch), true)
			helpers.assert_eq({ w.state.buffer, w.state.llm_buffer, w.state.llm_private_mark }, { "", "", "" })
			helpers.assert_eq(w.listener(w.epoch), true)
			helpers.assert_eq(w.asked("reset_for_action_epoch"), 1, "one reset per action")
			helpers.assert_eq(acknowledged(w), w.epoch)
		end)
	end)

	it("leaves everything alone for an action already superseded", function()
		with_started(function(w)
			w.type("ab")
			local stale = new_action()
			w.clear()
			helpers.assert_eq(w.listener(stale), true)
			helpers.assert_eq({ w.state.buffer, w.state.llm_buffer }, { "ab", "ab" })
			helpers.assert_eq(w.asked("reset_for_action_epoch"), 0)
		end)
	end)

	it("fails a refused AI reset unless a newer action overtook it", function()
		with_started(function(w)
			w.epoch = new_action()
			w.answers.reset_for_action_epoch = false
			local ok, err = pcall(w.listener, w.epoch)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "LLM action-epoch reset did not reconcile the current token")
			w.answers.reset_for_action_epoch = function()
				w.epoch = new_action()
				return false
			end
			helpers.assert_eq(w.listener(w.epoch), true)
		end)
	end)

	it("does not catch up on text a newer action already replaced", function()
		with_started(function(w)
			type_while_closed(w, "ab")
			w.epoch = new_action()
			w.listener(w.epoch)
			helpers.assert_eq(w.asked("update_preview"), 0)
		end)
	end)

	it("does not acknowledge an action that another one overtook during the catch-up", function()
		with_started(function(w)
			type_while_closed(w, "ab")
			local first = w.epoch
			local before = w.registered[#w.registered]
			w.answers.update_preview = function() w.epoch = new_action() end
			helpers.assert_eq(w.listener(first), true)
			helpers.assert_eq(acknowledged(w), before)
		end)
	end)

	it("shows nothing while the AI is still closed when the action ends", function()
		with_started(function(w)
			type_while_closed(w, "ab")
			w.answers.is_runtime_available = false
			w.listener(w.epoch)
			helpers.assert_eq(w.asked("update_preview"), 0)
		end)
	end)
end)

--- Leaves a catch-up pending with a reconciliation armed, the new window classified.
local function pending_behind_a_window(w)
	w.epoch = new_action()
	w.generation = 1
	w.answers.is_runtime_available = false
	w.down(0, "a")
	w.answers.is_runtime_available = true
	w.down(0, "b")
	w.clear()
end

helpers.describe("keymap catch-up owed once", function()
	it("is not repeated by the reconciliation once the preview was shown", function()
		with_started(function(w)
			pending_behind_a_window(w)
			w.listener(w.epoch)
			w.run_timers()
			helpers.assert_eq(w.asked("update_preview"), 1)
		end)
	end)

	it("stays owed when the AI closed again during the preview", function()
		with_started(function(w)
			pending_behind_a_window(w)
			w.answers.update_preview = function() w.answers.is_runtime_available = false end
			w.listener(w.epoch)
			w.answers.is_runtime_available = true
			w.answers.update_preview = nil
			w.run_timers()
			helpers.assert_eq(w.asked("update_preview"), 2)
		end)
	end)
end)
