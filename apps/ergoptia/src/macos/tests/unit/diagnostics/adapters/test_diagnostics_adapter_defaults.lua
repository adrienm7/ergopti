--- tests/unit/diagnostics/adapters/test_diagnostics_adapter_defaults.lua

--- ==============================================================================
--- MODULE: Diagnostics Adapters — defaults and failure paths
--- DESCRIPTION:
--- A fatal report raised without test seams, a PAC answer with no status, a
--- ledger scan that raises and the tag of the install journal's warning.
--- ==============================================================================

local helpers = require("tests.helpers")
local PortsFixture = require("tests.support.diagnostics.field_check_ports_fixture")
local Ledger = require("tests.support.diagnostics.foreign_ledger_reader")
local Runtime = require("tests.support.diagnostics.runtime_owner_ports_fixture")

helpers.describe("fatal reporter: production call without seams", function()
	helpers.it("writes the fallback log when no seam table is given", function()
		helpers.with_fresh_modules({ "core.logger.engine.logger", "core.logger.adapters.boot_journal",
			"diagnostics.adapters.boot_fatal" }, function()
			local logger = helpers.make_logger_stub()
			logger.FALLBACK_BOOT_LOG_FILE = "/default/boot_journal.log"
			logger.redact_message = function(text) return text end
			package.loaded["core.logger.engine.logger"] = logger
			local Fatal = require("diagnostics.adapters.boot_fatal")
			local native_open, native_getenv = io.open, os.getenv
			local opened = {}
			io.open = function(path)
				opened[#opened + 1] = path
				local function ok() return true end
				return { write = ok, flush = ok, close = ok }
			end
			os.getenv = function() return nil end
			local ran, notified = pcall(Fatal.report, "stage", "detail", "message")
			io.open, os.getenv = native_open, native_getenv
			helpers.assert_eq({ ran, notified }, { true, false })
			helpers.assert_eq(opened, { "/default/boot_journal.log" })
		end)
	end)
end)

helpers.describe("field check ports: PAC answer without a status", function()
	helpers.it("warns of a failed download when the transport gives no status", function()
		PortsFixture.with_ports({ ["core.network.adapters.http_client"] = { new = function()
			return { get = function(_, _, callback) callback({ error = "refused" }) end }
		end } }, function(module, world)
			module.new().fetch_pac("http://proxy.invalid/pac", function() end)
			helpers.assert_eq(world.warnings, { "PAC download failed: refused." })
		end)
	end)
end)

helpers.describe("foreign ledger snapshot: a scan that raises", function()
	helpers.it("names the framing stage, not the digest stage", function()
		Ledger.with("a\nCOMMIT;\n", function(adapter)
			local reader = adapter.open("/ledger", 10, 0)
			-- A scanner that lost its state makes the framing of the read raise.
			reader.scanner = {}
			helpers.assert_eq({ adapter.advance(reader) }, { "failed", "framing" })
		end)
	end)
end)

helpers.describe("owned runtime ports: log tag", function()
	helpers.it("tags the unreadable journal warning with the module's tag", function()
		local logger, tags = helpers.make_logger_stub(), {}
		logger.warn = function(tag) tags[#tags + 1] = tag end
		Runtime.with_module({ fakes = { ["core.logger.engine.logger"] = logger } }, function(module, world)
			world.files["/home/u/art/journal"] = "garbage"
			helpers.assert_nil(module.install_journal().read())
			helpers.assert_eq(tags, { "remap.runtime_owner_ports" })
		end)
	end)
end)
