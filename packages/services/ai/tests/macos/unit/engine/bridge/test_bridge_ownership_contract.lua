--- tests/unit/ai/engine/bridge/test_bridge_ownership_contract.lua

--- ==============================================================================
--- MODULE: Bridge Ownership Contract
--- DESCRIPTION:
--- The bridge scenarios replace the surfaces around it by doubles. A function
--- renamed or removed in a real module would leave them green over a call that
--- fails for the user, so each double is held to its real module here.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bridge_ownership_fixture")

--- Loads the real module a port alias stands for.
--- @param alias string
--- @return table module
local function real_module(alias)
	local name = Fixture.PORTS[alias][1]
	package.loaded[name] = nil
	return helpers.load_with_stubs(name)
end

helpers.describe("AI bridge: the doubles match the modules they stand for", function()
	helpers.it("each port is a function of its real module", function()
		local missing = {}
		Fixture.isolated(function()
			-- The physical ledger needs a native file watcher; no port reads it.
			package.loaded["metrics.adapters.kc_bridge"] = { init = function() return true end }
			for _, port in pairs(Fixture.PORTS) do package.loaded[port[1]] = nil end
			for alias, port in pairs(Fixture.PORTS) do
				local real = real_module(alias)
				for key in pairs(port[2]) do
					if type(real[key]) ~= "function" then missing[#missing + 1] = alias .. "." .. key end
				end
			end
		end)
		table.sort(missing)
		helpers.assert_eq(missing, {})
	end)

	helpers.it("each setting the bridge forwards exists on its owner", function()
		local missing, asked = {}, 0
		Fixture.isolated(function()
			local owners = { engine = real_module("engine"), agent = real_module("agent") }
			Fixture.with_world(function(world)
				for owner, module in pairs(owners) do
					-- Whatever name the bridge asks its owner for must exist there.
					setmetatable(world[owner], { __index = function(_, key)
						asked = asked + 1
						if type(module[key]) ~= "function" then missing[#missing + 1] = owner .. "." .. key end
						return function() return true end
					end })
				end
				for name, setter in pairs(world.bridge) do
					if name:find("^set_llm_") or name:find("^set_preview_ai_") then setter(1) end
				end
			end)
		end)
		helpers.assert_eq(missing, {})
		helpers.assert_true(asked > 30, "the bridge forwards its settings: " .. asked)
	end)
end)
