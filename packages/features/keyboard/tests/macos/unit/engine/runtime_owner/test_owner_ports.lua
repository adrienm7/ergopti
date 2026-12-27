--- tests/unit/keyboard/engine/runtime_owner/test_owner_ports.lua

--- ==============================================================================
--- MODULE: Owned Runtime Owner Ports
--- DESCRIPTION:
--- Which ports keyboard/adapters/runtime/owner_ports.lua requires, how it names the
--- missing one, and which ones may be left out.
---
--- ROOT CAUSE ENCODED: a port noticed missing only when it is called would stop an
--- admission half way; it is named before anything is bound.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.runtime_owner_fixture")
local Scope = require("tests.support.keyboard.engine.runtime_scope")

local REQUIRED = {
	{ "fs", "exists" }, { "fs", "expand" }, { "launchd", "loaded" }, { "system_extensions", "listing" },
	{ "coexistence", "detect" }, { "artifact", "pinned" }, { "capture", "start" }, { "capture", "stop" },
	{ "capture", "status" }, { "capture", "on_lost" }, { "timer", "after" }, { "timer", "cancel" },
}
local OPTIONAL = { { "coexistence", "close" }, { "artifact", "fetch" }, { "artifact", "installed_matches" } }

--- Validates ports; an accepted table raises nothing.
--- @param ports any Candidate.
local function validate(ports) require("keyboard.adapters.runtime.owner_ports").validate(ports) end

--- A table that answers calls: callable, yet not a port function.
--- @return table callable
local function callable() return setmetatable({}, { __call = function() end }) end

helpers.describe("owned runtime owner: its ports", function()
	Scope.it("names each function that is missing or is not one", function()
		for _, port in ipairs(REQUIRED) do
			for _, wrong in ipairs({ false, callable() }) do
				local ports = Fixture.new_world().ports
				ports[port[1]][port[2]] = wrong or nil
				Scope.raises("Missing owned runtime port: " .. port[1] .. "." .. port[2], function() validate(ports) end)
			end
		end
	end)

	Scope.it("names each group that is missing", function()
		for _, port in ipairs(REQUIRED) do
			local ports = Fixture.new_world().ports
			ports[port[1]] = nil
			Scope.raises("Missing owned runtime port group: " .. port[1], function() validate(ports) end)
		end
		Scope.raises("Missing owned runtime ports", function() validate(nil) end)
		Scope.raises("Missing owned runtime ports", function() validate("text") end)
	end)

	Scope.it("does without the optional ports, and names one that is not a function", function()
		for _, port in ipairs(OPTIONAL) do
			local ports = Fixture.new_world().ports
			ports[port[1]][port[2]] = function() end
			validate(ports)
			ports[port[1]][port[2]] = nil
			validate(ports)
			ports[port[1]][port[2]] = callable()
			Scope.raises("Invalid owned runtime port: " .. port[1] .. "." .. port[2], function() validate(ports) end)
		end
		local ports = Fixture.new_world().ports
		ports.observer = nil
		validate(ports)
		ports.observer = callable()
		Scope.raises("Invalid owned runtime observer", function() validate(ports) end)
	end)
end)
