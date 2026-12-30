--- tests/unit/platform/focus/atspi/watch/test_owner_log.lua

--- ==============================================================================
--- MODULE: What The Focus Watch Owner Says And Forgets
--- DESCRIPTION:
--- When the watch loses its authority, rules that depend on the focused field
--- stop, so the one line it logs must name the step that failed. A second worker
--- starts without an answer, a caret or a process of the first one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Owner = require("tests.support.platform.atspi_watch.owner")

local MODULE = "platform.focus.atspi_focus_watch"
local LIMIT = require("ai.engine.policy.process_limits").defaults().max_output_bytes

local function withheld(reason) return { "warn " .. MODULE .. " Native focus authority withheld (" .. reason .. ")." } end

--- Everything a watcher logs while a body runs on it.
local function said(prepare, body)
	local state = Owner.new()
	prepare(state)
	state.logged(function() body(state) end)
	return state.said, state
end

local function nothing() end

helpers.describe("focus watch owner: the reason it logs", function()
	helpers.it("names the step of a start that failed, once", function()
		local cases = {
			["transport unavailable"] = function(state) state.pipeless = true end,
			["refused"] = function(state) state.transport_error = "refused" end,
			["interpreter unavailable"] = function(state) state.commandless = true end,
			["worker dispatch refused"] = function(state) state.exits_at_once = true end,
		}
		for reason, prepare in pairs(cases) do
			helpers.assert_eq(said(prepare, function(state) state.watch.start() end), withheld(reason))
		end
		helpers.assert_eq(said(function(state) state.started = false end, function(state) state.watch.start() end),
			withheld("worker dispatch refused"))
	end)

	helpers.it("names what ended a running watch, once", function()
		local cases = {
			["worker exited"] = function(state) state.exit() end,
			["worker unavailable"] = function(state) state.running = false; state.watch.pump() end,
			["invalid native receipt"] = function(state) state.chunks[1] = "broken\n"; state.watch.pump() end,
			["output ended"] = function(state) state.pipe_status = "eof"; state.watch.pump() end,
			["output exceeded bound"] = function(state) state.chunks[1] = ("x"):rep(LIMIT + 1); state.watch.pump() end,
			["refresh request refused"] = function(state) state.pipe_full = true; state.watch.invalidate() end,
			["admission request refused"] = function(state) state.pipe_full = true; state.watch.barrier() end,
		}
		for reason, break_it in pairs(cases) do
			helpers.assert_eq(said(function(state) state.listen(); state.open() end, function(state)
				break_it(state)
				state.watch.pump()
			end), withheld(reason))
		end
	end)

	helpers.it("adds the failure of a listener that could not hear of it", function()
		local lines = said(function(state)
			state.watch.on_change(function(snapshot) if not snapshot then error("listener died", 0) end end)
			state.open()
		end, function(state) state.exit() end)
		helpers.assert_eq(lines, { withheld("worker exited")[1],
			"error " .. MODULE .. " Native focus revocation listener failed: listener died" })
	end)
end)

helpers.describe("focus watch owner: the switch it gives back", function()
	helpers.it("says that it does, and how it went", function()
		local OFF = "info " .. MODULE .. " Turning the session's accessibility switch back off: "
		local STAYS = "warn " .. MODULE .. " The session's accessibility switch stays on: "
		local cases = {
			{ function(state) state.restore = { false, "the bus refused" } end, STAYS .. "the bus refused." },
			{ function(state) state.restore = {} end, STAYS .. "not restored." },
			{ nothing, "success " .. MODULE .. " The session's accessibility switch is off again" },
		}
		for _, case in ipairs(cases) do
			local lines = said(function(state) case[1](state); state.open({ accessibility = "enabled_now" }) end,
				function(state) state.watch.stop() end)
			helpers.assert_eq({ #lines, lines[1]:sub(1, #OFF), lines[2]:sub(1, #case[2]) }, { 2, OFF, case[2] })
		end
		local broken = said(function(state) state.restore_error = true; state.open({ accessibility = "enabled_now" }) end,
			function(state) state.watch.stop() end)
		helpers.assert_true(broken[2]:find("injected switch failure", #STAYS, true) ~= nil, "the failure is named: " .. broken[2])
	end)
end)

helpers.describe("focus watch owner: what a new watch knows", function()
	helpers.it("is nothing before it starts, with or without options", function()
		local watch = require(MODULE).new()
		helpers.assert_eq({ watch.take_caret_move(), watch.authority(), watch.is_settled() }, { false, "unavailable", true })
		helpers.assert_eq(Owner.new().watch.take_caret_move(), false)
	end)

	helpers.it("is nothing of the first worker's answer to the same request number", function()
		local state = Owner.new()
		assert(state.watch.start())
		state.send("ready")
		state.send("absent")
		state.watch.pump()
		helpers.assert_eq(state.watch.authority(), "absent")
		state.watch.stop()
		state.settle()
		state.sequence, state.running = 0, true
		assert(state.watch.start())
		state.send("ready")
		state.watch.pump()
		helpers.assert_eq(state.watch.authority(), "unanswered")
	end)

	helpers.it("does not cancel the first worker again when the second cannot start", function()
		local state = Owner.new()
		state.open()
		state.watch.stop()
		state.settle()
		local cancels = state.cancels
		state.pipeless = true
		helpers.assert_eq({ state.watch.start(), state.cancels }, { false, cancels })
	end)
end)
