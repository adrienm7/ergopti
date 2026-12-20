--- _shared/shortcuts/engine/personal_features.lua

--- ==============================================================================
--- MODULE: Personal Features Registry — Shared Lua Implementation
--- DESCRIPTION:
--- The named parts of the user's personal_shortcuts.lua, on macOS and Linux,
--- as RegisterPersonalFeature and PersonalFeatureEnabled are on Windows
--- (windows/settings/engine/preferences/personal_features.ahk). The user's own
--- code registers each part with a name and a description, then asks
--- enabled(name) before running it; the tray lists the registered parts as
--- switches in « — Raccourcis personnels — ».
---
--- FEATURES & RATIONALE:
--- 1. The file stays free code (maintainer, 2026-12-20): this module stores no
---    action and no key, only one switch per registered name, saved as a
---    boolean under [shortcuts.personal] in config.toml like the Windows ones.
--- 2. A name is lowercased, as on Windows, and must be a bare TOML key so the
---    switch can be saved; anything else raises in the user's file, where the
---    error is logged with its line.
--- 3. A second registration of a name keeps the first description and order,
---    as on Windows.
--- 4. enabled() follows the Shortcuts switch too, as the Windows gate does:
---    a part never runs while Shortcuts is off.
--- 5. Explicit ownership: init() takes the driver's ports under a named owner
---    and refuses another owner; the same owner starting again (the macOS menu
---    restarting in one Lua state) takes it over with an empty registry, and
---    shutdown() releases it.
--- ==============================================================================

local M = {}

local ConfigKeys = require("settings.engine.keys")

--- Config prefix of the saved switches: [shortcuts.personal].
M.PATH_PREFIX = ConfigKeys.KEY.SHORTCUTS .. "." .. ConfigKeys.LEAF.PERSONAL

--- Longest accepted name, in bytes.
M.MAX_NAME_BYTES = 64

local _ports = nil
local _owner = nil
local _order = {}
local _descriptions = {}




-- ==========================================
-- ==========================================
-- ======= 1/ Ownership =====================
-- ==========================================
-- ==========================================

--- Takes the driver's ports. The registry starts empty.
--- @param ports table { owner = string, saved = fn() -> table name->boolean,
---   persist = fn(name, enabled) -> boolean, category_enabled = fn() -> boolean,
---   default_for = fn(path) -> boolean, on_changed = fn()|nil }
function M.init(ports)
	if type(ports) ~= "table" then error("personal_features: init requires its ports", 2) end
	if type(ports.owner) ~= "string" or ports.owner == "" then error("personal_features: init requires an owner", 2) end
	if _ports ~= nil and _owner ~= ports.owner then
		error("personal_features: already initialised by " .. tostring(_owner), 2)
	end
	for _, name in ipairs({ "saved", "persist", "category_enabled", "default_for" }) do
		if type(ports[name]) ~= "function" then error("personal_features: port " .. name .. " is missing", 2) end
	end
	if ports.on_changed ~= nil and type(ports.on_changed) ~= "function" then
		error("personal_features: on_changed must be a function", 2)
	end
	_ports, _owner = ports, ports.owner
	_order, _descriptions = {}, {}
end

--- Releases the ports and forgets every registration.
function M.shutdown()
	_ports, _owner = nil, nil
	_order, _descriptions = {}, {}
end

--- Whether init() has run.
--- @return boolean
function M.is_initialised()
	return _ports ~= nil
end

local function ports()
	if _ports == nil then error("personal_features: not initialised", 3) end
	return _ports
end




-- ==========================================
-- ==========================================
-- ======= 2/ Registration ==================
-- ==========================================
-- ==========================================

--- The saved name of a part: lowercased, a bare TOML key.
--- @param name any
--- @return string|nil normalized
function M.normalize(name)
	if type(name) ~= "string" then return nil end
	local lowered = name:lower()
	if #lowered == 0 or #lowered > M.MAX_NAME_BYTES or not lowered:match("^[a-z0-9_%-]+$") then return nil end
	return lowered
end

--- Registers one part of the user's file.
--- @param name string Part name (letters, digits, _ and -).
--- @param description string|nil Menu label; the name when absent or empty.
--- @return string name The saved name.
function M.register(name, description)
	ports()
	local normalized = M.normalize(name)
	if normalized == nil then
		error(string.format("personal_features: %q is not a valid name (letters, digits, _ and -, at most %d)",
			tostring(name), M.MAX_NAME_BYTES), 2)
	end
	if description ~= nil and type(description) ~= "string" then
		error("personal_features: the description of " .. normalized .. " must be a string", 2)
	end
	if _descriptions[normalized] == nil then
		_descriptions[normalized] = (description ~= nil and description ~= "") and description or normalized
		_order[#_order + 1] = normalized
		if _ports.on_changed then _ports.on_changed() end
	end
	return normalized
end




-- ==========================================
-- ==========================================
-- ======= 3/ State =========================
-- ==========================================
-- ==========================================

--- The saved switch of a registered part, or its manifest default.
--- @param name string Normalized name.
--- @return boolean
local function switch_of(name)
	local saved = _ports.saved()
	if type(saved) ~= "table" then error("personal_features: the saved switches are unavailable", 3) end
	local value = saved[name]
	if value == nil then value = _ports.default_for(M.PATH_PREFIX .. "." .. name) end
	if type(value) ~= "boolean" then error("personal_features: the switch of " .. name .. " is not a boolean", 3) end
	return value
end

--- Whether a part runs now: registered, its switch on, and Shortcuts on.
--- @param name string
--- @return boolean
function M.enabled(name)
	ports()
	local normalized = M.normalize(name)
	if normalized == nil or _descriptions[normalized] == nil then return false end
	return _ports.category_enabled() == true and switch_of(normalized)
end

--- The registered parts, in registration order, with their switch.
--- @return table rows { { name, label, checked } }
function M.rows()
	ports()
	local rows = {}
	for index, name in ipairs(_order) do
		rows[index] = { name = name, label = _descriptions[name], checked = switch_of(name) }
	end
	return rows
end

--- The config paths of the registered parts (the Shortcuts scope inventory).
--- @return table paths
function M.scope_paths()
	ports()
	local paths = {}
	for index, name in ipairs(_order) do paths[index] = M.PATH_PREFIX .. "." .. name end
	return paths
end

--- Turns one registered part's switch over and saves it.
--- @param name string
--- @return boolean committed
function M.toggle(name)
	ports()
	local normalized = M.normalize(name)
	if normalized == nil or _descriptions[normalized] == nil then return false end
	local target = not switch_of(normalized)
	if _ports.persist(normalized, target) ~= true then return false end
	if _ports.on_changed then _ports.on_changed() end
	return true
end

return M
