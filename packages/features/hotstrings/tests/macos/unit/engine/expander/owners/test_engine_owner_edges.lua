--- tests/unit/hotstrings/engine/expander/owners/test_engine_owner_edges.lua

--- ==============================================================================
--- MODULE: Copy Watch And Reminder Edges
--- DESCRIPTION:
--- Which modifier keys the copy watch names, what its statistics hand out, the
--- last instant a dance may take, the checker it needs and what the reminder
--- answers for a mode it does not know.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapCopy = require("hotstrings.engine.expander.tap_copy")

--- Ports over hand-driven stamps; deferred work runs on flush.
local function watch(overrides)
	local queued, checks = {}, {}
	local ports = {
		change_count = function() return 1 end,
		duration_ms = function(earlier, later) return later - earlier end,
		defer = function(_, fn) queued[#queued + 1] = fn return true end,
		event_flags = function(event) return event.flags end,
		event_chars = function(event) return event.chars end,
		key_config = function() return "copy", 200 end,
		tap_wait_ms = function() return 50 end,
		log = function() end,
		checker = { start = function(_, _, key_id) checks[#checks + 1] = key_id end },
	}
	for key, value in pairs(overrides or {}) do ports[key] = value end
	local owner = TapCopy.new(ports)
	local function flush()
		while #queued > 0 do table.remove(queued, 1)() end
	end
	return owner, flush, checks
end

--- One modifier tap whose Cmd+C follows its release.
local function tap(owner, flush, keycode, flag, at)
	owner:modifier_edge(keycode, { [flag] = true }, at)
	owner:modifier_edge(keycode, {}, at + 10)
	flush()
	owner:key_down({ flags = { cmd = true }, chars = "c" }, at + 11)
	flush()
end

helpers.describe("the copy watch", function()
	helpers.it("names each watched modifier key", function()
		helpers.assert_eq(TapCopy.KEY_IDS, { [56] = "left_shift", [60] = "right_shift", [59] = "left_control",
			[58] = "left_option", [61] = "right_option", [55] = "left_command", [54] = "right_command" })
		for keycode, flag in pairs({ [58] = "alt", [59] = "ctrl" }) do
			local owner, flush, checks = watch()
			tap(owner, flush, keycode, flag, 0)
			helpers.assert_eq(checks, { TapCopy.KEY_IDS[keycode] })
		end
	end)

	helpers.it("hands out the outcomes it counted", function()
		local owner = watch()
		owner:note_outcome("copied")
		owner:note_outcome("copied")
		helpers.assert_eq(owner:statistics().outcomes, { copied = 2 })
	end)

	helpers.it("takes the next tap of a dance up to the last instant of its wait", function()
		for gap, watched in pairs({ [50] = false, [51] = true }) do
			local owner, flush = watch()
			tap(owner, flush, 56, "shift", 0)
			owner:modifier_edge(56, { shift = true }, 10 + gap)
			helpers.assert_eq(owner:watching(), watched == true and owner:watching() or false, "gap " .. gap)
			owner:modifier_edge(56, {}, 20 + gap)
			helpers.assert_eq(owner:watching(), watched, "gap " .. gap)
		end
	end)

	helpers.it("needs a checker that can start", function()
		local ok, failure = pcall(watch, { checker = {} })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(failure, "checker must be a tap_hold.engine.copy_check checker")
	end)
end)

helpers.describe("the reminder", function()
	helpers.it("refuses a mode it does not know and keeps the current one", function()
		local Reminder = require("hotstrings.engine.expander.reminder")
		local owner = Reminder.new({ mappings = {} }, {
			timings = require("core.timing.engine.timings"), generation = function() return 0 end,
			defer = function() end, now_ms = function() return 0 end,
		})
		helpers.assert_eq(owner.set_mode("loud"), false)
		helpers.assert_eq(owner.mode(), "off")
	end)
end)
