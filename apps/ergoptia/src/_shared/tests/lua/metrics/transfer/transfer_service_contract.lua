--- _shared/tests/lua/metrics/transfer/transfer_service_contract.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Service Contract
--- DESCRIPTION:
--- Builds the shared service over a scripted driver: which folders and hotstring
--- files the copy takes, what an opened vault tells the driver, and which notice
--- row the menu gets. transfer_job_contract.lua runs the real programs.
--- ==============================================================================

local M = {}

local A = "f3c1a8e0-9b3d-4d2c-8a4f-2b6e1d9c0e3a"

-- Set by register().
local helpers, env, Service

--- A driver's ports, and what they were asked.
--- @param files table Sizes by path: what exists on this computer.
local function host_of(files, names)
	local seen = { runs = {}, opened = 0, changed = 0, log = {} }
	local function nothing() end
	local function never() return nil end
	local dialogs = {
		opened = function() seen.opened = seen.opened + 1 end,
		changed = function() seen.changed = seen.changed + 1 end,
		provision = function(on_done) on_done(true) end,
		remind = nothing, text = function(key) return key end, confirm = nothing, show_code = nothing, copy = nothing,
		ask = nothing, inform = nothing, refuse = nothing, warn = nothing, choose_save = nothing, choose_open = nothing,
		choose_folder = nothing,
	}
	local host = {
		dialogs = dialogs, json = env.json,
		tool = function(name) return "/bin/" .. name end,
		run = function(_, args, on_done) seen.runs[#seen.runs + 1] = args on_done(true, "") end,
		work_folder = never, remove_work = nothing, write = never,
		metrics_dir = function() return "home/metrics//" end,
		config_dir = function() return "home/config//" end,
		list = function(folder) return names[folder] or {} end,
		size = function(path) return files[path] end,
		log = function(message) seen.log[#seen.log + 1] = message end,
		read_state = function() return env.json.encode({ folder = "/cloud" }) end,
		write_state = function() return true end,
		clock = function() return 1 end,
		is_sealed = function() return true end,
		is_sealing = function() return false end,
		date = function() return "2026-01-01" end,
		wanted = function() return true end,
		reload = nothing, read_mark = never, write_mark = function() return true end,
		now_ms = function() return 0 end,
		keyring = never,
	}
	return host, seen
end

--- A keyring in one state.
local function ring(state, reason)
	return {
		state = function() return state, reason end,
		active = function() return "key", "folder-id" end,
		create = function() return "code" end,
	}
end

local function copy_cases()
	helpers.it("(vault-transfer) copies the device folders that hold a ledger and the user's own hotstrings", function()
		local files = {
			["home/metrics/by_device/" .. A .. "/data.sql"] = 12, ["home/metrics/by_device/" .. A .. "/device.json"] = 3,
			["home/metrics/by_device/no-description/data.sql"] = 1,
			["home/metrics/by_device/no-ledger/device.json"] = 1,
		}
		for _, name in ipairs({ "perso.toml", ".hidden.toml", "notes.txt", "line\nbreak.toml", "toml" }) do
			files["home/config/hotstrings/" .. name] = 1
		end
		local host = host_of(files, {
			["home/metrics/by_device"] = { A, "no-description", "no-ledger" },
			["home/config/hotstrings"] = { "perso.toml", ".hidden.toml", "notes.txt", "line\nbreak.toml", "toml", "gone.toml" },
		})
		local seen_args
		host.run = function(_, args, on_done) seen_args = args on_done(true, "") end
		host.keyring = function() return ring("unlocked") end
		local result
		Service.new(host).backup.now(function(value) result = value end)
		helpers.assert_true(result.ok, tostring(result.reason))
		helpers.assert_eq(seen_args, {
			"/cloud", "0", "home/metrics/vault.key", "metrics/vault.key", "-",
			"home/metrics/by_device/" .. A .. "/data.sql", "metrics/by_device/" .. A .. "/data.sql", "12",
			"home/config/hotstrings/perso.toml", "hotstrings/perso.toml", "-",
		})
	end)

	helpers.it("(vault-transfer) tells the driver and the menu when the keeper opens a vault", function()
		local host, seen = host_of({}, {})
		host.keyring = function() return ring("absent") end
		local done
		Service.new(host).keeper.create(function(ok) done = ok end)
		helpers.assert_true(done)
		helpers.assert_eq({ seen.opened, seen.changed }, { 1, 1 })
	end)

	helpers.it("(vault-transfer) refuses to be built without one of its ports", function()
		for _, name in ipairs({ "keyring", "tool", "run", "work_folder", "remove_work", "write", "metrics_dir", "log",
			"config_dir", "list", "size", "read_state", "write_state", "clock", "is_sealed", "is_sealing", "date", "wanted",
			"reload", "read_mark", "write_mark", "now_ms" }) do
			local host = host_of({}, {})
			host[name] = nil
			local ok, failure = pcall(Service.new, host)
			helpers.assert_eq(ok, false, name)
			helpers.assert_true(tostring(failure):find("the transfer service needs the port " .. name, 1, true) ~= nil, name)
		end
		local host = host_of({}, {})
		host.dialogs.warn = nil
		local ok, failure = pcall(Service.new, host)
		helpers.assert_eq(ok, false, "a purge would have no way to say the copy still holds the old history")
		helpers.assert_true(tostring(failure):find("the transfer service needs the dialog warn", 1, true) ~= nil)
	end)
end

--- The one service of a driver, over a keyring the case changes.
local function owner_of(open)
	local built = { count = 0 }
	local owner = Service.owner(function(changed)
		built.count = built.count + 1
		local host, seen = host_of({}, {})
		host.dialogs.changed = changed
		built.host, built.seen = host, seen
		return host
	end, function() return open.ring end)
	return owner, built
end

local function owner_cases()
	helpers.it("(vault-transfer) builds one service and redraws the menu once told how", function()
		local open = {}
		local owner, built = owner_of(open)
		local service = owner.service()
		helpers.assert_eq(rawequal(owner.service(), service), true)
		helpers.assert_eq(built.count, 1)
		built.host.dialogs.changed()
		local redrawn = 0
		owner.set_on_changed(function() redrawn = redrawn + 1 end)
		built.host.dialogs.changed()
		helpers.assert_eq(redrawn, 1)
		owner._reset_for_test()
		helpers.assert_eq(rawequal(owner.service(), service), false)
		built.host.dialogs.changed()
		helpers.assert_eq(redrawn, 1, "a reset forgets the callback")
	end)

	helpers.it("(vault-transfer) says whether this computer has a vault yet", function()
		local open = {}
		local owner = owner_of(open)
		helpers.assert_true(owner.vault_absent())
		open.ring = ring("absent")
		helpers.assert_true(owner.vault_absent())
		open.ring = ring("unlocked")
		helpers.assert_eq(owner.vault_absent(), false)
	end)

	helpers.it("(vault-transfer) asks for the row of what is left to do, and none when nothing is", function()
		local Keyring = require("metrics.engine.privacy.vault_keyring")
		for notice, open in pairs({
			code = { ring = ring("unlocked") },
			recovery = { ring = ring("locked", Keyring.NEEDS_RECOVERY) },
			clear = { ring = ring("locked", "no-store") },
		}) do
			local owner = owner_of(open)
			local rows = owner.notice_rows(function(commands, getters)
				helpers.assert_type(commands.vault_notice, "function")
				local named = {}
				for name, getter in pairs(getters) do
					if getter() then named[#named + 1] = name end
					helpers.assert_eq(getter(), name == "vault_notice_is_" .. notice, name)
				end
				return named
			end)
			helpers.assert_eq(rows, { "vault_notice_is_" .. notice }, notice)
			helpers.assert_eq(owner.notice_rows(function() return nil end), {}, notice)
		end
		local quiet = owner_of({ ring = ring("locked", Keyring.PENDING) })
		helpers.assert_eq(quiet.notice_rows(function() error("no row is due") end), {})
	end)

	helpers.it("(vault-transfer) offers the former-key row while new rows are sealed", function()
		local former = Service.owner(function()
			local host = host_of({}, {})
			host.is_sealing = function() return true end
			return host
		end, function() return nil end)
		local named = former.notice_rows(function(_, getters) return { getters.vault_notice_is_former() } end)
		helpers.assert_eq(named, { true })
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
--- @param test_env table { json = { encode, decode } }
function M.register(test_helpers, test_env)
	helpers, env = test_helpers, test_env
	Service = require("metrics.engine.transfer.transfer_service")
	helpers.describe("statistics transfer service (vault-transfer)", function()
		copy_cases()
		owner_cases()
	end)
end

return M
