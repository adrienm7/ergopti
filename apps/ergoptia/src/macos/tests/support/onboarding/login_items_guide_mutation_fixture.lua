--- tests/support/onboarding/login_items_guide_mutation_fixture.lua

--- ==============================================================================
--- MODULE: Login Items Guide Fixture
--- DESCRIPTION:
--- Shared ports and helpers of the login items guide behaviour tests.
--- ==============================================================================

local helpers = require("tests.helpers")


local NAME = "onboarding.ui.permission_dialog.login_items_guide"
local TAG = "login_items_guide"

local FAKED = { NAME, "core.logger.engine.logger", "core.i18n.engine.i18n", "core.ui.engine.notifications",
	"onboarding.ui.permission_dialog", "core.events.timer_scheduler" }

local function with_guide(scenario)
	helpers.with_fresh_modules(FAKED, function()
		local ctx = { log = {}, timers = {}, now = 100.25, state = "requires_approval", tap_holds = true,
			openers = {} }
		local function push(line) ctx.log[#ctx.log + 1] = line end
		ctx.push = push
		ctx.lines_of = function(wanted)
			local out = {}
			for _, line in ipairs(ctx.log) do
				if line == wanted then out[#out + 1] = line end
			end
			return out
		end
		local logger = {}
		for _, name in ipairs({ "debug", "info", "start", "success", "warn", "error" }) do
			logger[name] = function(tag, message, ...)
				helpers.assert_eq(tag, TAG)
				push(name .. " " .. string.format(message, ...))
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "<" .. key .. ">" end }
		package.loaded["core.ui.engine.notifications"] = { notify = function(text, body, kind)
			helpers.assert_eq(body, nil)
			push("notify " .. text .. " " .. kind)
			if ctx.notify then return ctx.notify() end
			return true
		end }
		local dialog = {}
		function dialog.is_open(kind)
			if ctx.accessibility == true then return kind == "accessibility_copies" end
			return kind == ctx.accessibility
		end
		function dialog.show(spec)
			push("show " .. spec.kind)
			ctx.spec = spec
			if ctx.show then return ctx.show(spec) end
			return true
		end
		function dialog.close(kind)
			push("close " .. kind)
			if ctx.close then return ctx.close(kind) end
			return true
		end
		package.loaded["onboarding.ui.permission_dialog"] = dialog
		local scheduler = {}
		function scheduler.awake_time() return ctx.now end
		function scheduler.every(seconds, callback)
			local timer = { seconds = seconds, fire = callback }
			ctx.timers[#ctx.timers + 1] = timer
			if ctx.refuse_timer ~= nil then return timer, ctx.refuse_timer end
			return timer, true
		end
		function scheduler.cancel(timer)
			push("cancel")
			helpers.assert_true(rawequal(timer, ctx.timers[#ctx.timers]))
			if ctx.cancel ~= nil then return ctx.cancel end
			return true
		end
		function scheduler.onSettled(timer, callback)
			push("onSettled")
			helpers.assert_true(rawequal(timer, ctx.timers[#ctx.timers]))
			ctx.settle = callback
		end
		package.loaded["core.events.timer_scheduler"] = scheduler
		ctx.remap = {
			guardian_state = function()
				if type(ctx.state) == "function" then return ctx.state() end
				return ctx.state
			end,
			get_tap_holds_enabled = function()
				if type(ctx.tap_holds) == "function" then return ctx.tap_holds() end
				return ctx.tap_holds
			end,
			open_login_items = function(on_done)
				ctx.openers[#ctx.openers + 1] = on_done
				if ctx.accept ~= nil then return ctx.accept end
				return true
			end,
		}
		scenario(require(NAME), ctx)
	end)
end

local function drain(ctx)
	local log = ctx.log
	ctx.log = {}
	return log
end

local function tick(ctx, seconds)
	ctx.now = ctx.now + (seconds or 1)
	ctx.timers[#ctx.timers].fire()
end

local START = "start Waiting for the remap guardian's Login Items approval (%s, up to 600 s)…"

local function started(guide, ctx)
	helpers.assert_eq(guide.reopen(ctx.remap), true)
	drain(ctx)
end

local WARNED = "warn Login Items settings did not open from the steps: refused."

local NOTICE = "notify <karabiner.guardian_settings_open_failed> error"

local QUEUED = "info The Accessibility steps are open; the Login Items steps follow once they close."

local REFUSED = "warn The Login Items steps did not close; their original poll retains the retry."

local M = {}

M.with_guide = with_guide
M.drain = drain
M.tick = tick
M.START = START
M.started = started
M.WARNED = WARNED
M.NOTICE = NOTICE
M.QUEUED = QUEUED
M.REFUSED = REFUSED

return M
