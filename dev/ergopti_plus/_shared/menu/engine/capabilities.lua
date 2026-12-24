--- _shared/menu/engine/capabilities.lua

--- ==============================================================================
--- MODULE: Menu Capability Probes
--- DESCRIPTION:
--- The one place a Lua driver tells the shared menu renderer whether an OS
--- capability a feature needs is there right now: one probe per capability
--- (`[menu.capabilities]` in menu.toml), registered once at boot by the owner
--- of the engine it describes, read by the renderer at every build.
---
--- FEATURES & RATIONALE:
--- 1. Declared Once, Gated Everywhere: a feature names what it needs on its
---    enable row (`requires`); the renderer greys its whole submenu while a
---    probe answers false, so no menu builder lists the rows by hand.
--- 2. Live: the probe is read at every build, so a runtime that comes back or
---    goes away shows at the next open or refresh, with nothing to notify.
--- 3. Only A Proof Greys: a probe answers true, false, or nil when it cannot
---    tell yet (an owner still starting); nil and an unregistered capability
---    leave the rows live, as an unanswered enable row does, since greying a
---    working feature on a guess is the worse failure. The menu gate test holds
---    every driver to registering the probes its platform declares.
--- 4. Its Own Module: every renderer instance (each driver's binding, and a
---    test's fresh load) reads the same probes, as `row_refs` is shared.
--- 5. One Owner Per Capability: a probe is registered under the name of the
---    owner of its engine. That owner registering again (its boot run again in
---    the same Lua state) replaces its own probe; another owner is refused, so
---    two engines can never answer for one capability.
--- ==============================================================================

local M = {}

local _probes = {}
local _owners = {}




-- ====================================
-- ====================================
-- ======= 1/ Registration ============
-- ====================================
-- ====================================

--- Registers the probe of one capability for its owner. A probe of another
--- owner is refused: two owners answering for one engine would let the menu
--- follow either.
--- @param name string Capability name, as `[menu.capabilities]` declares it.
--- @param owner string The module that owns the engine.
--- @param probe function Returns true, false, or nil while it cannot tell.
function M.register(name, owner, probe)
	if type(name) ~= "string" or not name:match("^[a-z][a-z0-9_]*$") then
		error("menu capability name must be snake_case, got " .. tostring(name), 2)
	end
	if type(owner) ~= "string" or owner == "" then error("menu capability '" .. name .. "' needs its owner", 2) end
	if type(probe) ~= "function" then error("menu capability '" .. name .. "' needs a probe function", 2) end
	if _owners[name] ~= nil and _owners[name] ~= owner then
		error("menu capability '" .. name .. "' is already probed by " .. _owners[name], 2)
	end
	_probes[name], _owners[name] = probe, owner
end

--- Whether a capability has a registered probe.
--- @param name string Capability name.
--- @return boolean
function M.is_registered(name)
	return _probes[name] ~= nil
end




-- ==============================
-- ==============================
-- ======= 2/ Reading ===========
-- ==============================
-- ==============================

--- Reads one capability now.
--- @param name string Capability name.
--- @return boolean|nil available True or false as the probe answers; nil when
---   no probe is registered or it cannot tell yet.
--- @return string|nil err Why the probe gave no answer, when it raised or
---   returned something other than a boolean or nil.
function M.read(name)
	local probe = _probes[name]
	if probe == nil then return nil end
	local ok, value = pcall(probe)
	if not ok then return nil, tostring(value) end
	if value ~= nil and type(value) ~= "boolean" then
		return nil, "probe returned " .. type(value) .. ", expected a boolean or nil"
	end
	return value
end

--- Forgets every probe, for a test that registers its own.
function M._reset_for_test()
	_probes, _owners = {}, {}
end

return M
