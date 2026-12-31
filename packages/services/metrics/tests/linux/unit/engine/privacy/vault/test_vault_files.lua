--- tests/unit/metrics/engine/privacy/vault/test_vault_files.lua

--- ==============================================================================
--- MODULE: Vault Files And Primitives Tests (Linux)
--- DESCRIPTION:
--- Answers for the ports the shared keyring gets from this driver: where the
--- vault file and this device's copy live, what an unreadable or absent file
--- answers, how values are sealed, and what opening the vault attaches.
--- ==============================================================================

local helpers = require("tests.helpers")
local Isolated = require("tests.support.metrics.mutation.isolated")
local World = require("tests.support.metrics.mutation.vault_world")

local function opened(body, options)
	World.with(options, function(Vault, world, lines)
		World.open(Vault, world)
		body(Vault, world, lines, world.ports)
	end)
end

helpers.describe("vault ports: its files", function()
	helpers.it("lives at the root of the metrics folder, with a copy in the driver's state", function()
		World.with(nil, function(Vault, world)
			World.open(Vault, world, world.folder .. "//")
			local ports = world.ports
			helpers.assert_eq({ ports.read_file() }, {})
			helpers.assert_eq(ports.write_file("shared text"), true)
			helpers.assert_eq(world.read("vault.key"), "shared text")
			helpers.assert_eq(ports.read_file(), "shared text")
			helpers.assert_eq({ ports.read_copy() }, {})
			helpers.assert_eq(ports.write_copy("own text"), true)
			helpers.assert_eq(world.read("state/metrics_vault_copy.key"), "own text")
			helpers.assert_eq(ports.read_copy(), "own text")
		end)
	end)

	helpers.it("answers why a file that exists cannot be read, never that it is absent", function()
		opened(function(_, world, _, ports)
			assert(os.execute("mkdir '" .. world.folder .. "/vault.key'"))
			local text, reason = ports.read_file()
			helpers.assert_eq(text, false)
			helpers.assert_eq(reason, "read failed")
			local open = io.open
			io.open = function() return nil, "permission denied", 13 end
			local ok, first, second = pcall(ports.read_file)
			io.open = open
			helpers.assert_eq({ ok, first, second }, { true, false, "permission denied" })
		end)
	end)

	helpers.it("names an unreadable file as the user would find it, however the folder was written", function()
		World.with(nil, function(Vault, world)
			World.open(Vault, world, world.folder .. "//")
			local path = world.folder .. "/vault.key"
			-- A link to itself is refused to every user, root included
			assert(os.execute("ln -s vault.key '" .. path .. "'"))
			local text, reason = world.ports.read_file()
			helpers.assert_eq(text, false)
			helpers.assert_eq(reason:sub(1, #path + 1), path .. ":")
		end)
	end)

	helpers.it("closes every file it read", function()
		opened(function(_, _, _, ports)
			local closed, open = 0, io.open
			io.open = function()
				return { read = function() return "text" end, close = function() closed = closed + 1 end }
			end
			local ok, text = pcall(ports.read_file)
			io.open = open
			helpers.assert_eq({ ok, text, closed }, { true, "text", 1 })
		end)
	end)

	helpers.it("records and reads the vault whose code was noted", function()
		opened(function(Vault, world)
			helpers.assert_eq(Vault.read_mark(), nil)
			helpers.assert_eq(Vault.write_mark("vault-3"), true)
			helpers.assert_eq(world.read("state/metrics_vault_code.noted"), "vault-3")
			helpers.assert_eq(Vault.read_mark(), "vault-3")
			world.refused_writes["metrics_vault_code.noted"] = true
			helpers.assert_eq(Vault.write_mark("vault-4"), false)
		end)
	end)

	helpers.it("keeps its state in the driver's folder unless a test names another", function()
		opened(function(Vault, world)
			Vault._set_store_for_test(nil, nil)
			helpers.assert_eq(Vault.write_mark("m"), true)
			helpers.assert_eq(world.read("driver/metrics_vault_code.noted"), "m")
		end)
	end)
end)

helpers.describe("vault ports: its primitives", function()
	helpers.it("seals through the native AES and Base64, and opens the same way", function()
		opened(function(_, world, _, ports)
			helpers.assert_eq(ports.aes_encrypt("k", "i", "t"), "b64:bytes(k,i,t)")
			helpers.assert_eq(ports.aes_decrypt("k", "i", "b64:abc"), "k/i/abc")
			helpers.assert_eq(ports.aes_decrypt("k", "i", "not base64"), nil)
			for _, refused in ipairs({ false, "", 7 }) do
				world.sealed = refused
				helpers.assert_eq(ports.aes_encrypt("k", "i", "t"), nil)
			end
		end)
	end)

	helpers.it("takes its randomness and digest from the driver and logs the keyring's warnings", function()
		opened(function(_, _, lines, ports)
			helpers.assert_eq(ports.random(3), "\7\7\7")
			helpers.assert_eq(#ports.digest("x"), 32)
			ports.warn("healed %s")
			helpers.assert_eq(Isolated.count(lines, "warn", "healed %s [metrics.engine.privacy.vault]"), 1)
			local stored, reason = ports.store_put("n", "raw")
			helpers.assert_eq(stored, nil)
			helpers.assert_true(reason:find("provision()", 1, true) ~= nil, reason)
		end)
	end)
end)

helpers.describe("vault ports: opening", function()
	helpers.it("needs a metrics folder", function()
		for _, folder in ipairs({ "", 7 }) do
			World.with(nil, function(Vault, world)
				local ok, failure = pcall(Vault.open, folder, world.cipher, function() end)
				helpers.assert_eq(ok, false)
				helpers.assert_true(failure:find("needs its folder", 1, true) ~= nil, failure)
				helpers.assert_eq(Vault.keyring(), nil)
			end)
		end
	end)

	helpers.it("answers at once and asks the key store nothing when there is no vault", function()
		opened(function(Vault, world, lines)
			helpers.assert_eq(world.settled, { "absent" })
			helpers.assert_true(world.attached == Vault.keyring())
			helpers.assert_eq({ world.loads, #world.probes }, { 1, 0 })
			helpers.assert_eq(Isolated.count(lines, "start", "Opening the metrics vault"), 1)
			helpers.assert_eq(Isolated.count(lines, "success", "Metrics vault absent."), 1)
			local ok, failure = pcall(World.open, Vault, world)
			helpers.assert_eq(ok, false)
			helpers.assert_true(failure:find("already open", 1, true) ~= nil, failure)
		end)
	end)

	for _, case in ipairs({ { "unlocked", nil, "success", "Metrics vault open." },
		{ "locked", "needs-recovery", "warn", "locked on this device (needs-recovery)" } }) do
		helpers.it("reads it again once the key store answered: " .. case[1], function()
			World.with(nil, function(Vault, world, lines)
				world.state, world.reason = case[1], case[2]
				World.open(Vault, world)
				helpers.assert_eq(world.settled, { case[1], case[2] })
				helpers.assert_eq(world.loads, 2)
				helpers.assert_eq(Isolated.count(lines, case[3], case[4]), 1)
				helpers.assert_eq(Isolated.count(lines, "success"), case[1] == "unlocked" and 1 or 0)
				helpers.assert_eq(Isolated.count(lines, "warn"), case[1] == "locked" and 1 or 0)
			end)
		end)
	end

	helpers.it("can be opened again after a test reset", function()
		opened(function(Vault, world)
			Vault._reset_for_test()
			helpers.assert_eq(Vault.keyring(), nil)
			World.open(Vault, world)
			helpers.assert_eq(world.settled, { "absent" })
		end)
	end)
end)
