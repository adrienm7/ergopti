--- tests/unit/platform/input/keyboard_hook/lifecycle/test_replaced_owner.lua

--- ==============================================================================
--- MODULE: Somebody Changes The Hook While It Moves
--- DESCRIPTION:
--- Moving to another keyboard calls out: a device opens, a layout resets, the
--- owner publishes. Whatever one of those calls replaces (the engine, the
--- output, a port of the hook itself) must end the capture: going on would
--- type through an owner nobody checked. Each replacement is made here, one at
--- a time, during the same move.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local LEFT, RIGHT = "/dev/input/event1", "/dev/input/event2"
local HOOK = "platform.input.keyboard_hook"
local OWNER_PORTS = { "capture_input_owner", "input_owner_current", "arm_one_shot", "set_remapper", "stop", "emergency_stop",
	"key_text", "capture_buffered_input", "buffered_input_current", "buffered_input_view", "retire_buffered_input",
	"refresh_capture" }

local function engine(w) return Session.engine(w, { [58] = 29 }, true) end

--- Runs a move to the second keyboard with `during` called as it opens.
--- @param options table
--- @param during function Receives the world.
--- @param body function Receives the world and the check's answer.
local function move(options, during, body)
	options.engine = engine
	Session.run(options, function(w)
		w.keyboards = { LEFT, RIGHT }
		w.on.open = function(open, path, slot)
			local opened = open(path, slot)
			w.on.open = nil
			during(w)
			return opened
		end
		body(w, w.check())
	end)
end

--- Requires the capture to have ended with every device closed.
--- @param w table
--- @param answer boolean|nil The check's answer.
--- @param label string
local function assert_ended(w, answer, label)
	helpers.assert_eq(answer, false, label .. ": the move is refused")
	helpers.assert_eq(w.hook.isRunning(), false, label .. ": and the capture ends")
	helpers.assert_eq({ w.reader.is_open("keyboard:" .. LEFT), w.reader.is_open("keyboard:" .. RIGHT) }, { false, false },
		label .. ": with both keyboards back on the desktop")
end

-- What a call can replace, whoever owns the capture.
local REPLACEMENTS = {
	["another engine"] = function(w) w.hook.set_remapper(Session.engine(w, {}, true)) end,
	["the same engine installed again"] = function(w) w.hook.set_remapper(w.engine) end,
	["no engine"] = function(w) w.hook.set_remapper(nil) end,
	["the capture stopped"] = function(w) w.hook.stop() end,
	["another publisher"] = function(w) w.start_options.onCaptureReacquired = function() return true end end,
	["another hook module"] = function() package.loaded[HOOK] = {} end,
	["another writer"] = function() package.loaded["platform.input.uinput_writer"] = {} end,
	["another broker module"] = function() package.loaded["platform.input.modifier_broker"] = {} end,
	["another broker lookup"] = function(w) w.brokers.for_channel = function() return w.broker, w.binding end end,
	["another broker for the writer"] = function(w) w.on.for_channel = function() return {}, w.binding end end,
	["another binding"] = function(w) w.on.for_channel = function() return w.broker, function() return true end end end,
	["a binding that says no"] = function(w) w.unbound = true end,
}

helpers.describe("keyboard hook: replaced during a move", function()

	helpers.it("ends the capture for every owner that changed", function()
		for _, managed in ipairs({ true, false }) do
			for label, replace in pairs(REPLACEMENTS) do
				move({ managed = managed }, replace, function(w, answer)
					assert_ended(w, answer, label .. (managed and " (managed)" or ""))
				end)
			end
		end
	end)

	helpers.it("ends a capture without input rights for every owner that changed", function()
		for label, replace in pairs(REPLACEMENTS) do
			move({}, function(w) w.refused.lease["keyboard:" .. RIGHT] = true; replace(w) end, function(w, answer)
				helpers.assert_eq({ answer, w.hook.isRunning() }, { false, false }, label)
			end)
			Session.run({ engine = engine }, function(w)
				w.refused.lease["keyboard:" .. RIGHT], w.keyboards = true, { LEFT, RIGHT }
				w.on.reset_state = function(reset) w.on.reset_state = nil; replace(w); return reset() end
				helpers.assert_eq({ w.check(), w.hook.isRunning() }, { false, false }, label .. ", once the devices are open")
			end)
		end
	end)

	helpers.it("ends the capture when a port of the hook, the writer or the broker changed", function()
		local function replaced(owner, name)
			move({}, function(w) w[owner][name] = function() return true end end, function(w, answer)
				assert_ended(w, answer, owner .. "." .. name)
			end)
		end
		for _, name in ipairs(OWNER_PORTS) do replaced("hook", name) end
		for _, name in ipairs({ "capture_output", "transaction_view", "close_owned" }) do replaced("writer", name) end
		for _, name in ipairs({ "view", "has_debt", "output_current", "output_retired", "retire" }) do replaced("broker", name) end
	end)

	helpers.it("ends a managed capture when a reader port changed, not an unmanaged one", function()
		local function replace(w)
			local release = w.reader.ungrab
			w.reader.ungrab = function(...) return release(...) end
		end
		move({ managed = true }, replace, function(w, answer) assert_ended(w, answer, "a reader port") end)
		move({}, replace, function(w, answer)
			helpers.assert_eq({ answer, w.hook.isRunning() }, { true, true }, "raw capture needs no input right")
			helpers.assert_eq(w.reader.is_grabbed("keyboard:" .. RIGHT), true)
		end)
	end)

	helpers.it("goes on when nothing changed", function()
		for _, managed in ipairs({ true, false }) do
			move({ managed = managed }, function() end, function(w, answer)
				helpers.assert_eq({ answer, w.hook.isRunning() }, { true, true })
			end)
		end
	end)

end)





-- ======================================
-- ======================================
-- ======= 2/ What the end leaves =======
-- ======================================
-- ======================================

helpers.describe("keyboard hook: a capture ended during a move", function()

	helpers.it("retires its output and settles the engine once that is acknowledged", function()
		for _, case in ipairs({
			{ true, { "engine release 1", "engine ack true" }, "the output is gone, so its keys are up" },
			{ false, {}, "an output still open may hold the engine's keys" },
		}) do
			Session.run({ engine = engine }, function(w)
				w.type(LEFT, { 58, 1 })
				w.output.retired = case[1]
				w.keyboards = { LEFT, RIGHT }
				w.on.open = function() error("controlled open failure", 0) end
				w.happened()
				helpers.assert_eq(w.check(), false)
				local trail = w.happened()
				helpers.assert_eq({ trail[1], trail[2] }, { "retire keyboard:" .. LEFT, "retire output" })
				helpers.assert_eq({ trail[3], trail[4] }, case[2], case[3])
				local stop = w.hook.last_stop()
				helpers.assert_eq({ stop.deliberate, stop.reason, #stop.detail > 0 }, { false, "capture_retired", true })
				helpers.assert_eq({ w.hook.isRunning(), w.hook.isRecovering(), w.lines("error") }, { false, false, 1 })
			end)
		end
	end)

	helpers.it("ends for a refused layout reset, unread lights or a refused publication", function()
		for _, case in ipairs({
			{ "reset_state", function() return false, "refused" end, false, false, "the layout state" },
			{ "active_leds", function() return nil, "refused" end, false, true, "the lights" },
			{ "publish", function() return false end, false, true, "the owner says no" },
			{ "publish", function() return "yes" end, false, true, "the owner does not say true" },
			{ "publish", function() error("controlled publication failure", 0) end, false, true, "the owner raises" },
			{ "output_current", function() return false end, false, true, "the output is not current" },
			{ "output_current", function() error("controlled output failure", 0) end, false, true, "the output raises" },
		}) do
			for _, managed in ipairs({ true, false }) do
				Session.run({ managed = managed }, function(w)
					w.on[case[1]] = case[2]
					w.keyboards = { RIGHT }
					local answer = w.check()
					helpers.assert_eq(answer, not managed and case[4], case[5])
					helpers.assert_eq(w.hook.isRunning(), answer, case[5])
					helpers.assert_eq(w.reader.is_open("keyboard:" .. RIGHT), answer, case[5])
				end)
			end
		end
	end)

	helpers.it("ends when the publication itself replaced the engine", function()
		Session.run({ managed = true, engine = engine }, function(w)
			w.on.publish = function() w.hook.set_remapper(nil); return true end
			w.keyboards = { LEFT, RIGHT }
			assert_ended(w, w.check(), "an engine replaced while it was published")
		end)
	end)

	helpers.it("refuses to check, start, refresh or pump again from inside the move", function()
		Session.run({}, function(w)
			local inside = {}
			w.on.open = function(open, path, slot)
				local opened = open(path, slot)
				inside.check = w.check()
				inside.start = w.hook.start(w.start_options)
				inside.refresh = w.hook.refresh_capture("azerty", function() return true end, function() return true end)
				local ran = false
				local result = w.hook.while_released(function() ran = true end,
					{ observer = function(stage, receipt) inside.stage = stage; inside.reason = receipt.reason end })
				inside.dialog = { ran, result }
				return opened
			end
			w.keyboards = { LEFT, RIGHT }
			helpers.assert_eq(w.check(), true, "the move itself completes")
			helpers.assert_eq({ inside.check, inside.start, inside.refresh }, { nil, false, false })
			helpers.assert_eq({ inside.dialog[1], inside.stage, inside.reason }, { false, "refused", "reconciliation_pending" })
			helpers.assert_eq(w.reader.is_grabbed("keyboard:" .. RIGHT), true)
		end)
	end)

end)





-- ==========================================
-- ==========================================
-- ======= 3/ A device reopened aside =======
-- ==========================================
-- ==========================================

helpers.describe("keyboard hook: a device somebody reopened", function()

	--- Closes and opens the first keyboard behind the hook's back.
	local function reopen(w)
		w.reader.close("keyboard:" .. LEFT)
		w.reader.open(LEFT, "keyboard:" .. LEFT)
		w.reader.grab("keyboard:" .. LEFT)
		w.happened()
	end

	helpers.it("is not adopted, before the move or during it", function()
		for _, managed in ipairs({ true, false }) do
			Session.run({ managed = managed }, function(w)
				reopen(w)
				w.keyboards = { LEFT, RIGHT }
				helpers.assert_eq(w.check(), false, "before the move")
				helpers.assert_eq(w.hook.isRunning(), false)
				helpers.assert_eq(w.reader.is_open("keyboard:" .. LEFT), true, "a foreign descriptor is not ours to close")
			end)
			move({ managed = managed, keyboards = { LEFT } }, function(w) reopen(w) end, function(w, answer)
				helpers.assert_eq({ answer, w.hook.isRunning() }, { false, false }, "during the move")
				helpers.assert_eq(w.reader.is_open("keyboard:" .. RIGHT), false)
			end)
		end
	end)

	helpers.it("ends a managed capture even when no keyboard moves", function()
		Session.run({ managed = true }, function(w)
			reopen(w)
			helpers.assert_eq(w.check(), false, "its input right is gone")
			helpers.assert_eq(w.hook.isRunning(), false)
		end)
	end)

end)
