--- tests/support/hotstrings/dynamic_scope_world.lua

--- ==============================================================================
--- MODULE: Dynamic Bulk Selection World (Linux suite)
--- DESCRIPTION:
--- Recording owners for the dynamic bulk selection over a real config file in a
--- private folder. Each owner answers what the case tells it to in `world`, so
--- one refusal at a time can be injected.
--- ==============================================================================

local M = {}

--- The families of the manifest, written out rather than read from the planner.
M.FAMILIES = { "date", "date_fr", "date_long_fr", "phone_prefixes", "ssn_prefixes",
	"iban_prefixes", "text_expansion_personal_information" }

--- Every leaf the preference owner declares, the programmable one included.
function M.owned_paths()
	local paths = { "hotstrings.dynamic.enabled", "hotstrings.dynamic.user_code.enabled" }
	for _, id in ipairs(M.FAMILIES) do paths[#paths + 1] = "hotstrings.dynamic." .. id .. ".enabled" end
	return paths
end

--- Reads a whole file, or nil.
function M.read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local content = handle:read("*a")
	handle:close()
	return content
end

--- Writes a whole file.
function M.write(path, content)
	local handle = assert(io.open(path, "wb"))
	handle:write(content)
	handle:close()
end

--- Builds the recording owners.
--- @param world table Switches read at call time; gets `calls`.
--- @return table config
--- @return table preferences
--- @return table dynamic
function M.owners(world)
	world.calls = {}
	local function record(name, ...) world.calls[#world.calls + 1] = { name, ... } end
	local function answer(key, default)
		local value = world[key]
		if value == nil then return default end
		return value
	end
	local config = {
		acquire = function(owner) record("config.acquire", owner); return answer("config_free", true) end,
		release = function(owner) record("config.release", owner); return answer("config_releases", true) end,
		configuration_snapshot = function() return answer("config_snapshot", { "config" }) end,
		reload = function() record("reload"); return 1, answer("reloaded", true) end,
		restore_configuration = function(owner, snapshot)
			record("config.restore", owner, snapshot)
			return answer("config_restored", true)
		end,
	}
	local preferences = {
		acquire = function(owner) record("preferences.acquire", owner); return answer("preferences_free", true) end,
		release = function(owner) record("preferences.release", owner); return answer("preferences_releases", true) end,
		snapshot = function() return answer("preferences_snapshot", { "preferences" }) end,
		paths = function() return world.paths or M.owned_paths() end,
		adopt = function(owner, document, touched)
			record("adopt", owner, document, touched)
			return answer("adopted", true)
		end,
		restore = function(owner, snapshot)
			record("preferences.restore", owner, snapshot)
			return answer("preferences_restored", true)
		end,
	}
	local dynamic = {
		is_enabled = function() return answer("enabled", true) end,
		refresh = function(snapshot, inverse)
			record("refresh", snapshot, inverse)
			if inverse then return answer("restored_refresh", true), world.restored_reason end
			return answer("refreshed", true)
		end,
		get_rules_count = function() return answer("rules", 0) end,
	}
	if not world.no_user_code then
		dynamic.user_code_scope_snapshot = function() return world.programmable end
		dynamic.user_code_time_activation = function() return world.activation end
		dynamic.user_code_scope_current = function(snapshot)
			record("current", snapshot)
			return answer("programmable_current", true)
		end
	end
	return config, preferences, dynamic
end

--- How often an owner was called.
function M.count(world, name)
	local count = 0
	for _, call in ipairs(world.calls) do if call[1] == name then count = count + 1 end end
	return count
end

--- The first call of an owner.
function M.first(world, name)
	for _, call in ipairs(world.calls) do if call[1] == name then return call end end
end

--- A private folder for one case, removed afterwards.
function M.in_folder(body)
	local uv = require("luv")
	local directory = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/dynamic-scope-XXXXXX"))
	local ok, failure = pcall(body, directory)
	os.execute("rm -rf '" .. directory .. "'")
	if not ok then error(failure, 0) end
end

return M
