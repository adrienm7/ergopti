--- tests/unit/diagnostics/adapters/test_runtime_owner_ports_journal_read.lua

--- ==============================================================================
--- MODULE: Owned Runtime Install Journal Read-Back
--- DESCRIPTION:
--- A written record reads back with its attempt count and outcome. `cond and
--- text:match(...)` kept only the first capture, so every record was unreadable.
--- ==============================================================================

local helpers = require("tests.helpers")

local TARGET = "diagnostics.adapters.runtime_owner_ports"

helpers.describe("install journal: a written record", function()
	helpers.it("reads back its count and outcome, with or without the newline", function()
		local text
		local fakes = {
			["core.fs.adapters.file_system"] = {
				expand_path = function(path) return path end,
				exists = function() return true end,
				read = function() return text end,
			},
			["keyboard.adapters.karabiner.ke_paths"] = { OWNED = { INSTALL_JOURNAL = "/j" } },
			["ai.ui.owned_runtime_install"] = { OUTCOME = { FAILED = "failed" } },
			["core.logger.engine.logger"] = helpers.make_logger_stub(),
		}
		local names = { TARGET }
		for name in pairs(fakes) do names[#names + 1] = name end
		helpers.with_stub_scope(names, function()
			for name, fake in pairs(fakes) do package.loaded[name] = fake end
			local journal = require(TARGET).install_journal()
			for _, stored in ipairs({ "12|failed\n", "12|failed" }) do
				text = stored
				helpers.assert_eq(journal.read(), { count = 12, outcome = "failed" })
			end
		end)
	end)
end)
