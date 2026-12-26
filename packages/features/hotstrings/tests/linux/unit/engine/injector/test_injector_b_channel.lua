--- tests/unit/hotstrings/engine/injector/test_injector_b_channel.lua

--- ==============================================================================
--- MODULE: Injector Output Channel Lifetime and Ports
--- DESCRIPTION:
--- What the daemon relies on when it closes or reopens the virtual keyboard and
--- when it installs the injector's ports: a channel that cannot be released is
--- never forgotten, a retired one is replaced, a refused port changes nothing,
--- and a failing port never stops the output.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.injector_b_world")

--- A broker registry and a writer for the reopen and close paths.
--- @return table rig `channel` is the installed one, `writer` the replacement.
local function rig()
	local state = { open = true, debt = false, closes = true, retired = false, detached = {}, attached = {} }
	state.broker = { output_retired = function() return state.retired end }
	state.channel = {
		is_open = function() return state.open end,
		has_output_debt = function() return state.debt end,
		close = function()
			state.closed = (state.closed or 0) + 1
			return state.closes
		end,
		emit = function() return true end,
	}
	state.writer = {
		is_available = function() return true end, open = function() return true end,
		is_open = function() return true end, emit = function() return true end,
		close = function() return true end, has_output_debt = function() return false end,
	}
	local registry = {
		for_channel = function(channel)
			if channel == state.channel and not state.no_broker then return state.broker end
		end,
		attach = function(mod)
			state.attached[#state.attached + 1] = mod
			return true
		end,
		detach = function(channel) state.detached[#state.detached + 1] = channel end,
	}
	state.stubs = {
		["platform.input.modifier_broker"] = registry,
		["platform.input.uinput_writer"] = state.writer,
	}
	return state
end

--- Runs `body(injector, state, world)` with the rig's channel installed.
local function with_rig(body)
	local state = rig()
	World.with({ stubs = state.stubs, bare = true }, function(injector, world)
		injector._set_uinput(state.channel)
		body(injector, state, world)
	end)
end

--- What a relative report reaches: it tells which channel is installed.
local function installed(injector, state)
	state.channel.emit_relative = function() return "old" end
	state.writer.emit_relative = function() return "new" end
	state.open = true
	local ok, reached = pcall(injector.emit_relative, 0, 1)
	return ok and reached
end

helpers.describe("injector: closing the output channel (injector-channel)", function()
	helpers.it("(injector-channel) keeps a channel that does not acknowledge its retirement", function()
		with_rig(function(injector, state, world)
			state.closes = false
			helpers.assert_eq(world.run(function() return injector.close_fast_channel() end), false)
			helpers.assert_true(world.logged("error", "retirement remains unacknowledged"))
			helpers.assert_eq(installed(injector, state), "old", "the output debt stays owned")
			helpers.assert_eq(#state.detached, 0)
		end)
	end)

	helpers.it("(injector-channel) forgets an acknowledged channel and says so", function()
		with_rig(function(injector, state, world)
			helpers.assert_eq(world.run(function() return injector.close_fast_channel() end), true)
			helpers.assert_true(world.logged("done", "Non-forking uinput channel closed"))
			helpers.assert_eq(state.detached, { state.channel })
			helpers.assert_eq(installed(injector, state), false, "nothing is written to a closed channel")
		end)
	end)
end)

helpers.describe("injector: reopening a live channel (injector-channel)", function()
	helpers.it("(injector-channel) keeps an open channel whose broker is not retired", function()
		with_rig(function(injector, state, world)
			helpers.assert_eq(world.run(function() return injector.reopen_fast_channel() end), true)
			helpers.assert_eq(state.closed, nil, "a live channel is not closed")
			helpers.assert_eq(installed(injector, state), "old")
		end)
	end)

	helpers.it("(injector-channel) keeps it when the broker cannot tell retirement", function()
		with_rig(function(injector, state, world)
			state.broker.output_retired = nil
			helpers.assert_eq(world.run(function() return injector.reopen_fast_channel() end), true)
			helpers.assert_eq(state.closed, nil)
		end)
	end)

	helpers.it("(injector-channel) opens one when none is installed", function()
		with_rig(function(injector, state, world)
			injector._set_uinput(nil)
			helpers.assert_eq(world.run(function() return injector.reopen_fast_channel() end), true)
			helpers.assert_eq(state.attached, { state.writer })
			helpers.assert_eq(state.closed, nil)
		end)
	end)
end)

--- Reopens with the installed channel in the given condition and expects a
--- replacement.
local function assert_replaced(prepare)
	with_rig(function(injector, state, world)
		prepare(state)
		helpers.assert_eq(world.run(function() return injector.reopen_fast_channel() end), true)
		helpers.assert_eq(state.closed, 1)
		helpers.assert_eq(state.detached, { state.channel })
		helpers.assert_eq(state.attached, { state.writer })
		helpers.assert_eq(installed(injector, state), "new")
	end)
end

--- Reopens a retired channel that cannot be released and expects it to stay.
local function assert_held(prepare)
	with_rig(function(injector, state, world)
		prepare(state)
		helpers.assert_eq(world.run(function() return injector.reopen_fast_channel() end), false)
		helpers.assert_true(world.logged("error", "could not be released"))
		helpers.assert_eq(#state.attached, 0, "no second virtual keyboard")
		helpers.assert_eq(#state.detached, 0)
		helpers.assert_eq(installed(injector, state), "old")
	end)
end

helpers.describe("injector: replacing a retired channel (injector-channel)", function()
	helpers.it("(injector-channel) replaces a channel the broker retired", function()
		assert_replaced(function(state) state.retired = true end)
	end)

	helpers.it("(injector-channel) replaces a closed channel and one with no broker", function()
		assert_replaced(function(state) state.open = false end)
		assert_replaced(function(state) state.no_broker = true end)
	end)

	helpers.it("(injector-channel) replaces a closed, debt-free channel whose close says nothing", function()
		assert_replaced(function(state) state.open, state.closes = false, false end)
	end)

	helpers.it("(injector-channel) keeps a channel that is still open or still owes output", function()
		assert_held(function(state) state.retired, state.closes = true, false end)
		assert_held(function(state) state.open, state.closes, state.debt = false, false, true end)
	end)

	helpers.it("(injector-channel) forgets the released channel when no new one opens", function()
		with_rig(function(injector, state, world)
			state.retired, state.writer.open = true, function() return false end
			helpers.assert_eq(world.run(function() return injector.reopen_fast_channel() end), false)
			helpers.assert_eq(installed(injector, state), false, "nothing is written to a released channel")
		end)
	end)

	helpers.it("(injector-channel) does not overwrite a channel installed during the close", function()
		with_rig(function(injector, state, world)
			state.retired = true
			local other = { emit_relative = function() return "other" end, is_open = function() return true end }
			state.channel.close = function()
				injector._set_uinput(other)
				return true
			end
			helpers.assert_eq(world.run(function() return injector.reopen_fast_channel() end), false)
			helpers.assert_eq(injector.emit_relative(0, 1), "other")
			helpers.assert_eq(#state.attached, 0)
		end)
	end)
end)

helpers.describe("injector: installing its ports (injector-ports)", function()
	helpers.it("(injector-ports) refuses a pacing or insertion port that is no function", function()
		World.with(nil, function(injector, world)
			for name, install in pairs({ ["set_erase_pacing()"] = injector.set_erase_pacing,
				["set_insertion_rule()"] = injector.set_insertion_rule,
				["set_inline_completion()"] = injector.set_inline_completion }) do
				helpers.assert_eq(world.run(function() return install("yes") end), false, name)
				helpers.assert_true(world.logged("error", name .. ": a function or nil is required, got string"), name)
				helpers.assert_eq(install(function() end), true, name)
				helpers.assert_eq(install(nil), true, name)
			end
		end)
	end)

	helpers.it("(injector-ports) names the pacing it installed", function()
		World.with(nil, function(injector, world)
			world.run(function() return injector.set_erase_pacing(function() return true end) end)
			helpers.assert_true(world.logged("debug", "Erase pacing: terminals only."))
			world.run(function() return injector.set_erase_pacing(nil) end)
			helpers.assert_true(world.logged("debug", "Erase pacing: every target."))
		end)
	end)

	helpers.it("(injector-ports) types when the insertion rule port fails, and reports it", function()
		World.with(nil, function(injector, world)
			injector.set_insertion_rule(function() error("no focus", 0) end)
			helpers.assert_true(world.run(function() return injector.inject(0, "ab") end).ok)
			helpers.assert_eq(world.keys(), "a b")
			helpers.assert_true(world.logged("error", "The insertion rule port failed: no focus"))
		end)
	end)
end)

helpers.describe("injector: inline completion count (injector-ports)", function()
	helpers.it("(injector-ports) adds one Backspace only for a selection behind something erased", function()
		World.with(nil, function(injector)
			for _, case in ipairs({ { 0, 1, 0 }, { 1, 0, 1 }, { 1, 1, 2 }, { 3, 0, 3 }, { 3, 7, 4 } }) do
				helpers.assert_eq(injector.inline_completion_backspaces(case[1], case[2]), case[3],
					case[1] .. " erased, " .. case[2] .. " selected")
			end
		end)
	end)

	helpers.it("(injector-ports) keeps the exact count when the port fails or answers no number", function()
		World.with(nil, function(injector, world)
			injector.set_inline_completion(function() error("probe gone", 0) end)
			helpers.assert_eq(world.run(function() return injector.erase_count_for_field(2) end), 2)
			helpers.assert_true(world.logged("error", "The inline completion port failed: probe gone"))
			for _, answer in ipairs({ false, "7", 0 }) do
				injector.set_inline_completion(function() return answer end)
				helpers.assert_eq(injector.erase_count_for_field(2), 2, tostring(answer))
			end
		end)
	end)

	helpers.it("(injector-ports) clears a single selected character and says why", function()
		World.with(nil, function(injector, world)
			injector.set_inline_completion(function() return 1 end)
			helpers.assert_eq(world.run(function() return injector.erase_count_for_field(2) end), 3)
			helpers.assert_true(world.logged("debug", "An inline completion of 1 character(s) is selected"))
		end)
	end)
end)

helpers.describe("injector: the output observer (injector-observer)", function()
	helpers.it("(injector-observer) refuses a mutation observer without a function observer", function()
		World.with(nil, function(injector)
			local seen = function() end
			helpers.assert_eq(injector.set_output_observer(nil, seen), false)
			helpers.assert_eq(injector.set_output_observer("text", seen), false)
			helpers.assert_eq(injector.set_output_observer(seen, "text"), false)
			helpers.assert_eq(injector.set_output_observer(seen, seen), true)
			helpers.assert_eq(injector.set_output_observer(nil), true)
		end)
	end)

	helpers.it("(injector-observer) refuses a non-function and a second observer, with the reason", function()
		World.with(nil, function(injector, world)
			local first = {}
			local function observer(text) first[#first + 1] = text end
			helpers.assert_eq(world.run(function() return injector.set_output_observer(7) end), false)
			helpers.assert_true(world.logged("error", "a function or nil is required, got number"))
			helpers.assert_eq(injector.set_output_observer(observer), true)
			helpers.assert_eq(injector.set_output_observer(observer), true, "the same one is no second")
			helpers.assert_eq(world.run(function() return injector.set_output_observer(function() end) end), false)
			helpers.assert_true(world.logged("error", "already installed"))
			injector.inject(0, "a")
			helpers.assert_eq(first, { "a" }, "the first observer is still the one told")
		end)
	end)

	helpers.it("(injector-observer) logs a failing observer, withholding a private reason", function()
		World.with(nil, function(injector, world)
			injector.set_output_observer(function(text) error("saw " .. text, 0) end)
			helpers.assert_true(world.run(function() return injector.inject(0, "ab") end).ok)
			helpers.assert_true(world.logged("error", "The output observer failed: saw ab"))
			world.lines = {}
			helpers.assert_true(world.run(function() return injector.inject(0, "ba", true) end).ok)
			helpers.assert_true(world.logged("error", "The output observer failed: private replacement failed"))
			helpers.assert_eq(world.log_text():find("saw ba", 1, true), nil)
		end)
	end)

	helpers.it("(injector-observer) logs no failure for an observer that succeeds", function()
		World.with(nil, function(injector, world)
			injector.set_output_observer(function() end)
			helpers.assert_true(world.run(function() return injector.inject(0, "a") end).ok)
			helpers.assert_true(not world.logged("error", "observer"))
		end)
	end)
end)
