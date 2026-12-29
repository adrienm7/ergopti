--- tests/unit/metrics/engine/privacy/focus/test_focus_guard_interruptions.lua

--- ==============================================================================
--- MODULE: Checks And Failures In The Middle Of A Focus Change
--- DESCRIPTION:
--- A collaborator can ask the guard something while a focus change is being
--- announced, or fail before it is finished. Text is then withheld, and no
--- destination, context or receipt of the earlier field is answered.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local World = require("tests.support.metrics.engine.guard_world")

local function allow() return true end

local function joined(options)
	local guard, state = World.new(options)
	state.join()
	return guard, state
end

--- The automation answer as one text: allowed, mode and reason.
local function answer_of(guard)
	local allowed, mode, reason = guard.text_automation()
	return tostring(allowed) .. " " .. mode .. " " .. reason
end

--- A synchronous guard that joined its field inside a navigation whose clock then
--- failed: the field is known, and the navigation still awaits its probe.
local function half_announced()
	local clock = {}
	local guard, state = World.new({ mode = "sync", opts = { now_ms = function()
		if clock.fails then clock.fails = false; error("clock") end
		return 1000
	end } })
	state.on_invalidate = function() state.on_invalidate = nil; guard.refresh(true) end
	clock.fails = true
	helpers.assert_eq(pcall(guard.invalidate), false)
	helpers.assert_eq(guard.blocks_text(), false)
	helpers.assert_eq(guard.is_pending(), true)
	return guard, state
end

--- A table that answers like `source` until `state.vanished`, then raises.
local function vanishing(state, source)
	return setmetatable({}, { __index = function(_, key)
		if state.vanished then error("the object vanished") end
		return source[key]
	end })
end

--- Starts a join whose field vanishes once the detector accepted it.
local function join_vanishing_field(guard, state)
	state.on_shown = function(shown) return vanishing(state, shown) end
	state.accept_focus = function() state.vanished = true; state.verdict = "insecure"; return true end
	local ok = pcall(guard.refresh, true)
	state.on_shown, state.accept_focus, state.vanished = nil, nil, nil
	helpers.assert_eq(ok, false)
end

--- Starts a join whose second reading of the field raises, leaving it unfinished.
local function join_losing_the_watcher(guard, state)
	local readings = 0
	state.on_barrier = function()
		readings = readings + 1
		if readings == 2 then state.on_barrier = nil; error("the watcher is gone") end
	end
	helpers.assert_eq(pcall(guard.refresh, true), false)
end

helpers.describe("Text asked about while a navigation is announced", function()
	-- The bus may name a role as text or as a number: both read alike.
	for _, case in ipairs({ { World.TEXT, World.TEXT, "context_pending" }, { 41, 41, "context_pending" },
		{ tostring(World.PASSWORD), World.PASSWORD, "password_field" } }) do
		it("is withheld as " .. case[3] .. " for the role " .. case[2], function()
			local guard, state = World.new()
			state.field.role = case[1]
			state.join()
			local blocked, answer
			state.on_invalidate = function()
				state.on_invalidate = nil
				state.field.role = case[2]
				blocked, answer = guard.blocks_text(), answer_of(guard)
			end
			guard.invalidate()
			helpers.assert_eq(blocked, true)
			helpers.assert_eq(answer, "false closed " .. case[3])
		end)
	end

	it("is withheld in a password field the window mode would open", function()
		local guard, state = joined({ opts = { window_policy = allow } })
		state.field = World.field("/pw", World.PASSWORD)
		state.on_reset = guard.window_changed
		helpers.assert_eq(answer_of(guard), "false closed password_field")
		local watched, two = World.new({ mode = "watch", opts = { window_policy = allow } })
		two.field = World.field("/pw", World.PASSWORD)
		two.secure_answer = function() watched.window_changed(); return true end
		helpers.assert_eq(answer_of(watched), "false closed password_field")
	end)

	it("is not admitted by a check the watcher makes meanwhile", function()
		local guard, state = World.new({ mode = "watch" })
		local accepted, blocked
		state.watch.invalidate = function() accepted, blocked = guard.refresh(true), guard.blocks_text() end
		guard.invalidate()
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(blocked, true)
		helpers.assert_eq(state.metrics_closed, true)
	end)
end)

helpers.describe("A navigation that meets a failing collaborator", function()
	it("names no epoch once the detector can no longer give one", function()
		local guard, state = World.new()
		helpers.assert_eq(guard.invalidate(), state.epoch)
		state.detector.invalidateFocus = nil
		helpers.assert_nil(guard.invalidate())
	end)

	it("is probed without a delay when the clock failed to give one", function()
		local fails = true
		local guard, state = World.new({ mode = "probe", opts = { now_ms = function()
			if fails then fails = false; error("clock") end
			return 0
		end } })
		helpers.assert_eq(pcall(guard.invalidate), false)
		helpers.assert_eq(guard.refresh(), true)
		helpers.assert_eq(state.refreshed, 1)
	end)

	it("asks about the new field at the next check when the helper started nothing", function()
		local guard, state = World.new()
		state.dispatch = function() guard.invalidate(); return nil end
		guard.refresh(true)
		state.dispatch = nil
		guard.refresh(true)
		helpers.assert_eq(#state.requests, 2)
	end)

	it("labels the helper's request as the focus context's", function()
		local guard, state = World.new()
		guard.refresh(true)
		helpers.assert_eq(state.requests[1].owner:sub(1, #"focus-context:"), "focus-context:")
	end)

	it("tells apart two fields whose bus and path concatenate alike", function()
		local one, other = World.field("/b", nil, ":1.7/a"), World.field("/a/b", nil, ":1.7")
		local guard, state = World.new()
		state.field = one
		state.join()
		state.field = other
		helpers.assert_eq(guard.blocks_text(), true)
		helpers.assert_nil(guard.current_context())
		local _, watched = World.new({ mode = "watch" })
		watched.listener(one)
		watched.cancels = 0
		watched.listener(other)
		helpers.assert_eq(watched.cancels, 1)
	end)
end)

helpers.describe("The earlier field, asked about from a collaborator", function()
	--- Asks for every answer about the earlier field, and counts the detector's readings.
	local function ask(guard, state)
		local readings = 0
		state.on_epoch = function() readings = readings + 1; return state.epoch end
		local told = tostring(guard.current_context()) .. " " .. tostring(guard.admitted_text_identity())
			.. " " .. tostring(guard.focused_text_identity())
		state.on_epoch = nil
		return told .. " " .. readings
	end

	it("is not answered while it is joined again", function()
		local guard, state = half_announced()
		local told
		state.capture = function() told = ask(guard, state); return World.context() end
		helpers.assert_eq(guard.refresh(true), true)
		helpers.assert_eq(told, "nil nil nil 0")
	end)

	it("is no text target once the guard is stopping", function()
		local guard, state, told
		guard, state = joined({ opts = { on_state = function(_, reason)
			if reason ~= "stopped" then return end
			local readings = 0
			state.on_epoch = function() readings = readings + 1; return state.epoch end
			told = { guard.admitted_text_identity() or "none", guard.focused_text_identity() or "none", readings }
		end } })
		guard.blocks_text()
		helpers.assert_true(guard.admitted_text_identity() ~= nil)
		guard.stop()
		helpers.assert_eq(told, { "none", "none", 0 })
	end)

	it("is not claimed while a fresh answer about it is awaited", function()
		local guard, state = joined()
		guard.blocks_text()
		local claimed = "unasked"
		state.on_epoch = function()
			state.on_epoch = nil
			claimed = guard.admitted_text_identity()
			return state.epoch
		end
		helpers.assert_true(guard.focused_text_identity() ~= nil)
		helpers.assert_nil(claimed)
	end)
end)

helpers.describe("A join that fails before it is finished", function()
	it("gives no context when the window vanished", function()
		local guard, state = World.new({ mode = "sync" })
		state.capture = function() return vanishing(state, World.context()) end
		state.accept_focus = function() state.vanished = true; return true end
		helpers.assert_eq(pcall(guard.refresh, true), false)
		helpers.assert_nil(guard.current_context())
	end)

	it("judges no title of a window the user left while it was joined", function()
		local clock = {}
		local guard, state = World.new({ mode = "sync", opts = { now_ms = function()
			if clock.fails then clock.fails = false; error("clock") end
			return 1000
		end } })
		local context = World.context()
		state.capture = function()
			return setmetatable({}, { __index = function(_, key)
				if state.admitted then
					state.admitted, clock.fails = nil, true
					pcall(guard.invalidate)
				end
				return context[key]
			end })
		end
		state.accept_focus = function() state.admitted = true; return true end
		guard.refresh(true)
		state.take()
		state.listener(World.field(), "Other")
		helpers.assert_eq(state.take(), "true/false")
		helpers.assert_eq(#state.published, 1)
	end)

	it("names no text target when a navigation overtook it, though its epoch never changed", function()
		local guard, state = World.new({ mode = "sync", without = { "invalidateFocus" } })
		local context = World.context()
		state.capture = function()
			return setmetatable({}, { __index = function(_, key)
				if state.admitted then
					state.admitted, state.capture, state.accept_focus = nil, nil, nil
					guard.invalidate()
					helpers.assert_eq(guard.refresh(true), true)
				end
				return context[key]
			end })
		end
		state.accept_focus = function() state.admitted = true; return true end
		helpers.assert_eq(guard.refresh(true), true)
		helpers.assert_nil(state.admitted)
		helpers.assert_eq(guard.blocks_text(), false)
		helpers.assert_nil(guard.admitted_text_identity())
		helpers.assert_nil(guard.focused_text_identity())
	end)

	it("leaves the earlier receipt unclaimed when the field vanished", function()
		local guard, state = half_announced()
		helpers.assert_true(guard.admitted_text_identity() ~= nil)
		join_vanishing_field(guard, state)
		helpers.assert_nil(guard.admitted_text_identity())
	end)
end)

helpers.describe("A field lost while it is checked", function()
	for _, failure in ipairs({ { "the field vanished", join_vanishing_field },
		{ "the watcher was lost", join_losing_the_watcher } }) do
		it("names no text target when " .. failure[1] .. " during its own check", function()
			local guard, state = half_announced()
			helpers.assert_true(guard.focused_text_identity() ~= nil)
			state.secure_answer = function()
				state.secure_answer = nil
				failure[2](guard, state)
				return false
			end
			helpers.assert_nil(guard.focused_text_identity())
		end)
	end

	it("gives no output owner when the field vanished while its receipt was claimed", function()
		local guard, state = World.new({ mode = "sync" })
		guard.refresh(true)
		guard.blocks_text()
		state.on_epoch = function()
			state.on_epoch = nil
			local claimed = state.epoch
			guard.invalidate()
			join_vanishing_field(guard, state)
			return claimed
		end
		helpers.assert_nil(guard.capture_field_owner(nil, true))
	end)

	it("is not overtaken by the check that met it", function()
		local guard, state = World.new({ mode = "sync" })
		state.on_pump = function()
			state.on_pump = nil
			join_losing_the_watcher(guard, state)
		end
		helpers.assert_eq(guard.refresh(true), false)
		helpers.assert_eq(state.captures, 1)
	end)
end)

helpers.describe("A destination whose proof does not hold together", function()
	for _, case in ipairs({ { "bus", ":1.9" }, { "path", "/z" }, { "role", 62 }, { "role", World.PASSWORD } }) do
		it("is not named when the helper left the field with the " .. case[1] .. " " .. case[2], function()
			local guard, state = World.new({ mode = "sync" })
			local password = case[2] == World.PASSWORD
			if password then state.field.role = tostring(World.PASSWORD) end
			state.capture = function(field) field[case[1]] = case[2]; return World.context() end
			state.secure_answer = function() return false end
			helpers.assert_eq(guard.refresh(true), true)
			if password then state.field.role = World.PASSWORD end
			helpers.assert_nil(guard.focused_text_identity())
		end)
	end

	it("is not owned without a window context, whatever became of the watcher", function()
		local _, state = World.new({ mode = "watch" })
		state.opts.watch = vanishing(state, state.watch)
		local guard = require("metrics.engine.focus_guard").new(state.opts)
		state.vanished = true
		helpers.assert_nil(guard.capture_field_owner())
		helpers.assert_nil(guard.capture_text_owner())
	end)

	it("is not named by a detector that cannot date its verdict", function()
		local guard, state = World.new({ mode = "sync" })
		state.on_epoch = function() return nil end
		state.accept_focus = true
		state.secure_answer = function() return false end
		helpers.assert_eq(guard.refresh(true), true)
		helpers.assert_nil(guard.focused_text_identity())
	end)

	it("lapses in the window mode once no policy admits the window any more", function()
		local guard, state = World.new({ opts = { window_policy = allow } })
		state.field = nil
		guard.text_automation()
		local owner = assert(guard.capture_text_owner())
		state.opts.window_policy = nil
		helpers.assert_eq(owner.cached(), false)
		helpers.assert_eq(owner.current(), false)
	end)

	for _, port in ipairs({ { "watch", "barrier" }, { "watch", "pump" }, { "watch", "snapshot" },
		{ "detector", "currentEpoch" }, { "detector", "getVerdict" }, { "keystats", "is_context_protected" } }) do
		it("is not owned, nor asked about, over a " .. port[2] .. " that came and went", function()
			local _, state = World.new({ mode = "sync" })
			local holder = state[port[1]]
			local original = holder[port[2]]
			holder[port[2]] = nil
			local guard = require("metrics.engine.focus_guard").new(state.opts)
			holder[port[2]] = original
			helpers.assert_eq(guard.refresh(true), true)
			helpers.assert_eq(guard.blocks_text(), false)
			holder[port[2]] = nil
			local asked = 0
			state.judge = function() asked = asked + 1; return false end
			state.on_epoch = function() asked = asked + 1; return state.epoch end
			helpers.assert_nil(guard.capture_field_owner(nil, true))
			helpers.assert_eq(asked, 0)
		end)
	end
end)
