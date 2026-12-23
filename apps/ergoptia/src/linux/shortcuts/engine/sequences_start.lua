--- shortcuts/engine/sequences_start.lua

--- ==============================================================================
--- MODULE: Shortcut Sequences Start (Linux)
--- DESCRIPTION:
--- Gives the double-tap and chord-sequence shortcuts (ADR 013) the daemon's
--- ports. They run under the same gates as the keyboard slots.
---
--- FEATURES & RATIONALE:
--- 1. A configuration that cannot be read is logged and leaves them unbound: the
---    keyboard slots and typing go on.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")

local LOG = "shortcut_sequences"

--- Starts the sequences over the daemon's ports.
--- @param daemon table { defer, gestures = the action executor or nil, app =
---   function() -> the application in front, dry_run, and what each step asks:
---   paused(), blocks_text() (a protected field or a capture), enabled() (the
---   Shortcuts master) }.
function M.start(daemon)
	local gestures = daemon.gestures
	local started, refusal = pcall(require("shortcuts.engine.sequences").start, {
		defer = function(fn, delay_ms) return daemon.defer(fn, delay_ms) end,
		execute = function(action, binding)
			if gestures and type(gestures.execute_action) == "function" then
				return gestures.execute_action(action, binding)
			end
			Logger.error(LOG, "No action executor: the sequence bound to %s cannot run.", tostring(action))
		end,
		press = function(combo) return (require("gestures.engine.combo_emitter").press(combo)) end,
		notify = function(message, notice) return require("platform.system.notifier").send(message, notice) end,
		app = daemon.app,
		enabled = daemon.enabled,
		active = function()
			return not daemon.dry_run and not daemon.paused() and daemon.enabled() and daemon.blocks_text() ~= true
		end,
		action_label = function(action)
			return gestures and type(gestures.get_action_label) == "function" and gestures.get_action_label(action) or action
		end,
	})
	if not started then Logger.error(LOG, "Shortcut sequences not started: %s", tostring(refusal)) end
end

return M
