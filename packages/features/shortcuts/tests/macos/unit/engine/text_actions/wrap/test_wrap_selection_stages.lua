--- tests/unit/shortcuts/engine/text_actions/wrap/test_wrap_selection_stages.lua

--- ==============================================================================
--- MODULE: Wrap Selection Stages And Refusals
--- DESCRIPTION:
--- wrap_selection answers true only once the paste and the clipboard restore are
--- both armed. Every refused stage answers false, gives the clipboard back,
--- names the stage in a deferred diagnostic and leaves the next wrap possible.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local DELAYS = World.DELAYS
local PLAIN = World.PLAIN_UTI
local logged = World.logged

local function wrap(world)
	return world.text.wrap_selection("word", "(", ")")
end

local function assert_restored(world)
	helpers.assert_eq(world.clipboard, world.initial)
	helpers.assert_eq(world.text.has_pending_text_action(), false)
	helpers.assert_eq(#world.armed(), 0)
end

local function finish(world)
	world.complete("complete")
	world.fire()
end

helpers.describe("wrap selection: the healthy path", function()
	helpers.it("pastes the wrapped text once, with its restore already armed", function()
		World.run(nil, function(world)
			local armed_at_paste
			world.plan.paste = { function(tx)
				armed_at_paste = #world.armed()
				world.pasted[1] = { text = world.clipboard[PLAIN] }
				tx.stroke = "cmd+v"
				return true
			end }
			helpers.assert_eq(wrap(world), true)
			helpers.assert_eq(armed_at_paste, 1)
			helpers.assert_eq(world.pasted[1].text, "(word)")
			helpers.assert_eq(world.transactions[1].sealed, true)
			helpers.assert_eq(world.armed()[1].delay, DELAYS.clipboard_restore_ms)
			world.complete("complete")
			helpers.assert_eq(world.clipboard, { [PLAIN] = "(word)" })
			world.fire()
			assert_restored(world)
			world.run_deferred()
			helpers.assert_true(logged(world, "debug", "Selection wrapped and clipboard restored"))
			helpers.assert_eq(wrap(world), true)
			finish(world)
			assert_restored(world)
		end)
	end)

	helpers.it("restores an empty clipboard to empty", function()
		World.run({ clipboard = {} }, function(world)
			helpers.assert_eq(wrap(world), true)
			finish(world)
			assert_restored(world)
			helpers.assert_eq(world.calls.clear, 1)
		end)
	end)

	helpers.it("waits out the whole grace when the paste completes late", function()
		World.run(nil, function(world)
			wrap(world)
			world.now = world.now + 0.1
			world.complete("complete")
			world.fire()
			helpers.assert_eq(world.clipboard, { [PLAIN] = "(word)" })
			helpers.assert_eq(#world.armed(), 1)
			local remaining = world.fire()
			helpers.assert_eq(remaining < DELAYS.clipboard_restore_ms and remaining > 0, true)
			assert_restored(world)
		end)
	end)

	helpers.it("starts a fresh settling delay when the restore timer beat the paste", function()
		World.run(nil, function(world)
			wrap(world)
			world.fire()
			helpers.assert_eq(world.clipboard, { [PLAIN] = "(word)" })
			helpers.assert_eq(#world.armed(), 0)
			world.complete("complete")
			helpers.assert_eq(world.fire(), DELAYS.clipboard_restore_ms)
			assert_restored(world)
		end)
	end)
end)

helpers.describe("wrap selection: the healthy path, part 2", function()
	helpers.it("uses the dispatcher when the post-paste restore timer is refused", function()
		World.run(nil, function(world)
			wrap(world)
			world.fire()
			world.plan.after = { "nil", "nil" }
			world.complete("complete")
			helpers.assert_eq(world.text.has_pending_text_action(), true)
			world.now = world.now + 1
			world.run_deferred()
			world.run_deferred()
			assert_restored(world)
			helpers.assert_true(logged(world, "error", "Post-paste restore timer was refused"))
			helpers.assert_true(logged(world, "error", "Paste settling timer was refused"))
		end)
	end)

	helpers.it("lets the dispatcher rearm the grace it is still inside", function()
		World.run(nil, function(world)
			wrap(world)
			world.fire()
			world.plan.after = { "nil", "nil" }
			world.complete("complete")
			world.run_deferred()
			helpers.assert_eq(world.clipboard, { [PLAIN] = "(word)" })
			helpers.assert_eq(#world.armed(), 1)
			world.fire()
			assert_restored(world)
		end)
	end)
end)

-- Each case: what is refused and the diagnostic naming the stage
local REFUSALS = {
	{ name = "an unreadable clipboard", plan = { read = { "nil" } },
		says = "aborted at clipboard snapshot: clipboard snapshot incomplete or unavailable" },
	{ name = "a focus change during the snapshot", revoke_in = "read",
		says = "aborted at destination: focus changed" },
	{ name = "a refused write", plan = { set = { "false" } },
		says = "aborted at clipboard write: operation failed" },
	{ name = "a silent write", plan = { set = { "nil" } },
		says = "aborted at clipboard write: operation failed" },
	{ name = "a raising write", plan = { set = { "throw" } },
		says = "aborted at clipboard write: " },
	{ name = "a focus change during the write", revoke_in = "set",
		says = "aborted at destination: focus changed" },
	{ name = "a refused restore timer", plan = { after = { "nil" } },
		says = "aborted at restore timer: " },
	{ name = "a focus change while arming the restore", revoke_in = "observe",
		says = "aborted at destination: focus changed" },
	{ name = "no paste transaction", plan = { begin = { "throw" } },
		says = "aborted at paste producer: " },
	{ name = "a refused dispatch observer", plan = { on_dispatched = { "throw" } },
		says = "aborted at paste dispatch observer: " },
	{ name = "a refused completion observer", plan = { on_complete = { "throw" } },
		says = "aborted at paste completion observer: " },
	{ name = "a focus change before Cmd+V", revoke_in = "on_complete",
		says = "aborted at destination: focus changed" },
	{ name = "a refused Cmd+V", plan = { paste = { "false" } },
		says = "aborted at paste dispatch: operation failed" },
	{ name = "a raising Cmd+V", plan = { paste = { "throw" } },
		says = "aborted at paste dispatch: " },
	{ name = "a refused seal", plan = { seal = { "false" } },
		says = "aborted at paste seal: operation failed", sent = true },
	{ name = "a raising seal", plan = { seal = { "throw" } },
		says = "aborted at paste seal: ", sent = true },
}

--- Revokes the destination from inside one port, then lets the port succeed.
local function revoke_during(world, port)
	if port == "set" then
		world.plan.set = { function() world.destination.revoke() return true end }
	elseif port == "read" then
		world.plan.read = { function() world.destination.revoke() return { [PLAIN] = "ORIGINAL",
			["public.html"] = "<b>ORIGINAL</b>" } end }
	elseif port == "observe" then
		world.plan.observe = { function() world.destination.revoke() return true end }
	else
		world.plan.on_complete = { function(tx, callback)
			tx.on_complete = callback
			world.destination.revoke()
		end }
	end
end

local DECLINES = {
	{ name = "an empty selection", args = { "", "(", ")" } },
	{ name = "a missing selection", args = { nil, "(", ")" } },
	{ name = "a numeric opener", args = { "word", 1, ")" } },
	{ name = "a missing closer", args = { "word", "(" } },
}

helpers.describe("wrap selection: a refused stage commits nothing", function()
	for _, case in ipairs(REFUSALS) do
		helpers.it(case.name, function()
			World.run(nil, function(world)
				world.plan = case.plan or {}
				if case.revoke_in then revoke_during(world, case.revoke_in) end
				helpers.assert_eq(wrap(world), false)
				assert_restored(world)
				helpers.assert_eq(#world.pasted, case.sent and 1 or 0)
				world.run_deferred()
				helpers.assert_true(logged(world, "error", "Wrap transaction " .. case.says),
					"missing: " .. case.says)
				world.destination = require("tests.support.core.text_destination_receipt").install()
				helpers.assert_eq(wrap(world), true)
			end)
		end)
	end

	for _, case in ipairs(DECLINES) do
		helpers.it("declines " .. case.name .. " before touching the clipboard", function()
			World.run(nil, function(world)
				helpers.assert_eq(world.text.wrap_selection(case.args[1], case.args[2], case.args[3]), false)
				helpers.assert_eq(world.calls.set, 0)
				world.run_deferred()
				helpers.assert_true(logged(world, "error", "invalid selection or delimiter arguments"))
			end)
		end)
	end

	helpers.it("wraps with empty delimiters given as strings", function()
		World.run(nil, function(world)
			helpers.assert_eq(world.text.wrap_selection("word", "", ""), true)
		end)
	end)

	helpers.it("declines without a classified destination and says so later", function()
		World.run(nil, function(world)
			world.destination.revoke()
			helpers.assert_eq(wrap(world), false)
			helpers.assert_eq(#world.logs > 0 and logged(world, "debug", "not classified"), false,
				"the key callback itself writes no log line")
			world.run_deferred()
			helpers.assert_true(logged(world, "debug", "destination is not classified"))
		end)
	end)

	helpers.it("declines while another wrap owns the clipboard", function()
		World.run(nil, function(world)
			wrap(world)
			helpers.assert_eq(wrap(world), false)
			helpers.assert_eq(world.calls.set, 1)
			world.run_deferred()
			helpers.assert_true(logged(world, "debug", "another clipboard transaction is active"))
		end)
	end)

	helpers.it("declines a destination lost as soon as it was captured", function()
		World.run(nil, function(world)
			local capture = world.destination.capture_text_destination
			local first = true
			world.destination.capture_text_destination = function()
				if first then first = false return capture() end
			end
			helpers.assert_eq(wrap(world), false)
			helpers.assert_eq(world.text.has_pending_text_action(), false)
		end)
	end)
end)

helpers.describe("wrap selection: a refused stage commits nothing, part 2", function()
	helpers.it("declines while paused", function()
		World.run(nil, function(world)
			world.text.pause_text_actions()
			helpers.assert_eq(wrap(world), false)
			helpers.assert_eq(world.calls.set, 0)
		end)
	end)

	helpers.it("declines quietly when no dispatcher can carry the diagnostic", function()
		World.run({ no_defer = true }, function(world)
			helpers.assert_eq(world.text.wrap_selection("", "(", ")"), false)
			helpers.assert_eq(#world.deferred, 0)
		end)
	end)
end)
