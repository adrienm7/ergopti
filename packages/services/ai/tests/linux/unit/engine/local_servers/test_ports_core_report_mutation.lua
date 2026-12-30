--- tests/unit/ai/engine/local_servers/test_ports_core_report_mutation.lua

--- ==============================================================================
--- MODULE: Attached Address Flags
--- DESCRIPTION:
--- The attached form of an address flag.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("local port readings", function()
	helpers.it("reads an address attached to its flag", function()
		local Ports = require("ai.engine.local_servers.ports_core")
		local descriptor = assert(Ports.descriptor("srv", { process_names = { "srv" }, address_flags = { "--address" } }))
		local found = Ports.resolve("srv", descriptor, "http://127.0.0.1:1234/v1",
			{ { pid = 1, command = "srv --address=127.0.0.1:5002" } }, { os = "linux", home = "/home/u" })
		helpers.assert_eq(found.port, 5002)
	end)

	helpers.it("reads an address attached to a flag of one letter", function()
		local Ports = require("ai.engine.local_servers.ports_core")
		local descriptor = assert(Ports.descriptor("srv", { process_names = { "srv" }, address_flags = { "b" } }))
		local found = Ports.resolve("srv", descriptor, "http://127.0.0.1:1234/v1",
			{ { pid = 1, command = "srv b=127.0.0.1:5002" } }, { os = "linux", home = "/home/u" })
		helpers.assert_eq(found.port, 5002)
	end)
end)
