--- tests/unit/metrics/engine/privacy/test_vault.lua

--- ==============================================================================
--- MODULE: Metrics Vault Tests (Linux)
--- DESCRIPTION:
--- Drives the Linux vault ports through the real native AES and a temporary
--- metrics folder, with a scripted Secret Service: a created vault reopens in
--- a new process from the stored device key, a device whose Secret Service
--- refuses the key gets that reason back, and the cipher seals version 2 once
--- the vault is attached.
--- ==============================================================================

local helpers = require("tests.helpers")
local Shell = require("core.process.adapters.shell_runner")

--- A scripted Secret Service: references map to stored hex keys.
local function fake_store(refuse)
	local items, counter = {}, 0
	return {
		probe_lock_async = function(_, on_answer) on_answer("unlocked") end,
		store_async = function(entry_id, token, _, on_answer)
			if refuse then return on_answer(nil, "Cannot autolaunch D-Bus without X11 $DISPLAY") end
			counter = counter + 1
			local reference = "secret-service:" .. entry_id .. "#" .. counter
			items[reference] = token
			on_answer(reference)
		end,
		lookup_many = function(references)
			local tokens, reasons = {}, {}
			for _, reference in ipairs(references) do
				if items[reference] then tokens[reference] = items[reference] else reasons[reference] = "absent" end
			end
			return tokens, reasons
		end,
	}
end

local function temporary_folder()
	local dir = os.tmpname()
	os.remove(dir)
	assert(Shell.run("mkdir -p -- " .. Shell.quote(dir .. "/state")))
	return dir
end

--- A fresh vault module and a scripted cipher that records the attached keyring.
local function fresh(store, folder)
	local Vault = helpers.fresh_module("metrics.engine.privacy.vault")
	Vault._set_store_for_test(store, folder .. "/state")
	local cipher = { attached = nil }
	function cipher.attach_vault(keyring) cipher.attached = keyring end
	return Vault, cipher
end

--- Opens the vault and answers what it settled on.
local function open(Vault, folder, cipher)
	local state, reason
	Vault.open(folder, cipher, function(...) state, reason = ... end)
	return state, reason
end

--- Creates a vault once this device has its key.
local function create(Vault)
	local ready, refusal
	Vault.provision(function(...) ready, refusal = ... end)
	if not ready then return nil, refusal end
	return Vault.keyring().create()
end

helpers.describe("metrics vault (Linux ports)", function()
	helpers.it("creates a vault that reopens from the stored device key", function()
		helpers.assert_true(require("core.network.engine.openssl_cipher").available, "the native AES of the runtime")
		local folder, store = temporary_folder(), fake_store(false)
		local Vault, cipher = fresh(store, folder)
		helpers.assert_eq(open(Vault, folder, cipher), "absent")
		local code = assert(create(Vault))
		helpers.assert_true(#code == 44, "nine groups of four and their dashes")
		local handle = assert(io.open(folder .. "/vault.key", "rb"))
		local text = handle:read("*a")
		handle:close()
		helpers.assert_true(text:find("^ergopti%-vault%-v1\n") ~= nil, "the vault file is written at the folder root")
		local again, again_cipher = fresh(store, folder)
		helpers.assert_eq(open(again, folder, again_cipher), "unlocked")
		helpers.assert_true(again_cipher.attached == again.keyring(), "the keyring is attached to the cipher")
		Shell.run("rm -rf -- " .. Shell.quote(folder))
	end)

	helpers.it("restores a deleted vault file from this device's own copy (vault-own-copy)", function()
		local folder, store = temporary_folder(), fake_store(false)
		local Vault, cipher = fresh(store, folder)
		open(Vault, folder, cipher)
		assert(create(Vault))
		local function read(path)
			local handle = assert(io.open(path, "rb"))
			local text = handle:read("*a")
			handle:close()
			return text
		end
		local text = read(folder .. "/vault.key")
		helpers.assert_eq(read(folder .. "/state/metrics_vault_copy.key"), text)
		assert(os.remove(folder .. "/vault.key"))
		local again, again_cipher = fresh(store, folder)
		helpers.assert_eq(open(again, folder, again_cipher), "unlocked")
		helpers.assert_eq(read(folder .. "/vault.key"), text)
		Shell.run("rm -rf -- " .. Shell.quote(folder))
	end)

	helpers.it("creates no vault when its file cannot be written", function()
		local folder = temporary_folder()
		local Vault, cipher = fresh(fake_store(false), folder)
		helpers.assert_eq(open(Vault, folder .. "/missing", cipher), "absent")
		local code, reason = create(Vault)
		helpers.assert_nil(code)
		helpers.assert_true(tostring(reason):find("cannot create", 1, true) ~= nil, tostring(reason))
		helpers.assert_eq(Vault.keyring().state(), "absent")
		Shell.run("rm -rf -- " .. Shell.quote(folder))
	end)

	helpers.it("names the Secret Service refusal when the device key cannot be stored", function()
		local folder = temporary_folder()
		local Vault, cipher = fresh(fake_store(true), folder)
		open(Vault, folder, cipher)
		local code, reason = create(Vault)
		helpers.assert_nil(code)
		helpers.assert_true(tostring(reason):find("D-Bus", 1, true) ~= nil, tostring(reason))
		Shell.run("rm -rf -- " .. Shell.quote(folder))
	end)
end)

helpers.describe("metrics vault and a key store that answers late (Linux ports)", function()
	helpers.it("(vault-always) asks a locked key store nothing, waits meanwhile, and opens once it answers", function()
		local folder, store = temporary_folder(), fake_store(false)
		local Vault, cipher = fresh(store, folder)
		open(Vault, folder, cipher)
		assert(create(Vault))
		local again, again_cipher = fresh(store, folder)
		local answer, asked = nil, 0
		local lookup = store.lookup_many
		store.lookup_many = function(...) asked = asked + 1 return lookup(...) end
		store.probe_lock_async = function(_, on_answer) answer = on_answer end
		helpers.assert_nil(open(again, folder, again_cipher), "the key store has not answered")
		helpers.assert_eq({ again.keyring().state() }, { "locked", "store-pending" })
		answer("locked")
		helpers.assert_eq({ again.keyring().state() }, { "locked", "the system's key store is locked" })
		helpers.assert_eq(asked, 0, "reading it would open a password prompt")
		local settled
		again.reload(function(state) settled = state end)
		answer("unlocked")
		helpers.assert_eq(settled, "unlocked")
		Shell.run("rm -rf -- " .. Shell.quote(folder))
	end)

	helpers.it("(vault-always) asks a key store that cannot say it is locked only once", function()
		local folder, store = temporary_folder(), fake_store(false)
		store.probe_lock_async = function(_, on_answer) on_answer("unknown", "no such name") end
		local Vault, cipher = fresh(store, folder)
		open(Vault, folder, cipher)
		assert(create(Vault), "a store without a default collection still gets its chance")
		local again, again_cipher = fresh(store, folder)
		store.lookup_many = function(references) return {}, { [references[1]] = "no such name" } end
		open(again, folder, again_cipher)
		local calls = 0
		store.lookup_many = function() calls = calls + 1 return {}, {} end
		again.reload(function() end)
		helpers.assert_eq(calls, 0, "a prompt may follow each question")
		Shell.run("rm -rf -- " .. Shell.quote(folder))
	end)

	helpers.it("(vault-no-keyring-prompt) makes no keyring unasked, and gives a person time to choose its password", function()
		local folder, store = temporary_folder(), fake_store(false)
		store.probe_lock_async = function(_, on_answer) on_answer("none", "this session has no default keyring yet") end
		local deadlines, put = {}, store.store_async
		store.store_async = function(id, token, timeout_ms, on_answer)
			deadlines[#deadlines + 1] = timeout_ms
			return put(id, token, timeout_ms, on_answer)
		end
		local Vault, cipher = fresh(store, folder)
		helpers.assert_eq(open(Vault, folder, cipher), "absent")
		local code, reason = create(Vault)
		helpers.assert_nil(code)
		helpers.assert_eq(reason, "this session has no default keyring yet")
		helpers.assert_eq(#deadlines, 0, "storing would open a password window that takes the focus")
		local ready
		Vault.provision(function(ok) ready = ok end, true)
		helpers.assert_eq(ready, true, "a person who asked may make the keyring")
		helpers.assert_true(deadlines[1] > require("core.timing.engine.timings").ms("keystats", "vault_store_timeout_ms"),
			"typing a new password takes longer than a silent store")
		Shell.run("rm -rf -- " .. Shell.quote(folder))
	end)

	helpers.it("refuses a second open in one process", function()
		local folder = temporary_folder()
		local Vault, cipher = fresh(fake_store(false), folder)
		open(Vault, folder, cipher)
		helpers.assert_throws(function() open(Vault, folder, cipher) end)
		Shell.run("rm -rf -- " .. Shell.quote(folder))
	end)
end)
