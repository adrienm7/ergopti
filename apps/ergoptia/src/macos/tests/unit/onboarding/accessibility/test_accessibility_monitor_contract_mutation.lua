--- tests/unit/onboarding/accessibility/test_accessibility_monitor_contract_mutation.lua

--- ==============================================================================
--- MODULE: Accessibility Monitor, Exact Contract
--- DESCRIPTION:
--- Pins what a caller and the log see of the monitor: the refusal of each
--- incomplete caller, the refused starts, the diagnostic trail of an unreadable
--- state and of a grant, and the reasons the event tap gate is given.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")

local TAG = "accessibility_monitor"
local UNREADABLE = "warn|" .. TAG .. "|The Accessibility permission cannot be read: no answer."

--- Runs a case against a fresh monitor over a recorded gate and logger.
--- @param scenario function scenario(monitor, h)
local function with_monitor(scenario)
	helpers.with_fresh_modules({ "core.logger.engine.logger", "onboarding.engine.accessibility_monitor" }, function()
		local logger, lines = Log.new()
		package.loaded["core.logger.engine.logger"] = logger
		local h = { lines = lines, reasons = {}, open = false, trusted = nil }
		h.opts = {
			permission = { is_trusted = function() return h.trusted, "no answer" end },
			gate = {
				is_open = function() return h.open end,
				open = function(reason) h.open = true; h.reasons[#h.reasons + 1] = "open: " .. tostring(reason) end,
				close = function(reason) h.open = false; h.reasons[#h.reasons + 1] = "close: " .. tostring(reason) end,
				retry_refused = function() end,
			},
			poll_seconds = 1,
			every = function(_, fn) h.tick = fn; return {}, true end,
			may_open = function() return true end,
			before_open = function() end,
			after_open = function() end,
			after_removal = function() end,
		}
		scenario(require("onboarding.engine.accessibility_monitor"), h)
	end)
end





-- =============================
-- =============================
-- ======= 1/ Refusals =========
-- =============================
-- =============================

helpers.describe("accessibility monitor: refused callers", function()
	--- Asserts that start raises exactly this message and follows nothing.
	local function refused(monitor, h, opts, message)
		helpers.assert_contains(Log.raised(function() monitor.start(opts) end), ": accessibility_monitor.start: " .. message)
		helpers.assert_nil(h.tick, "no timer is armed for a refused caller")
	end

	helpers.it("refuses options that are no table", function()
		with_monitor(function(monitor, h)
			refused(monitor, h, nil, "opts must be a table")
			refused(monitor, h, "opts", "opts must be a table")
		end)
	end)

	helpers.it("names every missing option function", function()
		for _, name in ipairs({ "every", "may_open", "before_open", "after_open", "after_removal" }) do
			with_monitor(function(monitor, h)
				h.opts[name] = "no"
				refused(monitor, h, h.opts, name .. " must be a function")
			end)
		end
	end)

	helpers.it("names every missing gate function, and a missing gate", function()
		for _, name in ipairs({ "is_open", "open", "close", "retry_refused" }) do
			with_monitor(function(monitor, h)
				h.opts.gate[name] = nil
				refused(monitor, h, h.opts, "gate." .. name .. " must be a function")
			end)
		end
		with_monitor(function(monitor, h)
			h.opts.gate = nil
			refused(monitor, h, h.opts, "gate.is_open must be a function")
		end)
	end)

	helpers.it("requires a permission that can be read", function()
		for _, permission in ipairs({ false, {}, { is_trusted = true } }) do
			with_monitor(function(monitor, h)
				h.opts.permission = permission or nil
				refused(monitor, h, h.opts, "permission.is_trusted must be a function")
			end)
		end
	end)

	helpers.it("says why a start is refused", function()
		with_monitor(function(monitor, h)
			h.opts.every = function() return {}, false end
			helpers.assert_eq({ monitor.start(h.opts) }, { false, "the Accessibility poll timer did not arm" })
			h.opts.every = function() return {}, true end
			helpers.assert_eq(monitor.start(h.opts), true)
			helpers.assert_eq({ monitor.start(h.opts) }, { false, "the Accessibility permission is already followed" })
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Following ========
-- =============================
-- =============================

helpers.describe("accessibility monitor: what following leaves behind", function()
	helpers.it("does nothing when checked before it was started", function()
		with_monitor(function(monitor, h)
			h.trusted = true
			monitor.check()
			helpers.assert_eq(h.reasons, {})
			helpers.assert_eq(h.lines, {})
		end)
	end)

	helpers.it("logs each unreadable episode once, from the very first read", function()
		with_monitor(function(monitor, h)
			monitor.start(h.opts)
			h.tick(); h.tick(); h.tick()
			helpers.assert_eq(h.lines, { UNREADABLE })
			h.trusted = false
			h.tick()
			h.trusted = nil
			h.tick(); h.tick()
			helpers.assert_eq(h.lines, { UNREADABLE, UNREADABLE })
		end)
	end)

	helpers.it("logs the grant and tells the gate why it opens and closes", function()
		with_monitor(function(monitor, h)
			monitor.start(h.opts)
			h.trusted = true
			h.tick()
			helpers.assert_eq(h.lines, { "info|" .. TAG .. "|Accessibility granted; starting what waited for it." })
			h.trusted = false
			h.tick()
			helpers.assert_eq(h.reasons, { "open: permission granted", "close: permission removed while running" })
		end)
	end)

	helpers.it("can be started anew once forgotten", function()
		with_monitor(function(monitor, h)
			helpers.assert_eq(monitor.start(h.opts), true)
			monitor._reset_for_test()
			helpers.assert_eq(monitor.start(h.opts), true)
		end)
	end)
end)
