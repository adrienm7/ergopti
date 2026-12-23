--- _shared/core/network/engine/proxy_override.lua

--- core/network/engine/proxy_override.lua

--- ==============================================================================
--- MODULE: Shared Proxy Override Setting
--- DESCRIPTION:
--- Interprets the user's proxy override (Issue #101 point 2): automatic (the
--- system settings, a company PAC included), direct, or one explicit relay
--- every download uses. Pure policy over the canonical declaration
--- (_shared/core/network/data/proxy_override.json); each driver reads the stored
--- value through its own storage owner and hands it to proxy_policy.route.
---
--- FEATURES & RATIONALE:
--- 1. An escape hatch: a PAC Ergopti cannot fetch or evaluate, or one naming a
---    relay that refuses Ergopti's clients, left no way to download from a
---    network where a terminal works; the override bypasses the lookup.
--- 2. One relay grammar: a relay is accepted exactly when the route plan
---    accepts it (core/network/engine/route_plan.lua), so every environment-driven client
---    can export it.
--- 3. Fail fast: a stored value that is neither empty, the direct token nor a
---    valid relay is refused with a closed reason, never read as automatic.
--- ==============================================================================

local M = {}

local RoutePlan = require("core.network.engine.route_plan")
local TextUtils = require("core.text.engine.utils_core")

--- The closed refusal reasons.
M.INVALID = "proxy-override-invalid"
M.DECLARATION_INVALID = "proxy-override-declaration-invalid"

--- Builds the interpreter of one decoded declaration.
--- @param data table Decoded proxy_override.json.
--- @return table|nil override, string|nil reason
function M.new(data)
	if type(data) ~= "table" or data.schema_version ~= 1 or type(data.storage_key) ~= "string"
		or not data.storage_key:match("^%l[%l_]*%.%l[%l_]*$") or data.default ~= ""
		or type(data.direct) ~= "string" or not data.direct:match("^%l+$") then
		return nil, M.DECLARATION_INVALID
	end
	local direct = data.direct
	local override = { storage_key = data.storage_key, default = data.default, direct = direct }

	--- Classifies a stored or typed value.
	--- @param value any nil (never set) reads as the default.
	--- @return table|nil choice { mode = "automatic"|"direct"|"relay", relay = string|nil }, string|nil reason
	function override.parse(value)
		if value == nil then value = data.default end
		if type(value) ~= "string" then return nil, M.INVALID end
		value = TextUtils.trim(value)
		if value == "" then return { mode = "automatic" } end
		if value:lower() == direct then return { mode = "direct" } end
		if value == "direct" or not RoutePlan.valid_route(value) then return nil, M.INVALID end
		return { mode = "relay", relay = value }
	end

	--- The canonical form a valid value is stored under.
	--- @param value any
	--- @return string|nil stored, string|nil reason
	function override.normalize(value)
		local choice, reason = override.parse(value)
		if not choice then return nil, reason end
		if choice.mode == "automatic" then return data.default end
		if choice.mode == "direct" then return direct end
		return choice.relay
	end

	return override
end

--- The i18n keys of the edit dialog, one per message.
M.KEYS = {
	title = "proxy_override.title",
	prompt = "proxy_override.prompt",
	invalid = "proxy_override.invalid",
	not_saved = "proxy_override.not_saved",
	saved = {
		automatic = "proxy_override.saved_automatic",
		direct = "proxy_override.saved_direct",
		relay = "proxy_override.saved_relay",
	},
}

--- Runs the Debug menu row: shows the stored value, validates what the user
--- types, stores its canonical form and says what downloads now do. A value
--- the parser refuses is never stored. Logs name the mode only, never a relay.
--- @param setting table Interpreter from M.new.
--- @param ports table { get = fn(key) -> any, boolean|nil (false on refused read), set = fn(key, value) -> boolean,
---   prompt = fn(title, text, initial, on_answer) -> opened: on_answer gets the typed text, or nil on
---     cancel, at once for a modal dialog (macOS) or later for an asynchronous one (Linux),
---     whose daemon keeps reading the keyboard so the emulation types in it,
---   error = fn(title, text), info = fn(title, text), t = fn(key) -> string,
---   log = fn(level, message, ...) }.
--- @return boolean saved True once saved, or, for a prompt still open, once it opened.
function M.edit(setting, ports)
	local stored, readable = ports.get(setting.storage_key)
	if readable == false then
		ports.log("error", "Proxy override not saved: the settings store refused the read.")
		ports.error(ports.t(M.KEYS.title), ports.t(M.KEYS.not_saved))
		return false
	end
	local initial = type(stored) == "string" and stored or setting.default
	local outcome
	local opened = ports.prompt(ports.t(M.KEYS.title), ports.t(M.KEYS.prompt), initial, function(typed)
		outcome = M._commit(setting, ports, typed)
		return outcome
	end)
	if outcome ~= nil then return outcome end
	return opened == true
end

--- Validates and stores what the user typed, then says what downloads now do.
--- @param setting table Interpreter from M.new.
--- @param ports table As for M.edit.
--- @param typed string|nil The answer; nil when the dialog was cancelled.
--- @return boolean saved
function M._commit(setting, ports, typed)
	if typed == nil then return false end
	local value = setting.normalize(typed)
	if value == nil then
		ports.log("warn", "Proxy override refused: the typed value is not a relay URL, direct or empty.")
		ports.error(ports.t(M.KEYS.title), ports.t(M.KEYS.invalid))
		return false
	end
	if ports.set(setting.storage_key, value) ~= true then
		ports.log("error", "Proxy override not saved: the settings store refused the write.")
		ports.error(ports.t(M.KEYS.title), ports.t(M.KEYS.not_saved))
		return false
	end
	local mode = setting.parse(value).mode
	ports.log("info", "Proxy override saved: %s.", mode)
	ports.info(ports.t(M.KEYS.title), ports.t(M.KEYS.saved[mode]))
	return true
end

return M
