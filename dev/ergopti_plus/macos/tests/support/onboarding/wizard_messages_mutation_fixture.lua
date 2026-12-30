--- tests/support/onboarding/wizard_messages_mutation_fixture.lua

--- ==============================================================================
--- MODULE: Onboarding Wizard Messages Fixture
--- DESCRIPTION:
--- Shared ports and helpers of the onboarding wizard messages behaviour tests.
--- ==============================================================================

local helpers = require("tests.helpers")

local Fixture = require("tests.support.onboarding.wizard_mutation_fixture")
local Json = require("core.text.engine.json")

local with_wizard = Fixture.with_wizard
local CONFIG, TAP_HOLD = Fixture.CONFIG, Fixture.TAP_HOLD
local CHOSEN = "/chosen/hammerspoon/config.toml"
local VALUES = { ["a.path"] = 1, ["tap.path"] = 2 }

local function scripts(ctx) return ctx.view.scripts end
local function last_script(ctx) return ctx.view.scripts[#ctx.view.scripts] end

--- Opens the wizard and runs the first delivery.
local function ready(ctx)
	ctx.open()
	ctx.post({ action = "ready" })
	ctx.run_deferred("onboarding.ready")
end

--- Whether reopening the wizard schedules the first delivery again.
local function retries(wizard, ctx)
	local before = #ctx.deferred
	wizard.run(CONFIG)
	return #ctx.deferred > before and ctx.deferred[#ctx.deferred].label or false
end

local function opened_log(action) return "debug usercontent message: action='" .. action .. "'." end

local function preview(ctx) ctx.post({ action = "previewLocale", locale = "fr" }) end

--- The prompt of the folder picker, in the wizard's language.
local function prompt(ctx)
	ctx.drain()
	ctx.post({ action = "pickConfigDir" })
	return ctx.lines("pick [")[1]
end

local KEY = "dialog.config_folder.select_title"

--- Each stage at which the captured authority can be lost.
local stages = {
	["the read"] = function(ctx, lose) ctx.read_with_status = function() lose(); return "text", "ok" end end,
	["a read that raises"] = function(ctx, lose)
		ctx.read_with_status = function() lose(); error("x") end
	end,
	["a read report"] = function(ctx, lose)
		ctx.read_with_status = function(_, report) lose(); report("open"); return nil, "failed" end
	end,
	["an absent file's remap report"] = function(ctx, lose)
		ctx.read_with_status = function() return nil, "absent" end
		ctx.report = function() lose(); return { keys = {} } end
	end,
	["the decoding"] = function(ctx, lose) ctx.decode = function() lose(); return 4 end end,
	["the projection"] = function(ctx, lose) ctx.project = function() lose(); error("x") end end,
}

local function load_config(ctx, folder, request)
	return ctx.post({ action = "loadExistingConfig", config_dir = folder, request = request or 3 })
end

local function with_config(scenario)
	with_wizard(function(wizard, ctx)
		ctx.files[CHOSEN], ctx.files[CONFIG] = "chosen", "captured"
		ctx.decoded.chosen, ctx.decoded.captured = { from = "chosen" }, { from = "captured" }
		ctx.project = function(decoded) return { ["from"] = decoded.from } end
		ctx.open()
		scenario(wizard, ctx)
	end)
end

local function failure(label)
	return "error Onboarding existing configuration import failed (" .. label
		.. "; content withheld; repeats suppressed)."
end

local ABSENT = "debug Onboarding existing configuration absent; neutral values shown (repeats suppressed)."

local M = {}

M.Json = Json
M.with_wizard = with_wizard
M.CONFIG = CONFIG
M.TAP_HOLD = TAP_HOLD
M.CHOSEN = CHOSEN
M.VALUES = VALUES
M.scripts = scripts
M.last_script = last_script
M.ready = ready
M.retries = retries
M.opened_log = opened_log
M.preview = preview
M.prompt = prompt
M.KEY = KEY
M.stages = stages
M.load_config = load_config
M.with_config = with_config
M.failure = failure
M.ABSENT = ABSENT

return M
