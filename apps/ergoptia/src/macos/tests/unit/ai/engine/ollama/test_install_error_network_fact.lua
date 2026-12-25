--- tests/unit/ai/engine/ollama/test_install_error_network_fact.lua

--- ==============================================================================
--- MODULE: Managed Ollama Install Network Fact Tests
--- DESCRIPTION:
--- Drives ai/engine/ollama/install_error_messages.lua directly: whether a
--- failed download's network fact proves the network missing, what an
--- unclassifiable fact logs, and what an unreadable shared data file raises.
---
--- ROOT CAUSE ENCODED:
--- A missing network is no fault (maintainer report 2026-12-18): only a proven
--- offline fact may calm the log, and a classifier that raises proves nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Runs a scenario over a fresh module, restoring every replaced module.
--- @param scenario function Receives (Messages, logger, lines).
local function with_messages(scenario)
	helpers.with_fresh_modules({ "ai.engine.ollama.install_error_messages",
		"core.network.engine.managed_http_protocol", "core.fs.engine.paths" }, function()
		local lines = {}
		local logger = { error = function(tag, template, ...)
			lines[#lines + 1] = { tag = tag, text = string.format(template, ...) }
		end }
		scenario(require("ai.engine.ollama.install_error_messages"), logger, lines)
	end)
end

helpers.describe("Managed Ollama install network fact", function()
	helpers.it("calls the network missing only for a fact that proves it offline", function()
		with_messages(function(Messages, logger, lines)
			helpers.assert_eq(Messages.network_is_missing("native:offline", logger, "tag"), true)
			helpers.assert_eq(Messages.network_is_missing("native:certificate", logger, "tag"), false)
			helpers.assert_eq(Messages.network_is_missing("native:unheard_of", logger, "tag"), false)
			helpers.assert_eq(Messages.network_is_missing("", logger, "tag"), false)
			helpers.assert_eq(Messages.network_is_missing(nil, logger, "tag"), false)
			helpers.assert_eq(#lines, 0, "a classified or absent fact is no error")
		end)
	end)

	helpers.it("logs a fact it cannot classify under the caller's tag and proves nothing", function()
		with_messages(function(Messages, logger, lines)
			package.loaded["core.network.engine.managed_http_protocol"] = {
				fact_receipt = function() error("contract broken") end,
			}
			helpers.assert_eq(Messages.network_is_missing("native:offline", logger, "caller.tag"), false)
			helpers.assert_eq(#lines, 1)
			helpers.assert_eq(lines[1].tag, "caller.tag")
			helpers.assert_contains(lines[1].text, "native:offline")
			helpers.assert_contains(lines[1].text, "contract broken")
		end)
	end)

	helpers.it("ignores a fact that is not a string", function()
		with_messages(function(Messages)
			package.loaded["core.network.engine.managed_http_protocol"] = {
				fact_receipt = function() error("a non-string fact must never reach the contract") end,
			}
			helpers.assert_nil(Messages.network_report(60))
			helpers.assert_nil(Messages.network_report(""))
		end)
	end)

	helpers.it("reads the managed-network contract once for every later fact", function()
		with_messages(function(Messages)
			local Paths = require("core.fs.engine.paths")
			local asked = 0
			package.loaded["core.fs.engine.paths"] = { shared = function(relative)
				asked = asked + 1
				return Paths.shared(relative)
			end }
			helpers.assert_eq(Messages.network_report("native:offline").kind, "offline")
			local after_first = asked
			helpers.assert_true(after_first > 0, "the first fact reads the contract")
			helpers.assert_eq(Messages.network_report("native:certificate").kind, "error")
			helpers.assert_eq(asked, after_first)
		end)
	end)

	helpers.it("answers the key then the class of an install evidence line", function()
		with_messages(function(Messages)
			local key, class = Messages.for_evidence("phase=install reason=install_disk_full")
			helpers.assert_eq(key, "ollama.install_error.disk_full")
			helpers.assert_eq(class, "disk_full")
		end)
	end)

	helpers.it("raises with the system's reason when the shared data file cannot be opened", function()
		with_messages(function(Messages)
			package.loaded["core.fs.engine.paths"] = {
				shared = function() return "/nonexistent-ergopti/ollama_install_errors.json" end,
			}
			local ok, err = pcall(Messages.for_evidence, "phase=download reason=connect")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "No such file or directory")
		end)
	end)
end)
