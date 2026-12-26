--- tests/unit/onboarding/privacy_settings/test_privacy_settings_drag_panel_reset_reentry_mutation.lua

--- ==============================================================================
--- MODULE: Privacy Settings Drag Panel, Reset During A Launch
--- DESCRIPTION:
--- A new request from the user can reset the panel while a launch is still
--- resolving its launcher. Hiding the icon that launch then starts is still a
--- requested end, never one more early exit of the retired launch bounds.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")

local APP = "/Applications/A.app"
local MODULES = { "core.logger.engine.logger", "onboarding.adapters.privacy_settings_drag_panel",
	"core.process.adapters.shell_runner", "keyboard.adapters.karabiner.lease_helper",
	"core.events.timer_scheduler", "core.timing.engine.timings", "updater.engine.release_installer" }

helpers.describe("drag panel reset during a launch", function()
	helpers.it("counts no early exit for the icon hidden after the reset", function()
		helpers.with_fresh_modules(MODULES, function()
			local logger, lines = Log.new()
			package.loaded["core.logger.engine.logger"] = logger
			local now_ms, done, during_resolve = 5000, {}, nil
			-- Two early exits are allowed, so one counted by mistake trips the bounds.
			package.loaded["core.timing.engine.timings"] = {
				count = function() return 2 end,
				ms = function(_, key)
					return key == "permissions_assistant_drag_stable_ms" and 1000 or 100
				end,
			}
			package.loaded["core.events.timer_scheduler"] = { now_ns = function() return now_ms * 1000000 end }
			package.loaded["keyboard.adapters.karabiner.lease_helper"] = { resolve = function()
				if during_resolve then
					local hook = during_resolve
					during_resolve = nil
					hook()
				end
				return "/L", nil, {}
			end }
			package.loaded["updater.engine.release_installer"] = { launcher_pid = function() return nil end }
			package.loaded["core.process.adapters.shell_runner"] = { spawn = function(_, _, on_done)
				done[#done + 1] = on_done
				return {
					start = function() return true end,
					terminate = function() return true end,
					set_input = function() return true end,
				}
			end }
			local Panel = require("onboarding.adapters.privacy_settings_drag_panel")

			helpers.assert_eq(Panel.show(APP, 1, 2), true)
			done[1](1, "", "no window")
			now_ms = now_ms + 100
			during_resolve = Panel.reset
			helpers.assert_eq(Panel.show(APP, 1, 2), true)
			Panel.reset()
			done[2](15, "", "")

			helpers.assert_eq(Log.level(lines, "error"), {
				"error|onboarding.adapters.privacy_settings_drag_panel|The drag icon of " .. APP
					.. " exited by itself with 1: no window.",
			})
		end)
	end)
end)
