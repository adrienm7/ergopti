--- tests/meta/architecture/test_healthcheck_adapter_specs_resolve.lua

--- ==============================================================================
--- MODULE: Healthcheck Adapter Specs Resolve Meta-Test
--- DESCRIPTION:
--- Every ADAPTER_SPECS id of the healthcheck is a require path; each one must
--- resolve through the package path the app builds and expose its contract.
---
--- ROOT CAUSE ENCODED:
--- The structure migration moved the one-shot Shift adapter to
--- keyboard/adapters/one_shot_shift.lua, but the healthcheck still named it
--- "tap_hold.one_shot_shift". v1.1.5 logged "Adapter 'tap_hold.one_shot_shift'
--- could not be loaded" at every start, and no test noticed because the only
--- spec test parsed the updater adapters alone. This test reads every id of the
--- spec table, so the next moved module fails here instead of on a Mac.
--- ==============================================================================

local helpers = require("tests.helpers")

local HEALTHCHECK_CORE = "diagnostics.ui.healthcheck.core"

--- The production search path: init.lua puts the shared tree before the
--- driver root, which Hammerspoon already searches; no test folder is on it.
--- @return string
local function production_path()
	local driver_root = helpers.driver_root():gsub("/$", "")
	local shared_root = (driver_root:match("^(.*)/[^/]+$") or driver_root) .. "/_shared"
	return table.concat({
		shared_root .. "/?.lua", shared_root .. "/?/init.lua",
		driver_root .. "/?.lua", driver_root .. "/?/init.lua",
	}, ";")
end

--- Every { id, contract } entry of the ADAPTER_SPECS literal, in source order.
--- @param source string The healthcheck core source.
--- @return table
local function read_specs(source)
	local block = assert(source:match("\nlocal ADAPTER_SPECS = (%b{})"), "ADAPTER_SPECS literal not found")
	local specs = {}
	for entry in block:sub(2, -2):gmatch("%b{}") do
		local id = entry:match('id%s*=%s*"([^"]+)"')
		local contract_block = entry:match("contract%s*=%s*(%b{})")
		assert(id and contract_block, "an ADAPTER_SPECS entry lacks its id or contract: " .. entry)
		local contract = {}
		for method in contract_block:gmatch('"([^"]+)"') do contract[#contract + 1] = method end
		specs[#specs + 1] = { id = id, contract = contract }
	end
	return specs
end

--- Lets require("hs.<name>") return the stub's module, as Hammerspoon's own
--- loader does, while the specs load; restores the previous preloaders.
--- @param fn function
local function with_hs_submodules(fn)
	local saved = {}
	for name, value in pairs(_G.hs) do
		local module_name = "hs." .. name
		if type(value) == "table" and package.loaded[module_name] == nil then
			saved[module_name] = package.preload[module_name] or false
			package.preload[module_name] = function() return value end
		end
	end
	local ok, err = pcall(fn)
	for module_name, previous in pairs(saved) do
		package.preload[module_name] = previous or nil
	end
	if not ok then error(err, 0) end
end

helpers.describe("meta: every healthcheck adapter spec resolves to a real module", function()
	local source = helpers.read_module_source(HEALTHCHECK_CORE)
	helpers.assert_true(type(source) == "string", "cannot read the module " .. HEALTHCHECK_CORE)
	local specs = read_specs(source)
	local search = production_path()

	helpers.it("reads the whole spec table", function()
		helpers.assert_true(#specs >= 40, "expected the full ADAPTER_SPECS table, got " .. #specs .. " entries")
	end)

	for _, spec in ipairs(specs) do
		helpers.it(spec.id .. " resolves on the production package path and keeps its contract", function()
			local file, err = package.searchpath(spec.id, search)
			helpers.assert_true(file ~= nil,
				string.format("ADAPTER_SPECS names '%s', which the app cannot require (moved module?): %s",
					spec.id, tostring(err)))
			local loaded, mod
			with_hs_submodules(function() loaded, mod = pcall(require, spec.id) end)
			helpers.assert_true(loaded and type(mod) == "table",
				string.format("'%s' must load: %s", spec.id, tostring(mod)))
			for _, method in ipairs(spec.contract) do
				helpers.assert_true(type(mod[method]) == "function",
					string.format("'%s' must expose its contract method '%s'", spec.id, method))
			end
		end)
	end
end)
