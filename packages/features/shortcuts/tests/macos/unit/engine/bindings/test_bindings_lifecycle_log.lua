--- tests/unit/shortcuts/engine/bindings/test_bindings_lifecycle_log.lua

--- ==============================================================================
--- MODULE: Shortcut Bindings Lifecycle Log
--- DESCRIPTION:
--- The log is where a user's report shows what the shortcut layer did: each
--- bind, release, start, stop, rebind and preference change leaves its line.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.bindings.bindings_desk")

local WRAP = "wrap_text_if_selected"

--- Runs a scenario over a registry whose every log line is recorded.
--- @param scenario function Receives (bindings, desk, said): said(line) asserts
--- the line was logged since the previous question and forgets the record.
local function recorded(scenario)
	Desk.with_bindings(nil, function(bindings, desk)
		local lines = {}
		local logger = package.loaded["core.logger.engine.logger"]
		for _, level in ipairs({ "debug", "trace", "done", "start", "success" }) do
			logger[level] = function(_, message, ...)
				lines[#lines + 1] = level .. ": " .. string.format(message, ...)
			end
		end
		local function said(...)
			local text = table.concat(lines, "\n")
			for _, line in ipairs({ ... }) do
				helpers.assert_true(("\n" .. text .. "\n"):find("\n" .. line .. "\n", 1, true) ~= nil,
					"missing line '" .. line .. "' in:\n" .. text)
			end
			lines = {}
		end
		scenario(bindings, desk, said)
	end)
end

helpers.describe("bindings log: the layer's lifecycle", function()
	helpers.it("records a start, its hotkey and the reconciling second start", function()
		recorded(function(bindings, _, said)
			bindings.enable(WRAP)
			bindings.start()
			said("start: Starting shortcuts bindings…", "debug: Hotkey '" .. WRAP .. "' bound.",
				"success: Shortcuts bindings started (1 hotkey(s), 0 waiting for a retry).")
			bindings.start()
			said("debug: M.start() already active — ignoring duplicate start (boot reconciliation).")
		end)
	end)

	helpers.it("records a stop, the release and a stop that had nothing to do", function()
		recorded(function(bindings, _, said)
			bindings.enable(WRAP)
			bindings.start()
			bindings.stop()
			said("start: Stopping shortcuts bindings…", "debug: Hotkey '" .. WRAP .. "' unbound.",
				"success: Shortcuts bindings stopped.")
			bindings.stop()
			said("debug: M.stop() called when not started — nothing to do.")
		end)
	end)

	helpers.it("records a rebind, and a rebind with nothing to re-arm", function()
		recorded(function(bindings, _, said)
			bindings.rebind()
			said("debug: M.rebind() called when not started — nothing to re-arm.")
			bindings.start()
			bindings.rebind()
			said("trace: Rebinding shortcuts hotkeys…", "done: Shortcuts hotkeys rebound.")
		end)
	end)
end)

helpers.describe("bindings log: preference changes", function()
	helpers.it("records an enable, its repeat, a disable and its repeat", function()
		recorded(function(bindings, _, said)
			bindings.start()
			bindings.enable(WRAP)
			said("debug: Hotkey '" .. WRAP .. "' enabled.")
			bindings.enable(WRAP)
			said("debug: Hotkey '" .. WRAP .. "' already enabled — skipping.")
			bindings.disable(WRAP)
			said("debug: Hotkey '" .. WRAP .. "' disabled.")
			bindings.disable(WRAP)
			said("debug: Hotkey '" .. WRAP .. "' not active — nothing to disable.")
		end)
	end)

	helpers.it("records an enable taken while the layer is paused", function()
		recorded(function(bindings, _, said)
			bindings.pause()
			bindings.enable(WRAP)
			said("debug: Hotkey '" .. WRAP .. "' enabled while the layer is paused — it binds on resume.")
		end)
	end)

	helpers.it("records the wrap pairs and the ChatGPT URL being replaced", function()
		recorded(function(bindings, _, said)
			bindings.set_wrap_pairs_getter(nil)
			said("debug: wrap_pairs_getter updated.")
			bindings.set_chatgpt_url(nil)
			said("debug: ChatGPT URL updated.")
		end)
	end)
end)
