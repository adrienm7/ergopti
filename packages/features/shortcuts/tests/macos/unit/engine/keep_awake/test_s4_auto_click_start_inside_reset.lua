--- tests/unit/shortcuts/engine/keep_awake/test_s4_auto_click_start_inside_reset.lua

--- ==============================================================================
--- MODULE: Auto-Clicker Started While Its Owner Resets
--- DESCRIPTION:
--- A run started on its own from the reset's "stopped" line does not end with a
--- keep-awake session it never had.
--- ==============================================================================

local helpers = require("tests.helpers")

local SUBJECT = "shortcuts.engine.actions.auto_click"
local REPLACED = { SUBJECT, "core.logger.engine.shim", "core.events.timer_scheduler", "shortcuts.engine.actions.system" }

local PLAN = { auto_click = true, templates = {}, text_targets = {}, allowed_apps = {} }

--- Loads a fresh owner over a memory scheduler, with no keep-awake session.
--- @param body function Receives the owner, the armed ticks and a hook table.
local function with(body)
	helpers.with_stub_scope(REPLACED, function()
		local ticks, hooks, quiet = {}, {}, {}
		for _, level in ipairs({ "debug", "warn", "error" }) do quiet[level] = function() end end
		quiet.info = function(_, message)
			local hook = hooks[message]
			hooks[message] = nil
			if hook then hook() end
		end
		package.loaded["core.logger.engine.shim"] = quiet
		package.loaded["core.events.timer_scheduler"] = {
			every = function(_, tick)
				ticks[#ticks + 1] = tick
				return #ticks
			end,
			cancel = function() return true end,
		}
		package.loaded["shortcuts.engine.actions.system"] = { is_awake_active = function() return false end }
		package.loaded[SUBJECT] = nil
		local Mode = require(SUBJECT)
		Mode._set_ports({
			foreground = function() return nil end,
			state = function() return { locked = false, paused = false, secure_field = false } end,
			scan = function() end, click = function() return true end,
			now_ms = function() return 0 end, log = function() end,
		})
		body(Mode, ticks, hooks)
		Mode._reset()
	end)
end

helpers.describe("auto-click started while the owner resets", function()
	helpers.it("keeps a run of its own alive without a keep-awake session", function()
		with(function(Mode, ticks, hooks)
			helpers.assert_eq(Mode.start(PLAN, false), true)
			hooks["Auto-click stopped."] = function()
				helpers.assert_eq(Mode.start(PLAN, false), true)
			end
			Mode._reset()
			helpers.assert_eq(#ticks, 2, "the second run is armed")
			ticks[2]()
			helpers.assert_eq(Mode.running(), true)
		end)
	end)
end)
