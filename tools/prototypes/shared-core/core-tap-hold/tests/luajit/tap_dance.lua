-- tools/prototypes/shared-core/core-tap-hold/tests/luajit/tap_dance.lua

--- ==============================================================================
--- MODULE: Tap Dance (core, LuaJIT)
--- DESCRIPTION:
--- The tap-dance machine of the shared core behind the API of the shared Lua
--- machine (shape, is_dance, tap_plan, new, and a machine's down, up,
--- other_down, tick, cancel, deadline, busy, key_down), so the Linux daemon's
--- dance keys and the shared contracts call it unchanged.
---
--- FEATURES & RATIONALE:
--- 1. A hold's action is any Lua value: equal values get one number, so the
---    core can tell a later count's hold that is count 1's.
--- 2. Only the Lua types are checked here; every rule of a dance is the core's.
--- ==============================================================================

local ffi = require("ffi")
local bit = require("bit")

ffi.cdef([[
typedef struct {
	const uint32_t* taps; uint32_t tap_count;
	const uint32_t* hold_counts; const uint32_t* hold_actions; uint32_t hold_count;
	const uint32_t* early; uint32_t early_count;
	uint32_t term_ms; uint32_t interrupt; uint32_t max_count; uint32_t at_once;
	uint32_t lone_tap_ms; uint32_t tap_min_ms;
} ergopti_tap_dance_spec;
int32_t ergopti_tap_dance_new(const ergopti_tap_dance_spec*, void**);
void ergopti_tap_dance_free(void*);
uint32_t ergopti_tap_dance_step(void*, uint32_t, double, double*);
uint32_t ergopti_tap_dance_state(const void*);
uint32_t ergopti_tap_dance_tap_plan(const void*, uint32_t);
]])

local M = {}
M.DECISIONS = { tap = true, hold = true, release = true }

local ERROR_COUNT = -3
local OPS = { down = 0, up = 1, other_down = 2, tick = 3, cancel = 4 }
local KINDS = { "tap", "hold", "release" }

local core

--- Uses a core already loaded (the home row adapter's, or ffi.load's).
--- @param library userdata
function M.use(library) core = library end

local function whole(value)
	return type(value) == "number" and value >= 0 and value == math.floor(value) and value < math.huge
end

local function counts(source, max_count, action_id)
	local listed = {}
	for count, action in pairs(source or {}) do
		if not whole(count) or count < 1 or count > max_count then
			error(string.format("a tap dance counts 1 to %d taps, not %s", max_count, tostring(count)), 4)
		end
		if action then listed[#listed + 1] = { count = count, id = action_id and action_id(action) or 0 } end
	end
	return listed
end

local function array(values)
	local out = ffi.new("uint32_t[?]", math.max(1, #values))
	for index, value in ipairs(values) do out[index - 1] = value end
	return out, #values
end

-- Refuses a dance whose Lua types the core cannot take, as the Lua machine words it.
local function check(spec)
	if type(spec) ~= "table" then error("a tap dance needs a table", 4) end
	if spec.interrupt ~= "hold" and spec.interrupt ~= "tap" then
		error("a tap dance's interrupt is 'hold' or 'tap', not " .. tostring(spec.interrupt), 4)
	end
	if not whole(spec.term_ms) then error("a tap dance needs term_ms, the key's tap-hold threshold in whole ms", 4) end
	if not whole(spec.max_count) or spec.max_count < 2 then
		error("a tap dance needs max_count, the shared maximum of taps", 4)
	end
end

-- The counts of a dance and its holds' numbers: equal actions get one number.
local function lists(spec)
	local ids, next_id = {}, 0
	local function action_id(action)
		if ids[action] == nil then next_id = next_id + 1; ids[action] = next_id end
		return ids[action]
	end
	local out = { taps = {}, hold_counts = {}, hold_actions = {}, early = {}, holds = {} }
	for _, entry in ipairs(counts(spec.taps, spec.max_count)) do out.taps[#out.taps + 1] = entry.count end
	for _, entry in ipairs(counts(spec.holds, spec.max_count, action_id)) do
		out.hold_counts[#out.hold_counts + 1], out.hold_actions[#out.hold_actions + 1] = entry.count, entry.id
		out.holds[entry.count] = spec.holds[entry.count]
	end
	for _, entry in ipairs(counts(spec.early, spec.max_count)) do out.early[#out.early + 1] = entry.count end
	return out
end

--- Builds the core's machine of a dance; the Lua types are checked here.
local function build(spec)
	check(spec)
	local listed = lists(spec)
	local c, kept = ffi.new("ergopti_tap_dance_spec"), {}
	local function put(field, count_field, values)
		local data, count = array(values)
		kept[#kept + 1] = data
		c[field] = data
		if count_field then c[count_field] = count end
	end
	put("taps", "tap_count", listed.taps)
	put("hold_counts", "hold_count", listed.hold_counts)
	put("hold_actions", nil, listed.hold_actions)
	put("early", "early_count", listed.early)
	c.term_ms, c.interrupt, c.max_count = spec.term_ms, spec.interrupt == "hold" and 0 or 1, spec.max_count
	c.at_once, c.lone_tap_ms, c.tap_min_ms = spec.at_once and 1 or 0, spec.lone_tap_ms or 0, spec.tap_min_ms or 0
	local handle = ffi.new("void*[1]")
	local status = core.ergopti_tap_dance_new(c, handle)
	if status == ERROR_COUNT then error("a tap dance counts 1 to " .. spec.max_count .. " taps", 3) end
	assert(status == 0, "the core refused the tap dance")
	return ffi.gc(handle[0], core.ergopti_tap_dance_free), listed.holds
end

--- A checked dance, as tap_dance.shape returns it, holding the core's machine.
function M.shape(spec)
	local handle, holds = build(spec)
	return { spec = spec, handle = handle, holds = holds, taps = spec.taps or {}, term_ms = spec.term_ms,
		interrupt = spec.interrupt, max_count = spec.max_count }
end

function M.is_dance(shape)
	return bit.band(core.ergopti_tap_dance_state(shape.handle), 1) == 1
end

function M.tap_plan(shape, count)
	local plan = core.ergopti_tap_dance_tap_plan(shape.handle, count)
	return bit.rshift(plan, 16), bit.band(plan, 0xFFFF)
end

local Machine = {}
Machine.__index = Machine

--- A fresh machine for one key, from a spec or a shape.
function M.new(spec)
	local shape = spec.handle and spec or M.shape(spec)
	return setmetatable({ shape = shape, handle = shape.handle, deadline_out = ffi.new("double[1]") }, Machine)
end

local function step(self, op, now_ms)
	local packed = core.ergopti_tap_dance_step(self.handle, OPS[op], now_ms or 0, self.deadline_out)
	local out = {}
	while packed ~= 0 do
		local decision = bit.band(packed, 0xFFFF)
		out[#out + 1] = { kind = KINDS[bit.rshift(decision, 8)], count = bit.band(decision, 0xFF) }
		packed = bit.rshift(packed, 16)
	end
	return out
end

for op in pairs(OPS) do
	Machine[op] = function(self, now_ms) return step(self, op, now_ms) end
end

function Machine:deadline()
	local packed = core.ergopti_tap_dance_step(self.handle, 0xFF, 0, self.deadline_out)
	assert(packed == 0)
	local due = self.deadline_out[0]
	return due >= 0 and due or nil
end

function Machine:busy() return bit.band(core.ergopti_tap_dance_state(self.handle), 2) == 2 end
function Machine:key_down() return bit.band(core.ergopti_tap_dance_state(self.handle), 4) == 4 end

return M
