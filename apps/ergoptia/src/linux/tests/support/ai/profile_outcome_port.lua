--- tests/support/ai/profile_outcome_port.lua

--- ==============================================================================
--- MODULE: Profile Outcome Port
--- DESCRIPTION:
--- A preference port that keeps the values and renders the exact TOML source a
--- profile reader decodes, with the user-profile fixtures that go with it.
--- ==============================================================================

local Keys = require("settings._generated.keys").KEY
local Manifest = require("menu.engine.manifest_reader")
local Registry = require("ai.engine.settings.profile_registry_codec")

local M = {}

M.NAME = "ai.engine.settings.profile_settings"
local USERS, APPS = Keys.LLM_USER_PROFILES, Keys.LLM_APP_PROFILE_OVERRIDES

--- A minimal readable user profile.
function M.user(id, extra)
	local profile = { id = id, label = "L " .. id, system_single = "P " .. id, batch = false }
	for key, value in pairs(extra or {}) do profile[key] = value end
	return profile
end

--- The stored envelope of the given profiles.
function M.registry(...) return Registry.encode({ ... }) end

--- The identifiers of a profile list, in order.
function M.ids(list)
	local out = {}
	for index, profile in ipairs(list) do out[index] = profile.id end
	return out
end

--- A menu admission that still holds.
function M.admitted() return true end

--- A menu admission that was withdrawn.
function M.refused() return false end

--- Renders the two stored texts as the llm section of a configuration file.
local function render(port)
	if port.content then return { status = "ok", content = port.content } end
	local lines = { "[llm]", "# revision " .. port.revision }
	for _, key in ipairs({ USERS, APPS }) do
		local value = port.stored[key]
		if value ~= nil then
			local leaf = key:match("^llm%.(.+)$")
			if type(value) == "string" then lines[#lines + 1] = leaf .. " = \"" .. value .. "\""
			else lines[#lines + 1] = leaf .. " = 5" end
		end
	end
	return { status = "ok", content = table.concat(lines, "\n") .. "\n" }
end

--- The batch writers: refusal, source comparison and admission before commit.
local function add_batch_writers(port)
	local function commit(values, expected, admission)
		port.batches[#port.batches + 1] = { values = values, source = expected, admission = admission }
		if port.during_write then port.during_write() end
		if port.accept ~= true then return port.accept end
		if expected and expected.content ~= render(port).content then return false end
		if admission and admission() ~= true then return false end
		for key, value in pairs(values) do port.stored[key] = value end
		port.revision = port.revision + 1
		return true
	end
	function port.set_many(values, expected, admission) return commit(values, expected, admission) end
	function port.set_many_with_notice(values, expected, admission, notice)
		port.notice = notice
		if port.notify then
			if type(notice) == "table" then notice.acknowledge() else notice() end
		end
		return commit(values, expected, admission)
	end
end

--- @param stored table|nil Initial values by path.
--- @return table port
function M.preferences(stored)
	local port = { stored = stored or {}, writes = {}, batches = {}, reads = 0, accept = true, revision = 1 }
	function port.get(key) port.reads = port.reads + 1; return port.stored[key] end
	function port.get_many(keys)
		local values = {}
		for _, key in ipairs(keys) do
			local value = port.stored[key]
			if type(value) ~= "string" then value = Manifest.default_for(key) end
			values[key] = value
		end
		return values, render(port)
	end
	function port.set(key, value)
		port.writes[#port.writes + 1] = { key, value }
		if port.during_write then port.during_write() end
		return port.accept
	end
	add_batch_writers(port)
	function port.mark_config_read(document, key, mark, accepts)
		if document[key] ~= nil and accepts(document[key]) then mark(key) end
	end
	function port.source() return render(port) end
	return port
end

return M
