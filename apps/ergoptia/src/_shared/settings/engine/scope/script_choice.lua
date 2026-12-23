--- _shared/settings/engine/scope/script_choice.lua

--- ==============================================================================
--- MODULE: Script Choice Owner (Shared)
--- DESCRIPTION:
--- The native owner of one `script.*` choice set from the menu: a boolean or an
--- enum of the features manifest, on the shared scope protocol (owner.lua). Its
--- value comes from the driver's settings store, else the manifest's default; an
--- unknown stored value reads as the default. The windows' reading choices and
--- the Quit confirmation are built by it, and hand it the driver modules it works
--- on, so it imports none itself.
--- ==============================================================================

local M = {}

--- Builds the native owner module of one choice. Called once, by that choice's
--- module file, which returns the result as itself.
--- @param path string Feature path (`script.reading_font`).
--- @param name string The module's package.loaded key.
--- @param ports table { new_scope = fun(options): the scope protocol's constructor,
---   find_entry = fun(path): the manifest entry, storage = fun(): the settings
---   store, script_scope = fun(): the driver's script scope }. The last two are
---   read at use: both load after the owners.
--- @return table owner get(), set(value) and the six scope methods.
function M.new(path, name, ports)
	local owner = {}
	local scope = ports.new_scope({ name = name, module = owner })
	local value = nil

	--- The feature's accepted values, first one its default.
	local function values()
		local entry = ports.find_entry(path)
		if type(entry) == "table" and entry.type == "boolean" and type(entry.default) == "boolean" then
			return { entry.default, not entry.default }
		end
		if type(entry) ~= "table" or type(entry.enum_values) ~= "table" or entry.enum_values[1] ~= entry.default then
			error("the features manifest declares neither a boolean nor an enum with its default first for " .. path)
		end
		return entry.enum_values
	end

	--- Whether a value is one of the feature's.
	local function accepted(candidate)
		for _, allowed in ipairs(values()) do
			if candidate == allowed then return true end
		end
		return false
	end

	--- The current choice: the published one, else the stored one, else the default.
	--- @return string|boolean
	function owner.get()
		if value ~= nil then return value end
		local stored = ports.storage().get(path, nil)
		if stored ~= nil and accepted(stored) then return stored end
		return values()[1]
	end

	--- Persists a menu choice, then publishes it. Linux commits config.toml
	--- and its store as one transaction (script_scope.edit_setting), which
	--- publishes through scope_apply; macOS rewrites the configured row, then
	--- stores the value, as its other script rows do.
	--- @param candidate any The chosen value.
	--- @return boolean saved
	function owner.set(candidate)
		if not accepted(candidate) then return false end
		local ScriptScope = ports.script_scope()
		if type(ScriptScope.edit_setting) == "function" then
			if not ScriptScope.retry_edit(path) or not scope.admit_change() then return false end
			return ScriptScope.edit_setting(path, candidate) == true
		end
		if not scope.admit_change() then return false end
		if not ScriptScope.rewrite_configured(path, candidate) then return false end
		if ports.storage().set(path, candidate) ~= true then return false end
		value = candidate
		return true
	end

	--- Test seam: forgets the published value.
	function owner._reset()
		if not scope.admit_change() then return false end
		value = nil
		return true
	end

	scope.install({
		-- Reads only the choice this module owns; no persistence occurs here.
		state = function() return { value = value } end,
		published = { "value" },
		accept = function(candidate)
			if not accepted(candidate) then return nil end
			return { value = candidate }
		end,
		publish = function(target) value = target.value end,
	})
	return owner
end

return M
