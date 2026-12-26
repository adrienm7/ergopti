--- tests/unit/diagnostics/adapters/field_check_ports/test_field_check_ports_edges.lua

--- ==============================================================================
--- MODULE: Field Check Ports Edges
--- DESCRIPTION:
--- A refused deadline is named when the child cannot be retired, the PAC
--- download's bound and failure line, a short tap delay of the user's, the tag
--- of the ports' lines and the line blamed for a port declared twice.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_check_ports_fixture")

--- Fetches a PAC that answers `status`, returning the client's options and warnings.
local function fetch(status)
	local seen
	local tags = {}
	local logger = helpers.make_logger_stub()
	logger.warn = function(tag, format, ...) tags[#tags + 1] = tag .. ": " .. string.format(format, ...) end
	Fixture.with_ports({ ["core.logger.engine.logger"] = logger,
		["core.network.adapters.http_client"] = { new = function(options)
			seen = options
			return { get = function(_, _, callback) callback({ status = status, error = "refused" }) end }
		end } }, function(module)
		module.new().fetch_pac("http://proxy.invalid/pac", function() end)
	end)
	return seen, tags
end

helpers.describe("field check ports: PAC download", function()
	helpers.it("bounds the request at six seconds and names a transport failure", function()
		local options, warnings = fetch(0)
		helpers.assert_eq(options, { timeout_ms = 6000 })
		helpers.assert_eq(warnings, { "diagnostics.adapters.field_check_ports: PAC download failed: refused." })
	end)

	helpers.it("warns of nothing when the server answered", function()
		local _, warnings = fetch(1)
		helpers.assert_eq(warnings, {})
	end)
end)

helpers.describe("field check ports: a command without a deadline", function()
	helpers.it("names the refused deadline when the child will not stop", function()
		local errors = {}
		local logger = helpers.make_logger_stub()
		logger.error = function(_, format, ...) errors[#errors + 1] = string.format(format, ...) end
		Fixture.with_ports({ ["core.logger.engine.logger"] = logger,
			["core.events.timer_scheduler"] = {
				after = function() return {}, false end, cancel = function() return true end },
			["core.process.adapters.shell_runner"] = { spawn = function()
				return { isSettled = function() return false end, start = function() return true end,
					onSettled = function() return true end, terminate = function() return false end }
			end } }, function(module)
			module.exec("/usr/bin/tool", {}, 7, function() end)
		end)
		helpers.assert_eq(errors, { "Could not terminate the child after deadline unavailable." })
	end)
end)

helpers.describe("field check ports: tap delays", function()
	helpers.it("keeps a delay of one millisecond the user chose", function()
		Fixture.with_ports({
			["keyboard.engine"] = { get_enabled = function() return true end,
				get_tap_hold_timeout = function() return 200 end, get_tap_timeout = function() return 1 end,
				TAP_HOLD_KEYS = { { id = "caps", from = { key_code = "caps_lock" } } } },
			["keyboard.engine.runtime.generator"] = { last_tap_timeouts = function() return nil end },
			["keyboard.adapters.karabiner.ke_paths"] = { OWNED = "owned", STOCK = "stock",
				selected_runtime = function() return "stock" end, config_file_for = function() return "/k.json" end },
			["keyboard.adapters.karabiner.lease_contract"] = { MANAGED_TAG_LABEL = "tag" },
		}, function(module)
			local facts = module.new().tap_hold_threshold_facts()
			helpers.assert_eq(facts.expected.caps_lock.term_ms, 1)
		end)
	end)
end)

helpers.describe("field check ports: one owner per port", function()
	helpers.it("blames the caller of new() for a port declared twice", function()
		Fixture.with_ports({ ["diagnostics.adapters.field_probe_ports"] = {
			new = function() return { home = function() end } end } }, function(module)
			local expected
			local ok, err = pcall(function()
				expected = debug.getinfo(1, "l").currentline; module.new()
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err),
				"test_field_check_ports_edges.lua:" .. expected .. ": field check ports: duplicate port home")
		end)
	end)
end)
