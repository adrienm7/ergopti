--- tests/unit/platform/input/keyboard_hook/test_device_watchdog_held_keys.lua

--- ==============================================================================
--- MODULE: Keys Held While Another Keyboard Arrives
--- DESCRIPTION:
--- Plugging or unplugging a second keyboard re-acquires the source set while the
--- user may be holding keys on the first one. Under the grab the held keys stay
--- held: their repeats type, their releases reach the application once and a
--- held Shift keeps capitalizing.
--- ==============================================================================

-- The cases replace this entry; the module end puts it back.
local restore_loaded = require("tests.helpers").keep_loaded({ "hotstrings.engine.device_finder" })
package.loaded["tests.support.platform.input.keyboard_hook.device_watchdog_fixture"] = nil
local Fixture = require("tests.support.platform.input.keyboard_hook.device_watchdog_fixture")
local helpers, tick_until_check, aggregate_consumer_session =
	Fixture.helpers, Fixture.tick_until_check, Fixture.aggregate_consumer_session

--- Holds Shift and A on one keyboard, plugs a second, then types on it.
--- @return table session After the second keyboard typed one key.
local function hold_across_plug()
	local session = aggregate_consumer_session({ a = { { 42, 1, 1 }, { 30, 1, 2 } }, b = {} },
		{ initial_sources = { "a" } })
	session.pump()
	session.select({ "a", "b" })
	tick_until_check(session.hook, 1)
	-- A second change of the source set must still know what is held.
	session.select({ "a" })
	tick_until_check(session.hook, 1)
	session.select({ "a", "b" })
	tick_until_check(session.hook, 1)
	session.queue("a", 30, 2, 3)
	session.queue("a", 30, 0, 4)
	session.queue("b", 30, 1, 5)
	session.pump()
	return session
end




helpers.describe("keyboard_hook: keys held while another keyboard is plugged in", function()

	helpers.it("keeps them held and releases each once (linux-plug-held-keys)", function()
		local session = hold_across_plug()
		session.queue("b", 30, 0, 6)
		session.queue("a", 42, 0, 7)
		session.pump()
		local rows, chars = session.rows, session.chars
		session.close()
		helpers.assert_eq(rows, {
			{ 42, 1 }, { 30, 1 }, { 30, 2 }, { 30, 0 }, { 30, 1 }, { 30, 0 }, { 42, 0 },
		}, "no release is lost or invented by the new keyboard")
		helpers.assert_eq(chars, { "A", "A", "A" }, "the held Shift still applies to both keyboards")
	end)

end)

restore_loaded()
