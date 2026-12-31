--- common/tests/lua/metrics/transfer/vault_transfer_contract.lua

--- ==============================================================================
--- MODULE: Metrics Vault Transfer Failures Contract
--- DESCRIPTION:
--- Fails each thing the vault's part of a transfer depends on (the vault file,
--- the key store, the random source, the write) and checks that the reason
--- reaches the caller and that this computer's vault is as it was.
--- tests/lua/backup/backup_job_contract.lua covers the transfer that goes well.
--- ==============================================================================

local M = {}

local Quick = require("tests.lua.metrics.vault_quick")

-- Set by register().
local helpers, env, Keyring, digest

--- One computer whose ports a case can break after its vault exists.
local function computer()
	local machine = { store = {}, shared = {}, breaks = {}, warnings = {} }
	local breaks = machine.breaks
	machine.keyring = Keyring.new({
		digest = digest, aes_encrypt = env.aes.encrypt, aes_decrypt = env.aes.decrypt,
		random = function(count)
			if breaks.random == 0 then return nil end
			if breaks.random then breaks.random = breaks.random - 1 end
			return env.random(count)
		end,
		store_get = function()
			if breaks.store_once then
				local reason = breaks.store_once
				breaks.store_once = nil
				return nil, reason
			end
			if breaks.store then return nil, breaks.store end
			return machine.store.key
		end,
		store_put = function(_, raw)
			if breaks.put then return nil, breaks.put end
			machine.store.key = raw
			return true
		end,
		read_file = function()
			if breaks.read then return false, breaks.read end
			return machine.shared.text
		end,
		write_file = function(text)
			if breaks.write then return nil, breaks.write end
			machine.shared.text = text
			return true
		end,
		read_copy = function() return machine.store.copy end,
		write_copy = function(text) machine.store.copy = text return true end,
		warn = function(message) machine.warnings[#machine.warnings + 1] = message end,
	})
	machine.keyring.load()
	return machine
end

--- The vault part of another computer's transfer, and that computer's code.
local function travelling()
	local old = computer()
	local code = assert(old.keyring.create())
	return assert(old.keyring.transfer_vault()), code
end

local function export_cases()
	helpers.it("(vault-transfer) exports no vault when the file no longer holds the open key", function()
		Quick.run(function()
			local here, other = computer(), computer()
			assert(here.keyring.create())
			assert(other.keyring.create())
			here.breaks.read = "disk-gone"
			helpers.assert_eq({ here.keyring.transfer_vault() }, { nil, "disk-gone" })
			here.breaks.read = nil
			here.shared.text = other.shared.text
			helpers.assert_eq({ here.keyring.transfer_vault() }, { nil, "key-mismatch" })
		end)
	end)
end

--- What breaks while a transferred key joins the vault this computer has.
local JOINS = {
	{ "disk-gone", { read = "disk-gone" } },
	{ "store-refused", { store = "store-refused" } },
	-- A key store that answers again at once must not hide the first refusal.
	{ "store-busy", { store_once = "store-busy" } },
	{ "random-failed", { random = 0 } },
	-- The transferred file takes its device line, then sealing the former key fails.
	{ "random-failed", { random = 1 } },
	{ "disk-full", { write = "disk-full" } },
}

local function join_cases()
	helpers.it("(vault-transfer) says why a transferred key could not join this computer's vault", function()
		Quick.run(function()
			local text, code = travelling()
			for index, case in ipairs(JOINS) do
				local here = computer()
				assert(here.keyring.create())
				local transfer = assert(here.keyring.open_transfer(text, code))
				local before, id = here.shared.text, select(2, here.keyring.active())
				for name, value in pairs(case[2]) do here.breaks[name] = value end
				helpers.assert_eq({ transfer.adopt() }, { nil, case[1] }, tostring(index))
				helpers.assert_eq(here.shared.text, before, index .. ": the vault file is as it was")
				helpers.assert_eq(select(2, here.keyring.active()), id, tostring(index))
			end
		end)
	end)

	helpers.it("(vault-transfer) joins it with a new device key when this one was lost", function()
		Quick.run(function()
			local text, code = travelling()
			local here = computer()
			assert(here.keyring.create())
			local transfer = assert(here.keyring.open_transfer(text, code))
			here.store.key = nil
			helpers.assert_eq({ transfer.adopt() }, { true })
			helpers.assert_not_nil(here.store.key)
		end)
	end)
end

--- What breaks while a computer without a vault takes the transferred one.
local ADOPTIONS = {
	{ "store-refused", { put = "store-refused" } },
	{ "disk-full", { write = "disk-full" } },
}

local function adoption_cases()
	helpers.it("(vault-transfer) stays without a vault when the transferred one cannot be kept", function()
		Quick.run(function()
			local text, code = travelling()
			for index, case in ipairs(ADOPTIONS) do
				local here = computer()
				local transfer = assert(here.keyring.open_transfer(text, code))
				for name, value in pairs(case[2]) do here.breaks[name] = value end
				helpers.assert_eq({ transfer.adopt() }, { nil, case[1] }, tostring(index))
				helpers.assert_eq(here.keyring.state(), "absent", tostring(index))
				helpers.assert_nil(here.shared.text, tostring(index))
			end
		end)
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
--- @param test_env table { aes = { encrypt, decrypt }, random = function }
function M.register(test_helpers, test_env)
	helpers, env = test_helpers, test_env
	Keyring = require("metrics.engine.privacy.vault_keyring")
	digest = require("core.crypto.engine.sha256").digest
	helpers.describe("metrics vault transfer failures (vault-transfer)", function()
		export_cases()
		join_cases()
		adoption_cases()
	end)
end

return M
