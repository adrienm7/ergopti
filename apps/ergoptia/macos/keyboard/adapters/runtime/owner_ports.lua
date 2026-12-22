--- keyboard/adapters/runtime/owner_ports.lua

--- ==============================================================================
--- MODULE: Owned Runtime Ports
--- DESCRIPTION:
--- The ports the owned runtime owner (owner.lua, init) needs and may be given,
--- checked before the owner binds them.
--- ==============================================================================

local M = {}

local PORT_FUNCTIONS = {
	fs = { "exists", "expand" },
	launchd = { "loaded" },
	system_extensions = { "listing" },
	coexistence = { "detect" },
	artifact = { "pinned" },
	capture = { "start", "stop", "status", "on_lost" },
	timer = { "after", "cancel" },
}

--- Checks that every required port function exists.
--- @param candidate table Ports table.
function M.validate(candidate)
	assert(type(candidate) == "table", "Missing owned runtime ports")
	for group, names in pairs(PORT_FUNCTIONS) do
		assert(type(candidate[group]) == "table", "Missing owned runtime port group: " .. group)
		for _, name in ipairs(names) do
			assert(type(candidate[group][name]) == "function", "Missing owned runtime port: " .. group .. "." .. name)
		end
	end
	assert(candidate.coexistence.close == nil or type(candidate.coexistence.close) == "function",
		"Invalid owned runtime port: coexistence.close")
	assert(candidate.artifact.fetch == nil or type(candidate.artifact.fetch) == "function",
		"Invalid owned runtime port: artifact.fetch")
	assert(candidate.artifact.installed_matches == nil or type(candidate.artifact.installed_matches) == "function",
		"Invalid owned runtime port: artifact.installed_matches")
	assert(candidate.observer == nil or type(candidate.observer) == "function", "Invalid owned runtime observer")
end

return M
