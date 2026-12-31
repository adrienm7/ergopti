--- tests/unit/shortcuts/engine/script_control/test_pause_operations.lua

--- ==============================================================================
--- MODULE: Script Control Pause Operations
--- DESCRIPTION:
--- A pause stops every running surface once, in a fixed order, and a resume
--- restores exactly those. A surface that refuses is named in the log, and
--- everything already stopped is restored before the failure is reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

local PAUSE_ORDER = {
	"keymap.pause", "shortcuts.pause_bindings", "shortcuts.pause_wheel", "gestures.suspend",
	"mlx.pause", "warmup.pause", "ollama.pause", "remote.pause", "discovery.pause",
	"menubar.stop", "widget.stop", "onboarding.stop", "keymap.reset_for_pause",
	"capsword.end", "keystats.close", "tooltip.hide",
}
local RESUME_ORDER = {
	"keymap.resume", "shortcuts.resume_bindings", "shortcuts.resume_wheel", "gestures.resume",
	"mlx.resume", "warmup.resume", "ollama.resume", "remote.resume", "discovery.resume",
	"menubar.resume", "widget.resume", "keystats.resync",
}

-- Operation name -> the name the failure log gives it.
local PAUSE_LABELS = {
	["keymap.pause"] = "keymap.pause_processing",
	["shortcuts.pause_bindings"] = "shortcuts.pause_bindings",
	["shortcuts.pause_wheel"] = "shortcuts.pause_layer_wheel",
	["gestures.suspend"] = "gestures.suspend",
	["mlx.pause"] = "api_mlx.pause_warmup",
	["warmup.pause"] = "warmup_controller.pause_warmup",
	["ollama.pause"] = "api_ollama.pause_warmup",
	["remote.pause"] = "api_remote.pause_warmup",
	["discovery.pause"] = "api_remote.pause_local_discovery",
	["menubar.stop"] = "wpm_menubar.stop",
	["widget.stop"] = "wpm_widget.stop",
	["onboarding.stop"] = "remap_onboarding.stop",
	["keymap.reset_for_pause"] = "keymap.reset_predictions",
	["capsword.end"] = "watchers.end_capsword_for_pause",
	["keystats.close"] = "keystats.close_app_interval_for_pause",
	["tooltip.hide"] = "tooltip.hide_forced",
}
local RESUME_LABELS = {
	["keymap.resume"] = "keymap.resume_processing",
	["shortcuts.resume_bindings"] = "shortcuts.resume_bindings",
	["shortcuts.resume_wheel"] = "shortcuts.resume_layer_wheel",
	["gestures.resume"] = "gestures.resume",
	["mlx.resume"] = "api_mlx.resume_warmup",
	["warmup.resume"] = "warmup_controller.resume_warmup",
	["ollama.resume"] = "api_ollama.resume_warmup",
	["remote.resume"] = "api_remote.resume_warmup",
	["discovery.resume"] = "api_remote.resume_local_discovery",
	["menubar.resume"] = "wpm_menubar.resume_after_pause",
	["widget.resume"] = "wpm_widget.resume_after_pause",
}

local function assert_calls(desk, expected, message)
	helpers.assert_eq(table.concat(desk.calls, " "), table.concat(expected, " "), message)
end

--- A started module without a remapper: a request commits at once.
local function started(scenario, prepare)
	Desk.run(function(desk)
		desk.start(true)
		desk.clear()
		scenario(desk)
	end, prepare)
end

helpers.describe("script control: what a pause stops and a resume restores", function()
	helpers.it("stops every surface once in order and restores the reversible ones", function()
		started(function(desk)
			helpers.assert_eq(desk.sc.pause_all(), true)
			assert_calls(desk, PAUSE_ORDER, "every running surface stops once")
			helpers.assert_eq(desk.args["shortcuts.pause_bindings"][1],
				require("settings._generated.keys").LEAF.SCRIPT_CONTROL, "the claim names script control")
			desk.clear()
			helpers.assert_eq(desk.sc.resume_all(), true)
			assert_calls(desk, RESUME_ORDER, "only what was reversibly stopped is restored")
			helpers.assert_eq(desk.args["shortcuts.resume_bindings"][1],
				require("settings._generated.keys").LEAF.SCRIPT_CONTROL)
			helpers.assert_eq(desk.sc.is_paused(), false)
		end)
	end)

	helpers.it("names the refusing surface and restores what was already stopped", function()
		for index, failed in ipairs(PAUSE_ORDER) do
			started(function(desk)
				desk.fail[failed] = "false"
				desk.sc.pause_all()
				helpers.assert_eq(desk.sc.is_paused(), false, failed)
				helpers.assert_true(desk.logged("error", PAUSE_LABELS[failed] .. " returned false: " .. failed .. " refused"),
					failed .. " must be named with its detail")
				helpers.assert_eq(desk.shown(), "script_control.pause_failed/error")
				helpers.assert_nil(desk.fence, "a refused pause reopens synthetic input")
				for later = index + 1, #PAUSE_ORDER do
					helpers.assert_eq(desk.count(PAUSE_ORDER[later]), 0, failed .. " must stop the sequence")
				end
			end)
		end
	end)

	helpers.it("treats a silent or raising surface as a refusal", function()
		for _, mode in ipairs({ "nil", "throw" }) do
			started(function(desk)
				desk.fail["gestures.suspend"] = mode
				desk.sc.pause_all()
				helpers.assert_eq(desk.sc.is_paused(), false)
				helpers.assert_true(desk.logged("error", mode == "nil" and "gestures.suspend returned nil"
					or "gestures.suspend raised: gestures.suspend exploded"))
				helpers.assert_eq(desk.count("keymap.resume"), 1)
			end)
		end
	end)

	helpers.it("names the refusing restoration and stops again what it had restored", function()
		for failed, label in pairs(RESUME_LABELS) do
			started(function(desk)
				helpers.assert_eq(desk.sc.pause_all(), true)
				desk.clear()
				desk.fail[failed] = "false"
				helpers.assert_eq(desk.sc.resume_all(), false, failed)
				helpers.assert_eq(desk.sc.is_paused(), true)
				helpers.assert_true(desk.logged("error", label .. " returned false"), failed .. " must be named")
				helpers.assert_eq(desk.count("keymap.pause"), 1, failed .. ": the first restoration is undone")
			end)
		end
	end)
end)

helpers.describe("script control: rollbacks that refuse", function()
	helpers.it("reports every inverse that refuses while rolling a pause back", function()
		started(function(desk)
			desk.fail["gestures.suspend"] = "false"
			desk.fail["shortcuts.resume_bindings"] = "false"
			desk.fail["keymap.resume"] = "false"
			desk.sc.pause_all()
			helpers.assert_true(desk.logged("error", "Pause rollback failed: shortcuts.pause_bindings rollback returned false"))
			helpers.assert_true(desk.logged("error", "Pause rollback failed: keymap.pause_processing rollback returned false"))
			helpers.assert_true(desk.logged("error", "gestures.suspend refused; rollback failures: shortcuts.pause_bindings rollback"))
			helpers.assert_true(desk.logged("error", "shortcuts.resume_bindings refused; keymap.pause_processing rollback"))
		end)
	end)

	helpers.it("reports every re-pause that refuses while rolling a resume back", function()
		started(function(desk)
			desk.sc.pause_all()
			desk.fail["gestures.resume"] = "false"
			desk.fail["keymap.pause"] = "false"
			desk.sc.resume_all()
			helpers.assert_true(desk.logged("error", "Resume rollback failed: keymap.resume_processing rollback returned false"))
			helpers.assert_true(desk.logged("error", "gestures.resume refused; rollback failures: keymap.resume_processing"))
		end)
	end)

	helpers.it("keeps the inverses a refused rollback still owes until a later pause settles them", function()
		started(function(desk)
			desk.fail["gestures.suspend"] = "false"
			desk.fail["shortcuts.resume_bindings"] = "false"
			desk.fail["keymap.resume"] = "false"
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), true, "debt keeps the boundary open")
			desk.fail = {}
			-- Both surfaces now read as inactive: only the retained debt can name them.
			desk.state["shortcuts.is_bindings_started"] = false
			desk.clear()
			helpers.assert_eq(desk.sc.pause_all(), true)
			helpers.assert_eq(desk.count("shortcuts.pause_bindings"), 1, "a retained owner is paused once")
			helpers.assert_eq(desk.count("keymap.pause"), 1)
			desk.clear()
			helpers.assert_eq(desk.sc.resume_all(), true)
			helpers.assert_eq(desk.count("shortcuts.resume_bindings"), 1, "the owed inverse is replayed")
			helpers.assert_eq(desk.count("shortcuts.resume_after_pause"), 0)
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
		end)
	end)
end)

helpers.describe("script control: the debt a rollback leaves", function()
	helpers.it("keeps the debt of an owner a retried pause never reached", function()
		started(function(desk)
			desk.fail["gestures.suspend"] = "false"
			desk.fail["shortcuts.resume_bindings"] = "false"
			desk.sc.pause_all()
			desk.state["shortcuts.is_bindings_started"] = false
			desk.fail = { ["keymap.pause"] = "false" }
			desk.sc.pause_all()
			desk.fail = {}
			desk.clear()
			helpers.assert_eq(desk.sc.pause_all(), true)
			desk.clear()
			desk.sc.resume_all()
			helpers.assert_eq(desk.count("shortcuts.resume_bindings"), 1, "the untouched debt survived")
		end)
	end)

	helpers.it("drops a debt the retried rollback settles", function()
		started(function(desk)
			desk.fail["gestures.suspend"] = "false"
			desk.fail["shortcuts.resume_bindings"] = "false"
			desk.sc.pause_all()
			desk.fail = { ["gestures.suspend"] = "false" }
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
		end)
	end)

	helpers.it("replays a debt once even when the surface it came from is gone", function()
		started(function(desk)
			desk.fail["gestures.suspend"] = "false"
			desk.fail["shortcuts.resume_wheel"] = "false"
			desk.sc.pause_all()
			desk.fail = {}
			desk.shortcuts.pause_layer_wheel = nil
			desk.clear()
			helpers.assert_eq(desk.sc.pause_all(), true)
			helpers.assert_eq(desk.count("shortcuts.pause_wheel"), 1, "the owed owner is still stopped")
			desk.clear()
			desk.sc.resume_all()
			helpers.assert_eq(desk.count("shortcuts.resume_wheel"), 1)
		end)
	end)
end)

helpers.describe("script control: the surfaces a pause chooses", function()
	helpers.it("uses the older entry points of a surface without the pause-specific ones", function()
		started(function(desk)
			desk.modules["ai.engine.api.mlx"].pause_warmup = nil
			desk.modules["ai.engine.local_servers.warmup_controller"].pause_warmup = nil
			desk.modules["ai.engine.local_servers.warmup_controller"].resume_warmup = nil
			desk.modules["ai.engine.api.ollama"].pause_warmup = nil
			desk.modules["ai.engine.api.remote"].pause_warmup = nil
			desk.modules["ai.engine.api.remote"].pause_local_discovery = nil
			desk.modules["metrics.ui.wpm.menubar"].resume_after_pause = nil
			desk.keymap.reset_predictions_for_pause = nil
			helpers.assert_eq(desk.sc.pause_all(), true)
			for _, name in ipairs({ "mlx.stop", "warmup.stop", "ollama.stop", "remote.stop", "keymap.reset" }) do
				helpers.assert_eq(desk.count(name), 1, name)
			end
			helpers.assert_eq(desk.count("discovery.pause"), 0)
			desk.clear()
			helpers.assert_eq(desk.sc.resume_all(), true)
			helpers.assert_eq(desk.count("mlx.resume"), 1)
			helpers.assert_eq(desk.count("warmup.schedule"), 1)
			helpers.assert_eq(desk.args["warmup.schedule"][1], "script pause rollback")
			helpers.assert_eq(desk.count("menubar.start"), 1, "start restores a meter without its own inverse")
			helpers.assert_eq(desk.count("ollama.resume") + desk.count("remote.resume"), 0,
				"a legacy stop has no restart")
		end)
	end)

	helpers.it("labels the older entry points too", function()
		for operation_name, label in pairs({
			["mlx.stop"] = "api_mlx.stop_warmup", ["warmup.stop"] = "warmup_controller.stop",
			["ollama.stop"] = "api_ollama.stop_warmup", ["remote.stop"] = "api_remote.stop_warmup",
		}) do
			started(function(desk)
				for _, name in ipairs({ "ai.engine.api.mlx", "ai.engine.local_servers.warmup_controller",
					"ai.engine.api.ollama", "ai.engine.api.remote" }) do
					desk.modules[name].pause_warmup = nil
				end
				desk.fail[operation_name] = "false"
				desk.sc.pause_all()
				helpers.assert_true(desk.logged("error", label .. " returned false"), label)
			end)
		end
	end)

	helpers.it("leaves a meter that was not running stopped", function()
		started(function(desk)
			desk.state["wpm_menubar.is_running"] = false
			desk.sc.pause_all()
			desk.sc.resume_all()
			helpers.assert_eq(desk.count("menubar.stop") + desk.count("menubar.resume"), 0)
			helpers.assert_eq(desk.count("widget.resume"), 1)
		end)
	end)
end)

helpers.describe("script control: gestures and shortcut layers", function()
	helpers.it("disables then enables gestures that cannot be suspended, only if they were on", function()
		for _, enabled in ipairs({ true, false }) do
			started(function(desk)
				desk.gestures.suspend = nil
				desk.state["gestures.is_enabled"] = enabled
				helpers.assert_eq(desk.sc.pause_all(), true)
				desk.sc.resume_all()
				helpers.assert_eq(desk.count("gestures.disable_all"), enabled and 1 or 0)
				helpers.assert_eq(desk.count("gestures.enable_all"), enabled and 1 or 0)
			end)
		end
		started(function(desk)
			desk.gestures.suspend = nil
			desk.fail["gestures.disable_all"] = "false"
			desk.sc.pause_all()
			helpers.assert_true(desk.logged("error", "gestures.disable_all returned false"))
		end)
		started(function(desk)
			desk.gestures.suspend = nil
			desk.sc.pause_all()
			desk.fail["gestures.enable_all"] = "false"
			desk.sc.resume_all()
			helpers.assert_true(desk.logged("error", "gestures.enable_all returned false"))
		end)
	end)

	helpers.it("claims a shortcut layer that was off so a later switch stays fenced", function()
		started(function(desk)
			desk.state["shortcuts.is_bindings_started"] = false
			desk.sc.pause_all()
			helpers.assert_eq(desk.count("shortcuts.pause_bindings"), 1)
			desk.sc.resume_all()
			helpers.assert_eq(desk.count("shortcuts.resume_after_pause"), 1)
			helpers.assert_eq(desk.count("shortcuts.resume_bindings") + desk.count("shortcuts.release_claim"), 0)
		end)
		started(function(desk)
			desk.state["shortcuts.is_bindings_started"] = false
			desk.sc.pause_all()
			desk.fail["shortcuts.resume_after_pause"] = "false"
			desk.sc.resume_all()
			helpers.assert_true(desk.logged("error", "shortcuts.resume_bindings_after_pause returned false"))
		end)
		started(function(desk)
			desk.state["shortcuts.is_bindings_started"] = false
			desk.shortcuts.resume_bindings_after_pause = nil
			desk.sc.pause_all()
			desk.fail["shortcuts.release_claim"] = "false"
			desk.sc.resume_all()
			helpers.assert_eq(desk.args["shortcuts.release_claim"][1],
				require("settings._generated.keys").LEAF.SCRIPT_CONTROL)
			helpers.assert_true(desk.logged("error", "shortcuts.release_bindings_pause_claim returned false"))
		end)
	end)
end)

helpers.describe("script control: a shortcut layer without a pause claim", function()
	helpers.it("stops and restarts a shortcut layer that has no pause claim", function()
		started(function(desk)
			desk.shortcuts.pause_bindings = nil
			helpers.assert_eq(desk.sc.pause_all(), true)
			desk.sc.resume_all()
			helpers.assert_eq(desk.count("shortcuts.stop"), 1)
			helpers.assert_eq(desk.count("shortcuts.start"), 1)
		end)
		started(function(desk)
			desk.shortcuts.pause_bindings = nil
			desk.fail["shortcuts.stop"] = "false"
			desk.sc.pause_all()
			helpers.assert_true(desk.logged("error", "shortcuts.stop returned false"))
		end)
		started(function(desk)
			desk.shortcuts.pause_bindings = nil
			desk.sc.pause_all()
			desk.fail["shortcuts.start"] = "false"
			desk.sc.resume_all()
			helpers.assert_true(desk.logged("error", "shortcuts.start returned false"))
		end)
		started(function(desk)
			desk.shortcuts.pause_bindings = nil
			desk.state["shortcuts.is_bindings_started"] = false
			desk.sc.pause_all()
			helpers.assert_eq(desk.count("shortcuts.stop"), 0, "a layer that is off stays untouched")
		end)
	end)
end)

helpers.describe("script control: debts and unreadable states", function()
	helpers.it("settles the native debt of an off layer without restarting it", function()
		for _, without_claim in ipairs({ false, true }) do
			started(function(desk)
				desk.state["shortcuts.is_bindings_started"] = false
				desk.state["shortcuts.has_bindings_pause_debt"] = true
				if without_claim then desk.shortcuts.pause_bindings = nil end
				helpers.assert_eq(desk.sc.pause_all(), true)
				helpers.assert_eq(desk.count(without_claim and "shortcuts.stop" or "shortcuts.pause_bindings"), 1)
			end)
		end
		started(function(desk)
			desk.state["shortcuts.is_bindings_started"] = false
			desk.state["shortcuts.has_bindings_pause_debt"] = true
			desk.shortcuts.pause_bindings = nil
			desk.fail["shortcuts.stop"] = "false"
			desk.sc.pause_all()
			helpers.assert_true(desk.logged("error", "shortcuts.cleanup_bindings_debt returned false"))
			helpers.assert_eq(desk.count("shortcuts.start"), 0)
		end)
	end)

	helpers.it("refuses a pause whose state cannot be read", function()
		for _, name in ipairs({ "shortcuts.is_bindings_started", "shortcuts.has_bindings_pause_debt",
			"gestures.is_enabled", "wpm_menubar.is_running" }) do
			for _, mode in ipairs({ "throw", "nil" }) do
				started(function(desk)
					desk.fail[name] = mode
					desk.sc.pause_all()
					helpers.assert_eq(desk.sc.is_paused(), false, name)
					helpers.assert_true(desk.logged("error",
						name .. (mode == "throw" and " raised: " or " returned non-boolean: nil")), name)
					helpers.assert_eq(desk.count("keymap.pause"), 0, "nothing stops before every state is read")
				end)
			end
		end
	end)
end)
