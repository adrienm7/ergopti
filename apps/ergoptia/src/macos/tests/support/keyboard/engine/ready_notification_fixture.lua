--- tests/support/keyboard/engine/ready_notification_fixture.lua

--- ==============================================================================
--- MODULE: Ready Notification Fixture
--- DESCRIPTION:
--- Loads keyboard/adapters/karabiner/ke_lifecycle.lua over a scripted lease,
--- clock, timer port and boot setting, and keeps every log line, banner and
--- timer handle, so a test can follow one « Karabiner ready » banner.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.TOKEN = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
M.OTHER_TOKEN = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

local LEASE = "keyboard.adapters.karabiner.lease_controller"
local OWNED_MODULES = {
	"core.fs.adapters.storage",
	"core.logger.engine.logger",
	"core.ui.engine.notifications",
	"keyboard.adapters.karabiner.ke_lifecycle",
	"keyboard.adapters.karabiner.ke_paths",
	LEASE,
}

local LOG_VARIANTS = {
	"debug", "trace", "done", "info", "start", "success", "warn", "error", "evidence",
}

--- Builds a logger double that keeps "variant [tag] text" rows.
--- @param lines table Receives the rows.
--- @return table logger
local function recording_logger(lines)
	local logger = helpers.make_logger_stub()
	for _, variant in ipairs(LOG_VARIANTS) do
		logger[variant] = function(tag, message, ...)
			lines[#lines + 1] = string.format("%s [%s] %s", variant, tostring(tag),
				string.format(message, ...))
		end
	end
	return logger
end

--- Builds the timer port. ctx.creation[n] scripts the nth creation: a function
--- answers in its place, "early" fires the callback before the handle is
--- returned. The nth callback stays reachable through ctx.fire(n).
--- @param ctx table Fixture context.
--- @return table timer
local function timer_port(ctx)
	return {
		secondsSinceEpoch = function() return ctx.now end,
		doAfter = function(delay, callback)
			local index = #ctx.callbacks + 1
			ctx.callbacks[index], ctx.delays[index] = callback, delay
			local script = ctx.creation[index]
			if type(script) == "function" then return script() end
			local timer = { stops = 0 }
			function timer:stop()
				self.stops = self.stops + 1
				if self.stop_error then error(self.stop_error, 0) end
			end
			ctx.timers[index] = timer
			if script == "early" then callback() end
			return timer
		end,
	}
end

--- Installs the lease, boot setting, logger and banner doubles.
--- @param ctx table Fixture context.
local function install_ports(ctx)
	package.loaded[LEASE] = {
		status = function() return ctx.phase, { phase = ctx.phase, token = ctx.token } end,
	}
	package.loaded["core.logger.engine.logger"] = recording_logger(ctx.lines)
	package.loaded["core.fs.adapters.storage"] = {
		get = function(key)
			if ctx.storage_error then error(ctx.storage_error, 0) end
			if key == "hs_boot_ready_v1" then return ctx.boot_ready end
			return nil
		end,
	}
	package.loaded["core.ui.engine.notifications"] = {
		notify = function(...)
			if ctx.on_banner then ctx.on_banner() end
			ctx.banners[#ctx.banners + 1] = { ... }
		end,
	}
end

--- Runs a callback over a freshly loaded lifecycle.
--- @param options table paths (ke_paths double), hs (native overrides).
--- @param run function fn(lifecycle, ctx).
function M.with_lifecycle(options, run)
	helpers.with_stub_scope(OWNED_MODULES, function()
		local ctx = {
			phase = "active", token = M.TOKEN, boot_ready = true, now = 100,
			creation = {}, callbacks = {}, delays = {}, timers = {}, banners = {}, lines = {},
		}
		--- Fires the nth callback the timer port received.
		function ctx.fire(index) ctx.callbacks[index]() end
		install_ports(ctx)
		if options.paths then package.loaded["keyboard.adapters.karabiner.ke_paths"] = options.paths end
		local overrides = { timer = timer_port(ctx) }
		for name, value in pairs(options.hs or {}) do overrides[name] = value end
		local lifecycle = helpers.load_with_stubs("keyboard.adapters.karabiner.ke_lifecycle", overrides)
		-- Loading the module also loads the timing registry, which logs.
		for index = #ctx.lines, 1, -1 do ctx.lines[index] = nil end
		run(lifecycle, ctx)
	end)
end

--- Lists the log lines of one variant.
--- @param ctx table Fixture context.
--- @param variant string Logger variant.
--- @return table texts
function M.logged(ctx, variant)
	local texts = {}
	local prefix = variant .. " [karabiner] "
	for _, line in ipairs(ctx.lines) do
		if line:sub(1, #prefix) == prefix then texts[#texts + 1] = line:sub(#prefix + 1) end
	end
	return texts
end

--- Checks that one variant logged exactly one line, holding both facts.
--- @param ctx table Fixture context.
--- @param variant string Logger variant.
--- @param opening string Exact start of the line.
--- @param fact string|nil Text the line also holds.
function M.assert_single(ctx, variant, opening, fact)
	local texts = M.logged(ctx, variant)
	helpers.assert_eq(#texts, 1, table.concat(texts, "\n"))
	helpers.assert_eq(texts[1]:sub(1, #opening), opening)
	if fact then helpers.assert_contains(texts[1], fact) end
end

--- Sends one banner at ctx.now through timer 1, then asks for another later:
--- its delay timer is timer 2.
--- @param lifecycle table Module under test.
--- @param ctx table Fixture context.
--- @param elapsed number Seconds between the banner and the second request.
function M.send_then_request(lifecycle, ctx, elapsed)
	lifecycle.notify_ready()
	ctx.fire(1)
	helpers.assert_eq(#ctx.banners, 1)
	ctx.now = ctx.now + elapsed
	lifecycle.notify_ready()
end

return M
