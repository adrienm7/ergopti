--- _shared/tests/lua/metrics/backup_refresh_contract.lua

--- ==============================================================================
--- MODULE: Safety Copy Refresh Contract
--- DESCRIPTION:
--- After a purge of this computer's data.sql, the copy in the chosen folder is
--- rewritten from it at once. A folder that cannot be reached keeps the refresh
--- due, also after a restart, and the user is told the copy still holds the old
--- history. Registered by the transfer job contract, over its computers.
--- ==============================================================================

local M = {}

local OWN = "f3c1a8e0-9b3d-4d2c-8a4f-2b6e1d9c0e3a"
local SIBLING = "0a1b2c3d-4e5f-4061-8a7b-9c0d1e2f3a4b"
local BEFORE = "-- ledger\nINSERT INTO t VALUES ('before the purge');\n"
local AFTER = "-- ledger\n"

-- Set by register().
local helpers, kit, RETRY

--- The job over one computer, its state kept across restarts.
local function copier(root)
	local Backup = require("metrics.engine.transfer.backup_job")
	local machine = kit.computer(root)
	assert(machine.keyring.create())
	machine.add(OWN, BEFORE, "host")
	machine.add(SIBLING, BEFORE, "other")
	kit.write(root .. "/vault.key", "the key")
	kit.write(root .. "/perso.toml", "[a]\n")
	local world = { root = root, machine = machine, now = 1000, vault = "unlocked",
		cloud = root .. "/cloud", told = 0, text = nil, refuse_state = false, held = nil }
	function world.boot()
		world.job = Backup.new({
			read_state = function() return world.text end,
			write_state = function(text)
				if world.refuse_state then return false end
				world.text = text
				return true
			end,
			json = kit.env.json, clock = function() return world.now end,
			vault_state = function() return world.vault end, is_sealed = function() return true end,
			vault_path = function() return root .. "/vault.key" end, devices = machine.ports.devices,
			hotstrings = function() return { { name = "perso.toml", path = root .. "/perso.toml" } } end,
			tool = machine.ports.tool, log = machine.ports.log,
			run = function(script, args, on_done)
				if not world.held then return machine.ports.run(script, args, on_done) end
				world.held[#world.held + 1] = function() machine.ports.run(script, args, on_done) end
			end,
			tell_stale = function() world.told = world.told + 1 end,
		})
		return world.job
	end
	function world.purge()
		kit.write(root .. "/metrics/by_device/" .. OWN .. "/data.sql", AFTER)
		return world.job.purged(OWN)
	end
	function world.copied(id) return kit.read(world.cloud .. "/metrics/by_device/" .. id .. "/data.sql") end
	function world.first_copy()
		assert(kit.capture("mkdir " .. kit.quote(world.cloud)))
		assert(world.job.set_folder(world.cloud))
		local done
		world.job.now(function(result) done = result end)
		assert(done.ok, tostring(done.reason))
	end
	function world.unplug() assert(os.rename(world.cloud, world.cloud .. ".away")) end
	function world.plug() assert(os.rename(world.cloud .. ".away", world.cloud)) end
	world.boot()
	return world
end

--- What a reachable folder receives.
local function reachable_cases()
	kit.it("does nothing for a purge without a chosen folder (metrics-backup-purge)", function(root)
		local world = copier(root)
		helpers.assert_eq(world.purge(), true)
		world.job.daily()
		helpers.assert_eq({ #world.machine.commands, world.told, world.text }, { 0, 0, nil })
	end)

	kit.it("rewrites this computer's ledger in the copy at once, and nothing else (metrics-backup-purge)", function(root)
		local world = copier(root)
		world.first_copy()
		kit.write(world.cloud .. "/export.metrics-transfer", "exported by hand")
		kit.write(root .. "/metrics/by_device/" .. SIBLING .. "/data.sql", "newer\n")
		kit.write(root .. "/perso.toml", "[b]\n")
		world.now = 1100
		helpers.assert_eq(world.purge(), true)
		helpers.assert_eq(world.copied(OWN), AFTER)
		helpers.assert_eq(world.copied(SIBLING), BEFORE, "the other computer's file is its own to rewrite")
		helpers.assert_eq(kit.read(world.cloud .. "/hotstrings/perso.toml"), "[a]\n")
		helpers.assert_eq(kit.read(world.cloud .. "/export.metrics-transfer"), "exported by hand")
		helpers.assert_eq(world.told, 0)
		helpers.assert_eq(kit.env.json.decode(world.text).copied_at, 1000, "the day's copy keeps its own time")
		local runs = #world.machine.commands
		world.job.daily()
		helpers.assert_eq(#world.machine.commands, runs, "nothing stays due")
	end)

	kit.it("refreshes again after a copy that was running during the purge (metrics-backup-purge)", function(root)
		local world = copier(root)
		world.first_copy()
		world.held = {}
		world.job.now(function() end)
		helpers.assert_eq(world.purge(), true)
		helpers.assert_eq(#world.held, 1, "one copy at a time")
		local running = world.held[1]
		world.held = nil
		running()
		kit.write(world.cloud .. "/metrics/by_device/" .. OWN .. "/data.sql", BEFORE)
		world.job.daily()
		helpers.assert_eq(world.copied(OWN), AFTER)
		helpers.assert_eq(world.told, 0, "a copy in flight is no failure")
	end)

	kit.it("keeps a refresh due when a purge arrives during a refresh (metrics-backup-purge)", function(root)
		local world = copier(root)
		world.first_copy()
		world.held = {}
		world.purge()
		world.purge()
		local running = world.held[1]
		world.held = nil
		running()
		local runs = #world.machine.commands
		world.job.daily()
		helpers.assert_eq(#world.machine.commands, runs + 1)
	end)
end

--- A folder that cannot be reached, or a copy that cannot be made yet.
local function due_cases()
	kit.it("stays due while the folder is away, says so once, and runs when it is back (metrics-backup-purge)",
		function(root)
			local world = copier(root)
			world.first_copy()
			world.unplug()
			helpers.assert_eq(world.purge(), true)
			helpers.assert_eq(world.told, 1, "the copy still holds the old history")
			local runs = #world.machine.commands
			world.job.daily()
			helpers.assert_eq(#world.machine.commands, runs, "not tried again at once")
			world.now = world.now + RETRY
			world.job.daily()
			helpers.assert_eq(world.told, 1, "said once")
			world.plug()
			world.now = world.now + RETRY
			world.job.daily()
			helpers.assert_eq(world.copied(OWN), AFTER)
			helpers.assert_eq(world.told, 1)
		end)

	kit.it("retries a due refresh alone when nothing makes the day's copy (metrics-backup-purge)", function(root)
		local world = copier(root)
		world.first_copy()
		helpers.assert_eq(world.job.owes_refresh(), false)
		world.unplug()
		world.purge()
		helpers.assert_eq(world.job.owes_refresh(), true)
		world.plug()
		world.job.retry_refresh()
		helpers.assert_eq(world.copied(OWN), BEFORE, "not tried again at once")
		world.now = world.now + RETRY
		world.job.retry_refresh()
		helpers.assert_eq({ world.copied(OWN), world.job.owes_refresh() }, { AFTER, false })
		local runs = #world.machine.commands
		world.now = world.now + require("metrics.engine.transfer.backup_job").INTERVAL_SECONDS
		world.job.retry_refresh()
		helpers.assert_eq(#world.machine.commands, runs, "the day's copy is not its business")
	end)

	kit.it("runs a due refresh after a restart (metrics-backup-purge)", function(root)
		local world = copier(root)
		world.first_copy()
		world.unplug()
		world.purge()
		world.plug()
		world.boot()
		world.job.daily()
		helpers.assert_eq(world.copied(OWN), AFTER)
		helpers.assert_eq(world.told, 1)
	end)
end

--- What must not be taken for a refreshed copy.
local function refused_cases()
	kit.it("does not take an empty folder left at the drive's place for the copy (metrics-backup-purge)", function(root)
		local world = copier(root)
		world.first_copy()
		world.unplug()
		assert(kit.capture("mkdir " .. kit.quote(world.cloud)))
		world.purge()
		helpers.assert_eq({ world.copied(OWN), world.told }, { nil, 1 })
		assert(kit.capture("rmdir " .. kit.quote(world.cloud)))
		world.plug()
		world.now = world.now + RETRY
		world.job.daily()
		helpers.assert_eq(world.copied(OWN), AFTER)
	end)

	kit.it("waits for the vault before copying (metrics-backup-purge)", function(root)
		local world = copier(root)
		world.first_copy()
		world.vault = "locked"
		world.purge()
		helpers.assert_eq({ world.copied(OWN), world.told }, { BEFORE, 1 })
		world.vault, world.now = "unlocked", world.now + RETRY
		world.job.daily()
		helpers.assert_eq(world.copied(OWN), AFTER)
	end)

	kit.it("answers false when the due refresh cannot be recorded (metrics-backup-purge)", function(root)
		local world = copier(root)
		world.first_copy()
		world.refuse_state = true
		helpers.assert_eq(world.purge(), false)
	end)
end

--- Registers the contract.
--- @param test_helpers table Test helpers of the driver suite.
--- @param test_kit table { computer, it, env, read, write, capture, quote } of the transfer job contract.
function M.register(test_helpers, test_kit)
	helpers, kit = test_helpers, test_kit
	RETRY = require("metrics.engine.privacy.vault_data").backup.purge_retry_seconds
	helpers.describe("safety copy refresh after a purge (metrics-backup-purge)", function()
		reachable_cases()
		due_cases()
		refused_cases()
	end)
end

return M
