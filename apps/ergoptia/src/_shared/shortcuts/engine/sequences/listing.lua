--- _shared/shortcuts/engine/sequences/listing.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Listing
--- DESCRIPTION:
--- Lists the double taps, sequences and releases of a driver for a window that
--- draws them: what each is pressed with, what it runs, whether it runs now and
--- why not. Windows lists the same fields (listing.ahk); the corpus
--- _shared/tests/corpus/shortcuts/sequence_listing_vectors.json replays the three.
---
--- FEATURES & RATIONALE:
--- 1. Computed on demand from the options the running engine was built with:
---    nothing is kept up to date, and nothing costs while nobody asks.
--- 2. A refused binding stays in the list with the check's own reason.
--- 3. A key is a slot's key id: the character the layout types, or a name such as
---    "space", never a position. Only the keys of a release are physical.
--- ==============================================================================

local Check = require("shortcuts.engine.sequences.check")
local Grammar = require("shortcuts.engine.sequences.grammar")
local SlotRoles = require("shortcuts.engine.slot_roles")

local M = {}

--- The reason of a binding whose modifier this keyboard has not.
M.UNAVAILABLE = "unavailable"

--- One step as it is pressed.
--- @return table step { step, modifiers = native ids, key?, physical }.
--- @return boolean available False when this keyboard lacks a modifier of it.
local function describe(driver, step, kind)
	if kind == Grammar.RELEASE then return { step = step, modifiers = {}, key = step, physical = true }, true end
	local part = Grammar.parse_step(step)
	local row = { step = step, modifiers = {}, key = part.key, physical = false }
	if part.kind == "slot" or part.kind == "modifier" then
		-- A lone role has no slot of its own: any key resolves its modifiers.
		local native = SlotRoles.native(driver, part.kind == "slot" and step or step .. "_a")
		if native == nil then return row, false end
		row.modifiers = native.modifiers
	end
	return row, true
end

--- The refusal of each refused trigger; a warning keeps its binding.
local function refusals(options)
	local _, problems = Check.check(options.bindings, options)
	local by_trigger = {}
	for _, problem in ipairs(problems) do
		if Check.REFUSALS[problem.kind] then by_trigger[problem.trigger] = problem end
	end
	return by_trigger
end

--- The steps of a trigger as they are pressed, none when it cannot be read.
--- @return table steps
--- @return boolean available False when this keyboard lacks a modifier of one.
local function steps_of(parsed, leader, driver)
	local steps, all_available = {}, true
	if parsed == nil then return steps, all_available end
	for position, step in ipairs(Grammar.expand(parsed, leader) or parsed.steps) do
		local available
		steps[position], available = describe(driver, step, parsed.kind)
		all_available = all_available and available
	end
	return steps, all_available
end

--- One binding as a row of M.list.
local function row_of(binding, refusal, leader, driver)
	local parsed = Grammar.parse(binding.trigger)
	local scope = type(binding.scope) == "table" and binding.scope or { mode = "all", apps = {} }
	local steps, available = steps_of(parsed, leader, driver)
	return {
		id = binding.trigger, kind = parsed and parsed.kind, count = parsed and parsed.count or 0, steps = steps,
		action = binding.action, scope = scope.mode, apps = scope.apps or {},
		refused = refusal.kind or (not available and M.UNAVAILABLE), other = refusal.other,
	}
end

--- Lists every binding, in the order the check reads them: the user's own by
--- trigger, then the shipped ones.
--- @param options table The engine options (config.lua M.options).
--- @param running boolean Whether the driver runs its shortcuts now.
--- @return table rows Array of { id = trigger, kind = "taps"|"sequence"|"release"|nil,
---   count = taps or 0, steps, action, scope = "all"|"only"|"except", apps, enabled,
---   refused = false or a reason of check.lua REFUSALS or M.UNAVAILABLE, other? = the
---   slot or the trigger that takes its place }.
function M.list(options, running)
	assert(type(options) == "table" and type(options.bindings) == "table", "sequence listing: options required")
	local refusal_of, leader, rows = refusals(options), Grammar.leader(options.leader), {}
	for index, binding in ipairs(options.bindings) do
		local row = row_of(binding, refusal_of[binding.trigger] or {}, leader, options.driver)
		row.enabled = running == true and row.refused == false
		rows[index] = row
	end
	return rows
end

return M
