--- common/tests/lua/metrics/transfer/unreadable_sources_contract.lua

--- ==============================================================================
--- MODULE: Daily Copy Unreadable Sources Contract
--- DESCRIPTION:
--- A folder or a file the disk refuses is not an empty one. A backup is told of the
--- statistics that could not be listed, and the remembered folder and the refresh a
--- purge owes are never written over from a file that could not be read.
--- ==============================================================================

local M = {}

local DEVICE, NAME = "f3c1a8e0-9b3d-4d2c-8a4f-2b6e1d9c0e3a", "mine.backup"

-- Set by register().
local helpers, env, Service, Scripted

--- A driver whose disk can refuse a folder or the remembered state.
--- @param body function (world)
local function driver(body)
	Scripted.with_backup_job(function(built)
		local host, seen = Scripted.host(env, {}, {})
		local world = { seen = seen, built = built, writes = 0 }
		seen.state = env.json.encode({ folder = "/cloud", name = NAME })
		host.list = function() return {}, not world.folder_refused end
		host.size = function() return 12 end
		host.read_state = function()
			if world.state_refused then return nil, "unreadable" end
			if not seen.state then return nil, "absent" end
			return seen.state
		end
		host.write_state = function(text) seen.state, world.writes = text, world.writes + 1 return true end
		host.keyring = function() return { state = function() return "unlocked" end } end
		world.backup = Service.new(host).backup
		body(world)
	end)
end

local function folder_cases()
	helpers.it("tells the backup which statistics could not be listed", function()
		driver(function(world)
			helpers.assert_eq({ world.built.ports.devices() }, { {}, true })
			world.folder_refused = true
			helpers.assert_eq({ world.built.ports.devices() }, { {}, false })
		end)
	end)
end

local function state_cases()
	helpers.it("writes over no remembered state it could not read", function()
		driver(function(world)
			local remembered = env.json.encode({ folder = "/cloud", name = NAME, purge_due = DEVICE })
			world.seen.state, world.state_refused = remembered, true
			local backup = world.backup
			helpers.assert_nil(backup.folder())
			helpers.assert_eq(backup.set_folder("/other"), false)
			helpers.assert_eq(backup.purged(DEVICE), false, "the refresh could not be recorded")
			helpers.assert_eq(backup.owes_refresh(), true, "it may owe one")
			helpers.assert_eq({ world.seen.state == remembered, world.writes, #world.built.requests }, { true, 0, 0 })
			helpers.assert_eq(#world.seen.log, 1, "said once, not at each ask")
			helpers.assert_contains(world.seen.log[1], "could not be read")
		end)
	end)

	helpers.it("reads the state again once the disk answers", function()
		driver(function(world)
			world.seen.state = env.json.encode({ folder = "/cloud", name = NAME, purge_due = DEVICE })
			world.state_refused = true
			helpers.assert_nil(world.backup.folder())
			world.state_refused = false
			helpers.assert_eq(world.backup.folder(), "/cloud")
			world.backup.retry_refresh()
			helpers.assert_eq(#world.built.requests, 1)
			helpers.assert_eq(world.backup.owes_refresh(), false)
		end)
	end)

	helpers.it("remembers a first choice when no state was ever written", function()
		driver(function(world)
			world.seen.state = nil
			helpers.assert_eq(world.backup.owes_refresh(), false)
			helpers.assert_eq(world.backup.set_folder("/first"), true)
			helpers.assert_eq(env.json.decode(world.seen.state).folder, "/first")
		end)
	end)

	helpers.it("tells a file that is not there from one that cannot be read", function()
		local FileHead = require("core.fs.engine.file_head")
		helpers.assert_eq({ select(2, FileHead.read("/nonexistent/file", 8)) }, { "absent" })
		helpers.assert_eq({ select(2, FileHead.read("/", 8)) }, { "unreadable" })
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
--- @param test_env table { json = { encode, decode } }
function M.register(test_helpers, test_env)
	helpers, env = test_helpers, test_env
	Service = require("metrics.engine.transfer.transfer_service")
	Scripted = require("tests.lua.metrics.transfer.service_host")
	helpers.describe("daily copy over a disk that refuses (vault-transfer)", function()
		folder_cases()
		state_cases()
	end)
end

return M
