--- tests/unit/keyboard/tap_hold/manager/test_manager_pending_copy.lua

--- ==============================================================================
--- MODULE: A Tapped Copy Whose Check Is Still Pending (Linux)
--- DESCRIPTION:
--- A copy sent by a tap is checked a moment later and sent again when it did not
--- land. A pause or a stop abandons that check; a resume that changes nothing
--- does not, and a terminal's copy has none.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.unit.keyboard.tap_hold.manager.manager_session")

--- Runs `body` over a clipboard that never changes and a clock that never fires;
--- `clock` counts the checks armed and abandoned.
local function pending(over, body)
	local clock = { armed = 0, abandoned = 0 }
	local doubles = {
		["clipboard.adapters.clipboard"] = { change_counter = function() return 100 end },
		["core.events.timer_scheduler"] = {
			after = function() clock.armed = clock.armed + 1; return { armed = true } end,
			cancel = function() clock.abandoned = clock.abandoned + 1; return true end,
		},
	}
	local kept = {}
	for name, double in pairs(doubles) do kept[name], package.loaded[name] = package.loaded[name] or false, double end
	local ok, why = pcall(Session.run, { idle = true }, function(s)
		assert(s.start(over) == true)
		s.hook.on_tap("copy", "tap_hold__left_shift")
		helpers.assert_eq(s.actions, { "copy@tap_hold__left_shift" })
		body(s.manager, clock)
	end)
	for name, module in pairs(kept) do package.loaded[name] = module or nil end
	if not ok then error(why, 0) end
end

helpers.describe("tap-hold manager: a pending copy check (manager-pending-copy)", function()
	helpers.it("abandons the check at a pause, and not when nothing was paused", function()
		pending(nil, function(manager, clock)
			helpers.assert_eq(clock, { armed = 1, abandoned = 0 })
			helpers.assert_eq(manager.set_paused(false), true)
			helpers.assert_eq(clock.abandoned, 0, "a resume with no pause")
			helpers.assert_eq(manager.set_paused(true), true)
			helpers.assert_eq(clock.abandoned, 1)
		end)
	end)

	helpers.it("abandons the check at a stop", function()
		pending(nil, function(manager, clock)
			helpers.assert_eq({ manager._reset_for_test(), clock.abandoned }, { true, 1 })
		end)
	end)

	helpers.it("checks no copy of a terminal", function()
		pending({ copies_once = function() return true end }, function(_, clock)
			helpers.assert_eq(clock, { armed = 0, abandoned = 0 })
		end)
	end)
end)
