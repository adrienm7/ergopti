--- tests/unit/metrics/engine/privacy/vault/test_vault_device_key.lua

--- ==============================================================================
--- MODULE: Vault Device Key Tests (Linux)
--- DESCRIPTION:
--- Answers for this device's key in the Secret Service: when the service is
--- asked, what each of its answers leaves known, when a new key is stored and
--- what a refusal along the way reports.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.mutation.vault_world")

local KEY = string.rep("07", 32)
local RAW = string.rep("\7", 32)
local REFERENCE = "state/metrics_vault_device.ref"

local function opened(body, options, prepare)
	World.with(options, function(Vault, world, lines)
		World.open(Vault, world)
		if prepare then prepare(world) end
		body(Vault, world, world.ports, lines)
	end)
end

local function known(ports) return { ports.store_get("n") } end

--- A device that already has its key in the Secret Service.
local function has_key(world)
	world.write(REFERENCE, "ref-1\n  ")
	world.items["ref-1"] = KEY
end

helpers.describe("vault device key: what is known", function()
	helpers.it("is pending until the Secret Service was asked", function()
		opened(function(_, _, ports)
			helpers.assert_eq(known(ports), { nil, World.PENDING })
		end)
	end)

	helpers.it("is read once under its stored reference, then served from memory", function()
		opened(function(Vault, world, ports)
			local settled
			Vault.reload(function(...) settled = { ... } end)
			helpers.assert_eq(settled, { "absent" })
			helpers.assert_eq(world.looked_up, "ref-1", "the reference without its blanks")
			helpers.assert_eq(known(ports), { RAW })
			helpers.assert_eq(world.probes, { World.SILENT })
			helpers.assert_eq({ ports.random(1), world.asked_command }, { "\7" })
			World.provision(Vault, world)
			helpers.assert_eq(world.provisioned, { true })
			helpers.assert_eq(#world.probes, 1)
		end, nil, has_key)
	end)

	helpers.it("is known to be none when no reference was ever written", function()
		opened(function(Vault, world, ports)
			Vault.reload(function() end)
			helpers.assert_eq(known(ports), {})
			helpers.assert_eq(#world.probes, 0, "nothing to look up")
		end)
	end)

	helpers.it("stays unknown, with the reason, when the reference cannot be read", function()
		opened(function(Vault, world, ports)
			assert(os.execute("mkdir '" .. world.folder .. "/" .. REFERENCE .. "'"))
			Vault.reload(function() end)
			helpers.assert_eq(known(ports), { nil, "read failed" })
			World.provision(Vault, world)
			helpers.assert_eq(world.provisioned, { false, "read failed" })
		end)
	end)

	for _, case in ipairs({
		{ "the entry was deleted", { lookup_reason = "absent" }, {} },
		{ "the service gives nothing", {}, { nil, "the Secret Service returned no key" } },
		{ "the service refuses", { lookup_reason = "denied" }, { nil, "denied" } },
		{ "the service is locked", { lock = "locked" }, { nil, "the system's key store is locked" } },
		{ "there is no keyring", { lock = "none", detail = "no keyring yet" }, { nil, "no keyring yet" } },
	}) do
		helpers.it("answers when " .. case[1], function()
			opened(function(Vault, world, ports)
				world.items = {}
				for name, value in pairs(case[2]) do world[name] = value end
				local settled = false
				Vault.reload(function() settled = true end)
				helpers.assert_eq(settled, true)
				helpers.assert_eq(known(ports), case[3])
			end, nil, has_key)
		end)
	end
end)

helpers.describe("vault device key: a service that cannot say", function()
	helpers.it("asks a service that cannot say whether it is locked only once", function()
		opened(function(Vault, world, ports)
			world.lock, world.detail = "unknown", "no such name"
			Vault.reload(function() end)
			helpers.assert_eq(known(ports), { RAW })
			Vault._reset_for_test()
			World.open(Vault, world)
			Vault.reload(function() end)
			helpers.assert_eq(known(world.ports), { RAW })
			world.items = {}
			world.lookup_reason = "gone"
			Vault.reload(function() end)
			helpers.assert_eq(known(world.ports), { nil, "no such name" })
		end, nil, has_key)
	end)

	helpers.it("names the state when a silent service gives no detail", function()
		opened(function(Vault, world, ports)
			world.lock = "unknown"
			Vault.reload(function() end)
			Vault.reload(function() end)
			helpers.assert_eq(known(ports), { nil, "unknown" })
		end, nil, has_key)
	end)
end)

helpers.describe("vault device key: a new one", function()
	helpers.it("is not made when the Secret Service already holds one nobody had asked for", function()
		opened(function(Vault, world, ports)
			World.provision(Vault, world)
			helpers.assert_eq(world.provisioned, { true })
			helpers.assert_eq(world.stored, nil, "a new key would orphan the wrapped folder keys")
			helpers.assert_eq(known(ports), { RAW })
		end, nil, has_key)
	end)

	helpers.it("takes the place of a deleted entry without asking for that entry again", function()
		opened(function(Vault, world)
			world.items = {}
			world.lookup_reason = "absent"
			Vault.reload(function() end)
			World.provision(Vault, world)
			helpers.assert_eq(world.provisioned, { true })
			helpers.assert_eq(#world.probes, 2, "one to look up, one to store")
		end, nil, has_key)
	end)

	helpers.it("is stored once, its reference kept in the driver's state", function()
		opened(function(Vault, world, ports)
			World.provision(Vault, world)
			helpers.assert_eq(world.provisioned, { true })
			helpers.assert_eq(world.stored, { entry = require("metrics.engine.privacy.vault_data").device.entry_id,
				token = KEY, deadline = World.SILENT })
			helpers.assert_eq(world.read(REFERENCE), "ref-1\n")
			helpers.assert_eq(known(ports), { RAW })
			world.stored = nil
			World.provision(Vault, world)
			helpers.assert_eq({ world.provisioned, world.stored }, { { true } })
		end)
	end)

	helpers.it("is stored at once when none is known", function()
		opened(function(Vault, world)
			Vault.reload(function() end)
			World.provision(Vault, world)
			helpers.assert_eq(world.provisioned, { true })
			helpers.assert_true(world.stored ~= nil)
		end)
	end)

	helpers.it("waits for whoever chooses a new keyring's password, and only when they asked", function()
		opened(function(Vault, world)
			world.lock, world.detail = "none", "no keyring yet"
			World.provision(Vault, world)
			helpers.assert_eq({ world.provisioned, world.stored }, { { false, "no keyring yet" } })
			World.provision(Vault, world, true)
			helpers.assert_eq(world.provisioned, { true })
			helpers.assert_eq(world.stored.deadline, World.ATTENDED)
		end)
	end)

	for _, case in ipairs({
		{ "without random bytes", { no_random = true }, "no random source" },
		{ "with a locked service", { lock = "locked" }, "the system's key store is locked" },
		{ "when the service refuses it", { store_refusal = "denied" }, "denied" },
		{ "when its reference cannot be written", { refused_writes = { ["metrics_vault_device.ref"] = true } }, "no space left" },
	}) do
		helpers.it("is not kept " .. case[1], function()
			opened(function(Vault, world, ports)
				for name, value in pairs(case[2]) do world[name] = value end
				World.provision(Vault, world)
				helpers.assert_eq(world.provisioned, { false, case[3] })
				helpers.assert_eq(world.read(REFERENCE), nil)
				helpers.assert_eq(known(ports), {})
			end)
		end)
	end
end)

helpers.describe("vault device key: without the means", function()
	helpers.it("says native AES is missing, and asks nothing", function()
		opened(function(Vault, world, ports)
			helpers.assert_eq(Vault.unavailable(), "native AES unavailable")
			Vault.reload(function() end)
			helpers.assert_eq(known(ports), { nil, "native AES unavailable" })
			helpers.assert_eq(#world.probes, 0)
		end, { no_aes = true }, has_key)
	end)

	helpers.it("names a missing secret-tool, looked up afresh, for the real key store only", function()
		opened(function(Vault, world)
			world.has_tool = false
			helpers.assert_eq(Vault.unavailable(), World.MISSING)
			helpers.assert_eq(world.asked_command, { "secret-tool", true })
			world.has_tool = true
			helpers.assert_eq(Vault.unavailable(), nil)
			Vault.reload(function() end)
			helpers.assert_eq(world.looked_up, "ref-1", "the driver's own key store answers")
		end, { real_store = true }, function(world)
			world.items["ref-1"] = KEY
			world.write("driver/metrics_vault_device.ref", "ref-1")
		end)
		opened(function(Vault, world)
			world.has_tool = false
			helpers.assert_eq(Vault.unavailable(), nil)
		end)
	end)
end)
