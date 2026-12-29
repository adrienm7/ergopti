--- tests/unit/metrics/engine/privacy/test_vault_keychain.lua

--- ==============================================================================
--- MODULE: Metrics Vault Keychain And File Answers (macOS)
--- DESCRIPTION:
--- Drives the macOS vault ports over a scripted Keychain, file adapter and
--- timer: what a refused, malformed or absent device key answers, when the
--- wait ends, where the device's own files go and how a write is reported.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = { "metrics.engine.privacy.vault", "core.logger.engine.logger", "core.fs.adapters.file_system",
	"core.process.adapters.shell_runner", "core.events.timer_scheduler", "core.crypto.engine.random_source" }

local ENTRY = "keychain:metrics-vault-device"
local PENDING = "store-pending"

local function with_vault(scenario)
	helpers.with_fresh_modules(OWNED, function()
		local world = { files = {}, warnings = {}, flushes = 0, reads = {}, writes = {}, timers = {}, armed = true }
		local logger = helpers.make_logger_stub()
		logger.warn = function(_, template, ...) world.warnings[#world.warnings + 1] = string.format(template, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.file_system"] = {
			read_with_status = function(path)
				if world.files[path] then return world.files[path], "ok" end
				return nil, "absent"
			end,
			directory_status = function() return "present" end,
			write = function(path, text)
				if world.refuse_write then return false, "disk full" end
				world.files[path], world.writes[#world.writes + 1] = text, path
				return true
			end,
		}
		package.loaded["core.process.adapters.shell_runner"] = { exec_checked = function(command)
			world.flushes, world.flush_command = world.flushes + 1, command
			if world.flush_refused then return nil, "exit 1" end
			return ""
		end }
		package.loaded["core.events.timer_scheduler"] = { after = function(delay, fn)
			world.timers[#world.timers + 1] = { delay = delay, fn = fn }
			return {}, world.armed
		end }
		package.loaded["core.crypto.engine.random_source"] = { bytes = function(count)
			if world.no_random then return nil end
			return string.rep("k", count)
		end }
		local keychain = { items = {}, pending = {}, asked = 0 }
		function keychain.encrypt_async(entry, hex, callback)
			if keychain.store_refusal then return callback(false, nil, keychain.store_refusal) end
			keychain.items["keychain:" .. entry] = hex
			callback(true, "keychain:" .. entry)
		end
		function keychain.decrypt_async(reference, callback)
			keychain.asked = keychain.asked + 1
			keychain.pending[#keychain.pending + 1] = function()
				if keychain.refusal then return callback(false, nil, keychain.refusal) end
				if keychain.items[reference] then return callback(true, keychain.items[reference]) end
				callback(false, nil, "absent")
			end
		end
		function keychain.flush()
			local queued = keychain.pending
			keychain.pending = {}
			for _, deliver in ipairs(queued) do deliver() end
		end
		world.keychain = keychain
		local Vault = require("metrics.engine.privacy.vault")
		Vault._set_keychain_for_test(keychain, "/support")
		function world.open(folder)
			world.settled = {}
			return Vault.open(folder or "/metrics", { attach_vault = function() end }, function(state, reason)
				world.settled[#world.settled + 1] = { state = state, reason = reason }
			end)
		end
		--- The answer of one provision() call.
		function world.provision(asked)
			local answer = {}
			Vault.provision(function(ok, reason) answer.ok, answer.reason = ok, reason end, asked)
			keychain.flush()
			return answer
		end
		scenario(world, Vault)
	end)
end

--- Creates a vault on this scripted Mac, then forgets the process state.
local function existing_vault(world, Vault)
	world.open()
	assert(world.provision().ok)
	assert(Vault.keyring().create())
	Vault._reset_for_test()
end

helpers.describe("the device key", function()
	helpers.it("is made of 32 random bytes and stored once", function()
		with_vault(function(world)
			world.open()
			helpers.assert_eq(world.provision().ok, true)
			helpers.assert_eq(world.keychain.items[ENTRY], string.rep("6b", 32))
			helpers.assert_eq(world.provision().ok, true)
			helpers.assert_eq(world.keychain.asked, 1, "a key already read is not asked for again")
		end)
	end)

	helpers.it("closes the vault once the Keychain, asked again, no longer gives it", function()
		with_vault(function(world, Vault)
			world.open()
			assert(world.provision().ok)
			assert(Vault.keyring().create())
			world.keychain.refusal = "denied"
			local answer
			Vault.reload(function(...) answer = { ... } end, true)
			world.keychain.flush()
			helpers.assert_eq(answer, { "locked", "the Keychain refused the device key (denied)" })
		end)
	end)

	helpers.it("is not stored without a random source", function()
		with_vault(function(world)
			world.open()
			world.no_random = true
			local answer = world.provision()
			helpers.assert_eq(answer.ok, false)
			helpers.assert_eq(answer.reason, "no random source")
			helpers.assert_nil(world.keychain.items[ENTRY])
		end)
	end)

	helpers.it("reports a Keychain that refuses to store it, and asks again only on demand", function()
		with_vault(function(world)
			world.open()
			world.keychain.store_refusal = "denied"
			local answer = world.provision()
			helpers.assert_eq(answer.ok, false)
			helpers.assert_true(answer.reason:find("denied", 1, true) ~= nil)
			local asked = world.keychain.asked
			helpers.assert_eq(world.provision().ok, false)
			helpers.assert_eq(world.keychain.asked, asked)
			world.keychain.store_refusal = nil
			helpers.assert_eq(world.provision(true).ok, true)
		end)
	end)

	for _, case in ipairs({ { "too short", "6b6b" }, { "not hexadecimal", string.rep("zz", 32) } }) do
		helpers.it("is refused when the Keychain holds one " .. case[1], function()
			with_vault(function(world)
				world.open()
				world.keychain.items[ENTRY] = case[2]
				local answer = world.provision()
				helpers.assert_eq(answer.ok, false)
				helpers.assert_eq(world.keychain.items[ENTRY], case[2], "the entry is left as it was")
			end)
		end)
	end

	helpers.it("does not put up a second question after a refusal", function()
		with_vault(function(world, Vault)
			existing_vault(world, Vault)
			world.keychain.refusal = "denied"
			world.open()
			world.keychain.flush()
			local asked = world.keychain.asked
			local answer = world.provision()
			helpers.assert_eq(answer.ok, false)
			helpers.assert_true(answer.reason:find("denied", 1, true) ~= nil)
			local state
			Vault.reload(function(value) state = value end, false)
			helpers.assert_eq(state, "locked")
			helpers.assert_eq(world.keychain.asked, asked)
		end)
	end)
end)

helpers.describe("the wait for the Keychain", function()
	helpers.it("is bounded by a timer and ends with a reason", function()
		with_vault(function(world, Vault)
			existing_vault(world, Vault)
			world.timers = {}
			helpers.assert_eq(world.open(), "locked")
			helpers.assert_true(world.timers[1].delay > 0)
			helpers.assert_eq(select(2, Vault.keyring().state()), PENDING)
			local warnings = #world.warnings
			world.timers[1].fn()
			helpers.assert_true(select(2, Vault.keyring().state()) ~= PENDING)
			helpers.assert_eq(#world.warnings, warnings + 1)
			Vault.stop_waiting()
			helpers.assert_eq(#world.warnings, warnings + 1, "a wait ends once")
		end)
	end)

	helpers.it("is not entered when its timer cannot be armed", function()
		with_vault(function(world, Vault)
			existing_vault(world, Vault)
			world.armed = false
			world.open()
			helpers.assert_true(select(2, Vault.keyring().state()) ~= PENDING)
		end)
	end)

	helpers.it("has nothing to end before the vault is opened or when none exists", function()
		with_vault(function(world, Vault)
			Vault.stop_waiting()
			helpers.assert_eq(world.open(), "absent")
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_eq(world.settled[1].state, "absent")
			helpers.assert_eq(world.keychain.asked, 0, "no question without a vault")
		end)
	end)
end)

helpers.describe("the vault files", function()
	helpers.it("puts the vault at the root of the folder and a copy with this device", function()
		with_vault(function(world, Vault)
			world.open("/metrics///")
			world.provision()
			assert(Vault.keyring().create())
			helpers.assert_true(world.files["/metrics/vault.key"] ~= nil)
			helpers.assert_eq(world.files["/support/metrics_vault_copy.key"], world.files["/metrics/vault.key"])
			helpers.assert_eq(world.flush_command, "/bin/sync")
			helpers.assert_eq(world.flushes, #world.writes, "every replaced file is flushed")
		end)
	end)

	helpers.it("keeps a vault it could not flush, and says so", function()
		with_vault(function(world, Vault)
			world.open()
			world.provision()
			world.flush_refused = true
			local warnings = #world.warnings
			helpers.assert_true(Vault.keyring().create() ~= nil)
			helpers.assert_true(#world.warnings > warnings)
		end)
	end)

	helpers.it("creates no vault it could not write", function()
		with_vault(function(world, Vault)
			world.open()
			world.provision()
			world.refuse_write = true
			helpers.assert_nil((Vault.keyring().create()))
			helpers.assert_nil(world.files["/metrics/vault.key"])
		end)
	end)

	helpers.it("remembers which vault's recovery code was noted", function()
		with_vault(function(world, Vault)
			helpers.assert_nil(Vault.read_mark())
			helpers.assert_eq(Vault.write_mark("0123"), true)
			helpers.assert_eq(Vault.read_mark(), "0123")
			helpers.assert_eq(world.files["/support/metrics_vault_code.noted"], "0123")
			world.refuse_write = true
			helpers.assert_eq(Vault.write_mark("4567"), false)
		end)
	end)

	helpers.it("refuses a second opening and a missing folder", function()
		with_vault(function(world, Vault)
			for _, folder in ipairs({ "", 7 }) do
				helpers.assert_eq(pcall(Vault.open, folder, { attach_vault = function() end }, function() end), false)
			end
			helpers.assert_nil(Vault.keyring())
			world.open()
			helpers.assert_eq(pcall(world.open), false)
		end)
	end)
end)

helpers.describe("a vault of another Mac, here without its key", function()
	helpers.it("still asks for the recovery code after the Keychain refused a new key", function()
		with_vault(function(world, Vault)
			world.open()
			assert(world.provision().ok)
			assert(Vault.keyring().create())
			-- Another Mac of the same synced folder: the vault file, no key here
			Vault._reset_for_test()
			world.keychain.items = {}
			world.open()
			world.keychain.flush()
			helpers.assert_eq(world.settled[1], { state = "locked", reason = "needs-recovery" })
			world.keychain.store_refusal = "denied"
			helpers.assert_eq(world.provision(true).ok, false)
			local state, reason
			Vault.reload(function(...) state, reason = ... end, false)
			helpers.assert_eq({ state, reason }, { "locked", "needs-recovery" })
		end)
	end)
end)
