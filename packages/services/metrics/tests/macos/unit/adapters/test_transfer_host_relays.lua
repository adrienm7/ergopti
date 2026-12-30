--- tests/unit/metrics/adapters/test_transfer_host_relays.lua

--- ==============================================================================
--- MODULE: What The Transfer Host Passes On (macOS)
--- DESCRIPTION:
--- The shared transfer service speaks through its host. A refused copy that
--- never reaches the log leaves no trace of why, and a request to read the
--- Keychain again that goes nowhere leaves the statistics locked.
--- ==============================================================================

local helpers = require("tests.helpers")

local HOST, VAULT = "metrics.adapters.transfer_host", "metrics.engine.privacy.vault"
local LOGGER, SERVICE = "core.logger.engine.logger", "metrics.engine.transfer.transfer_service"

--- Hands the body the ports the host gives the service.
local function with_ports(body)
	helpers.with_fresh_modules({ HOST, VAULT, LOGGER, SERVICE }, function()
		local world, build = { warnings = {}, reloads = {} }, nil
		local logger = helpers.make_logger_stub()
		logger.warn = function(_, message, ...) world.warnings[#world.warnings + 1] = string.format(message, ...) end
		package.loaded[LOGGER] = logger
		package.loaded[SERVICE] = { owner = function(given) build = given; return {} end }
		package.loaded[VAULT] = { reload = function(on_done, asked)
			world.reloads[#world.reloads + 1] = asked
			on_done("locked", "the Keychain refused the device key")
		end }
		helpers.load_with_stubs(HOST)
		body(build(function() end), world)
	end)
end

helpers.describe("the transfer host", function()
	helpers.it("logs what the service reports as a warning, whatever its text holds", function()
		with_ports(function(ports, world)
			ports.log("Statistics copy refused: disk 100% full.")
			helpers.assert_eq(world.warnings, { "Statistics copy refused: disk 100% full." })
		end)
	end)

	helpers.it("reads the Keychain again, says who asked, and answers what the vault said", function()
		with_ports(function(ports, world)
			local answers = {}
			for _, asked in ipairs({ true, false }) do
				ports.reload(function(...) answers[#answers + 1] = { ... } end, asked)
			end
			local locked = { "locked", "the Keychain refused the device key" }
			helpers.assert_eq({ world.reloads, answers }, { { true, false }, { locked, locked } })
		end)
	end)
end)
