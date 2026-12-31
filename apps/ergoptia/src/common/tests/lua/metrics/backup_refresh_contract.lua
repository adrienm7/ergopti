--- common/tests/lua/metrics/backup_refresh_contract.lua

--- ==============================================================================
--- MODULE: Daily Copy Refresh Contract
--- DESCRIPTION:
--- After a purge of this computer's data.sql, the copy in the chosen folder is
--- written again at once. A folder that cannot be reached keeps the refresh due,
--- also after a restart, and the user is told the copy still holds the old history.
--- ==============================================================================

local M = {}

local OWN = "f3c1a8e0-9b3d-4d2c-8a4f-2b6e1d9c0e3a"
local FOLDER, NAME = "/cloud", "mine.backup"
local BEFORE, AFTER = "before the purge", "after it"

-- Set by register().
local helpers, env, RETRY

--- The job over one computer whose ledger and folder are strings, its state kept across restarts.
local function copier()
	local Backup = require("metrics.engine.transfer.backup_job")
	local world = { ledger = BEFORE, files = {}, away = nil, now = 1000, vault = "unlocked", writes = 0, told = 0,
		text = nil, refuse_state = false, held = nil }
	function world.boot()
		world.job = Backup.new({
			read_state = function() return world.text end,
			write_state = function(text)
				if world.refuse_state then return false end
				world.text = text
				return true
			end,
			json = env.json, clock = function() return world.now end,
			vault_state = function() return world.vault end, is_sealed = function() return true end,
			save_copy = function(path, on_done)
				world.writes = world.writes + 1
				local ledger = world.ledger
				local function finish()
					if world.away then return on_done(nil, "publish-failed") end
					world.files[path] = ledger
					on_done({})
				end
				if not world.held then return finish() end
				world.held[#world.held + 1] = finish
			end,
			holds = function(path) return world.files[path] ~= nil end,
			new_name = function() return NAME end,
			log = function() end,
			tell_stale = function() world.told = world.told + 1 end,
		})
	end
	function world.purge()
		world.ledger = AFTER
		return world.job.purged(OWN)
	end
	function world.copied() return world.files[FOLDER .. "/" .. NAME] end
	function world.first_copy()
		assert(world.job.set_folder(FOLDER))
		local done
		world.job.now(function(result) done = result end)
		assert(done.ok, tostring(done.reason))
	end
	function world.unplug() world.away, world.files = world.files, {} end
	function world.plug() world.files, world.away = world.away, nil end
	--- Ends the copy that was held, and holds none any more.
	function world.release()
		local running = world.held[1]
		world.held = nil
		running()
	end
	world.boot()
	return world
end

local function it(name, body)
	helpers.it("(metrics-backup-purge) " .. name, function() body(copier()) end)
end

--- What a reachable folder receives.
local function reachable_cases()
	it("does nothing for a purge without a chosen folder", function(world)
		helpers.assert_eq(world.purge(), true)
		world.job.daily()
		helpers.assert_eq({ world.writes, world.told, world.text }, { 0, 0, nil })
	end)

	it("writes this computer's copy again at once, and nothing else", function(world)
		world.first_copy()
		world.files[FOLDER .. "/other.backup"] = BEFORE
		world.now = 1100
		helpers.assert_eq(world.purge(), true)
		helpers.assert_eq(world.copied(), AFTER)
		helpers.assert_eq(world.files[FOLDER .. "/other.backup"], BEFORE, "the other computer's file is its own to rewrite")
		helpers.assert_eq(world.told, 0)
		helpers.assert_eq(env.json.decode(world.text).copied_at, 1000, "the day's copy keeps its own time")
		local writes = world.writes
		world.job.daily()
		helpers.assert_eq(world.writes, writes, "nothing stays due")
	end)

	it("refreshes again after a copy that was running during the purge", function(world)
		world.first_copy()
		world.held = {}
		world.job.now(function() end)
		helpers.assert_eq(world.purge(), true)
		helpers.assert_eq(#world.held, 1, "one copy at a time")
		world.release()
		helpers.assert_eq(world.copied(), BEFORE)
		world.job.daily()
		helpers.assert_eq(world.copied(), AFTER)
		helpers.assert_eq(world.told, 0, "a copy in flight is no failure")
	end)

	it("keeps a refresh due when a purge arrives during a refresh", function(world)
		world.first_copy()
		world.held = {}
		world.purge()
		world.purge()
		world.release()
		local writes = world.writes
		world.job.daily()
		helpers.assert_eq(world.writes, writes + 1)
	end)
end

--- A folder that cannot be reached.
local function due_cases()
	it("stays due while the folder is away, says so once, and runs when it is back", function(world)
		world.first_copy()
		world.unplug()
		helpers.assert_eq(world.purge(), true)
		helpers.assert_eq(world.told, 1, "the copy still holds the old history")
		local writes = world.writes
		world.job.daily()
		helpers.assert_eq(world.writes, writes, "not tried again at once")
		world.now = world.now + RETRY
		world.job.daily()
		helpers.assert_eq(world.told, 1, "said once")
		world.plug()
		world.now = world.now + RETRY
		world.job.daily()
		helpers.assert_eq({ world.copied(), world.told }, { AFTER, 1 })
	end)

	it("retries a due refresh alone when nothing makes the day's copy", function(world)
		world.first_copy()
		helpers.assert_eq(world.job.owes_refresh(), false)
		world.unplug()
		world.purge()
		helpers.assert_eq(world.job.owes_refresh(), true)
		world.plug()
		world.job.retry_refresh()
		helpers.assert_eq(world.copied(), BEFORE, "not tried again at once")
		world.now = world.now + RETRY
		world.job.retry_refresh()
		helpers.assert_eq({ world.copied(), world.job.owes_refresh() }, { AFTER, false })
		local writes = world.writes
		world.now = world.now + require("metrics.engine.transfer.backup_job").INTERVAL_SECONDS
		world.job.retry_refresh()
		helpers.assert_eq(world.writes, writes, "the day's copy is not its business")
	end)

	it("runs a due refresh after a restart", function(world)
		world.first_copy()
		world.unplug()
		world.purge()
		world.plug()
		world.boot()
		world.job.daily()
		helpers.assert_eq({ world.copied(), world.told }, { AFTER, 1 })
	end)
end

--- What must not be taken for a refreshed copy.
local function refused_cases()
	it("does not take an empty folder left at the drive's place for the copy", function(world)
		world.first_copy()
		local kept = world.files
		world.files = {}
		world.purge()
		helpers.assert_eq({ world.copied(), world.told }, { nil, 1 })
		world.files, world.now = kept, world.now + RETRY
		world.job.daily()
		helpers.assert_eq(world.copied(), AFTER)
	end)

	it("waits for the vault before copying", function(world)
		world.first_copy()
		world.vault = "locked"
		world.purge()
		helpers.assert_eq({ world.copied(), world.told }, { BEFORE, 1 })
		world.vault, world.now = "unlocked", world.now + RETRY
		world.job.daily()
		helpers.assert_eq(world.copied(), AFTER)
	end)

	it("answers false when the due refresh cannot be recorded", function(world)
		world.first_copy()
		world.refuse_state = true
		helpers.assert_eq(world.purge(), false)
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
--- @param test_env table { json = { encode, decode } }
function M.register(test_helpers, test_env)
	helpers, env = test_helpers, test_env
	RETRY = require("metrics.engine.privacy.vault_data").backup.purge_retry_seconds
	helpers.describe("daily copy refresh after a purge (metrics-backup-purge)", function()
		reachable_cases()
		due_cases()
		refused_cases()
	end)
end

return M
