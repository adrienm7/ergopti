--- _shared/tests/lua/metrics/transfer/unreadable_sources_contract.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Unreadable Sources Contract
--- DESCRIPTION:
--- A folder or a file the disk refuses is not an empty one. A copy made without
--- the statistics it could not list is no complete copy, a file of them is no
--- transfer, and the remembered folder and the refresh a purge owes are never
--- written over from a file that could not be read.
--- ==============================================================================

local M = {}

local DEVICE = "f3c1a8e0-9b3d-4d2c-8a4f-2b6e1d9c0e3a"
local DEVICES_FOLDER, HOTSTRINGS_FOLDER = "home/metrics/by_device", "home/config/hotstrings"
local INCOMPLETE = "copy-failed:unreadable-folder"

-- Set by register().
local helpers, env, Service

--- A driver whose disk can refuse a folder or the remembered state.
local function driver()
	local world = { refused = {}, state = env.json.encode({ folder = "/cloud" }), runs = {}, log = {}, writes = 0 }
	local function nothing() end
	local dialogs = { warn = nothing, text = function(key) return key end }
	for _, name in ipairs({ "opened", "changed", "provision", "remind", "confirm", "show_code", "copy", "ask", "inform",
		"refuse", "choose_save", "choose_open", "choose_folder" }) do dialogs[name] = nothing end
	world.dialogs = dialogs
	local names = { [DEVICES_FOLDER] = { DEVICE }, [HOTSTRINGS_FOLDER] = { "perso.toml" } }
	world.host = {
		dialogs = dialogs, json = env.json, tool = function(name) return "/bin/" .. name end,
		run = function(_, args, on_done) world.runs[#world.runs + 1] = args; on_done(true, "") end,
		work_folder = function() return "/work" end, remove_work = nothing, write = function() return true end,
		metrics_dir = function() return "home/metrics" end, config_dir = function() return "home/config" end,
		list = function(folder)
			if world.refused[folder] then return {}, false end
			return names[folder] or {}, true
		end,
		size = function() return 12 end,
		log = function(message) world.log[#world.log + 1] = message end,
		read_state = function()
			if world.state_refused then return nil, "unreadable" end
			if not world.state then return nil, "absent" end
			return world.state
		end,
		write_state = function(text) world.state, world.writes = text, world.writes + 1; return true end,
		clock = function() return 100000 end, is_sealed = function() return true end,
		is_sealing = function() return false end, date = function() return "2026-01-01" end,
		wanted = function() return true end, reload = nothing, read_mark = nothing,
		write_mark = function() return true end, now_ms = function() return 0 end,
		keyring = function()
			return { state = function() return "unlocked" end, transfer_vault = function() return "vault" end }
		end,
	}
	world.service = Service.new(world.host)
	--- The result of a copy made now.
	world.copy = function()
		local result
		world.service.backup.now(function(value) result = value end)
		return result
	end
	return world
end

local function folder_cases()
	helpers.it("copies what it can list, but calls no copy complete without the rest", function()
		for _, refused in ipairs({ DEVICES_FOLDER, HOTSTRINGS_FOLDER }) do
			local world = driver()
			world.refused[refused] = true
			local result = world.copy()
			helpers.assert_eq({ result.ok, result.reason }, { false, INCOMPLETE }, refused)
			helpers.assert_eq(#world.runs, 1, refused)
			helpers.assert_nil(env.json.decode(world.state).copied_at, "the day's copy is still due")
			helpers.assert_eq(world.log, { "Statistics copy refused: " .. INCOMPLETE .. "." })
			world.refused = {}
			helpers.assert_eq(world.copy().ok, true, refused)
			helpers.assert_eq(env.json.decode(world.state).copied_at, 100000)
		end
	end)

	helpers.it("makes no file of statistics it could not list", function()
		local Transfer = require("metrics.engine.transfer.transfer_job")
		for _, case in ipairs({ { false, "unreadable-folder" }, { true, "nothing-to-transfer" } }) do
			local world = driver()
			local ports = { devices = function() return {}, case[1] end, read = function() end, random = function() end }
			for name, port in pairs(world.host) do ports[name] = port end
			local answers = {}
			Transfer.new(ports).export("/file", function(result, reason) answers[#answers + 1] = { result or false, reason } end)
			helpers.assert_eq(answers, { { false, case[2] } })
		end
	end)
end

local function state_cases()
	helpers.it("writes over no remembered state it could not read", function()
		local world = driver()
		local remembered = env.json.encode({ folder = "/cloud", purge_due = DEVICE })
		world.state, world.state_refused = remembered, true
		local backup = world.service.backup
		helpers.assert_nil(backup.folder())
		helpers.assert_eq(backup.set_folder("/other"), false)
		helpers.assert_eq(backup.purged(DEVICE), false, "the refresh could not be recorded")
		helpers.assert_eq(backup.owes_refresh(), true, "it may owe one")
		helpers.assert_eq({ world.state == remembered, world.writes, #world.runs }, { true, 0, 0 })
		helpers.assert_eq(#world.log, 1, "said once, not at each ask")
		helpers.assert_contains(world.log[1], "could not be read")
	end)

	helpers.it("reads the state again once the disk answers", function()
		local world = driver()
		world.state = env.json.encode({ folder = "/cloud", purge_due = DEVICE })
		world.state_refused = true
		helpers.assert_nil(world.service.backup.folder())
		world.state_refused = false
		helpers.assert_eq(world.service.backup.folder(), "/cloud")
		world.service.backup.retry_refresh()
		helpers.assert_eq(#world.runs, 1)
		helpers.assert_eq(world.service.backup.owes_refresh(), false)
	end)

	helpers.it("remembers a first choice when no state was ever written", function()
		local world = driver()
		world.state = nil
		helpers.assert_eq(world.service.backup.owes_refresh(), false)
		helpers.assert_eq(world.service.backup.set_folder("/first"), true)
		helpers.assert_eq(env.json.decode(world.state), { folder = "/first" })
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
	helpers.describe("statistics transfer over a disk that refuses (vault-transfer)", function()
		folder_cases()
		state_cases()
	end)
end

return M
