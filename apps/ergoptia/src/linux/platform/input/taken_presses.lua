--- platform/input/taken_presses.lua

--- ==============================================================================
--- MODULE: Taken Presses (Linux)
--- DESCRIPTION:
--- A consumer may take a key press the keyboard hook read: the application never
--- sees it, another key may be held in its place, and Caps Lock or AltGr may be a
--- modifier of the consumer's own. This module says which receipts take a press and
--- which taken presses are still held; the hook owns them and ends them.
---
--- FEATURES & RATIONALE:
--- 1. A taken press lasts as long as its finger, whatever changes meanwhile: the
---    keymap, the set of keyboards, or a queue that lost events.
--- 2. Only the kernel can prove that a finger lifted unseen. A keyboard that cannot
---    be asked proves nothing, so its presses stay taken until their key-up.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")

local M = {}

local LOG = "platform.input.taken_presses"

-- The fields a consumption receipt may carry.
local RECEIPT_FIELDS = { consume = true, repeat_callback = true, release_callback = true,
	hold_code = true, after_hold = true }

-- KEY_MAX of the kernel's input-event-codes.h.
local LAST_KEY_CODE = 0x2ff

local function is_key_code(code)
	return type(code) == "number" and code == math.floor(code) and code >= 1 and code <= LAST_KEY_CODE
end

--- Whether a consumer's result is a table of the known fields that takes the press.
--- @param value any
--- @return boolean
local function is_plain_receipt(value)
	if type(value) ~= "table" or getmetatable(value) ~= nil then return false end
	for key in pairs(value) do
		if not RECEIPT_FIELDS[key] then return false end
	end
	return value.consume == true
end

--- Accepts only the explicit native repeat receipt; boolean consumers stay once-only.
--- A receipt may also name the owner of the press's release, and a key to hold
--- on the wire in the press's place (hold_code, an evdev code) with the
--- callback to run once that down is written (after_hold): the press then
--- behaves like a pass-through of that key, its repeats and its up following.
--- @param receipt any Consumer result.
--- @return function|nil callback Exact callback owned by this physical press.
--- @return function|nil release_callback Called once on the press's key-up.
--- @return table|nil hold { code, after } The key held in the press's place.
function M.receipt(receipt)
	if not is_plain_receipt(receipt) or type(receipt.repeat_callback) ~= "function" then return nil end
	local release = receipt.release_callback
	if release ~= nil and type(release) ~= "function" then return nil end
	local code, after = receipt.hold_code, receipt.after_hold
	if after ~= nil and (code == nil or type(after) ~= "function") then return nil end
	if code ~= nil and not is_key_code(code) then return nil end
	return receipt.repeat_callback, release, code and { code = code, after = after } or nil
end

--- The taken presses for which `ended(key, down)` answers yes.
--- @param state table { physical, consumed, releases, holds, modifiers }, by source key.
--- @param ended function
--- @return table presses Physical key records, by source key.
function M.where(state, ended)
	local presses = {}
	for key, down in pairs(state.physical) do
		if (state.consumed[key] or state.modifiers[key]) and ended(key, down) then presses[key] = down end
	end
	return presses
end

--- The presses taken on some keyboards.
--- @param paths table Keyboard source paths.
--- @param state table As for where().
--- @return table presses Physical key records, by source key.
function M.on(paths, state)
	local sources = {}
	for _, path in ipairs(paths) do sources[path] = true end
	return M.where(state, function(_, down) return sources[down.source] == true end)
end

--- The taken presses whose finger left some keyboards, as the kernel tells it.
--- @param sources table Keyboard source paths, as a set.
--- @param state table As for where().
--- @param pressed_keys function (source) -> set of codes, or nil and the reason.
--- @return table presses Physical key records, by source key.
local function lifted_presses(sources, state, pressed_keys)
	local answers = {}
	-- The kernel can prove a release whose event was lost while the descriptor
	-- was closed. An unavailable query proves no release.
	return M.where(state, function(_, down)
		if not sources[down.source] then return false end
		local answer = answers[down.source]
		if answer == nil then
			local keys, reason = pressed_keys(down.source)
			answer = { keys = keys }
			answers[down.source] = answer
			if keys == nil then
				Logger.warn(LOG, "Suppressed-key state unavailable on recovered source %s — "
					.. "retaining consumed presses until release (%s).", down.source, tostring(reason))
			end
		end
		return answer.keys ~= nil and answer.keys[down.code] ~= true
	end)
end

--- The keys still held on the keyboards a new set keeps, and the presses taken there.
--- The application never saw those presses: each keeps its suppression, the key held in
--- its place and the owner of its release until the finger lifts.
--- @param paths table Keyboard source paths now open.
--- @param state table { physical, consumed, releases, holds, modifiers }, by source key.
--- @param pressed_keys function (source) -> set of codes, or nil and the reason.
--- @return table kept The same five tables, for what lasts.
--- @return table lifted The taken presses whose finger left, by source key.
function M.kept(paths, state, pressed_keys)
	local kept = { consumed = {}, releases = {}, holds = {}, modifiers = {}, physical = {} }
	local sources = {}
	for _, path in ipairs(paths) do sources[path] = true end
	-- Every held key stays known with its keyboard: when another one loses events,
	-- the keys down on this one are read here, and a missing key would go up.
	for key, down in pairs(state.physical) do
		if sources[down.source] then kept.physical[key] = down end
	end
	local lifted = lifted_presses(sources, state, pressed_keys)
	for key in pairs(lifted) do kept.physical[key] = nil end
	for key in pairs(kept.physical) do
		kept.modifiers[key] = state.modifiers[key]
		kept.consumed[key] = state.consumed[key] and true or nil
		kept.releases[key], kept.holds[key] = state.releases[key], state.holds[key]
	end
	return kept, lifted
end

return M
