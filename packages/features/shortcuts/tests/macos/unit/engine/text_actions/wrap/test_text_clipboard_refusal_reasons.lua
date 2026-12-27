--- tests/unit/shortcuts/engine/text_actions/wrap/test_text_clipboard_refusal_reasons.lua

--- ==============================================================================
--- MODULE: Text Clipboard Refusal Reasons
--- DESCRIPTION:
--- Each way the clipboard can refuse or change under a text action stops it
--- before it writes, and the log names that reason.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local function external_copy_after_probe(w)
	return function()
		local count = w.count
		w.count = count + 1
		return count
	end
end

local function pause_then(w, answer)
	return function()
		w.text.pause_text_actions()
		return answer()
	end
end

local REVOKED = "text admission was revoked."
local CHANGED = "clipboard changed during snapshot capture."
local BEFORE = "native clipboard generation unavailable before snapshot."
local AFTER = "native clipboard generation unavailable after snapshot."

--- Count probes of one snapshot: before, the two inside the save, then after.
local SNAPSHOTS = {
	{ reason = BEFORE, reads = 0, plan = function() return { count = { "nil" } } end },
	{ reason = REVOKED, reads = 0, plan = function(w)
		return { read = { pause_then(w, function() return { [World.PLAIN_UTI] = "x" } end) } }
	end },
	{ reason = CHANGED, reads = 0, plan = function(w)
		return { count = { external_copy_after_probe(w) } }
	end },
	{ reason = REVOKED, reads = 1, plan = function(w)
		return {}, pause_then(w, function() return "x" end)
	end },
	{ reason = AFTER, reads = 1, plan = function() return { count = { "ok", "ok", "ok", "nil" } } end },
	{ reason = CHANGED, reads = 1, plan = function(w)
		return { count = { "ok", "ok", "ok", function() return w.count + 1 end } }
	end },
}

helpers.describe("text clipboard: a snapshot that cannot be trusted", function()
	helpers.it("names the reason and writes nothing", function()
		for index, case in ipairs(SNAPSHOTS) do
			World.run(nil, function(w)
				local plan, on_get = case.plan(w)
				w.plan = plan
				local reads = 0
				local function read_text()
					reads = reads + 1
					if on_get then return on_get() end
					return "x"
				end
				w.plan.get = { read_text }
				helpers.assert_eq(w.text.paste_as_plain_text(), false, index)
				helpers.assert_true(World.logged(w, "error", "snapshot failed: " .. case.reason),
					index .. " " .. case.reason)
				helpers.assert_eq(reads, case.reads, index)
				helpers.assert_eq(w.calls.set, 0, index)
				helpers.assert_eq(w.text.has_pending_text_action(), false, index)
			end)
		end
	end)

	helpers.it("names the reason it will not take the clipboard", function()
		for _, case in ipairs({
			{ probe = function() return "nil" end,
				reason = "native clipboard generation unavailable before clipboard mutation" },
			{ probe = function(w) return function() return w.count + 1 end end,
				reason = "clipboard changed before its first owned mutation" },
			{ probe = function(w) return pause_then(w, function() return w.count end) end },
		}) do
			World.run(nil, function(w)
				w.plan.count = { "ok", "ok", "ok", "ok", case.probe(w) }
				helpers.assert_eq(w.text.toggle_uppercase(), false)
				helpers.assert_eq(w.calls.clear, 0)
				if case.reason then helpers.assert_true(World.logged(w, "error", case.reason), case.reason) end
			end)
		end
	end)
end)

--- Pauses when the destination is next read once `arm` has been called.
local function pause_at_next_destination_read(w)
	local capture, armed = w.destination.capture_text_destination, false
	w.destination.capture_text_destination = function()
		if armed then
			armed = false
			w.text.pause_text_actions()
		end
		return capture()
	end
	return function() armed = true end
end

local BOUNDARIES = {
	{ line = "clipboard write: text admission is closed.", arrange = function(w)
		local arm = pause_at_next_destination_read(w)
		w.plan.count = { "ok", "ok", "ok", function() arm(); return w.count end }
	end },
	{ line = "paste producer: text admission is closed.", arrange = function(w)
		local arm = pause_at_next_destination_read(w)
		local scheduler = package.loaded["core.events.timer_scheduler"]
		local after = scheduler.after
		scheduler.after = function(delay, callback)
			arm()
			return after(delay, callback)
		end
	end },
	{ line = "clipboard write: text admission was revoked.", arrange = function(w)
		w.plan.set = { pause_then(w, function() return true end) }
	end },
	{ line = "paste producer: text admission was revoked.", arrange = function(w)
		w.plan.begin = { pause_then(w, function() return {} end) }
	end },
}

helpers.describe("text clipboard: a pause at a wrap boundary", function()
	helpers.it("stops there, says whether it came before or during the call", function()
		for _, case in ipairs(BOUNDARIES) do
			World.run(nil, function(w)
				case.arrange(w)
				helpers.assert_eq(w.text.wrap_selection("ab", "(", ")"), false, case.line)
				w.run_deferred()
				helpers.assert_true(World.logged(w, "error", "Wrap transaction aborted at " .. case.line),
					case.line)
				helpers.assert_eq(w.text.has_pending_text_action(), false, case.line)
				helpers.assert_eq(#w.pasted, 0, case.line)
			end)
		end
	end)

	helpers.it("arms no retry timer for a restore refused while paused", function()
		World.run({ no_defer = true }, function(w)
			w.plan.clear = { pause_then(w, function() return nil end) }
			w.plan.restore = { "false" }
			helpers.assert_eq(w.text.toggle_uppercase(), false)
			helpers.assert_true(World.logged(w, "error",
				"restore retry could not be armed: text admission is closed."))
			helpers.assert_eq(#w.armed(), 0)
			helpers.assert_eq(w.text.has_pending_text_action(), true)
		end)
	end)
end)
