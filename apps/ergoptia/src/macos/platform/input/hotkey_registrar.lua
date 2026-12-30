--- platform/input/hotkey_registrar.lua

--- ==============================================================================
--- MODULE: Hotkey Registrar Adapter (Hammerspoon)
--- DESCRIPTION:
--- Hammerspoon implementation of the HotkeyRegistrar port contract defined in
--- apps/ergoptia/src/_shared/core/ports/HotkeyRegistrar.spec.js. Wraps
--- hs.hotkey.bind so that "register a system-wide chord" is one call the caller
--- can make without knowing that Hammerspoon wants a modifier ARRAY and a
--- separate key, or that its handle is an object carrying :enable/:disable/:delete.
---
--- Before this adapter existed, three modules called hs.hotkey.bind directly and
--- each rebuilt its own idea of what a chord looks like. The OS call now happens
--- in exactly one file, which is the whole point of the adapters layer.
---
--- FEATURES & RATIONALE:
--- 1. Canonical chords only: every chord is parsed by the shared notation core
---    before it reaches Hammerspoon, so "shift+ctrl+s" and "Ctrl+Shift+S" produce
---    ONE registration rather than two live bindings that both fire.
--- 2. Handles are opaque tokens, not hs objects: the port promises the caller
---    nothing about the handle's shape, and returning the hs object would invite
---    callers to reach past the adapter for :delete(). A token also lets unbind()
---    answer honestly for a handle it has already released.
--- 3. Refusal is a return value: an unparseable chord never reaches the OS, and a
---    chord Hammerspoon rejects yields nil. A hotkey the user's other software has
---    already claimed is an ordinary fact the menu must be able to display.
--- 4. A hotkey waits for the Accessibility permission with the event taps: its
---    action types, copies or moves windows, which macOS refuses before the
---    grant, so a live hotkey would only swallow the user's key. It is bound at
---    once (a refusal stays known) and natively off until then. One whose action
---    needs no permission passes `{ without_accessibility = true }`.
--- ==============================================================================

local M = {}

local hs     = hs
local Chord  = require("keyboard.engine.chord")
local Logger = require("core.logger.engine.logger")
local TableUtil = require("core.text.engine.table_util")
local EventTapGate = require("keyboard.adapters.event_tap_gate")
local HotkeyLoan = require("platform.input.hotkey_loan")

local LOG = "platform.input.hotkey_registrar"

-- Key names hs.keycodes.map gives the modifier keys and Caps Lock. macOS reports
-- these keys only as flag changes, never as a key down, so a hotkey whose key is
-- one of them registers without complaint and can never fire. The chord grammar
-- already refuses the neutral modifier names; the lateral ones reach this set.
local MODIFIER_KEY_NAMES = {
	cmd = true, rightcmd = true, alt = true, rightalt = true,
	ctrl = true, rightctrl = true, shift = true, rightshift = true,
	fn = true, capslock = true,
}





-- =====================================
-- =====================================
-- ======= 1/ Handle Bookkeeping =======
-- =====================================
-- =====================================

-- Live bindings keyed by handle token. The token is what callers hold; the hs
-- object never leaves this file, so there is exactly one code path that can
-- delete a hotkey and exactly one place a leak could come from.
local _bindings = {}
local _physical_claims = {}
-- Only exact conditional generations actually suspended by a claim may resume.
local _claim_suspensions = {}
local _claim_transaction = false
local set_enabled

-- Monotonic token source. Tokens are never reused, so a handle from a released
-- binding stays permanently unknown instead of silently addressing a later one.
local _next_token = 0

-- Process-wide delivery policy injected by the shortcuts lifecycle. Native
-- hotkeys can remain registered during pause (UI shortcuts are not owned by the
-- bindings subsystem), so every adapter-owned callback re-checks this live gate.
local _delivery_guard = function() return true end

--- Issues the next handle token.
--- @return string A token unique for the lifetime of this Lua state.
local function next_handle()
	_next_token = _next_token + 1
	return "hotkey#" .. tostring(_next_token)
end





-- ==================================
-- ==================================
-- ======= 2/ Adapter Methods =======
-- ==================================
-- ==================================

--- Turns one bound hotkey natively off until the Accessibility grant.
--- @param entry table Exact owner, still enabled for its caller.
local function hold_until_grant(entry)
	entry.held = true
	local ok, result = pcall(function() return entry.hotkey:disable() end)
	if not ok or result == nil or result == false then
		Logger.error(LOG, "%s could not be turned off while the Accessibility permission is missing: %s.",
			entry.chord, tostring(result))
	end
end

--- Turns the held hotkeys on with the grant, and off again with its removal.
--- @param open boolean Whether the event taps run now.
local function on_event_tap_gate(open)
	for _, entry in pairs(_bindings) do
		if entry.waits and entry.enabled and entry.native_deleted ~= true then
			if not open then
				hold_until_grant(entry)
			elseif entry.held then
				entry.held = nil
				local ok, result = pcall(function() return entry.hotkey:enable() end)
				if not ok or result == nil or result == false then
					entry.enabled, entry.native_settled = false, false
					Logger.error(LOG, "%s did not turn on after the Accessibility grant: %s.",
						entry.chord, tostring(result))
				end
			end
		end
	end
end
EventTapGate.on_change("hotkeys", on_event_tap_gate)

--- Captures an immutable restoration receipt before changing native state.
--- @param entry table Exact conditional owner.
--- @param owner string Diagnostic claimant, never the receipt identity.
--- @return table receipt
local function suspension_receipt(entry, owner)
	return { entry = entry, generation = entry.claim_generation or 0, owner = owner }
end

--- Checks whether a receipt still belongs to the same requested activation.
--- @param entry table|nil Current owner.
--- @param receipt table Exact suspension receipt.
--- @return boolean current
local function suspension_current(entry, receipt)
	return entry == receipt.entry and (entry.claim_generation or 0) == receipt.generation
end

--- Restores every eligible receipt without abandoning siblings after a refusal.
--- @param identity string Target physical identity.
--- @return boolean settled
local function restore_suspensions(identity)
	local inherited_transaction = _claim_transaction
	_claim_transaction = true
	local remaining, settled = M.physical_claims(), true
	for handle, receipt in pairs(_claim_suspensions) do
		local entry = _bindings[handle]
		if not suspension_current(entry, receipt) then
			_claim_suspensions[handle] = nil
		elseif entry.identity == identity and remaining[identity] == nil then
			if set_enabled(handle, true, true) == true and suspension_current(_bindings[handle], receipt) then
				_claim_suspensions[handle] = nil
			else
				settled = false
			end
		end
	end
	_claim_transaction = inherited_transaction
	return settled
end

--- Reports whether a chord key names a modifier key, which never fires a hotkey.
--- @param key any Chord key in any spelling.
--- @return boolean modifier
function M.key_is_modifier(key)
	return type(key) == "string" and MODIFIER_KEY_NAMES[key:lower()] == true
end

--- Registers a system-wide chord against a callback.
--- @param chord string Canonical chord string, e.g. "Ctrl+Shift+S".
--- @param callback function Invoked with no arguments on each press.
--- @return string|nil handle An opaque handle, or nil when the chord was refused.
local function bind_native(chord, callback, native_key, conditional, admit_capslock, without_accessibility)
	if type(callback) ~= "function" then
		Logger.error(LOG, "bind(): callback must be a function, got %s.", type(callback))
		return nil
	end

	local parsed, err = Chord.parse(chord)
	if not parsed then
		Logger.error(LOG, "bind(): refusing '%s' — %s.", tostring(chord), tostring(err))
		return nil
	end
	if M.key_is_modifier(parsed.key)
			and not (admit_capslock == true and parsed.key:lower() == "capslock" and #parsed.mods > 0) then
		Logger.error(LOG, "bind(): refusing '%s' — its key is a modifier key, which never fires a hotkey.",
			tostring(chord))
		return nil
	end

	-- Hammerspoon resolves key names to physical scancodes at bind time and
	-- expects the key in the spelling the OS uses, which is the lower-cased form
	-- the notation core already produces for multi-character names.
	local hs_key = native_key or parsed.key:lower()
	local identity = M.physical_identity(parsed.mods, hs_key)
	if conditional and (identity == nil or M.physical_claims()[identity] ~= nil) then
		return nil
	end
	if _claim_transaction then return nil end
	local owns_transaction = not conditional and identity ~= nil
	if owns_transaction then
		_claim_transaction = true
		-- A failed acquisition has no ordinary token; its exact conditional
		-- receipts remain owned here and must settle before another acquisition.
		if not restore_suspensions(identity) then _claim_transaction = false; return nil end
		for handle, owned in pairs(_bindings) do
			if owned.conditional and owned.identity == identity
				and (owned.enabled or owned.native_settled ~= true) then
				if owned.enabled then _claim_suspensions[handle] = suspension_receipt(owned, "ordinary") end
				local generation = owned.claim_generation or 0
				if set_enabled(handle, false, true) ~= true or _bindings[handle] ~= owned
					or (owned.claim_generation or 0) ~= generation then
					restore_suspensions(identity)
					_claim_transaction = false
					return nil
				end
			end
		end
	end
	-- Keep a Lua-side delivery fence in front of the native callback. Native
	-- :disable()/:delete() can raise during teardown; without this independent
	-- fence, a retained Hammerspoon hotkey could still execute an Ergopti action
	-- after the owning feature had reported itself disabled.
	local entry = {
		hotkey = nil,
		chord = type(hs_key) == "number" and ("native " .. identity) or Chord.format(parsed.mods, parsed.key),
		enabled = false,
		native_settled = true,
		identity = identity,
		conditional = conditional == true,
		waits = without_accessibility ~= true,
	}
	local function deliver_if_enabled(...)
		if entry.enabled ~= true then return nil end
		if entry.waits and not EventTapGate.is_open() then return nil end
		local generation = entry.claim_generation or 0
		local guard = _delivery_guard
		local guard_ok, allowed_or_err = xpcall(guard, debug.traceback)
		if not guard_ok then
			Logger.error(LOG, "Delivery guard raised for %s — callback denied: %s.",
				entry.chord, tostring(allowed_or_err))
			return nil
		end
		if allowed_or_err ~= true or guard ~= _delivery_guard or entry.enabled ~= true
			or (entry.claim_generation or 0) ~= generation then return nil end

		local args = table.pack(...)
		local callback_ok, result_or_err = xpcall(function()
			return callback(table.unpack(args, 1, args.n))
		end, debug.traceback)
		if not callback_ok then
			Logger.error(LOG, "Hotkey callback raised for %s: %s.",
				entry.chord, tostring(result_or_err))
			return nil
		end
		return result_or_err
	end

	local ok, hotkey = pcall(hs.hotkey.bind, parsed.mods, hs_key, deliver_if_enabled)
	if not ok or not hotkey then
		if owns_transaction then restore_suspensions(identity); _claim_transaction = false end
		Logger.warn(LOG, "bind(): the OS refused '%s' — %s.", tostring(chord), tostring(hotkey))
		return nil
	end

	local handle = next_handle()
	entry.hotkey = hotkey
	_bindings[handle] = entry
	entry.enabled = true
	if entry.waits and not EventTapGate.is_open() then hold_until_grant(entry) end
	if owns_transaction then _claim_transaction = false end
	Logger.debug(LOG, "Bound %s → %s.", _bindings[handle].chord, handle)
	return handle
end

--- Resolves a modifier set and native key to one physical acquisition identity.
--- @param mods table Canonical modifier array.
--- @param key string|number Native key name or proven virtual keycode.
--- @return string|nil identity
function M.physical_identity(mods, key)
	local code = key
	if type(code) == "string" then code = hs.keycodes.map[code:lower()] end
	if type(code) ~= "number" or code % 1 ~= 0 or code < 0 or code > 127 then return nil end
	local parsed = Chord.parse(Chord.format(mods, "a"))
	if not parsed then return nil end
	return table.concat(parsed.mods, "+") .. ":" .. tostring(code)
end

--- Replaces one owner's explicit claims, including chords assigned to none.
--- @param owner string Stable assignment owner.
--- @param rows table[] Canonical chord, action and binding identifier records.
--- @return boolean committed
function M.replace_physical_claims(owner, rows)
	assert(type(owner) == "string" and owner ~= "", "physical claim owner is required")
	if _claim_transaction then return false end
	local claims = {}
	for _, row in ipairs(rows) do
		local mods, key
		if row.native_code ~= nil then
			assert(type(row.mods) == "table" and row.chord == nil, "physical native claim is invalid")
			mods, key = row.mods, row.native_code
		else
			local parsed = assert(Chord.parse(row.chord), "physical claim chord is invalid")
			mods, key = parsed.mods, parsed.key
		end
		local identity = M.physical_identity(mods, key)
		if identity then
			local existing = claims[identity]
			if existing and (existing.binding_id == nil or row.binding_id == nil
				or existing.binding_id ~= row.binding_id) then
				existing.multiple = true
			elseif not existing then
				claims[identity] = { action = row.action, binding_id = row.binding_id }
			end
		end
	end
	local previous = _physical_claims[owner]
	local suspended_before, touched = {}, {}
	for handle, claimant in pairs(_claim_suspensions) do suspended_before[handle] = claimant end
	_claim_transaction = true
	local function transition(handle, want)
		local entry = _bindings[handle]
		if touched[handle] == nil then
			touched[handle] = { enabled = entry.enabled, generation = entry.claim_generation or 0 }
		end
		local acknowledged = set_enabled(handle, want, true)
		return acknowledged == true and _bindings[handle] == entry
			and (entry.claim_generation or 0) == touched[handle].generation
	end
	local function refuse()
		_physical_claims[owner] = previous
		for handle, before in pairs(touched) do
			local entry = _bindings[handle]
			if entry and (entry.claim_generation or 0) == before.generation then
				if set_enabled(handle, before.enabled, true) ~= true and before.enabled then
					-- Failed compensation stays fenced and retains an exact retry receipt.
					suspended_before[handle] = suspension_receipt(entry, owner)
				end
			end
		end
		for handle in pairs(_claim_suspensions) do
			if touched[handle] then _claim_suspensions[handle] = nil end
		end
		for handle, claimant in pairs(suspended_before) do
			local entry = _bindings[handle]
			local before = touched[handle]
			if suspension_current(entry, claimant)
				and (not before or (entry.claim_generation or 0) == before.generation) then
				_claim_suspensions[handle] = claimant
			end
		end
		_claim_transaction = false
		return false
	end
	for handle, entry in pairs(_bindings) do
		if entry.conditional and claims[entry.identity]
			and (entry.enabled or entry.native_settled ~= true) then
			if entry.enabled then _claim_suspensions[handle] = suspension_receipt(entry, owner) end
			if not transition(handle, false) then return refuse() end
		end
	end
	_physical_claims[owner] = claims
	local remaining = M.physical_claims()
	local restored = {}
	for handle, receipt in pairs(_claim_suspensions) do
		local entry = _bindings[handle]
		if not suspension_current(entry, receipt) then restored[#restored + 1] = handle
		elseif remaining[entry.identity] == nil then
			if not transition(handle, true) then return refuse() end
			restored[#restored + 1] = handle
		end
	end
	for _, handle in ipairs(restored) do _claim_suspensions[handle] = nil end
	_claim_transaction = false
	return true
end

--- Checks every owner independently so merged-map order cannot hide a collision.
--- Only the caller's exact assignment is exempt; conditional recommendations yield.
function M.has_physical_conflict(mods, native_code, owner, binding_id)
	local identity = M.physical_identity(mods, native_code)
	if identity == nil then return true end
	for claimant, rows in pairs(_physical_claims) do
		local row = rows[identity]
		if row and (row.multiple == true or row.binding_id == nil or claimant ~= owner
			or row.binding_id ~= binding_id) then return true end
	end
	for _, entry in pairs(_bindings) do
		if entry.identity == identity and not entry.conditional and entry.native_deleted ~= true then return true end
	end
	return false
end

--- Reads all explicit native claims independently from conditional bindings.
--- @return table claims Physical identity to explicit assignment metadata.
function M.physical_claims()
	local claims = {}
	for _, rows in pairs(_physical_claims) do
		for identity, row in pairs(rows) do claims[identity] = row end
	end
	for handle, entry in pairs(_bindings) do
		if entry.identity and not entry.conditional and entry.native_deleted ~= true then
			claims[entry.identity] = { action = "explicit", binding_id = handle }
		end
	end
	return claims
end

--- Reports why one key name cannot be resolved in the active keyboard layout.
--- A single character is layout-dependent: when the active keymap lacks it,
--- Hammerspoon silently resolves it through its US-ANSI fallback table, which
--- can land on a physical key that another live hotkey of the old layout still
--- holds (the 2026-10-28 field run: 'g' fell back to keycode 5, where the
--- Ergopti '.' of Ctrl+. was still registered). Named keys (space, f17…) do not
--- depend on the layout. rawget skips the fallback metatable on purpose.
--- @param key string Native key name.
--- @return string|nil refusal Nil when the key resolves in the active layout.
function M.layout_key_refusal(key)
	if type(key) ~= "string" or utf8.len(key) ~= 1 then return nil end
	local name = key:lower()
	if rawget(hs.keycodes.map, name) ~= nil then return nil end
	return string.format("key '%s' is not in the active keyboard layout", name)
end

--- Why bind() returned no handle when the registrar or macOS refused it: most
--- often another live registration already holds the same physical key.
M.OS_REFUSAL = "the registrar or macOS refused the registration"

--- Registers an ordinary named chord through the common native owner.
--- @param chord string Canonical chord.
--- @param callback function Delivery callback.
--- @param ... table|nil Driver-only options beyond the two-parameter port
---   contract: `{require_layout_key = true}` refuses a key the active layout
---   cannot resolve instead of binding its US-ANSI fallback;
---   `{without_accessibility = true}` keeps the hotkey live while the
---   Accessibility permission is missing.
--- @return string|nil handle
--- @return string|nil refusal Why no handle was returned, when known.
function M.bind(chord, callback, ...)
	local options = ...
	if type(options) == "table" and options.require_layout_key == true then
		local parsed = Chord.parse(chord)
		local refusal = parsed and M.layout_key_refusal(parsed.key)
		if refusal then return nil, refusal end
	end
	local handle = bind_native(chord, callback, nil, nil, nil,
		type(options) == "table" and options.without_accessibility == true)
	if handle == nil then return nil, M.OS_REFUSAL end
	return handle
end

--- Registers a modified Caps Lock chord (e.g. "Ctrl+Capslock") through the
--- common native owner, for the secondary_capslock slot only. It is the same
--- Hammerspoon factory the retired Ctrl+CapsLock switch used, which was kept
--- apart from the generic guard; bind() still refuses Caps Lock as a key, and
--- this entry still refuses a bare Caps Lock and every other modifier key.
--- @param chord string Canonical chord whose key is Caps Lock.
--- @param callback function Delivery callback.
--- @return string|nil handle
function M.bind_capslock_chord(chord, callback)
	return bind_native(chord, callback, nil, nil, true)
end

--- Acquires a proven numeric source without resolving its displayed glyph.
--- @param mods table Canonical modifiers.
--- @param code number Proven native virtual keycode.
--- @param callback function Delivery callback.
--- @return string|nil handle
function M.bind_conditional(mods, code, callback)
	if type(code) ~= "number" or M.physical_identity(mods, code) == nil then return nil end
	return bind_native(Chord.format(mods, "a"), callback, code, true)
end

--- Installs the live process-wide delivery predicate for adapter-owned hotkeys.
--- The default allows delivery so the port remains usable before lifecycle
--- wiring; production injects the canonical script-pause predicate at boot.
--- @param guard function Predicate returning true when callbacks may run.
--- @return boolean True when the guard was accepted.
function M.set_delivery_guard(guard)
	if type(guard) ~= "function" then
		Logger.error(LOG, "set_delivery_guard(): guard must be a function, got %s.", type(guard))
		return false
	end
	_delivery_guard = guard
	return true
end

--- Releases a binding.
--- @param handle string A handle previously returned by M.bind().
--- @return boolean true if a live binding was released, false otherwise.
function M.unbind(handle)
	local entry = _bindings[handle]
	if not entry then
		-- Not an error: teardown paths unbind defensively and a second call must
		-- report "nothing to do" rather than raise mid-reload.
		Logger.debug(LOG, "unbind(): no live binding for %s.", tostring(handle))
		return false
	end

	-- Close delivery before touching the native object. This assignment cannot
	-- fail, so even a double native failure remains a fail-closed no-op.
	_claim_suspensions[handle] = nil
	entry.claim_generation = (entry.claim_generation or 0) + 1
	entry.enabled = false
	if entry.native_deleted ~= true then
		local ok, err = pcall(function() entry.hotkey:delete() end)
		if not ok then
			-- Keep the opaque handle retryable. Forgetting it here leaves a globally
			-- captured chord with no remaining owner capable of deleting it. Disable is
			-- a fail-safe best effort so personal bindings are not intercepted while a
			-- later teardown retries the actual delete.
			local disable_called, disable_err = pcall(function() return entry.hotkey:disable() end)
			local disabled_ok = disable_called and disable_err ~= nil and disable_err ~= false
			entry.native_settled = disabled_ok
			Logger.error(LOG, "unbind(): %s failed to release — %s; retained for retry (disabled=%s%s).",
				entry.chord,
				tostring(err),
				tostring(disabled_ok),
				disabled_ok and "" or ", disable error=" .. tostring(disable_err))
			return false
		end
		-- Native delete is void: only the nonthrowing terminal is an ACK.
		entry.native_deleted = true
		entry.native_settled = true
	end
	if not entry.conditional and entry.identity and not restore_suspensions(entry.identity) then
		-- Keep the exact token as restoration debt, never as a physical claim.
		return false
	end

	_bindings[handle] = nil
	Logger.debug(LOG, "Released %s (%s).", entry.chord, tostring(handle))
	return true
end

--- Reports an acknowledged native deletion whose conditional restoration is pending.
--- The token and chord remain stable for exact cleanup retry, but hold no claim.
--- @param handle string Opaque registrar token.
--- @return boolean pending
function M.release_pending(handle)
	local entry = _bindings[handle]
	return entry ~= nil and entry.native_deleted == true
end

--- Suspends or resumes a binding without releasing it.
--- @param handle string A handle previously returned by M.bind().
--- @param enabled boolean Desired state.
--- @return boolean true if the handle now holds the requested state.
set_enabled = function(handle, enabled, preserve_claim_suspension)
	local entry = _bindings[handle]
	if not entry then
		Logger.debug(LOG, "setEnabled(): no live binding for %s.", tostring(handle))
		return false
	end

	local want = enabled and true or false
	-- A deleted native owner is already disabled and must never be enabled again.
	if entry.native_deleted == true then return not want end
	if not preserve_claim_suspension then
		local receipt = _claim_suspensions[handle]
		local current = receipt and suspension_current(entry, receipt)
		entry.claim_generation = (entry.claim_generation or 0) + 1
		if not want then
			_claim_suspensions[handle] = nil
		elseif current then
			-- A blocked enable preserves the already-requested activation, using
			-- a new receipt so an in-flight transaction keeps its old snapshot.
			_claim_suspensions[handle] = suspension_receipt(entry, receipt.owner)
		end
	end
	if want and entry.conditional and M.physical_claims()[entry.identity] ~= nil then return false end
	if entry.enabled == want and entry.native_settled == true then return true end

	-- Disabling must become effective at the adapter boundary before the native
	-- call. If Hammerspoon raises, delivery stays fenced while native_settled=false
	-- keeps a later call retryable.
	if not want then entry.enabled = false end

	local generation = entry.claim_generation or 0
	local ok, native_result = pcall(function()
		if want and entry.waits and not EventTapGate.is_open() then
			entry.held = true
			return entry.hotkey
		end
		entry.held, entry.lent = nil, nil
		if want then return entry.hotkey:enable() end
		return entry.hotkey:disable()
	end)
	-- Hammerspoon returns the hotkey object on enable/disable. In particular,
	-- enable() returns nil when activation was refused; pcall success alone is
	-- therefore not evidence that the global shortcut became live.
	if not ok or native_result == nil or native_result == false then
		entry.native_settled = false
		Logger.error(LOG, "setEnabled(): %s failed to reach %s — %s.", entry.chord, tostring(want), tostring(native_result))
		return false
	end

	if _bindings[handle] ~= entry or (entry.claim_generation or 0) ~= generation then return false end
	entry.enabled = want
	entry.native_settled = true
	Logger.debug(LOG, "%s enabled=%s.", entry.chord, tostring(want))
	return true
end

function M.setEnabled(handle, enabled)
	return set_enabled(handle, enabled, false)
end





--- Leaves one chord to macOS for the time the driver types it.
--- @param mods table Canonical modifier array.
--- @param key string|number Native key name or virtual keycode.
--- @return boolean lent False when a hotkey still holds the chord.
function M.lend(mods, key)
	return HotkeyLoan.lend(_bindings, M.physical_identity(mods, key))
end





-- ================================
-- ================================
-- ======= 3/ Introspection =======
-- ================================
-- ================================

--- Reports the canonical chord a handle is bound to.
--- Exists so the menu can label a binding without holding the chord string it
--- passed in, which may have been in any accepted spelling.
--- @param handle string
--- @return string|nil The canonical chord, or nil when the handle is unknown.
function M.chord_of(handle)
	local entry = _bindings[handle]
	return entry and entry.chord or nil
end

--- Reports how many bindings this adapter currently holds.
--- A leak here is invisible in the UI — the hotkeys keep firing — so the count is
--- exposed for the suite to assert against after a stop/start cycle.
--- @return number
function M.live_count()
	return TableUtil.count(_bindings)
end

--- Reports whether an enabled binding answers one physical chord.
--- The modifiers + magic key save leaves such a chord to its shortcut.
--- @param mods table Canonical modifier array.
--- @param key number Virtual keycode.
--- @return boolean
function M.has_live_binding(mods, key)
	local identity = M.physical_identity(mods, key)
	if identity == nil then return false end
	for _, entry in pairs(_bindings) do
		if entry.enabled == true and entry.identity == identity then return true end
	end
	return false
end

return M
