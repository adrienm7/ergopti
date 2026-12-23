--- _shared/tests/lua/keyboard/tap_dance_notice_contract.lua

--- ==============================================================================
--- MODULE: Tap-Dance Notice Contract
--- DESCRIPTION:
--- Sends the two tap-dance notices through a driver's own functions and compares
--- the text its notifier receives with the English one. The other tests replace
--- those functions, so they never see what the user would read.
--- ==============================================================================

local M = {}

local NOTIFIER = "platform.system.notifier"
local TEXTS = {
	["notify.tap_dance_too_many_taps"] = "{1}: {2} is refused, at most {3}.",
	["notify.tap_dance_risky_key"] = "{1} is often pressed in a row.",
}

--- Runs the contract.
--- @param helpers table The driver's test helpers.
--- @param limit function fn(key_id, field, max_count) The driver's limit notice.
--- @param risky function fn(key_id) The driver's risky-key notice.
--- @param i18n table The driver's i18n module.
function M.run(helpers, limit, risky, i18n)
	local real_notifier, real_get, sent = package.loaded[NOTIFIER], i18n.get, {}
	package.loaded[NOTIFIER] = { send = function(message) sent[#sent + 1] = message return true end }
	i18n.get = function(key) return TEXTS[key] or "<" .. key .. ">" end
	local ok, err = pcall(function()
		limit("caps_lock", "tap_action_9", 5)
		risky("space")
	end)
	package.loaded[NOTIFIER], i18n.get = real_notifier, real_get
	if not ok then error(err, 0) end
	helpers.assert_eq(#sent, 2, "each notice reaches the notifier")
	helpers.assert_contains(sent[1], ": tap_action_9 is refused, at most 5.")
	helpers.assert_contains(sent[2], " is often pressed in a row.")
	for _, message in ipairs(sent) do
		helpers.assert_nil(message:find("{%d}"), "every value is filled: " .. message)
	end
end

return M
