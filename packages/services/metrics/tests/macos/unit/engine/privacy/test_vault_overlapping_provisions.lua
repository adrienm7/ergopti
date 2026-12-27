--- tests/unit/metrics/engine/privacy/test_vault_overlapping_provisions.lua

--- ==============================================================================
--- MODULE: Two Requests For One Device Key (macOS)
--- DESCRIPTION:
--- An import confirmed while the vault is being created asks for the device key a
--- second time before the Keychain answered the first. Each request must get the
--- same key: with two, the second replaces in the Keychain the one that wrapped
--- the vault, which the next start can then open only with the recovery code.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.engine.vault_world")

--- Makes the Keychain answer only when `drain` is called, in the order asked.
local function answering_later(mac)
	local queue, keychain = {}, mac.keychain
	for _, method in ipairs({ "decrypt_async", "encrypt_async" }) do
		local at_once = keychain[method]
		keychain[method] = function(...)
			local asked = table.pack(...)
			queue[#queue + 1] = function() at_once(table.unpack(asked, 1, asked.n)) end
		end
	end
	return function() while #queue > 0 do table.remove(queue, 1)() end end
end

helpers.describe("two overlapping requests for the device key", function()
	helpers.it("store one key, and the vault made with it opens at the next start", function()
		World.run(function(mac, Vault)
			local drain, answers = answering_later(mac), {}
			mac.open()
			Vault.provision(function(ok)
				answers[#answers + 1] = { "first", ok }
				assert(Vault.keyring().create())
			end)
			Vault.provision(function(ok) answers[#answers + 1] = { "second", ok } end, true)
			drain()
			helpers.assert_eq(answers, { { "first", true }, { "second", true } })
			helpers.assert_eq({ mac.keychain.questions, mac.keychain.offers }, { 1, 1 })
			Vault._reset_for_test()
			local state
			Vault.open("/metrics", { attach_vault = function() end }, function(settled) state = settled end)
			drain()
			helpers.assert_eq(state, "unlocked")
		end)
	end)

	helpers.it("share a refusal, after which a person may ask again", function()
		World.run(function(mac, Vault)
			local drain, reasons = answering_later(mac), {}
			mac.open()
			mac.keychain.refusal = "denied"
			for index = 1, 2 do
				Vault.provision(function(ok, reason) reasons[index] = { ok, reason } end, true)
			end
			drain()
			local refused = { false, "the Keychain refused the device key (denied)" }
			helpers.assert_eq(reasons, { refused, refused })
			mac.keychain.refusal = nil
			local granted
			Vault.provision(function(ok) granted = ok end, true)
			drain()
			helpers.assert_eq({ granted, mac.keychain.questions }, { true, 2 })
		end)
	end)

	helpers.it("are both answered when the first one's follow-up raises", function()
		World.run(function(mac, Vault)
			local drain, second = answering_later(mac), nil
			mac.open()
			Vault.provision(function() error("follow-up broke") end)
			Vault.provision(function(ok) second = ok end)
			drain()
			helpers.assert_eq(second, true)
			helpers.assert_contains(table.concat(mac.lines, "\n"), "follow-up broke")
		end)
	end)
end)
