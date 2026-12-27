--- tests/unit/shortcuts/adapters/test_physical_shortcut_hook_delivery.lua

--- ==============================================================================
--- MODULE: Physical shortcut hook delivery (macOS)
--- DESCRIPTION:
--- A key is swallowed only when its action is queued for a later turn; anything
--- unreadable, unassigned, unadmitted or contested reaches the application. Every
--- swallowed key ends delivered, unacknowledged or dropped, exactly once.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.adapters.physical_shortcut_hook_world")

local SLOT = World.SLOT

local function counts(w, suppressed, delivered, unacknowledged, dropped)
	helpers.assert_eq(w.factory.counts(), { suppressed = suppressed, delivered = delivered,
		unacknowledged = unacknowledged, dropped = dropped })
end

--- Starts, then asserts that one press goes through to the application.
local function passes(arrange, flags, extra)
	World.run(function(w)
		w.start()
		if arrange then arrange(w) end
		helpers.assert_eq(w.press(flags, extra), false)
		w.run()
		helpers.assert_eq(w.executed, {})
		counts(w, 0, 0, 0, 0)
	end)
end

helpers.describe("physical hook: what stays with the application", function()
	helpers.it("(hook-pass) keeps our own, selftest and unreadable events", function()
		passes(nil, {}, { provenance = {} })
		passes(nil, {}, { status = "unreadable" })
		passes(nil, {}, { raise = true })
		passes(nil, {}, { getKeyCode = function() error("unreadable key") end })
		passes(nil, {}, { getFlags = function() error("unreadable flags") end })
		passes(nil, {}, { getKeyCode = function() return "38" end })
		passes(nil, {}, { getKeyCode = function() return 38.5 end })
		passes(nil, {}, { getFlags = function() return "flags" end })
		passes(nil, { fn = true })
		for _, name in ipairs({ "ctrl", "alt", "shift", "cmd" }) do passes(nil, { [name] = 1 }) end
	end)

	helpers.it("(hook-pass) keeps a key with other modifiers than its slot", function()
		for _, name in ipairs({ "ctrl", "alt", "shift", "cmd" }) do passes(nil, { [name] = true }) end
	end)

	helpers.it("(hook-pass) asks no admission for a key it has no slot for", function()
		World.run(function(w)
			w.start()
			helpers.assert_eq(w.press({}, { getKeyCode = function() return 0 end }), false)
			helpers.assert_eq(w.admissions, 0)
		end)
	end)

	helpers.it("(hook-pass) keeps a key when not admitted, unassigned or contested", function()
		passes(function(w) w.settings.admitted = true end)
		passes(function(w) w.settings.admitted = "raise" end)
		passes(function(w) w.settings.action = false end)
		passes(function(w) w.settings.action = "none" end)
		passes(function(w) w.settings.action = "raise" end)
		passes(function(w) w.settings.conflict = true end)
		passes(function(w) w.settings.conflict = "unknown" end)
		passes(function(w) w.settings.conflicts = "raise" end)
	end)

	helpers.it("(hook-pass) keeps a key when a callback stops the owner under it", function()
		for _, port in ipairs({ "admitted", "action", "conflicts" }) do
			passes(function(w) w.hooks[port] = function() w.owner.stop() end end)
		end
		passes(function(w) w.owner.stop() end)
	end)

	helpers.it("(hook-pass) applies the fence of the provenance owner", function()
		World.run(function(w)
			w.start()
			local events = { "held" }
			local swallowed, returned = w.press({}, { fence = { consume_original = true, events = events } })
			helpers.assert_eq(swallowed, true)
			helpers.assert_true(rawequal(returned, events))
			counts(w, 0, 0, 0, 0)
			for _, extra in ipairs({ { fence = { events = events }, provenance = {} }, { fence = { events = events } },
				{ fence = { events = events }, getKeyCode = function() return 0 end } }) do
				local _, passed = w.press({}, extra)
				helpers.assert_true(rawequal(passed, events))
			end
		end)
	end)
end)

helpers.describe("physical hook: a swallowed key", function()
	helpers.it("(hook-deliver) swallows, then runs the action once on a later turn", function()
		World.run(function(w)
			w.start()
			helpers.assert_eq(w.press(), true)
			helpers.assert_eq(w.conflict_query, { SLOT, { ctrl = false, alt = false, shift = false, super = false }, 38 })
			helpers.assert_eq(w.executed, {})
			helpers.assert_eq(w.timers[1].delay, 0)
			counts(w, 1, 0, 0, 0)
			w.run()
			helpers.assert_eq(w.executed, { { SLOT, "send_text", true } })
			helpers.assert_eq(w.conflict_query, { SLOT, {}, 38 }, "the turn asks again for the parsed slot")
			counts(w, 1, 1, 0, 0)
			helpers.assert_eq(w.errors, {})
		end)
	end)

	helpers.it("(hook-deliver) matches the slot of the exact modifiers, Command being super", function()
		local rows = { physical_super_KeyJ = "send_text", physical_ctrl_alt_shift_KeyJ = "send_text" }
		for flags, slot in pairs({ [{ cmd = true }] = "physical_super_KeyJ",
			[{ ctrl = true, alt = true, shift = true }] = "physical_ctrl_alt_shift_KeyJ" }) do
			World.run(function(w)
				helpers.assert_eq(w.start(rows), true)
				helpers.assert_eq(w.press(flags), true)
				w.run()
				helpers.assert_eq(w.executed[1][1], slot)
			end)
		end
	end)

	helpers.it("(hook-deliver) logs an action that does not acknowledge", function()
		for _, outcome in ipairs({ "false", "raise" }) do
			World.run(function(w)
				w.start()
				w.settings.execute = outcome
				w.press()
				w.run()
				counts(w, 1, 0, 1, 0)
				helpers.assert_eq(w.errors,
					{ "Physical shortcut '" .. SLOT .. "' did not acknowledge action 'send_text'." })
				helpers.assert_eq(w.tags, { "shortcuts.adapters.physical_shortcut_hook" })
			end)
		end
	end)

	helpers.it("(hook-deliver) counts an action that stops the hook as its own outcome", function()
		World.run(function(w)
			w.start()
			w.hooks.execute = function() w.settled = w.owner.stop() end
			w.press()
			w.run()
			counts(w, 1, 1, 0, 0)
			helpers.assert_eq(w.owner.stop(), true)
		end)
	end)
end)

--- Swallows one press, changes the world, runs the turn and expects a drop.
local function dropped(arrange)
	World.run(function(w)
		w.start()
		helpers.assert_eq(w.press(), true)
		arrange(w)
		w.run()
		helpers.assert_eq(w.executed, {})
		counts(w, 1, 0, 0, 1)
	end)
end

helpers.describe("physical hook: a fence before the turn", function()
	helpers.it("(hook-drop) drops the action when anything changed", function()
		dropped(function(w) w.settings.admitted = true end)
		dropped(function(w) w.settings.action = "other" end)
		dropped(function(w) w.settings.action = "raise" end)
		dropped(function(w) w.settings.conflict = true end)
		dropped(function(w) w.settings.conflicts = "raise" end)
		dropped(function(w) w.model.stable_native_code = function() return nil end end)
		dropped(function(w) w.model.parse = function() return nil end end)
	end)

	helpers.it("(hook-drop) drops on a stop or an input source change", function()
		dropped(function(w) helpers.assert_eq(w.owner.stop(), true) end)
		dropped(function(w) w.source_changed() end)
	end)

	helpers.it("(hook-drop) drops when the last admission reads stop the owner", function()
		for offset = 1, 2 do
			dropped(function(w)
				local first = w.admissions + offset
				w.hooks.admitted = function(count) if count == first then w.owner.stop() end end
			end)
		end
		for _, port in ipairs({ "action", "conflicts" }) do
			dropped(function(w) w.hooks[port] = function() w.hooks[port] = nil w.owner.stop() end end)
		end
	end)

	helpers.it("(hook-drop) does nothing for a turn of an earlier start", function()
		World.run(function(w)
			w.start()
			w.press()
			w.settings.cancel = true
			helpers.assert_eq(w.owner.stop(), false)
			helpers.assert_eq(w.owner.has_debt(), true)
			w.run()
			helpers.assert_eq(w.executed, {})
			helpers.assert_eq(w.owner.stop(), true)
		end)
	end)
end)

helpers.describe("physical hook: a turn that cannot be queued", function()
	helpers.it("(hook-queue) leaves the key with the application and keeps nothing", function()
		for _, arrange in ipairs({
			function(w) w.settings.after = "raise" end,
			function(w) w.settings.after = "nil" end,
			function(w) w.settings.after = "false" end,
			function(w) w.settings.arm_refused = true end,
			function(w) w.settings.observe = true end,
			function(w) w.settings.observe = "raise" end,
			function(w) w.settings.early = true end,
			function(w) w.hooks.after = function() w.owner.stop() end end,
			function(w) w.hooks.after = function() w.settings.admitted = true end end,
		}) do
			World.run(function(w)
				w.start()
				arrange(w)
				helpers.assert_eq(w.press(), false)
				w.run()
				helpers.assert_eq(w.executed, {})
				counts(w, 0, 0, 0, 0)
				w.settings, w.hooks = {}, {}
				helpers.assert_eq(w.owner.stop(), true)
				helpers.assert_eq(w.owner.has_debt(), false)
			end)
		end
	end)

	helpers.it("(hook-queue) keeps a turn it could not cancel until it settles", function()
		World.run(function(w)
			w.start()
			w.settings.arm_refused, w.settings.cancel = true, "raise"
			helpers.assert_eq(w.press(), false)
			helpers.assert_eq(w.owner.stop(), false)
			w.settings = {}
			helpers.assert_eq(w.owner.stop(), true)
			helpers.assert_eq(w.owner.has_debt(), false)
		end)
	end)

	helpers.it("(hook-queue) does not settle while a turn is being queued", function()
		World.run(function(w)
			w.start()
			w.hooks.after = function() w.settled = w.owner.stop() end
			w.press()
			helpers.assert_eq(w.settled, false)
			helpers.assert_eq(w.owner.stop(), true)
		end)
	end)

	helpers.it("(hook-queue) asks admission before queuing", function()
		World.run(function(w)
			w.start()
			w.hooks.admitted = function(count) if count == 2 then w.owner.stop() end end
			helpers.assert_eq(w.press(), false)
			helpers.assert_eq(#w.timers, 0)
		end)
	end)
end)
