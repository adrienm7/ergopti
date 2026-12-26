--- tests/unit/onboarding/accessibility/test_accessibility_adapter_edges_mutation.lua

--- ==============================================================================
--- MODULE: Accessibility Adapters, Unusual Native Answers
--- DESCRIPTION:
--- Hands the permission and copy adapters the answers a healthy Mac never gives:
--- an application whose pid is not a method, an unreadable process table and a
--- copy whose name is an ordinary word.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "onboarding.adapters.accessibility_permission", "onboarding.adapters.accessibility_copies" }

--- Runs body against the permission adapter loaded over a native surface.
local function with_permission(native, body)
	helpers.with_fresh_modules(MODULES, function()
		local saved = rawget(_G, "hs")
		_G.hs = native
		local ok, err = xpcall(function()
			body(require("onboarding.adapters.accessibility_permission"))
		end, debug.traceback)
		_G.hs = saved
		if not ok then error(err, 0) end
	end)
end

helpers.describe("accessibility permission over unusual native answers", function()
	helpers.it("takes a pid only from a method of the frontmost application", function()
		local app = { pid = setmetatable({}, { __call = function() return 5 end }) }
		with_permission({ application = { frontmostApplication = function() return app end } }, function(Permission)
			helpers.assert_nil(Permission.frontmost_pid())
		end)
	end)

	helpers.it("asks an unknown pid without reading this process", function()
		local unreadable = setmetatable({}, { __index = function() error("process table unreadable", 0) end })
		with_permission({ processInfo = unreadable }, function(Permission)
			helpers.assert_eq(Permission.is_askable(nil), true)
		end)
	end)
end)

helpers.describe("accessibility copies probe lines", function()
	helpers.it("keeps every printed name, an ordinary word included", function()
		helpers.with_fresh_modules(MODULES, function()
			local Copies = require("onboarding.adapters.accessibility_copies")
			helpers.assert_eq(Copies.parse("mutated\n\n/Applications/A.app\nmutated\n"),
				{ "/Applications/A.app", "mutated" })
		end)
	end)
end)
