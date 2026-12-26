--- tests/unit/shortcuts/engine/script_control/test_pause_dependencies.lua

--- ==============================================================================
--- MODULE: Script Control Pause Dependencies
--- DESCRIPTION:
--- A running driver refuses a pause it could not complete or undo: a surface
--- lacking an entry point, or a module that cannot be loaded, leaves it active
--- and is named. Before any start the same gap is skipped with a warning.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

local function module_of(desk, name) return desk.modules[name] end

--- Each case removes entry points; `reason` is what the refusal names.
local GAPS = {
	{ reason = "keymap.pause_processing API unavailable",
		remove = function(desk) desk.keymap.pause_processing = nil end },
	{ reason = "keymap.pause_processing has no inverse rollback",
		remove = function(desk) desk.keymap.resume_processing = "resume" end },
	{ reason = "keymap.reset_predictions API unavailable",
		remove = function(desk) desk.keymap.reset_predictions, desk.keymap.reset_predictions_for_pause = nil, nil end },
	{ reason = "shortcuts.is_bindings_started API unavailable",
		remove = function(desk) desk.shortcuts.is_bindings_started = nil end },
	{ reason = "shortcuts.pause_bindings has no inverse rollback or one-way contract",
		remove = function(desk) desk.shortcuts.resume_bindings = nil end },
	{ reason = "shortcuts.pause_layer_wheel has no inverse rollback or one-way contract",
		remove = function(desk) desk.shortcuts.resume_layer_wheel = nil end },
	{ reason = "gestures.is_enabled API unavailable for disable_all fallback",
		remove = function(desk) desk.gestures.is_enabled, desk.gestures.suspend = nil, nil end },
	{ reason = "gestures.suspend has no inverse rollback or one-way contract",
		remove = function(desk) desk.gestures.resume = nil end },
	{ reason = "api_mlx.pause_warmup has no inverse rollback or one-way contract",
		remove = function(desk) module_of(desk, "ai.engine.api.mlx").resume_warmup = nil end },
	{ reason = "api_mlx.stop_warmup API unavailable",
		remove = function(desk)
			local mlx = module_of(desk, "ai.engine.api.mlx")
			mlx.pause_warmup, mlx.stop_warmup = nil, nil
		end },
	{ reason = "warmup_controller.pause_warmup has no inverse rollback or one-way contract",
		remove = function(desk)
			local warmup = module_of(desk, "ai.engine.local_servers.warmup_controller")
			warmup.resume_warmup, warmup.schedule_warmup_with_retry = nil, nil
		end },
	{ reason = "warmup_controller.stop API unavailable",
		remove = function(desk)
			local warmup = module_of(desk, "ai.engine.local_servers.warmup_controller")
			warmup.pause_warmup, warmup.stop = nil, nil
		end },
	{ reason = "api_ollama.stop_warmup API unavailable",
		remove = function(desk)
			local ollama = module_of(desk, "ai.engine.api.ollama")
			ollama.pause_warmup, ollama.stop_warmup = nil, nil
		end },
	{ reason = "api_remote.stop_warmup API unavailable",
		remove = function(desk)
			local remote = module_of(desk, "ai.engine.api.remote")
			remote.pause_warmup, remote.stop_warmup = nil, nil
		end },
	{ reason = "api_remote.pause_local_discovery has no inverse rollback or one-way contract",
		remove = function(desk) module_of(desk, "ai.engine.api.remote").resume_local_discovery = nil end },
	{ reason = "wpm_menubar.stop API unavailable",
		remove = function(desk) module_of(desk, "metrics.ui.wpm.menubar").stop = nil end },
	{ reason = "wpm_widget.stop has no inverse rollback or one-way contract",
		remove = function(desk)
			local widget = module_of(desk, "metrics.ui.wpm.widget")
			widget.start, widget.resume_after_pause = nil, nil
		end },
	{ reason = "remap_onboarding.stop API unavailable",
		remove = function(desk) module_of(desk, "keyboard.engine.runtime.onboarding").stop = nil end },
	{ reason = "tooltip.hide_forced API unavailable",
		remove = function(desk) module_of(desk, "core.ui.ui.tooltip").hide_forced = nil end },
}

local REQUIRED_MODULES = {
	"ai.engine.api.mlx", "ai.engine.local_servers.warmup_controller", "ai.engine.api.ollama",
	"ai.engine.api.remote", "metrics.ui.wpm.menubar", "metrics.ui.wpm.widget",
	"keyboard.engine.runtime.onboarding", "core.ui.ui.tooltip",
}

local function assert_refused(desk, reason)
	desk.sc.pause_all()
	helpers.assert_eq(desk.sc.is_paused(), false, reason)
	helpers.assert_true(desk.logged("error", "settled state preserved: " .. reason), reason)
	helpers.assert_eq(desk.count("keymap.pause") - desk.count("keymap.resume") <= 0
		or desk.keymap.resume_processing == "resume", true, reason .. ": nothing stays stopped")
end

helpers.describe("script control: a surface without its entry points", function()
	helpers.it("refuses a running driver's pause and names the gap", function()
		for _, gap in ipairs(GAPS) do
			Desk.run(function(desk)
				desk.start(true)
				gap.remove(desk)
				desk.clear()
				assert_refused(desk, gap.reason)
			end)
		end
	end)

	helpers.it("skips and names the gap before any start", function()
		-- Before a start no sibling is wired: only the lazily loaded modules remain.
		for _, gap in ipairs(GAPS) do
			if not gap.reason:match("^keymap") and not gap.reason:match("^shortcuts")
				and not gap.reason:match("^gestures") then
				Desk.run(function(desk)
					gap.remove(desk)
					helpers.assert_eq(desk.sc.pause_all(), true, gap.reason)
					helpers.assert_eq(desk.sc.is_paused(), true, gap.reason)
					helpers.assert_true(desk.logged("warn", "Pre-start pause dependency skipped: " .. gap.reason .. "."),
						gap.reason)
				end)
			end
		end
	end)
end)

helpers.describe("script control: a module that cannot be loaded", function()
	helpers.it("refuses a running driver's pause and names the module", function()
		for _, name in ipairs(REQUIRED_MODULES) do
			Desk.run(function(desk)
				desk.start(true)
				desk.clear()
				assert_refused(desk, "require(" .. name .. ") returned boolean")
			end, function(desk) desk.modules[name] = true end)
			Desk.run(function(desk)
				desk.start(true)
				desk.clear()
				assert_refused(desk, "require(" .. name .. ") raised: ")
			end, function(desk)
				desk.modules[name] = nil
				desk.unloadable = { [name] = function() error("module exploded", 0) end }
			end)
		end
	end)

	helpers.it("pauses without it before any start", function()
		for _, name in ipairs(REQUIRED_MODULES) do
			Desk.run(function(desk)
				helpers.assert_eq(desk.sc.pause_all(), true)
				helpers.assert_eq(desk.sc.is_paused(), true, name)
				helpers.assert_true(desk.logged("warn", "require(" .. name .. ") returned boolean"), name)
			end, function(desk) desk.modules[name] = true end)
		end
	end)
end)
