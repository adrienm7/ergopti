--- tests/support/onboarding/wizard_commit_mutation_fixture.lua

--- ==============================================================================
--- MODULE: Onboarding Wizard Finish Fixture
--- DESCRIPTION:
--- Shared ports and helpers of the onboarding wizard finish behaviour tests.
--- ==============================================================================

local helpers = require("tests.helpers")

local Fixture = require("tests.support.onboarding.wizard_mutation_fixture")

local with_wizard = Fixture.with_wizard
local CONFIG, TAP_HOLD = Fixture.CONFIG, Fixture.TAP_HOLD
local NEW_CONFIG = "/new/hammerspoon/config.toml"
local ELSEWHERE = "/elsewhere/hammerspoon/config.toml"

local START = "start Committing the onboarding answers…"
local ACTION = "debug usercontent message: action='finish'."

--- Sends Finish with French answers in the current folder, overridden by fields.
local function finish(ctx, fields)
	local answers = { locale = "fr", config_dir = "", operations = { "op" }, import = false }
	for key, value in pairs(fields or {}) do
		if value == "nil" then answers[key] = nil else answers[key] = value end
	end
	ctx.post({ action = "finish", answers = answers })
	return answers
end

local function alert(locale, title, body_locale, body)
	return "alert " .. locale .. ":" .. title .. " | " .. body_locale .. ":" .. body .. " | " .. locale
		.. ":onboarding.btn.ok"
end

--- Whether the retained window is bound to this configuration path.
local function bound_to(wizard, path) return wizard.run(path) end

--- Makes the next close keep the window, so the bound path stays observable.
local function retain_window(ctx) ctx.on_delete = function() error("kept", 0) end end

local function opened(scenario)
	with_wizard(function(wizard, ctx)
		ctx.open()
		scenario(wizard, ctx)
	end)
end

local function has(ctx, line)
	for _, entry in ipairs(ctx.log) do
		if entry == line then return true end
	end
	return false
end

local INVALID = alert("en", "onboarding.error.title", "en", "onboarding.error.invalid_answers")

local PENDING = alert("fr", "onboarding.error.title", "fr", "onboarding.error.reload_pending")

local function reload(ctx)
	finish(ctx)
	ctx.drain()
	ctx.run_deferred("onboarding.reload")
end

local TIMEOUT = "onboarding.tap_holds_import_timeout"
local DONE = "notify fr:onboarding.done.title | fr:onboarding.done.body"

local function with_keys(setup, fields)
	return function(scenario)
		opened(function(wizard, ctx)
			ctx.tap_hold_keys = { "caps", "tab" }
			if setup then setup(ctx) end
			finish(ctx, fields)
			scenario(ctx, wizard)
		end)
	end
end

local function notice(key) return alert("fr", "onboarding.error.title", "fr", key) end

local M = {}

M.CONFIG = CONFIG
M.TAP_HOLD = TAP_HOLD
M.NEW_CONFIG = NEW_CONFIG
M.ELSEWHERE = ELSEWHERE
M.START = START
M.ACTION = ACTION
M.finish = finish
M.alert = alert
M.bound_to = bound_to
M.retain_window = retain_window
M.opened = opened
M.has = has
M.INVALID = INVALID
M.PENDING = PENDING
M.reload = reload
M.TIMEOUT = TIMEOUT
M.DONE = DONE
M.with_keys = with_keys
M.notice = notice

return M
