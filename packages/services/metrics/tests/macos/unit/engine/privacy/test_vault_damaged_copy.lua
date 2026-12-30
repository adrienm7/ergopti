--- tests/unit/metrics/engine/privacy/test_vault_damaged_copy.lua

--- ==============================================================================
--- MODULE: A Damaged Copy Of The Vault File Is Reported (macOS)
--- DESCRIPTION:
--- This device keeps a copy of the vault file to survive a sync that loses it.
--- A damaged copy protects nothing: the log must say so, and the statistics
--- must still open from the file itself.
--- ==============================================================================

local helpers = require("tests.helpers")

local VAULT = "metrics.engine.privacy.vault"
local FILE, COPY = "/metrics/vault.key", "/support/metrics_vault_copy.key"
local OWNED = { VAULT, "core.logger.engine.logger", "core.fs.adapters.file_system", "core.events.timer_scheduler",
	"core.process.adapters.shell_runner" }
local KEYCHAIN = { decrypt_async = function(_, on_answer) on_answer(true, string.rep("6b", 32)) end }

--- Runs a case over an opened vault, its files and the warnings of the log.
local function with_vault(body)
	helpers.with_fresh_modules(OWNED, function()
		local files, warnings, logger = {}, {}, helpers.make_logger_stub()
		logger.warn = function(tag, text, ...) warnings[#warnings + 1] = tag .. " " .. text:format(...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.file_system"] = {
			read_with_status = function(path) return files[path], files[path] and "ok" or "absent" end,
			directory_status = function() return "present" end,
			write = function(path, text) files[path] = text; return true end,
		}
		package.loaded["core.process.adapters.shell_runner"] = { exec_checked = function() return "" end }
		package.loaded["core.events.timer_scheduler"] = { after = function() return {}, true end }
		local Vault = require(VAULT)
		Vault._set_keychain_for_test(KEYCHAIN, "/support")
		Vault.open("/metrics", { attach_vault = function() end }, function() end)
		Vault.provision(function(ok) helpers.assert_eq(ok, true) end)
		body(Vault, files, warnings)
	end)
end

helpers.describe("this device's damaged copy of the vault file", function()
	helpers.it("is reported and replaced, and the statistics still open", function()
		with_vault(function(vault, files, warnings)
			helpers.assert_eq(type(vault.keyring().create()), "string")
			files[COPY] = "damaged"
			local states = {}
			local function reopened(state) states[#states + 1] = state end
			vault.reload(reopened, true)
			vault.reload(reopened, true)
			helpers.assert_eq(states, { "unlocked", "unlocked" })
			helpers.assert_eq(files[COPY], files[FILE])
			helpers.assert_eq(warnings, { VAULT .. " This device's copy of the vault file is unusable (unknown-format)." })
		end)
	end)
end)
