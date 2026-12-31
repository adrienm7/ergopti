--- common/core/timing/host_zone.lua

--- ==============================================================================
--- MODULE: Host Time Zone
--- DESCRIPTION:
--- The device's local time zone, as the zone port the shared metrics engine
--- takes (metrics.engine.local_time): the local calendar fields of an instant
--- and the instant of local calendar fields. Every Lua driver hands this same
--- adapter, so the engine itself reads no clock and no zone.
---
--- FEATURES & RATIONALE:
--- 1. The only OS reading of the zone and of its clock: os.date and os.time are the Lua
---    runtime's view of the host's TZ, the same on macOS and Linux.
--- 2. Stateless: nothing to initialise, and a test hands its own fixed zone
---    instead of this one.
--- ==============================================================================

local M = {}

--- @return integer seconds Since 1970 (UTC).
function M.now() return os.time() end

--- The local calendar fields of an instant on this device.
--- @param seconds integer Seconds since 1970 (UTC).
--- @return table fields { year, month, day, hour, min, sec }
function M.local_fields(seconds)
	return os.date("*t", seconds)
end

--- The instant of local calendar fields on this device. In the repeated hour
--- of a daylight-saving fall-back the reading is ambiguous and the system's
--- choice is kept.
--- @param fields table { year, month, day, hour, min, sec }
--- @return integer|nil seconds Seconds since 1970 (UTC), nil when it has none.
function M.local_epoch(fields)
	return os.time({ year = fields.year, month = fields.month, day = fields.day,
		hour = fields.hour, min = fields.min, sec = fields.sec })
end

return M
