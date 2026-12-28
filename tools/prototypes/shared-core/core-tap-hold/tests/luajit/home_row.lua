-- tools/prototypes/shared-core/core-tap-hold/tests/luajit/home_row.lua

--- ==============================================================================
--- MODULE: Home Row Modifiers (core, LuaJIT)
--- DESCRIPTION:
--- The home row machine of the shared core behind the API of the shared Lua
--- machine (new, event, tick, deadline, pointer, type_waiting, release_all,
--- close, reconcile, state, is_down, is_untouched), so the Linux daemon and the
--- shared contracts call it unchanged.
---
--- FEATURES & RATIONALE:
--- 1. Keys and modifiers keep the host's names: each is given a number once.
--- 2. A ref is any Lua value: it crosses as a number and comes back as itself.
--- 3. The host's questions and the events let go arrive through four C
---    callbacks made once; the functions that call the core are not compiled
---    (LuaJIT refuses a callback from compiled code).
--- ==============================================================================

local ffi = require("ffi")

ffi.cdef([[
typedef struct {
	const uint32_t* keys; const uint32_t* modifiers_of_keys; uint32_t key_count;
	const uint32_t* hand_keys; const uint32_t* hands; uint32_t hand_count;
	const uint32_t* flow; uint32_t flow_count;
	const uint32_t* modifier_keys; uint32_t modifier_key_count;
	const uint32_t* one_shot; uint32_t one_shot_count;
	uint32_t escape; uint32_t tap_hold; uint32_t opposite_hand;
	uint32_t hold_ms; uint32_t prior_idle_ms; uint32_t quick_tap_ms; uint32_t lone_tap_ms;
} ergopti_home_row_settings;
typedef void (*ergopti_emit)(void*, uint32_t, uint32_t, uint32_t, uint32_t, uint64_t);
typedef uint32_t (*ergopti_ask)(void*);
typedef void (*ergopti_trace)(void*, uint32_t, uint32_t, uint32_t, double);
typedef struct { void* user; ergopti_emit emit; ergopti_ask layer_active; ergopti_ask modifier_held; ergopti_trace trace; } ergopti_home_row_host;
uint32_t ergopti_keys_abi_version(void);
int32_t ergopti_home_row_new(const ergopti_home_row_settings*, void**);
void ergopti_home_row_free(void*);
int32_t ergopti_home_row_event(void*, const ergopti_home_row_host*, uint32_t, uint32_t, double, uint32_t, uint64_t);
int32_t ergopti_home_row_do(void*, const ergopti_home_row_host*, uint32_t, double, double*);
double ergopti_home_row_deadline(const void*);
uint32_t ergopti_home_row_untouched(const void*, uint32_t);
uint32_t ergopti_home_row_armed(const void*, uint32_t*, uint32_t);
uint32_t ergopti_home_row_counts(const void*);
uint32_t ergopti_home_row_is_down(const void*, uint32_t);
uint32_t ergopti_home_row_down_keys(const void*, uint32_t*, uint32_t);
int32_t ergopti_home_row_reconcile(void*, const ergopti_home_row_host*, const uint32_t*, uint32_t, double);
int32_t ergopti_home_row_close(void*, const ergopti_home_row_host*, double, uint32_t*, uint32_t);
]])

local M = {}
M.UP, M.DOWN, M.REPEAT = 0, 1, 2
local ABI_VERSION = 1
local NO_KEY = 0xFFFFFFFF
local TIMES = { "hold_ms", "prior_idle_ms", "quick_tap_ms", "lone_tap_ms" }
local OPS = { tick = 0, pointer = 1, type_waiting = 2, release_all = 3 }
local WHYS = { "released_first", "same_hand", "nested", "delay", "modifier_held", "shortcut", "one_shot",
	"one_shot_cancel", "quick_tap", "typing", "stopped" }

local core

--- Loads the core from a path, once.
--- @param path string The shared library.
function M.load(path)
	core = ffi.load(path)
	assert(core.ergopti_keys_abi_version() == ABI_VERSION, "the core's key interface is not version " .. ABI_VERSION)
	return core
end

-- The machine a callback is for, by the number its user pointer holds.
local machines, last_id = {}, 0

local function machine_of(user) return machines[tonumber(ffi.cast("uintptr_t", user))] end

local emit = ffi.cast("ergopti_emit", function(user, kind, id, down, flag, reference)
	local self = machine_of(user)
	local value = down ~= 0 and M.DOWN or M.UP
	if kind == 0 then
		self.host.emit("key", self.key_names[id], value, flag ~= 0 and self.refs[tonumber(reference)] or nil)
	else
		self.host.emit("modifier", self.modifier_names[id], value, value == M.UP and flag ~= 0)
	end
end)
local layer_active = ffi.cast("ergopti_ask", function(user) return machine_of(user).host.layer_active() and 1 or 0 end)
local modifier_held = ffi.cast("ergopti_ask", function(user) return machine_of(user).host.modifier_held() and 1 or 0 end)
local trace = ffi.cast("ergopti_trace", function(user, key, became, why, waited_ms)
	local self = machine_of(user)
	if self.host.trace then
		self.host.trace(self.key_names[key], became ~= 0 and "modifier" or "letter", WHYS[why + 1], waited_ms)
	end
end)

local Machine = {}
Machine.__index = Machine

local function whole(value)
	return type(value) == "number" and value >= 0 and value == math.floor(value) and value < math.huge
end

-- What each part of the settings and the host must be, for the C structure to
-- be filled: the rules of the machine itself are the core's.
local NEEDS = {
	{ "keys", "table" }, { "hands", "table" }, { "flow", "table" }, { "modifiers", "table" },
}
local HOST_NEEDS = { "emit", "layer_active", "modifier_held" }

-- Refuses settings the core cannot be given, naming the field, in the words of
-- the Lua machine.
local function check(settings, host)
	if type(settings) ~= "table" or type(host) ~= "table" then error("home row modifiers need settings and a host", 3) end
	for _, need in ipairs(NEEDS) do
		if type(settings[need[1]]) ~= need[2] then error("home row modifiers need the table " .. need[1], 3) end
	end
	for _, name in ipairs(TIMES) do
		if not whole(settings[name]) then error("home row modifiers need " .. name .. " in whole ms", 3) end
	end
	for key, hand in pairs(settings.hands) do
		if hand ~= "left" and hand ~= "right" then
			error("the hand of " .. tostring(key) .. " is left or right, not " .. tostring(hand), 3)
		end
	end
	for _, name in ipairs(HOST_NEEDS) do
		if type(host[name]) ~= "function" then error("home row modifiers need the host's " .. name, 3) end
	end
end

-- The number a name has in one of the machine's tables, given on first sight.
local function intern(numbers, names, name)
	local number = numbers[name]
	if number then return number end
	number = #names + 1
	numbers[name], names[number] = number, name
	return number
end

local function number_of(self, key) return intern(self.key_numbers, self.key_names, key) end

local function modifier_number(self, name) return intern(self.modifier_numbers, self.modifier_names, name) end

local function array(values)
	local out = ffi.new("uint32_t[?]", math.max(1, #values))
	for index, value in ipairs(values) do out[index - 1] = value end
	return out, #values
end

local function set_numbers(self, set)
	local list = {}
	for key in pairs(set or {}) do list[#list + 1] = number_of(self, key) end
	return array(list)
end

--- Creates a machine, as home_row.new does.
function M.new(settings, host)
	check(settings, host)
	assert(core, "the core is not loaded")
	last_id = last_id + 1
	local self = setmetatable({ id = last_id, host = host, key_numbers = {}, key_names = {}, modifier_numbers = {},
		modifier_names = {}, refs = {}, next_ref = 0 }, Machine)
	local keys, modifiers, hand_keys, hands = {}, {}, {}, {}
	for key, modifier in pairs(settings.keys) do
		keys[#keys + 1], modifiers[#modifiers + 1] = number_of(self, key), modifier_number(self, modifier)
	end
	for key, hand in pairs(settings.hands) do
		hand_keys[#hand_keys + 1], hands[#hands + 1] = number_of(self, key), hand == "left" and 0 or 1
	end
	local c = ffi.new("ergopti_home_row_settings")
	local kept = {}
	local function put(field, count_field, values)
		local data, count = array(values)
		kept[#kept + 1] = data
		c[field], c[count_field] = data, count
	end
	put("keys", "key_count", keys)
	local modifiers_data = array(modifiers)
	kept[#kept + 1], c.modifiers_of_keys = modifiers_data, modifiers_data
	put("hand_keys", "hand_count", hand_keys)
	local hands_data = array(hands)
	kept[#kept + 1], c.hands = hands_data, hands_data
	local flow, flow_count = set_numbers(self, settings.flow)
	c.flow, c.flow_count, kept[#kept + 1] = flow, flow_count, flow
	local real, real_count = set_numbers(self, settings.modifiers)
	c.modifier_keys, c.modifier_key_count, kept[#kept + 1] = real, real_count, real
	local one_shot, one_shot_count = set_numbers(self, settings.one_shot)
	c.one_shot, c.one_shot_count, kept[#kept + 1] = one_shot, one_shot_count, one_shot
	c.escape = settings.escape ~= nil and number_of(self, settings.escape) or NO_KEY
	c.tap_hold, c.opposite_hand = settings.tap_hold and 1 or 0, settings.opposite_hand and 1 or 0
	for _, name in ipairs(TIMES) do c[name] = settings[name] end
	local handle = ffi.new("void*[1]")
	assert(core.ergopti_home_row_new(c, handle) == 0, "the core refused the home row settings")
	self.handle = ffi.gc(handle[0], core.ergopti_home_row_free)
	self.c_host = ffi.new("ergopti_home_row_host", { ffi.cast("void*", self.id), emit, layer_active, modifier_held, trace })
	self.deadline_out = ffi.new("double[1]")
	machines[self.id] = self
	return self
end

-- Nothing waits or is held: no event the core keeps can bring back an old ref.
local function forget_refs(self)
	if core.ergopti_home_row_counts(self.handle) == 0 then
		self.refs, self.next_ref = {}, 0
	end
end

function Machine:event(key, value, at_ms, ref)
	local has_ref, reference = 0, 0
	if ref ~= nil then
		self.next_ref = self.next_ref + 1
		self.refs[self.next_ref], has_ref, reference = ref, 1, self.next_ref
	end
	local taken = core.ergopti_home_row_event(self.handle, self.c_host, number_of(self, key), value, at_ms, has_ref,
		reference)
	assert(taken >= 0, "the core refused a home row event")
	forget_refs(self)
	return taken == 1
end

local function run(self, op, now_ms)
	assert(core.ergopti_home_row_do(self.handle, self.c_host, OPS[op], now_ms, self.deadline_out) == 0)
	forget_refs(self)
end

function Machine:tick(now_ms) run(self, "tick", now_ms) end
function Machine:pointer() run(self, "pointer", 0) end
function Machine:type_waiting(now_ms) run(self, "type_waiting", now_ms) end
function Machine:release_all(now_ms) run(self, "release_all", now_ms) end

function Machine:deadline()
	local due = core.ergopti_home_row_deadline(self.handle)
	return due >= 0 and due or nil
end

function Machine:is_down(key) return core.ergopti_home_row_is_down(self.handle, number_of(self, key)) == 1 end

-- The keys a list of numbers names.
local function names(self, buffer, count)
	local out = {}
	for index = 1, count do out[index] = self.key_names[buffer[index - 1]] end
	return out
end

-- Every key the core reports, however many.
local function listed(self, read)
	local capacity = 32
	while true do
		local buffer = ffi.new("uint32_t[?]", capacity)
		local count = read(buffer, capacity)
		if count <= capacity then return names(self, buffer, count), buffer, count end
		capacity = count
	end
end

function Machine:is_untouched(key) return core.ergopti_home_row_untouched(self.handle, number_of(self, key)) == 1 end

function Machine:reconcile(is_down, now_ms)
	local down = listed(self, function(buffer, capacity)
		return core.ergopti_home_row_down_keys(self.handle, buffer, capacity)
	end)
	local still = {}
	for _, key in ipairs(down) do
		if is_down(key) then still[#still + 1] = number_of(self, key) end
	end
	local data, count = array(still)
	assert(core.ergopti_home_row_reconcile(self.handle, self.c_host, data, count, now_ms) == 0)
	forget_refs(self)
end

function Machine:close(now_ms)
	return (listed(self, function(buffer, capacity)
		local count = core.ergopti_home_row_close(self.handle, self.c_host, now_ms, buffer, capacity)
		assert(count >= 0, "the core refused to close the home row")
		return count
	end))
end

function Machine:state()
	local buffer = ffi.new("uint32_t[8]")
	local count = core.ergopti_home_row_armed(self.handle, buffer, 8)
	local armed = {}
	for index = 1, math.min(count, 8) do armed[index] = self.modifier_names[buffer[index - 1]] end
	local counts = core.ergopti_home_row_counts(self.handle)
	return { waiting = bit.rshift(counts, 16), holding = bit.band(counts, 0xFFFF), armed = armed }
end

-- LuaJIT refuses a C callback from compiled code: the calls stay interpreted.
for _, method in pairs(Machine) do
	if type(method) == "function" then jit.off(method) end
end
jit.off(run)
jit.off(forget_refs)
jit.off(listed)

return M
