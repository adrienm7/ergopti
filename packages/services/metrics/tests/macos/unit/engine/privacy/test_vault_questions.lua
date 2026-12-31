--- tests/unit/metrics/engine/privacy/test_vault_questions.lua

--- ==============================================================================
--- MODULE: What The Vault Asks The Keychain (macOS)
--- DESCRIPTION:
--- Each question to the Keychain may open a password prompt, and each new device
--- key may orphan the folder key an earlier one wrapped. A refusal therefore
--- holds until a person asks again, an answer already given is not asked for
--- twice, and a key is only ever made by provisioning it. What the vault answers
--- then names the cause, which is all a person has to act on.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.engine.vault_world")

local ENTRY = "keychain:metrics-vault-device"
local DENIED = "the Keychain refused the device key (denied)"

--- How often a line was logged.
local function count(lines, wanted)
	local found = 0
	for _, line in ipairs(lines) do if line == wanted then found = found + 1 end end
	return found
end

helpers.describe("a Keychain that refused", function()
	helpers.it("is not offered a second device key until a person asks", function()
		World.run(function(mac, Vault)
			mac.open()
			Vault.reload(function() end, true)
			mac.keychain.refusal = "denied"
			helpers.assert_eq({ mac.provision() }, { false, DENIED })
			helpers.assert_eq({ mac.provision() }, { false, DENIED })
			helpers.assert_eq({ mac.keychain.questions, mac.keychain.offers }, { 1, 1 })
			helpers.assert_eq(count(mac.lines, "error: The Keychain refused the metrics vault device key (denied)."), 1)
		end)
	end)

	helpers.it("is not asked again by the opening that follows", function()
		World.run(function(mac)
			mac.vault_from_before()
			mac.keychain.refusal = "denied"
			helpers.assert_eq({ mac.provision() }, { false, DENIED })
			helpers.assert_eq({ mac.open() }, { "locked", DENIED })
			helpers.assert_eq(mac.keychain.questions, 1)
			helpers.assert_eq(count(mac.lines, "info: Metrics vault locked (" .. DENIED .. ")."), 1)
		end)
	end)

	helpers.it("is asked as usual once it has taken the key", function()
		World.run(function(mac, Vault)
			mac.open()
			Vault.reload(function() end, true)
			mac.keychain.refusal = "denied"
			mac.provision()
			mac.keychain.refusal = nil
			helpers.assert_eq({ mac.provision(true) }, { true })
			assert(Vault.keyring().create())
			local state
			Vault.reload(function(answer) state = answer end, false)
			helpers.assert_eq({ state, mac.keychain.questions }, { "unlocked", 2 })
			helpers.assert_eq(count(mac.lines, "info: Metrics vault unlocked."), 1)
		end)
	end)
end)

helpers.describe("a Keychain that lost the device key", function()
	helpers.it("is asked once, then given one new key that the recovery code puts to use", function()
		World.run(function(mac, Vault)
			local code = mac.vault_from_before()
			mac.keychain.items = {}
			helpers.assert_eq({ mac.open() }, { "locked", "needs-recovery" })
			helpers.assert_eq({ mac.provision() }, { true })
			helpers.assert_eq({ mac.keychain.questions, mac.keychain.offers }, { 1, 1 })
			helpers.assert_eq({ Vault.keyring().unlock_with_recovery(code) }, { true })
			Vault._reset_for_test()
			helpers.assert_eq(mac.open(), "unlocked", "the next start needs no code")
		end)
	end)

	helpers.it("gets no key from the vault itself, which says what is missing", function()
		World.run(function(mac, Vault)
			local code = mac.vault_from_before()
			mac.keychain.items = {}
			mac.open()
			local before = mac.files["/metrics/vault.key"]
			local opened, reason = Vault.keyring().unlock_with_recovery(code)
			helpers.assert_nil(opened)
			helpers.assert_eq(reason,
				"the device key is provisioned in the Keychain before a vault is created or opened")
			helpers.assert_nil(mac.keychain.items[ENTRY])
			helpers.assert_eq(mac.files["/metrics/vault.key"], before, "no line for a key nothing holds")
		end)
	end)
end)

helpers.describe("a Keychain that says nothing", function()
	helpers.it("is named as the reason once the wait ends", function()
		World.run(function(mac, Vault)
			mac.vault_from_before()
			mac.keychain.silent = true
			mac.open()
			Vault.stop_waiting()
			helpers.assert_eq({ Vault.keyring().state() }, { "locked", "the Keychain has not answered" })
		end)
	end)
end)

helpers.describe("a vault opened wrongly", function()
	helpers.it("says so", function()
		World.run(function(mac, Vault)
			local ok, failure = pcall(Vault.open, "", {}, function() end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "the metrics vault needs its folder")
			mac.open()
			ok, failure = pcall(mac.open)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "the metrics vault is already open")
		end)
	end)
end)

helpers.describe("this device's own files", function()
	--- Notes a vault id while HOME reads `home`.
	local function note_under(home, Vault)
		local real = os.getenv
		os.getenv = function(name) return name == "HOME" and home or real(name) end
		local ok, answer = pcall(Vault.write_mark, "0123")
		os.getenv = real
		return ok, answer
	end

	helpers.it("lie in the app's support folder of the home folder, never elsewhere", function()
		World.run(function(mac, Vault)
			Vault._set_keychain_for_test(mac.keychain, nil)
			helpers.assert_eq({ note_under("/Users/someone", Vault) }, { true, true })
			local support = "/Users/someone/" .. require("core.fs._generated.app_dirs").macos.support_relative .. "/"
			helpers.assert_eq(mac.files, { [support .. "metrics_vault_code.noted"] = "0123" })
			local ok, failure = note_under("relative", Vault)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "the metrics vault needs an absolute HOME")
		end)
	end)
end)
