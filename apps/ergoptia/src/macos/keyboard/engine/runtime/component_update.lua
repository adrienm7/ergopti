--- keyboard/engine/runtime/component_update.lua

--- ==============================================================================
--- MODULE: Keyboard Component Update Offer
--- DESCRIPTION:
--- Decides whether a start tells the user that the keyboard component (the
--- owned remap runtime) an earlier version installed must be updated, and
--- offers the update once per start until it is done or postponed.
---
--- FEATURES & RATIONALE:
--- 1. Only An Update: the app updates by itself, the component only behind an
---    administrator prompt, so an update of the app can leave one that no
---    longer fits, with the tap-holds off and the reason in a submenu. A Mac
---    that never had the component is not asked at launch (maintainer,
---    2026-12-19): the Tap-Holds row stays its only door.
--- 2. Two Leftovers: a component of the builds before the application was
---    renamed sits in a former folder, so the current one reads as never installed; one of
---    the current name fails the capture's identity proof.
--- 3. « Later » Is Remembered for the pinned version, so nobody is asked again
---    at each start. A prompt that was cancelled or an install that failed is
---    offered again by the next start: that user asked for the update.
--- 4. Nothing Is Half Applied: the owner is not admitted here, so no rule is
---    generated and the keyboard types normally until the update is done.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "remap.component_update"

--- Names the leftover behind an owner's block.
--- @param reason string|nil Stable reason of keyboard/adapters/runtime/owner.lua.
--- @param former_present boolean Whether a former component is on disk.
--- @return string|nil leftover `former` for a component of a build before the
---   application was renamed, `outdated` for one of the current name that this
---   version's proof refuses; nil when no update is due.
function M.leftover(reason, former_present)
	local Reason = require("keyboard.adapters.runtime.owner").REASON
	if reason == Reason.IDENTITY_REFUSED then return "outdated" end
	local missing = reason == Reason.NOT_INSTALLED
		or reason == require("keyboard.adapters.runtime.vhid").REASON_ABSENT
	if missing and former_present then return "former" end
	return nil
end

--- Creates this start's offer.
--- Port contracts:
---   former_present() -> boolean; version() -> string|nil, the pinned component's;
---   postponed.get() -> string|nil, postponed.set(version) -> boolean;
---   show(leftover, on_postponed) -> boolean: schedules the message, whose
---     « Later » calls on_postponed.
--- @param ports table former_present, version, postponed, show.
--- @return function observe fn(reason) -> boolean, true when the message covers this block.
function M.new(ports)
	assert(type(ports) == "table" and type(ports.former_present) == "function" and type(ports.version) == "function"
		and type(ports.show) == "function" and type(ports.postponed) == "table"
		and type(ports.postponed.get) == "function" and type(ports.postponed.set) == "function",
		"Missing keyboard component update port")
	local shown = false
	return function(reason)
		local leftover = M.leftover(reason, ports.former_present())
		if leftover == nil then return false end
		if shown then return true end
		local version = ports.version()
		if version == nil then return false end
		if ports.postponed.get() == version then
			Logger.info(LOG, "The keyboard component update to %s was postponed; the Tap-Holds menu still offers it.", version)
			return true
		end
		shown = ports.show(leftover, function()
			if ports.postponed.set(version) ~= true then
				Logger.error(LOG, "The postponed update to %s could not be remembered; the next start asks again.", version)
			end
		end) == true
		if shown then
			Logger.info(LOG, "Offering the keyboard component update to %s (%s component found).", version, leftover)
		else
			Logger.error(LOG, "The keyboard component update message could not be shown.")
		end
		return shown
	end
end

return M
