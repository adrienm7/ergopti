--- tests/unit/metrics/engine/privacy/test_vault.lua

--- ==============================================================================
--- MODULE: Metrics Vault Tests (macOS)
--- DESCRIPTION:
--- Drives the macOS vault ports over a temporary metrics folder, the real
--- in-process AES and a scripted Keychain that answers when
--- the test says so: an existing vault stays locked until the Keychain answers,
--- a created vault reopens from the provisioned device key, and a vault is
--- never created before its device key is in the Keychain.
--- ==============================================================================

local helpers = require("tests.helpers")

--- A scripted Keychain whose reads wait until flush() delivers them.
local function fake_keychain()
	local items, pending = {}, {}
	local port = { items = items, writes = 0 }
	function port.encrypt_async(entry_id, cleartext, callback)
		port.writes = port.writes + 1
		items["keychain:" .. entry_id] = cleartext
		callback(true, "keychain:" .. entry_id)
	end
	function port.decrypt_async(reference, callback)
		pending[#pending + 1] = function()
			if port.refusal then callback(false, nil, port.refusal)
			elseif items[reference] then callback(true, items[reference]) else callback(false, nil, "absent") end
		end
	end
	function port.flush()
		local queued = pending
		pending = {}
		for _, deliver in ipairs(queued) do deliver() end
	end
	return port
end

--- A cipher stand-in that records its attachment.
local function fake_cipher()
	local cipher = {}
	function cipher.attach_vault(keyring) cipher.attached = keyring end
	return cipher
end

local function temporary_folder()
	local dir = os.tmpname()
	os.remove(dir)
	assert(os.execute("mkdir -p -- '" .. dir .. "/support'"))
	return dir
end

--- A new process of the Mac whose support folder lies under `folder`.
local function fresh(keychain, folder)
	package.loaded["metrics.engine.privacy.vault"] = nil
	local Vault = require("metrics.engine.privacy.vault")
	Vault._reset_for_test()
	Vault._set_keychain_for_test(keychain, folder .. "/support")
	return Vault
end

--- Opens the vault, whose Keychain answer lands in the returned table.
local function open(Vault, folder, cipher)
	local settled = {}
	settled.at_once = Vault.open(folder, cipher or fake_cipher(), function(state, reason)
		settled.state, settled.reason = state, reason
	end)
	return settled
end

helpers.describe("metrics vault (macOS ports)", function()
	helpers.it("refuses to create a vault before its device key is in the Keychain", function()
		local folder = temporary_folder()
		local Vault = fresh(fake_keychain(), folder)
		helpers.assert_eq(open(Vault, folder).at_once, "absent")
		local code, reason = Vault.keyring().create()
		helpers.assert_nil(code)
		helpers.assert_eq(reason, "store-pending", "the Keychain has not been asked yet")
		os.execute("rm -rf -- '" .. folder .. "'")
	end)

	helpers.it("stays locked until the Keychain answers, then unlocks", function()
		local folder, keychain = temporary_folder(), fake_keychain()
		local Vault = fresh(keychain, folder)
		open(Vault, folder)
		local provisioned = false
		Vault.provision(function(ok) provisioned = ok end)
		helpers.assert_true(not provisioned, "the Keychain is asked before a key is made")
		keychain.flush()
		helpers.assert_true(provisioned, "the device key is stored first")
		helpers.assert_true(Vault.keyring().create() ~= nil, "then the vault is created")
		local again = fresh(keychain, folder)
		local cipher = fake_cipher()
		local settled = nil
		helpers.assert_eq(again.open(folder, cipher, function(state) settled = state end), "locked")
		helpers.assert_eq(select(2, again.keyring().state()), "store-pending")
		helpers.assert_true(cipher.attached == again.keyring(), "the locked keyring is attached at once")
		keychain.flush()
		helpers.assert_eq(settled, "unlocked")
		os.execute("rm -rf -- '" .. folder .. "'")
	end)

	helpers.it("keeps the device key the Keychain already holds (vault-provision-keeps-key)", function()
		local folder, keychain = temporary_folder(), fake_keychain()
		local first = fresh(keychain, folder)
		open(first, folder)
		first.provision(function() end)
		keychain.flush()
		assert(first.keyring().create())
		local stored = keychain.items["keychain:metrics-vault-device"]
		-- A new process over an empty folder: the vault is absent, the key is not
		local elsewhere = temporary_folder()
		local again = fresh(keychain, elsewhere)
		helpers.assert_eq(open(again, elsewhere).at_once, "absent")
		local ready = nil
		again.provision(function(ok) ready = ok end)
		keychain.flush()
		helpers.assert_true(ready)
		helpers.assert_eq(keychain.items["keychain:metrics-vault-device"], stored)
		helpers.assert_eq(keychain.writes, 1)
		os.execute("rm -rf -- '" .. folder .. "' '" .. elsewhere .. "'")
	end)

	helpers.it("has no vault, not a locked one, before the metrics folder exists (vault-first-start)", function()
		local folder = temporary_folder()
		local Vault = fresh(fake_keychain(), folder .. "/not-yet")
		helpers.assert_eq(open(Vault, folder .. "/not-yet/metrics").at_once, "absent")
		os.execute("rm -rf -- '" .. folder .. "'")
	end)

	helpers.it("makes no key when the Keychain refuses to answer", function()
		local folder, keychain = temporary_folder(), fake_keychain()
		keychain.refusal = "timeout"
		local Vault = fresh(keychain, folder)
		open(Vault, folder)
		local ready, reason = nil, nil
		Vault.provision(function(ok, why) ready, reason = ok, why end)
		keychain.flush()
		helpers.assert_eq(ready, false)
		helpers.assert_true(tostring(reason):find("timeout", 1, true) ~= nil, tostring(reason))
		helpers.assert_eq(keychain.writes, 0, "a refusal is not an absent key")
		os.execute("rm -rf -- '" .. folder .. "'")
	end)
end)

helpers.describe("metrics vault and a Keychain that answers late (macOS ports)", function()
	helpers.it("(vault-always) asks a Keychain that refused again only when a person wants it", function()
		local folder, keychain = temporary_folder(), fake_keychain()
		local Vault = fresh(keychain, folder)
		open(Vault, folder)
		Vault.provision(function() end)
		keychain.flush()
		assert(Vault.keyring().create())
		keychain.refusal = "security_failed"
		local again = fresh(keychain, folder)
		local settled = open(again, folder)
		keychain.flush()
		helpers.assert_eq(settled.state, "locked")
		helpers.assert_true(settled.reason ~= "store-pending", "the rows wait no longer")
		keychain.refusal = nil
		local state = nil
		again.reload(function(answer) state = answer end, false)
		helpers.assert_eq(state, "locked", "each question may open a password prompt")
		again.reload(function(answer) state = answer end, true)
		keychain.flush()
		helpers.assert_eq(state, "unlocked")
		os.execute("rm -rf -- '" .. folder .. "'")
	end)

	helpers.it("(vault-always) stops the wait for a Keychain that says nothing, and opens when it answers", function()
		local folder, keychain = temporary_folder(), fake_keychain()
		local Vault = fresh(keychain, folder)
		open(Vault, folder)
		Vault.provision(function() end)
		keychain.flush()
		assert(Vault.keyring().create())
		local again = fresh(keychain, folder)
		local settled = open(again, folder)
		helpers.assert_eq(select(2, again.keyring().state()), "store-pending")
		again.stop_waiting()
		helpers.assert_eq(again.keyring().state(), "locked")
		helpers.assert_true(select(2, again.keyring().state()) ~= "store-pending")
		keychain.flush()
		helpers.assert_eq(settled.state, "unlocked")
		os.execute("rm -rf -- '" .. folder .. "'")
	end)
end)

--- Records what the vault logs at one level while a body runs.
local function logged(level, body)
	local Logger = require("core.logger.engine.logger")
	local real, seen = Logger[level], {}
	Logger[level] = function(_, message, ...) seen[#seen + 1] = string.format(message, ...) end
	local ok, err = xpcall(body, debug.traceback)
	Logger[level] = real
	if not ok then error(err, 0) end
	return seen
end

helpers.describe("metrics vault (macOS ports): what it says and where it looks", function()
	helpers.it("confirms the stored device key, and warns of nothing when every write reached the disk", function()
		local folder, keychain = temporary_folder(), fake_keychain()
		local warnings, successes
		warnings = logged("warn", function()
			successes = logged("success", function()
				local Vault = fresh(keychain, folder)
				open(Vault, folder)
				Vault.provision(function() end)
				keychain.flush()
				assert(Vault.keyring().create())
			end)
		end)
		helpers.assert_eq(warnings, {})
		local stored = 0
		for _, message in ipairs(successes) do
			if message:find("device key stored", 1, true) then stored = stored + 1 end
		end
		helpers.assert_eq(stored, 1)
		os.execute("rm -rf -- '" .. folder .. "'")
	end)

	helpers.it("keeps its own files under an absolute home folder only", function()
		local Vault = fresh(fake_keychain(), "/unused")
		Vault._set_keychain_for_test(fake_keychain(), nil)
		local real = os.getenv
		local home = "/nonexistent-home"
		os.getenv = function(name) if name == "HOME" then return home end return real(name) end
		local ok_absolute, mark = pcall(Vault.read_mark)
		home = "relative/home"
		local ok_relative = pcall(Vault.read_mark)
		os.getenv = real
		helpers.assert_eq(ok_absolute, true, tostring(mark))
		helpers.assert_nil(mark)
		helpers.assert_eq(ok_relative, false)
	end)
end)
