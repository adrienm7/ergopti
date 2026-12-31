--- common/metrics/engine/local_time.lua

--- ==============================================================================
--- MODULE: Metrics Row Time — UTC Instant and Recorded Offset
--- DESCRIPTION:
--- A raw metrics row stores its instant in UTC (`ts`) and the local UTC offset
--- in force when it was recorded (`utc_offset_min`), on every OS (maintainer
--- decision KMD-1 of 11 November 2026). Hour-of-day slots, night wakes and the
--- day of a row are read in the local time the user lived: `ts` plus that
--- offset. A row recorded before the column existed has none: a Linux row then
--- held UTC and is read with the reading device's current offset (noted by the
--- caller), a macOS or Windows row held local time already.
---
--- FEATURES & RATIONALE:
--- 1. Calendar arithmetic only: the offset of an instant is the distance
---    between its local and its UTC calendar fields, so no os.time() reading of
---    a broken-down time can apply the wrong daylight-saving flag.
--- 2. A timestamp keeps its fractional seconds as written (macOS and Windows
---    write milliseconds, Linux whole seconds), so a converted value sorts and
---    compares like the original.
--- 3. Replayed by common/tests/corpus/keystats/local_time_vectors.json.
--- 4. No clock and no zone of its own: the caller hands the device's zone
---    (core.timing.host_zone, or a test's fixed zone), and UTC fields
---    are computed from the epoch, so the module makes no OS call.
--- ==============================================================================

local M = {}

local Civil = require("core.timing.engine.civil")

-- The widest offset a row may carry, in minutes: what the host clock can
-- report. A POSIX TZ allows hours 0-24 and minutes 0-59 (TZ=OWN-24 is +24:00),
-- so the bound is 24:59; ISO 8601's +-18:00 refused every row written under
-- such a zone and the flush lost them all. schema.sql spells the same bound.
M.MAX_OFFSET_MIN = 1499

local TIMESTAMP = "^(%d%d%d%d)%-(%d%d)%-(%d%d)[ T](%d%d):(%d%d):(%d%d)(.*)$"
local SECONDS_PER_DAY = 86400




-- ===============================
-- ===============================
-- ======= 1/ Calendar ===========
-- ===============================
-- ===============================

--- Splits a "YYYY-MM-DD HH:MM:SS[.fff]" timestamp.
--- @param ts string
--- @return table|nil fields { year, month, day, hour, min, sec, fraction }
local function split(ts)
	if type(ts) ~= "string" then return nil end
	local year, month, day, hour, min, sec, fraction = ts:match(TIMESTAMP)
	if not year then return nil end
	return { year = tonumber(year), month = tonumber(month), day = tonumber(day), hour = tonumber(hour),
		min = tonumber(min), sec = tonumber(sec), fraction = fraction }
end

--- The UTC calendar fields of an instant, whole seconds.
--- @param seconds integer
--- @return table fields { year, month, day, hour, min, sec }
local function utc_fields(seconds)
	local days = math.floor(seconds / SECONDS_PER_DAY)
	local rest = seconds - days * SECONDS_PER_DAY
	local year, month, day = Civil.civil_from_days(days)
	return { year = year, month = month, day = day, hour = math.floor(rest / 3600),
		min = math.floor(rest % 3600 / 60), sec = rest % 60 }
end

--- Checks a zone port: the local fields of an instant, the instant of local fields.
--- @param zone any
local function check_zone(zone)
	assert(type(zone) == "table" and type(zone.local_fields) == "function"
		and type(zone.local_epoch) == "function",
		"local_time needs the device's zone (core.timing.host_zone)")
end

--- The UTC epoch of a timestamp read as UTC, whole seconds.
--- @param fields table split() output.
--- @return integer epoch
local function utc_epoch(fields)
	return Civil.days_from_civil(fields.year, fields.month, fields.day) * SECONDS_PER_DAY
		+ fields.hour * 3600 + fields.min * 60 + fields.sec
end

--- Formats a UTC epoch as "YYYY-MM-DD HH:MM:SS" followed by a fraction.
--- @param epoch integer
--- @param fraction string The original fractional part (".mmm" or "").
--- @return string
local function format(epoch, fraction)
	local f = utc_fields(math.floor(epoch))
	return string.format("%04d-%02d-%02d %02d:%02d:%02d", f.year, f.month, f.day, f.hour, f.min, f.sec)
		.. fraction
end




-- ===============================
-- ===============================
-- ======= 2/ Public API =========
-- ===============================
-- ===============================

--- The local UTC offset, in minutes, in force at an instant on this device.
--- @param epoch number Seconds since 1970 (UTC).
--- @param zone table The device's zone (core.timing.host_zone).
--- @return integer offset East of UTC is positive.
function M.offset_at(epoch, zone)
	assert(type(epoch) == "number", "an instant needs its epoch")
	check_zone(zone)
	local seconds = math.floor(epoch)
	local here, utc = zone.local_fields(seconds), utc_fields(seconds)
	local days = Civil.days_from_civil(here.year, here.month, here.day) - Civil.days_from_civil(utc.year, utc.month, utc.day)
	return days * 1440 + (here.hour - utc.hour) * 60 + (here.min - utc.min)
end

--- An instant as UTC "YYYY-MM-DD HH:MM:SS", whole seconds.
--- @param epoch number Seconds since 1970 (UTC); its fraction is dropped.
--- @return string
function M.utc_ts(epoch)
	assert(type(epoch) == "number", "an instant needs its epoch")
	return format(epoch, "")
end

--- The local calendar fields of an instant, through the device's zone.
--- @param epoch number Seconds since 1970 (UTC); its fraction is dropped.
--- @param zone table The device's zone (core.timing.host_zone).
--- @return table fields { year, month, day, hour, min, sec }
function M.local_fields(epoch, zone)
	assert(type(epoch) == "number", "an instant needs its epoch")
	check_zone(zone)
	return zone.local_fields(math.floor(epoch))
end

--- The local calendar day a number of days before an instant's own. Days are
--- counted on the calendar, so a day of 23 or 25 hours counts as one.
--- @param epoch number Seconds since 1970 (UTC).
--- @param count integer Days to go back.
--- @param zone table The device's zone (core.timing.host_zone).
--- @return string day "YYYY-MM-DD".
function M.day_before(epoch, count, zone)
	local here = M.local_fields(epoch, zone)
	local year, month, day = Civil.civil_from_days(Civil.days_from_civil(here.year, here.month, here.day) - count)
	return string.format("%04d-%02d-%02d", year, month, day)
end

--- Whether a value is a recordable offset.
--- @param offset any
--- @return boolean
function M.valid_offset(offset)
	return type(offset) == "number" and offset % 1 == 0 and math.abs(offset) <= M.MAX_OFFSET_MIN
end

--- The offset of a UTC timestamp's instant on this device: what a writer
--- stores beside a row whose `ts` is already UTC (Linux).
--- @param ts string UTC "YYYY-MM-DD HH:MM:SS[.fff]".
--- @param zone table The device's zone (core.timing.host_zone).
--- @return integer offset
function M.offset_of_utc(ts, zone)
	local fields = split(ts)
	assert(fields, "not a metrics timestamp: " .. tostring(ts))
	return M.offset_at(utc_epoch(fields), zone)
end

--- A local timestamp as its UTC instant and the offset in force then: what a
--- writer stores for a row stamped in local time (macOS). In the repeated hour
--- of a daylight-saving fall-back the local reading is ambiguous and the
--- system's choice is kept.
--- @param ts string Local "YYYY-MM-DD HH:MM:SS[.fff]".
--- @param zone table The device's zone (core.timing.host_zone).
--- @return string utc_ts, integer offset
function M.from_local(ts, zone)
	local fields = split(ts)
	assert(fields, "not a metrics timestamp: " .. tostring(ts))
	check_zone(zone)
	local epoch = zone.local_epoch(fields)
	assert(type(epoch) == "number", "the local timestamp has no instant: " .. ts)
	return format(epoch, fields.fraction), M.offset_at(epoch, zone)
end

--- The local time a row's user lived, as "YYYY-MM-DD HH:MM:SS[.fff]": its UTC
--- `ts` plus its recorded offset. A row without one keeps its legacy reading:
--- a Linux row held UTC and takes `legacy_offset` (the reading device's
--- current offset), any other held local time already.
--- @param ts string The row's ts.
--- @param offset integer|nil The row's utc_offset_min.
--- @param legacy_utc boolean Whether an offset-less row of its device held UTC (Linux).
--- @param legacy_offset integer|nil The offset an offset-less UTC row is read with.
--- @return string|nil local_ts nil when ts is no timestamp.
function M.local_ts(ts, offset, legacy_utc, legacy_offset)
	local fields = split(ts)
	if not fields then return nil end
	if offset == nil then
		if not legacy_utc then return ts end
		offset = legacy_offset
	end
	assert(M.valid_offset(offset), "a row's offset must be whole minutes within +-18 h, got " .. tostring(offset))
	return format(utc_epoch(fields) + offset * 60, fields.fraction)
end

return M
