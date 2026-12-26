--- tests/unit/diagnostics/adapters/test_runtime_owner_ports_update_offer.lua

--- ==============================================================================
--- MODULE: Component Update Offer Wiring
--- DESCRIPTION:
--- A start reads the postponed version under its own setting name, and an offer
--- leaves the owner's callback without any delay.
--- ==============================================================================

local helpers = require("tests.helpers")

local TARGET = "diagnostics.adapters.runtime_owner_ports"

--- Observes one refused component.
--- @param postponed string|nil The stored postponed version.
--- @return table seen { keys, delays, notices }
local function observed(postponed)
	local seen = { keys = {}, delays = {}, notices = 0 }
	local reasons = { NOT_INSTALLED = "not_installed", IDENTITY_REFUSED = "identity_refused" }
	local fakes = {
		["core.fs.adapters.file_system"] = {
			expand_path = function(path) return path end,
			exists = function() return false end,
			read = function() return '{"runtime":{"version":"9.9.9"}}' end,
		},
		["core.fs.adapters.storage"] = {
			get = function(key) seen.keys[#seen.keys + 1] = key; return postponed end,
			set = function() return true end,
		},
		["core.timing.engine.deferred_work"] = { after = function(delay) seen.delays[#seen.delays + 1] = delay; return true end },
		["keyboard.adapters.runtime.owner"] = { REASON = reasons },
		["keyboard.adapters.runtime.vhid"] = { REASON_ABSENT = "vhid_absent", REASON_NOT_ACTIVE = "vhid_inactive" },
		["core.lifecycle.engine.dev_source"] = { is_active = function() return false end },
		["core.logger.engine.logger"] = helpers.make_logger_stub(),
	}
	local names = { TARGET, "keyboard.engine.runtime.component_update" }
	for name in pairs(fakes) do names[#names + 1] = name end
	local getenv = os.getenv
	os.getenv = function() return nil end
	local ok, err = pcall(helpers.with_stub_scope, names, function()
		for name, fake in pairs(fakes) do package.loaded[name] = fake end
		package.loaded[TARGET] = nil
		package.loaded["keyboard.engine.runtime.component_update"] = nil
		local Ports = require(TARGET)
		Ports.block_notice = function() return function() seen.notices = seen.notices + 1 end end
		Ports.automatic_observer(function() end)("unavailable", reasons.IDENTITY_REFUSED)
	end)
	os.getenv = getenv
	if not ok then error(err, 0) end
	return seen
end

helpers.describe("component update offer wiring", function()
	helpers.it("offers at once, after reading the postponed version under its setting", function()
		local seen = observed(nil)
		helpers.assert_eq(seen, { keys = { "component_update_postponed" }, delays = { 0 }, notices = 0 })
	end)
end)
