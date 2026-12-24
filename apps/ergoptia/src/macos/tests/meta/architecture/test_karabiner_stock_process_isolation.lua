--- tests/meta/architecture/test_karabiner_stock_process_isolation.lua

--- ==============================================================================
--- MODULE: Karabiner Stock Process Isolation Guard
--- DESCRIPTION:
--- Prevents Ergopti from controlling any official Karabiner process or treating
--- process identity as proof of ownership.
--- Karabiner's UI, Core Service, grabber, console server, session monitor,
--- watchers, updater, icon switcher and VirtualHID helpers are shared with the user's personal rules;
--- process identity therefore cannot establish Ergopti ownership.
---
--- FEATURES & RATIONALE:
--- 1. Whole-driver scope catches sibling kill, launch and probe paths instead of
---    protecting only the shutdown site where the defect was first observed.
--- 2. Command-shape checks leave read-only probes available while rejecting
---    launches and destructive commands, with no exception: nothing in the driver
---    opens the user's Karabiner-Elements.
--- 3. The source-size floor makes an empty production scan fail loudly.
--- 4. Narrow constant folding catches stock-family and destructive executable
---    names assembled inline or through aliases without evaluating dynamics.
--- ==============================================================================

local helpers = require("tests.helpers")
local RuntimeSources = require("tests.support.runtime_source_inventory")





-- ==============================================
-- ==============================================
-- ======= 1/ Stock Process Control Guard =======
-- ==============================================
-- ==============================================

--- Reads each executable/runtime translation unit separately. Keeping file
--- boundaries prevents a harmless Karabiner probe in one module from tainting
--- an unrelated Dock/Ollama kill in the next concatenated module.
--- @return table units Production { path, body } records.
--- @return table unreadable Enumerated runtime paths that could not be opened.
local function read_runtime_units()
	return RuntimeSources.read(helpers.driver_root())
end

local syntax = require("tests.support.karabiner_isolation.syntax")
local detector = require("tests.support.karabiner_isolation.detector")
local find_offenders = detector.find_offenders
local generated_swift_identifiers = syntax.generated_swift_identifiers
local fold_generated_identifiers = syntax.fold_generated_identifiers

helpers.describe("Karabiner isolation: runtime", function()
	helpers.it("stock-process isolation: contains no kill, launchd mutation, auto-launch or ownership path", function()
		local lua_source = helpers.read_driver_source()
		local units, unreadable = read_runtime_units()
		helpers.assert_true(type(lua_source) == "string" and #lua_source > 100000,
			"the production scan must cover the whole macOS driver")
		helpers.assert_true(#units > 100,
			"the per-translation-unit runtime scan must not be empty or narrowly scoped")
		helpers.assert_eq(#unreadable, 0,
			"every enumerated runtime source must be readable; missing: " .. table.concat(unreadable, ", "))
		local runtime_source = {}
		for _, unit in ipairs(units) do runtime_source[#runtime_source + 1] = unit.body end
		local all_runtime_source = table.concat(runtime_source, "\n")
		helpers.assert_true(all_runtime_source:find("enum KarabinerLeaseWorker", 1, true) ~= nil,
			"the runtime scan must include the native Swift lease worker, not only Lua")
		helpers.assert_true(all_runtime_source:find("karabiner_lease_watchdog.sh", 1, true) == nil,
			"the retired shell watchdog must not remain in production runtime sources")

		local identifier_values
		for _, unit in ipairs(units) do
			if unit.path:gsub("\\", "/"):match("/launcher/Sources/ErgoptiPlus/Identifiers%.generated%.swift$") then
				assert(identifier_values == nil, "the generated Swift identifiers must be one unit")
				identifier_values = generated_swift_identifiers(unit.body)
			end
		end
		helpers.assert_true(identifier_values ~= nil,
			"the runtime scan must include the launcher's generated Swift identifiers")

		local offenders = {}
		local folded_swift_units = 0
		for _, unit in ipairs(units) do
			local guarded_body = unit.body
			local normalized_path = unit.path:gsub("\\", "/")
			-- Swift names its owned labels through the generated enum; judge the
			-- value each reference holds, as the launcher does at run time.
			if normalized_path:match("%.swift$") then
				local folded = fold_generated_identifiers(guarded_body, identifier_values)
				if folded ~= guarded_body then folded_swift_units = folded_swift_units + 1 end
				guarded_body = folded
			end
			for _, label in ipairs(find_offenders(guarded_body)) do
				offenders[#offenders + 1] = unit.path .. ": " .. label
			end
		end
		helpers.assert_true(folded_swift_units > 0,
			"the launcher's generated identifier references must be folded before the scan")
		helpers.assert_eq(#offenders, 0,
			"Ergopti may revoke only its exact lease/watchdog; official Karabiner "
				.. "processes are shared with personal rules and must never be killed, "
				.. "auto-launched, launchd-mutated or claimed by process identity. Found: "
				.. table.concat(offenders, ", "))
	end)

end)
