--- tests/support/metrics/engine/vault_world.lua

--- ==============================================================================
--- MODULE: A Mac That Holds A Metrics Vault
--- DESCRIPTION:
--- The macOS vault over a disk in memory and a Keychain that counts what it is
--- asked. Both outlive a restart of the process, as they do on a real Mac.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local VAULT = "metrics.engine.privacy.vault"
local OWNERS = { VAULT, "core.logger.engine.logger", "core.fs.adapters.file_system",
	"core.process.adapters.shell_runner", "core.events.timer_scheduler" }

--- Keeps every formatted line as "level: text".
local function recording_logger(lines)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "info", "success", "warn", "error" }) do
		logger[level] = function(_, template, ...) table.insert(lines, level .. ": " .. template:format(...)) end
	end
	return logger
end

--- A disk in memory, where every folder exists.
local function memory_disk(files)
	return {
		read_with_status = function(path) return files[path], files[path] and "ok" or "absent" end,
		directory_status = function() return "present" end,
		write = function(path, text) files[path] = text; return true end,
	}
end

--- A Keychain that answers at once, unless it is silent or refuses.
--- questions and offers count the reads and the attempts to store a key.
local function counting_keychain()
	local keychain = { items = {}, questions = 0, offers = 0 }
	function keychain.decrypt_async(reference, answer)
		keychain.questions = keychain.questions + 1
		if keychain.silent then return end
		local held = keychain.items[reference]
		if keychain.refusal or not held then return answer(false, nil, keychain.refusal or "absent") end
		answer(true, held)
	end
	function keychain.encrypt_async(entry, hex, answer)
		keychain.offers = keychain.offers + 1
		if keychain.refusal then return answer(false, nil, keychain.refusal) end
		keychain.items["keychain:" .. entry] = hex
		answer(true, "keychain:" .. entry)
	end
	return keychain
end

--- Runs a scenario on a Mac with an empty disk and an empty Keychain.
--- @param scenario function fn(mac, Vault)
function M.run(scenario)
	helpers.with_fresh_modules(OWNERS, function()
		local mac = { files = {}, lines = {}, keychain = counting_keychain() }
		package.loaded["core.logger.engine.logger"] = recording_logger(mac.lines)
		package.loaded["core.fs.adapters.file_system"] = memory_disk(mac.files)
		package.loaded["core.process.adapters.shell_runner"] = { exec_checked = function() return "" end }
		package.loaded["core.events.timer_scheduler"] = { after = function() return {}, true end }
		local Vault = require(VAULT)
		Vault._set_keychain_for_test(mac.keychain, "/support")
		--- Opens the vault of this Mac; the last state and reason it settled on.
		function mac.open()
			local settled = {}
			Vault.open("/metrics", { attach_vault = function() end }, function(...) settled = { ... } end)
			return table.unpack(settled)
		end
		--- Asks for the device key; the answer and its reason.
		function mac.provision(asked)
			local answer = {}
			Vault.provision(function(...) answer = { ... } end, asked)
			return table.unpack(answer)
		end
		--- Creates a vault, then ends the process; the recovery code.
		function mac.vault_from_before()
			mac.open()
			mac.provision()
			local code = assert(Vault.keyring().create())
			Vault._reset_for_test()
			mac.keychain.questions, mac.keychain.offers = 0, 0
			return code
		end
		scenario(mac, Vault)
	end)
end

return M
