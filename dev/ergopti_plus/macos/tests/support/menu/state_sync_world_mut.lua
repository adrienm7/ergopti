--- tests/support/menu/state_sync_world_mut.lua

--- ==============================================================================
--- MODULE: Menu State Sync World
--- DESCRIPTION:
--- Fills the state sync fixture with owners exposing only the methods a test
--- names, and states the failure record and log line one refused step leaves.
--- ==============================================================================

local M = {}

--- Gives the sync a typing engine. Every sync sends the model to it, so that
--- method always exists; the fixture leaves its empty call out of `lines()`.
--- @param f table State sync fixture.
--- @param names table Extra method names.
--- @param fields table|nil Plain fields of the owner.
--- @return table keymap
function M.keymap(f, names, fields)
	local owner = f.owner("keymap", names, fields)
	owner.set_llm_model = f.method("keymap.set_llm_model")
	f.deps.keymap = owner
	return owner
end

--- The record of one refused step.
--- @param feature string
--- @param step string
--- @param detail string
--- @return table failure
function M.failure(feature, step, detail)
	return { feature = feature, step = step, detail = detail }
end

--- The log line of one refused step.
--- @param feature string
--- @param step string
--- @param detail string
--- @return string line
function M.refused(feature, step, detail)
	return "error menu_state: sync_state_to_modules: feature '" .. feature .. "' was not fully applied: "
		.. step .. " did not commit — " .. detail .. "."
end

--- The log line of one demoted feature.
--- @param feature string
--- @param posture string ON or OFF.
--- @param reason string
--- @return string line
function M.demoted(feature, posture, reason)
	return "error menu_state: Feature '" .. feature .. "' is " .. posture .. " for this session because "
		.. reason .. "; config.toml keeps its saved value."
end

--- The log line of one step whose outcome is unknown.
--- @param feature string
--- @param step string
--- @param detail string
--- @return string line
function M.unknown(feature, step, detail)
	return "error menu_state: Feature '" .. feature .. "' runtime posture is unknown after "
		.. step .. " — " .. detail .. "."
end

--- Sorts a transcript whose order follows a table's keys and is no contract.
--- @param lines table
--- @return table lines
function M.sorted(lines)
	table.sort(lines)
	return lines
end

return M
