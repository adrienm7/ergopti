--- _shared/shortcuts/engine/sequences/grammar.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Grammar
--- DESCRIPTION:
--- Parses and builds the trigger ids of the double-tap and chord-sequence
--- shortcuts (ADR 013): double-primary_c, double-shift, tap3-shift, seq-primary_k-s,
--- seq-leader-w-v, release-left_ctrl-left_shift. The vocabulary is generated from
--- _shared/shortcuts/data/shortcut_sequences.json (sequences_data.lua).
---
--- FEATURES & RATIONALE:
--- 1. Pure and closed: an unknown kind, step or key, a misplaced leader, a bare
---    key where it would fire while typing, or a sequence longer than the
---    shared limit is refused with a reason, never guessed.
--- 2. A step is a neutral slot (slot_roles), a lone modifier role, a key, or
---    the leader token; the slot grammar stays the one of slot_roles.lua.
--- 3. The AutoHotkey port (windows/shortcuts/engine/sequences/grammar.ahk) and
---    the page script (_shared/ui/shortcut_sequences.js) replay the same
---    vectors (_shared/tests/corpus/shortcuts/sequence_vectors.json).
--- ==============================================================================

local Data = require("shortcuts.engine.sequences.sequences_data")
local SlotRoles = require("shortcuts.engine.slot_roles")

local M = {}

M.TAPS = "taps"
M.SEQUENCE = "sequence"
M.RELEASE = "release"
M.data = Data

local KEYS, ROLES, TAPS_OF_HEAD, RELEASE_RANK = {}, {}, {}, {}
for _, key in ipairs(Data.keys) do KEYS[key] = true end
for _, role in ipairs(SlotRoles.roles()) do ROLES[role] = true end
for rank, key in ipairs(Data.release_keys) do RELEASE_RANK[key] = rank end
for index, head in ipairs(Data.tap_kinds) do TAPS_OF_HEAD[head] = index + 1 end

--- Splits a string on the one-character separator, keeping empty parts.
--- @param text string
--- @return table parts
local function split(text)
	local parts, start = {}, 1
	while true do
		local at = text:find(Data.separator, start, true)
		if at == nil then
			parts[#parts + 1] = text:sub(start)
			return parts
		end
		parts[#parts + 1] = text:sub(start, at - 1)
		start = at + 1
	end
end

--- Classifies one step.
--- @param step any Candidate step.
--- @return table|nil parsed { kind = "slot"|"modifier"|"key"|"leader", step = string, roles?, key? }.
--- @return string|nil reason Why the step is refused.
function M.parse_step(step)
	if type(step) ~= "string" or step == "" then return nil, "empty step" end
	if step == Data.leader_token then return { kind = "leader", step = step } end
	if ROLES[step] then return { kind = "modifier", step = step, roles = { step } } end
	if KEYS[step] then return { kind = "key", step = step, key = step } end
	if step == Data.cancel_key then return nil, "the cancel key is never a step" end
	local slot, reason = SlotRoles.parse(step)
	if slot == nil then return nil, "unknown step " .. step .. ": " .. reason end
	if not KEYS[slot.key] then return nil, "unknown key " .. slot.key end
	return { kind = "slot", step = step, roles = slot.roles, key = slot.key }
end

--- Whether a trigger asks for more taps than any key counts.
--- @param trigger any Candidate trigger id.
--- @return boolean
function M.too_many_taps(trigger)
	if type(trigger) ~= "string" then return false end
	local head = split(trigger)[1]
	if head:sub(1, #Data.tap_kind_prefix) ~= Data.tap_kind_prefix then return false end
	local digits = head:sub(#Data.tap_kind_prefix + 1):match("^[1-9]%d*$")
	return digits ~= nil and tonumber(digits) > Data.max_taps
end

--- Why a step cannot stand where it does in a trigger.
--- @return string|nil reason
local function misplaced(part, kind, first)
	if part.kind == "leader" and (kind == M.TAPS or not first) then
		return "the leader only starts a sequence"
	end
	if part.kind == "key" and first then
		return "a bare key cannot start a trigger: it would fire while typing"
	end
	if part.kind == "modifier" and not first then return "a lone modifier only starts a trigger" end
	return nil
end

--- The kind a trigger's head names and how many steps it may have.
--- @return string|nil kind
--- @return string|nil reason
local function kind_of(head, step_count)
	if TAPS_OF_HEAD[head] ~= nil then
		if step_count ~= 1 then return nil, "a repeated tap has exactly one step" end
		return M.TAPS
	end
	if head ~= Data.sequence_kind then return nil, "unknown kind " .. tostring(head) end
	if step_count < 2 or step_count > Data.max_steps then
		return nil, "a sequence has 2 to " .. Data.max_steps .. " steps"
	end
	return M.SEQUENCE
end

--- Parses the two keys of a release: physical modifier keys, in the shared order.
--- @param keys table The tokens after the head.
--- @return table|nil parsed
--- @return string|nil reason
local function parse_release(keys)
	if #keys ~= 2 then return nil, "two keys are released together" end
	local parts = {}
	for index, key in ipairs(keys) do
		if RELEASE_RANK[key] == nil then return nil, "unknown released key " .. tostring(key) end
		parts[index] = { kind = "physical", step = key, key = key }
	end
	if RELEASE_RANK[keys[1]] >= RELEASE_RANK[keys[2]] then return nil, "released keys out of order or repeated" end
	return { kind = M.RELEASE, steps = keys, parts = parts }
end

--- Parses a trigger id.
--- @param trigger any Candidate trigger id.
--- @return table|nil parsed { kind = "taps"|"sequence"|"release", count = taps (nil for a sequence), steps = { step strings }, parts = { parsed steps } }.
--- @return string|nil reason
function M.parse(trigger)
	if type(trigger) ~= "string" or trigger == "" then return nil, "not a string" end
	local tokens = split(trigger)
	local head = table.remove(tokens, 1)
	if M.too_many_taps(trigger) then return nil, "a key counts up to " .. Data.max_taps .. " taps" end
	if head == Data.release_kind then return parse_release(tokens) end
	local kind, refusal = kind_of(head, #tokens)
	if kind == nil then return nil, refusal end
	local parts = {}
	for index, token in ipairs(tokens) do
		local part, reason = M.parse_step(token)
		if part ~= nil then reason = misplaced(part, kind, index == 1) end
		if reason ~= nil then return nil, reason end
		parts[index] = part
	end
	return { kind = kind, count = TAPS_OF_HEAD[head], steps = tokens, parts = parts }
end

--- Builds a trigger id.
--- @param kind string "taps", "sequence" or "release".
--- @param steps table Step strings.
--- @param count number|nil How many taps, for "taps".
--- @return string|nil trigger
--- @return string|nil reason
function M.id(kind, steps, count)
	local heads = { [M.TAPS] = Data.tap_kinds[(count or 0) - 1], [M.SEQUENCE] = Data.sequence_kind, [M.RELEASE] = Data.release_kind }
	local head = heads[kind]
	if head == nil then return nil, "unknown kind " .. tostring(kind) .. " or number of taps " .. tostring(count) end
	if type(steps) ~= "table" then return nil, "steps required" end
	local trigger = head .. Data.separator .. table.concat(steps, Data.separator)
	local parsed, reason = M.parse(trigger)
	if parsed == nil then return nil, reason end
	return trigger
end

--- Validates the leader setting: "" (no leader) or a slot or lone modifier.
--- @param leader any The configured leader.
--- @return string|nil leader The leader step, nil when none is set.
--- @return string|nil reason Why the value is refused (raised by callers).
function M.leader(leader)
	if leader == nil or leader == "" then return nil end
	local part, reason = M.parse_step(leader)
	if part == nil then return nil, reason end
	if part.kind ~= "slot" and part.kind ~= "modifier" then
		return nil, "the leader is a shortcut or a lone modifier, not " .. part.kind
	end
	return leader
end

--- The concrete steps of a trigger, the leader token replaced.
--- @param parsed table A parse() result.
--- @param leader string|nil The validated leader step.
--- @return table|nil steps
--- @return string|nil reason "no leader" when the trigger needs one and none is set.
function M.expand(parsed, leader)
	local steps = {}
	for index, step in ipairs(parsed.steps) do
		if step == Data.leader_token then
			if leader == nil then return nil, "no leader" end
			steps[index] = leader
		else
			steps[index] = step
		end
	end
	return steps
end

--- Whether a step is reserved by the operating system on one driver.
--- @param driver string "windows", "macos" or "linux".
--- @param step string A step.
--- @return boolean reserved
function M.os_reserved(driver, step)
	local list = Data.os_reserved[driver]
	assert(list ~= nil, "sequences: unknown driver " .. tostring(driver))
	for _, reserved in ipairs(list) do
		if reserved == step then return true end
	end
	return false
end

return M
