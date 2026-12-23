--- _shared/metrics/engine/view/hotstring_usage.lua

--- ==============================================================================
--- MODULE: Hotstring Usage Counter
--- DESCRIPTION:
--- Adds up the hotstrings a range of the store recorded, by trigger and family,
--- for the typing dashboard's ranking (metrics_hotstrings.js sorts it).
---
--- FEATURES & RATIONALE:
--- 1. The store seals each trigger under its own random IV, so SQL cannot group
---    them: every row is opened, counted and forgotten here. The result is the
---    only place the triggers are in clear, and its owner must not store it.
--- 2. A value that cannot be opened is counted apart, never ranked: the page
---    says how many uses are missing.
--- 3. Windows stores a private expansion with its characters masked. Such a row
---    names nothing and is left out; macOS and Linux store none.
--- Windows runs its twin, windows/metrics/engine/view/hotstring_usage.ahk; both
--- replay _shared/tests/corpus/metrics/hotstring_usage_vectors.json.
--- ==============================================================================

local Family = require("metrics.engine.privacy.hotstring_family")

local M = {}

--- The mask character of a private trigger (U+2022, PersonalInfoRedactForLog).
local MASK = "\226\128\162"

--- Whether a trigger is only mask characters.
local function is_masked(trigger)
	return trigger:gsub(MASK, "") == ""
end

--- Creates a counter for one read.
--- @param decrypt function (stored, quiet) -> plain: the driver's cipher.decrypt,
---   which returns a clear value unchanged and "" for one it cannot open.
--- @return table counter { add, result }
function M.new(decrypt)
	assert(type(decrypt) == "function", "hotstring_usage.new: decrypt must be a function")
	local sums, unreadable = {}, 0
	local counter = {}

	--- Counts one fired hotstring.
	--- @param stored string The stored trigger.
	--- @param group string|nil The stored family (h_type).
	--- @param saved number|nil net_saved_chars.
	function counter.add(stored, group, saved)
		if type(stored) ~= "string" or stored == "" then return end
		local trigger = decrypt(stored, true)
		if trigger == "" then
			unreadable = unreadable + 1
			return
		end
		if is_masked(trigger) then return end
		local family = Family.of(group)
		local by_trigger = sums[family]
		if not by_trigger then
			by_trigger = {}
			sums[family] = by_trigger
		end
		local sum = by_trigger[trigger]
		if not sum then
			sum = { trigger = trigger, family = family, uses = 0, saved_chars = 0 }
			by_trigger[trigger] = sum
		end
		sum.uses = sum.uses + 1
		sum.saved_chars = sum.saved_chars + (tonumber(saved) or 0)
	end

	--- Returns the sums, ordered by family then trigger.
	--- @return table usage { rows = { { trigger, family, uses, saved_chars } }, unreadable }
	function counter.result()
		local rows = {}
		for _, by_trigger in pairs(sums) do
			for _, sum in pairs(by_trigger) do rows[#rows + 1] = sum end
		end
		table.sort(rows, function(a, b)
			if a.family ~= b.family then return a.family < b.family end
			return a.trigger < b.trigger
		end)
		return { rows = rows, unreadable = unreadable }
	end

	return counter
end

--- Reads and counts a range page by page. A page is a bounded piece of work, so a
--- driver runs one per slice of its main thread.
--- @param port table { page = function (after, page_rows) -> rows, accepted: the rows
---   { position, trigger, h_type, net_saved_chars } that follow a position, in order;
---   cipher = { decrypt, vault_state }, page_rows = rows per page }
--- @return table read { step, usage }
function M.read(port)
	local counter = M.new(port.cipher.decrypt)
	local after, complete, done = 0, true, false
	local read = {}

	--- Reads one page.
	--- @return boolean more Whether another page may follow.
	function read.step()
		assert(not done, "hotstring_usage.read: the range is already read")
		local rows, accepted = port.page(after, port.page_rows)
		if accepted ~= true then complete = false end
		for _, row in ipairs(rows) do
			counter.add(row.trigger, row.h_type, row.net_saved_chars)
			after = row.position
		end
		done = accepted ~= true or #rows < port.page_rows
		return not done
	end

	--- Returns what the page receives.
	--- @return table usage { rows, unreadable, locked, incomplete }
	function read.usage()
		local usage = counter.result()
		usage.locked = port.cipher.vault_state() == "locked"
		usage.incomplete = not complete
		return usage
	end

	return read
end

return M
