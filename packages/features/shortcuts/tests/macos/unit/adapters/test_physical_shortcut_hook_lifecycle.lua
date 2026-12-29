--- tests/unit/shortcuts/adapters/test_physical_shortcut_hook_lifecycle.lua

--- ==============================================================================
--- MODULE: Physical shortcut hook ownership (macOS)
--- DESCRIPTION:
--- Starting acquires one tap and one source subscription or nothing; stopping
--- releases both exactly, and reports what it could not release so a later stop
--- retries it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.adapters.physical_shortcut_hook_world")

local SLOT = World.SLOT

--- Asserts a refused start that keeps no native resource.
local function refused(w, reason)
	helpers.assert_eq({ w.start() }, { false, reason })
	helpers.assert_eq(w.owner.is_started(), false)
	helpers.assert_eq(w.owner.has_debt(), false)
end

helpers.describe("physical hook: what a start accepts", function()
	helpers.it("(hook-start) requires the shared physical-slot model", function()
		World.run(function(w)
			for _, model in ipairs({ false, "model", {} }) do
				local ok, reason = pcall(w.factory.new, model or nil)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(reason):find("requires its shared physical-slot owner", 1, true) ~= nil)
			end
		end)
	end)

	helpers.it("(hook-start) refuses malformed options before touching the system", function()
		World.run(function(w)
			helpers.assert_eq({ w.owner.start(nil) }, { false, "invalid_assignments" })
			helpers.assert_eq({ w.owner.start({ assignments = "x" }) }, { false, "invalid_assignments" })
			for _, name in ipairs({ "admitted", "action", "conflicts", "execute" }) do
				w.start({})
				local broken = w.options
				broken[name] = nil
				helpers.assert_eq({ w.owner.start(broken) }, { false, "invalid_collaborators" }, name)
			end
			for _, rows in ipairs({ { not_a_slot = "send_text" }, { [SLOT] = 3 }, { [SLOT] = "" } }) do
				helpers.assert_eq({ w.start(rows) }, { false, "invalid_assignments" })
			end
			helpers.assert_eq({ w.start({ physical_none_AudioVolumeUp = "send_text" }) },
				{ false, "native_key_unavailable" })
			local ok, reason = w.start({ physical_none_Backquote = "send_text" })
			local _, expected = w.model.stable_native_code("physical_none_Backquote", "hs")
			helpers.assert_eq({ ok, reason }, { false, expected })
			helpers.assert_eq(w.constructed, 0)
		end)
	end)

	helpers.it("(hook-start) acquires nothing when no slot carries an action", function()
		World.run(function(w)
			helpers.assert_eq(w.start({}), true)
			helpers.assert_eq(w.start({ [SLOT] = "none" }), true)
			helpers.assert_eq(w.constructed, 0)
			helpers.assert_eq(w.owner.has_debt(), false)
			helpers.assert_eq(w.owner.is_started(), false)
		end)
	end)

	helpers.it("(hook-start) watches key downs and holds one set at a time", function()
		World.run(function(w)
			helpers.assert_eq(w.start(), true)
			helpers.assert_eq(w.types, { 10 })
			helpers.assert_eq(w.consumer, "shortcuts.physical")
			helpers.assert_eq(w.owner.is_started(), true)
			helpers.assert_eq(w.owner.has_debt(), true)
			helpers.assert_eq({ w.start() }, { false, "ownership_pending" })
			helpers.assert_eq(w.constructed, 1)
			w.tap.active = false
			helpers.assert_eq(w.owner.is_started(), false, "a disabled tap is not started")
		end)
	end)
end)

helpers.describe("physical hook: a start that fails halfway", function()
	helpers.it("(hook-start) reports a tap that cannot be built", function()
		for _, outcome in ipairs({ "raise", "nil", "false" }) do
			World.run(function(w)
				w.settings.construct = outcome
				refused(w, "tap_construction_failed")
				w.settings.construct = nil
				helpers.assert_eq(w.start(), true, "a later start is free")
			end)
		end
	end)

	helpers.it("(hook-start) rolls back a tap that does not prove it started", function()
		for _, arrange in ipairs({
			function(w) w.settings.start = "raise" end,
			function(w) w.settings.start = "other" end,
			function(w) w.settings.enabled = "raise" end,
			function(w) w.settings.enabled = true end,
			function(w) w.hooks.start = function() w.tap.active = false end end,
			function(w) w.hooks.start = function() w.tap.isEnabled = nil end end,
		}) do
			World.run(function(w)
				arrange(w)
				helpers.assert_eq({ w.start() }, { false, "tap_start_failed" })
				helpers.assert_eq(w.owner.is_started(), false)
				helpers.assert_eq(w.stops, 1, "the failed tap is stopped")
				helpers.assert_eq(w.unsubscribed, {})
			end)
		end
	end)

	helpers.it("(hook-start) does not commit a start stopped from inside", function()
		World.run(function(w)
			local stopped
			w.hooks.start = function()
				stopped = w.owner.stop()
				w.hooks.start = nil
				helpers.assert_eq({ w.start() }, { false, "ownership_pending" })
			end
			helpers.assert_eq({ w.start() }, { false, "tap_start_failed" })
			helpers.assert_eq(stopped, false, "a stop during the start is not settled")
			helpers.assert_eq(w.owner.has_debt(), false)
		end)
	end)

	helpers.it("(hook-start) rolls back both owners when the source subscription fails", function()
		for _, arrange in ipairs({
			function(w) w.settings.subscribe = "raise" end,
			function(w) w.settings.subscribe = true end,
			function(w) w.hooks.subscribe = function() w.stopped = w.owner.stop() end end,
		}) do
			World.run(function(w)
				arrange(w)
				refused(w, "source_subscription_failed")
				helpers.assert_eq(w.unsubscribed[#w.unsubscribed], "shortcuts.physical")
				helpers.assert_true(w.stopped ~= true)
			end)
		end
	end)

	helpers.it("(hook-start) reports debt while an installation is in flight", function()
		World.run(function(w)
			local debt, started
			w.hooks.start = function() debt, started = w.owner.has_debt(), w.owner.is_started() end
			w.start()
			helpers.assert_eq({ debt, started }, { true, false })
		end)
	end)
end)

helpers.describe("physical hook: stopping", function()
	helpers.it("(hook-stop) releases the tap and subscription once", function()
		World.run(function(w)
			w.start()
			helpers.assert_eq(w.owner.stop(), true)
			helpers.assert_eq(w.owner.has_debt(), false)
			helpers.assert_eq({ w.stops, #w.unsubscribed }, { 1, 1 })
			helpers.assert_eq(w.owner.stop(), true)
			helpers.assert_eq({ w.stops, #w.unsubscribed }, { 1, 1 })
			helpers.assert_eq(w.start(), true)
		end)
	end)

	helpers.it("(hook-stop) keeps a tap that does not prove it stopped, and retries", function()
		for _, setting in ipairs({ { "stop", "raise" }, { "stop", "other" }, { "stay_enabled", true },
			{ "enabled", true } }) do
			World.run(function(w)
				w.start()
				w.settings[setting[1]] = setting[2]
				helpers.assert_eq(w.owner.stop(), false, setting[1])
				helpers.assert_eq(w.owner.has_debt(), true)
				helpers.assert_eq({ w.start() }, { false, "ownership_pending" })
				w.settings = {}
				helpers.assert_eq(w.owner.stop(), true)
				helpers.assert_eq(w.owner.has_debt(), false)
			end)
		end
	end)

	helpers.it("(hook-stop) keeps a subscription the broker does not release, and retries", function()
		for _, outcome in ipairs({ "raise", true }) do
			World.run(function(w)
				w.start()
				w.settings.unsubscribe = outcome
				helpers.assert_eq(w.owner.stop(), false)
				helpers.assert_eq(w.owner.has_debt(), true)
				helpers.assert_eq({ w.start() }, { false, "ownership_pending" })
				w.settings.unsubscribe = nil
				helpers.assert_eq(w.owner.stop(), true)
				helpers.assert_eq(#w.unsubscribed, 2)
			end)
		end
	end)
end)
