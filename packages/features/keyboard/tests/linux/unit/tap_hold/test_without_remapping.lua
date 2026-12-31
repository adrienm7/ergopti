--- tests/unit/keyboard/tap_hold/test_without_remapping.lua

--- ==============================================================================
--- MODULE: A Session Without Remapping (Linux)
--- DESCRIPTION:
--- When the tap-hold engine never started, the user reads one message saying the
--- keyboard is not remapped, the menu grays what needs the engine even while the
--- capture runs grabbed, and « My keyboard » still opens on everything else.
--- ==============================================================================

local helpers = require("tests.helpers")
local Capabilities = require("menu.engine.capabilities")

local MODULES = { "tap_hold.ui.without_remapping", "tap_hold.ui.remap_capability" }

--- Translations that answer their own key.
local I18N = { get = function(key) return "<" .. key .. ">" end }

--- Starts a session without remapping over a grabbed capture.
--- @param send function|nil The notifier's send; nil for a session without one.
--- @param i18n table|nil
--- @param body function body(log, RemapCapability, lose_keyboard)
local function without_remapping(send, i18n, body)
	local log, saved = {}, { ["core.logger.engine.shim"] = package.loaded["core.logger.engine.shim"] }
	local logger = helpers.make_logger_stub()
	logger.error = function(tag, format, ...)
		helpers.assert_eq(tag, "tap_hold.ui.without_remapping")
		log[#log + 1] = string.format(format, ...)
	end
	local running = true
	for _, name in ipairs(MODULES) do saved[name], package.loaded[name] = package.loaded[name] or false, nil end
	package.loaded["core.logger.engine.shim"] = logger
	Capabilities._reset_for_test()
	local ok, failure = xpcall(function()
		local RemapCapability = require("tap_hold.ui.remap_capability")
		RemapCapability.register({ isRunning = function() return running end, get_mode = function() return "intercept" end })
		require("tap_hold.ui.without_remapping").start(send and { send = send } or nil, i18n)
		body(log, RemapCapability, function() running = false end)
	end, debug.traceback)
	Capabilities._reset_for_test()
	for name, value in pairs(saved) do package.loaded[name] = value or nil end
	if not ok then error(failure, 0) end
end

helpers.describe("a session without remapping (Linux)", function()
	helpers.it("tells the user once, as an error", function()
		local sent = {}
		without_remapping(function(message, options)
			sent[#sent + 1] = { message, options }
			return true
		end, I18N, function(log)
			helpers.assert_eq(sent, { { "<startup.remap_unavailable>",
				{ title = "<startup.remap_unavailable_title>", level = "error" } } })
			helpers.assert_eq(log, {}, "a shown notice is not reported as lost")
		end)
	end)

	helpers.it("says in the log when nobody could be told, and goes on", function()
		local LOST = "The keyboard is not remapped and the user could not be told: "
		without_remapping(function() return false end, I18N, function(log)
			helpers.assert_eq(log, { LOST .. "the notifier refused the notice." })
		end)
		without_remapping(function() error("no bus", 0) end, I18N, function(log)
			helpers.assert_eq(log, { LOST .. "no bus." })
		end)
		without_remapping(nil, I18N, function(log)
			helpers.assert_eq(log, { LOST .. "no notifier or translations." })
		end)
		without_remapping(function() return true end, nil, function(log)
			helpers.assert_eq(log, { LOST .. "no notifier or translations." })
		end)
	end)

	helpers.it("grays the remap features although the capture runs grabbed", function()
		without_remapping(function() return true end, I18N, function(_, RemapCapability, lose_keyboard)
			helpers.assert_eq(Capabilities.read("remap_runtime"), false)
			local rebuilds = 0
			lose_keyboard()
			helpers.assert_eq(RemapCapability.poll(function() rebuilds = rebuilds + 1 end), false)
			helpers.assert_eq(rebuilds, 0, "nothing changes any more")
		end)
	end)
end)
