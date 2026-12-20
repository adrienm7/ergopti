--- _shared/hotstrings/engine/matcher/collisions.lua

--- ==============================================================================
--- MODULE: Hotstring Collision Report
--- DESCRIPTION:
--- Finds the hotstrings a loaded registry resolves against each other and says
--- which one wins and why, in one compact line a driver logs once per load.
---
--- FEATURES & RATIONALE:
--- 1. Two families. An override: two sources register the same trigger
---    (case-folded) for the same completion kind with different outputs, and
---    only one of them can ever fire. A mask: an entry whose output is its own
---    trigger (`arrê` > `arrê`) hides a shorter, lower-ranked entry that ends
---    its trigger (`rrê` > `rru`), on purpose.
--- 2. One order. The winner follows the collision order every engine applies
---    (project-hotstring-collision-order): effective priority, then trigger
---    length, then registration order; the reason names the deciding step, a
---    personal entry outranking a bundled one being its own reason.
--- 3. One input shape. Each driver adapts its registry to the records below
---    and private entries never reach this module, so a trigger that is a
---    fragment of a secret is never logged. Windows ports the same rules
---    (windows/hotstrings/engine/matcher/collisions.ahk); both replay
---    _shared/tests/corpus/hotstrings/collision_report_vectors.json.
--- 4. Pure: no logger, no registry, no platform.
---
--- Record fields: trigger, output (strings), auto (completes on its last
--- character), exact (the casing written is the only one matched, so two exact
--- triggers that differ in case are a case pair, not a collision), priority
--- (effective), label (the "group.section" that owns it), personal, order
--- (registration rank, lower first).
--- ==============================================================================

local TextUtils = require("core.text.engine.utils_core")

local M = {}

-- Items one log line names before folding the rest into « +K more ». The
-- registry's [hotstrings] collision_report_items, pinned here because the
-- driver registries load this module in tests that stub the timings reader
-- (tools/test/test-keystats-timings-single-source.cjs SOURCE_PINS).
M.DEFAULT_LIMIT = 3





-- ==================================
-- ==================================
-- ======= 1/ Ranking ===============
-- ==================================
-- ==================================

--- Whether record a outranks record b under the shared collision order.
--- @param a table
--- @param b table
--- @return boolean
local function beats(a, b)
	if a.priority ~= b.priority then return a.priority > b.priority end
	if a.tlen ~= b.tlen then return a.tlen > b.tlen end
	return a.order < b.order
end

--- The step of the collision order that decided between a winner and a loser.
--- @param winner table
--- @param loser table
--- @return string reason "personal", "priority" or "order".
local function reason_of(winner, loser)
	if winner.priority ~= loser.priority then
		return (winner.personal and not loser.personal) and "personal" or "priority"
	end
	return "order"
end

--- Whether two records of one key can both fire on the same typed text with
--- different results.
--- @param a table
--- @param b table
--- @return boolean
local function conflicting(a, b)
	if a.exact and b.exact and a.trigger ~= b.trigger then return false end
	return a.output ~= b.output
end

--- Whether a record types back exactly what triggered it.
--- @param r table
--- @return boolean
local function is_identity(r)
	if r.output == r.trigger then return true end
	return not r.exact and TextUtils.trig_fold(r.output) == r.fold
end





-- ==================================
-- ==================================
-- ======= 2/ Detection =============
-- ==================================
-- ==================================

--- Validates and normalises the driver's records.
--- @param records table Array of records (see the module header).
--- @return table normalised Array of copies with fold, tlen and key.
local function normalise(records)
	if type(records) ~= "table" then error("collisions.detect(): records must be a table", 3) end
	local out = {}
	for index, r in ipairs(records) do
		if type(r) ~= "table" or type(r.trigger) ~= "string" or r.trigger == ""
			or type(r.output) ~= "string" or type(r.label) ~= "string"
			or type(r.priority) ~= "number" or type(r.order) ~= "number" then
			error(string.format("collisions.detect(): record %d is malformed", index), 3)
		end
		local fold = TextUtils.trig_fold(r.trigger)
		out[#out + 1] = {
			trigger = r.trigger, output = r.output, auto = r.auto == true, exact = r.exact == true,
			priority = r.priority, label = r.label, personal = r.personal == true, order = r.order,
			fold = fold, tlen = TextUtils.utf8_len(r.trigger),
			key = fold .. "\0" .. (r.auto == true and "a" or "e"),
		}
	end
	return out
end

--- Detects the overrides and masks of a set of loaded records.
--- @param records table Array of records (see the module header).
--- @return table report { overrides = { {trigger, winner, losers, reason} },
---   masks = { {trigger, label, hidden, hidden_label} } }, each sorted by trigger.
function M.detect(records)
	local entries = normalise(records)
	local by_key = {}
	for _, e in ipairs(entries) do
		local list = by_key[e.key]
		if not list then list = {}; by_key[e.key] = list end
		list[#list + 1] = e
	end

	local overrides = {}
	for _, list in pairs(by_key) do
		if #list > 1 then
			table.sort(list, beats)
			local winner = list[1]
			local losers, seen, reason = {}, { [winner.label] = true }, nil
			for i = 2, #list do
				local e = list[i]
				if not seen[e.label] and conflicting(winner, e) then
					seen[e.label] = true
					losers[#losers + 1] = e.label
					reason = reason or reason_of(winner, e)
				end
			end
			if #losers > 0 then
				overrides[#overrides + 1] = { trigger = winner.trigger, winner = winner.label,
					losers = losers, reason = reason }
			end
		end
	end

	local masks = {}
	for _, m in ipairs(entries) do
		if is_identity(m) then
			local cps = TextUtils.utf8_chars(m.fold)
			local kind = m.auto and "a" or "e"
			-- The longest hidden suffix first: it is the entry the mask exists for.
			for start = 2, #cps do
				local suffix = table.concat(cps, "", start)
				local hidden = nil
				for _, e in ipairs(by_key[suffix .. "\0" .. kind] or {}) do
					if not is_identity(e) and e.priority <= m.priority
						and (not hidden or beats(e, hidden)) then
						hidden = e
					end
				end
				if hidden then
					masks[#masks + 1] = { trigger = m.trigger, label = m.label,
						hidden = hidden.trigger, hidden_label = hidden.label }
					break
				end
			end
		end
	end

	local function by_trigger(a, b)
		if a.trigger ~= b.trigger then return a.trigger < b.trigger end
		return (a.winner or a.label) < (b.winner or b.label)
	end
	table.sort(overrides, by_trigger)
	table.sort(masks, by_trigger)
	return { overrides = overrides, masks = masks }
end





-- ==================================
-- ==================================
-- ======= 3/ Formatting ============
-- ==================================
-- ==================================

--- Formats a report as one log line.
--- @param report table As returned by M.detect.
--- @param limit integer|nil Items named before « +K more »; M.DEFAULT_LIMIT when nil.
--- @return string|nil line Nil when there is nothing to report.
function M.format(report, limit)
	limit = limit or M.DEFAULT_LIMIT
	local total = #report.overrides + #report.masks
	if total == 0 then return nil end
	local items = {}
	for _, o in ipairs(report.overrides) do
		if #items >= limit then break end
		items[#items + 1] = string.format("'%s' %s wins over %s (%s)",
			o.trigger, o.winner, table.concat(o.losers, ", "), o.reason)
	end
	for _, m in ipairs(report.masks) do
		if #items >= limit then break end
		items[#items + 1] = string.format("'%s' %s masks '%s' %s (mask)",
			m.trigger, m.label, m.hidden, m.hidden_label)
	end
	local line = string.format("Hotstring collisions: %d overridden, %d masked; %s",
		#report.overrides, #report.masks, table.concat(items, "; "))
	if total > #items then line = line .. string.format("; +%d more", total - #items) end
	return line .. "."
end

--- Adapts the mapping tables the shared matcher loads (engine:load_mappings)
--- to records, in load order. Private entries are left out: their trigger is a
--- fragment of a secret and must never reach a log line.
--- @param mappings table Array of matcher mapping tables.
--- @return table records
function M.records_from_mappings(mappings)
	local records = {}
	for index, m in ipairs(mappings) do
		if not m.is_private and type(m.trigger) == "string" and m.trigger ~= ""
			and type(m.replacement) == "string" then
			local group = type(m.group) == "string" and m.group or ""
			records[#records + 1] = {
				trigger = m.trigger, output = m.replacement, auto = m.auto_expand == true,
				exact = m.is_case_sensitive_strict == true, priority = tonumber(m.priority) or 0,
				label = m.section and (group .. "." .. tostring(m.section)) or group,
				personal = m.personal_source ~= nil, order = index,
			}
		end
	end
	return records
end

--- Detects and formats in one call.
--- @param records table Array of records (see the module header).
--- @param limit integer|nil
--- @return string|nil line
--- @return table report
function M.report(records, limit)
	local report = M.detect(records)
	return M.format(report, limit), report
end

return M
