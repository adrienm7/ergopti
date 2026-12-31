--- common/tests/lua/metrics/transfer/backup_ports_contract.lua

--- ==============================================================================
--- MODULE: Statistics Backup Decisions Contract
--- DESCRIPTION:
--- Plays the shared backup job over scripted ports: what it remembers of the
--- chosen folder, what it asks the copying child for, when the automatic copy
--- runs and what it answers when the child or the disk fails. The refresh a purge
--- owes is played over real files in backup_refresh_contract.lua, and the real programs are run by
--- transfer_job_contract.lua.
--- ==============================================================================

local M = {}

local DEVICE = "f3c1a8e0-9b3d-4d2c-8a4f-2b6e1d9c0e3a"
local NOW = 100000

-- Set by register().
local helpers, env, Backup

--- Ports over values the case changes. `seen.reply` answers the child; without
--- one the child stays running until the case calls `seen.done`.
local function ports_of(state_text)
	local seen = { runs = {}, log = {}, state = state_text, now = NOW, reply = { true, "" }, writes = true }
	local ports = {
		read_state = function() return seen.state end,
		write_state = function(text)
			if not seen.writes then return false end
			seen.state = text
			return true
		end,
		json = env.json,
		clock = function() return seen.now end,
		vault_state = function() return "unlocked" end,
		is_sealed = function() return true end,
		vault_path = function() return "live/vault.key" end,
		devices = function() return { { id = DEVICE, folder = "live/one", bytes = 12 }, { id = "../x", folder = "bad", bytes = 1 } } end,
		hotstrings = function() return { { name = "perso.toml", path = "live/perso.toml" } } end,
		tool = function(name) return "/bin/" .. name end,
		run = function(script, args, on_done)
			seen.runs[#seen.runs + 1] = { script = script, args = args }
			seen.done = on_done
			if seen.reply then on_done(seen.reply[1], seen.reply[2]) end
		end,
		log = function(message) seen.log[#seen.log + 1] = message end,
		tell_stale = function() seen.told = assert(seen.told, "no purge is due here") + 1 end,
	}
	return ports, seen
end

local function state_of(folder, copied_at)
	return env.json.encode({ folder = folder, copied_at = copied_at })
end

--- The answer of a copy made now.
local function copy(job)
	local answers = {}
	job.now(function(result) answers[#answers + 1] = result end)
	helpers.assert_eq(#answers, 1, "a copy answers once")
	return answers[1]
end

local function memory_cases()
	helpers.it("(metrics-backup) reads back a chosen folder and nothing else", function()
		local cases = {
			{ state_of("/cloud", 5), "/cloud" },
			{ "5", nil },
			{ "not json", nil },
			{ '{"folder":5}', nil },
			{ '{"folder":""}', nil },
			{ nil, nil },
		}
		for index, case in ipairs(cases) do
			local job = Backup.new((ports_of(case[1])))
			helpers.assert_eq(job.folder(), case[2], tostring(index))
		end
	end)

	helpers.it("(metrics-backup) keeps the day of the last copy through a restart", function()
		for name, case in pairs({
			["copied now"] = { NOW, 0 },
			["copied a day ago"] = { NOW - Backup.INTERVAL_SECONDS, 1 },
			["no usable date"] = { "yesterday", 1 },
		}) do
			local ports, seen = ports_of(state_of("/cloud", case[1]))
			Backup.new(ports).daily()
			helpers.assert_eq(#seen.runs, case[2], name)
		end
	end)

	helpers.it("(metrics-backup) refuses a folder it cannot remember and one that is not absolute", function()
		local ports, seen = ports_of(state_of("/old", 5))
		local job = Backup.new(ports)
		seen.writes = false
		helpers.assert_eq(job.set_folder("/new"), false)
		helpers.assert_eq(job.folder(), "/old", "the previous choice stays")
		for _, path in ipairs({ 5, "cloud" }) do
			local ok, failure = pcall(job.set_folder, path)
			helpers.assert_eq(ok, false, tostring(path))
			helpers.assert_true(tostring(failure):find("a copy folder is an absolute path", 1, true) ~= nil, tostring(failure))
		end
	end)

	helpers.it("(metrics-backup) answers that the day could not be recorded", function()
		local ports, seen = ports_of(state_of("/cloud"))
		seen.writes = false
		local result = copy(Backup.new(ports))
		helpers.assert_eq({ result.ok, result.reason }, { false, "copy-failed:state" })
		helpers.assert_eq(seen.log, { "Statistics copy refused: copy-failed:state." })
	end)
end

local function copy_cases()
	helpers.it("(metrics-backup) asks for the key first, then each device folder and hotstring file", function()
		local ports, seen = ports_of(state_of("/cloud//"))
		seen.reply = { true, "metrics/vault.key\n" }
		local result = copy(Backup.new(ports))
		helpers.assert_eq(seen.runs[1].args, {
			-- "0": a whole copy, which may add files the folder does not hold yet.
			"/cloud", "0", "live/vault.key", "metrics/vault.key", "-",
			"live/one/data.sql", "metrics/by_device/" .. DEVICE .. "/data.sql", "12",
			"live/perso.toml", "hotstrings/perso.toml", "-",
		})
		helpers.assert_eq({ result.ok, result.folder, result.copied }, { true, "/cloud//", { "metrics/vault.key" } })
		helpers.assert_eq(seen.log, {})
		helpers.assert_eq(env.json.decode(seen.state).copied_at, NOW)
		for _, tool in ipairs({ "cp", "head", "mkdir", "mv", "rm" }) do
			helpers.assert_true(seen.runs[1].script:find("/bin/" .. tool .. " ", 1, true) ~= nil, tool)
		end
		helpers.assert_eq(Backup.TOOLS, { "cp", "head", "mkdir", "mv", "rm" })
	end)

	helpers.it("(metrics-backup) reports a child that stopped, naming the file when it said one", function()
		for name, case in pairs({
			["silent"] = { { false }, "copy-failed:interrupted", {} },
			["named"] = { { false, "metrics/vault.key\n!hotstrings/a\n" }, "copy-failed:hotstrings/a", { "metrics/vault.key" } },
		}) do
			local ports, seen = ports_of(state_of("/cloud"))
			seen.reply = case[1]
			local result = copy(Backup.new(ports))
			helpers.assert_eq({ result.ok, result.reason, result.copied }, { false, case[2], case[3] }, name)
			helpers.assert_eq(seen.log, { "Statistics copy refused: " .. case[2] .. "." }, name)
			helpers.assert_nil(env.json.decode(seen.state).copied_at, name)
		end
	end)

	helpers.it("(metrics-backup) runs one copy at a time", function()
		local ports, seen = ports_of(state_of("/cloud"))
		seen.reply = nil
		local job = Backup.new(ports)
		job.now(function() end)
		helpers.assert_eq(copy(job).reason, "copy-failed:already-running")
		seen.now = seen.now + Backup.RETRY_SECONDS
		job.daily()
		helpers.assert_eq(#seen.runs, 1)
		seen.done(true, "")
		seen.reply = { true, "" }
		helpers.assert_true(copy(job).ok, "free again once the child ended")
	end)
end

local function daily_cases()
	helpers.it("(metrics-backup) makes no automatic copy without a chosen folder", function()
		local ports, seen = ports_of("{}")
		Backup.new(ports).daily()
		helpers.assert_eq(#seen.runs, 0)
		helpers.assert_eq(seen.log, {})
	end)

	helpers.it("(metrics-backup) tries a failed automatic copy again after the delay, or when the clock went back", function()
		local ports, seen = ports_of(state_of("/cloud"))
		seen.reply = { false, "" }
		local job = Backup.new(ports)
		for index, case in ipairs({
			{ 0, 1 },
			{ Backup.RETRY_SECONDS - 1, 1 },
			{ Backup.RETRY_SECONDS, 2 },
			-- Back to the moment the second attempt was made: still waiting.
			{ Backup.RETRY_SECONDS, 2 },
			-- Before it: the delay counts from a time that no longer exists.
			{ Backup.RETRY_SECONDS - 1, 3 },
		}) do
			seen.now = NOW + case[1]
			job.daily()
			helpers.assert_eq(#seen.runs, case[2], tostring(index))
		end
	end)

	helpers.it("(metrics-backup) refuses to be built without one of its ports", function()
		for _, name in ipairs({ "read_state", "write_state", "clock", "vault_state", "is_sealed", "vault_path", "devices",
			"hotstrings", "tool", "run", "log", "tell_stale" }) do
			local ports = ports_of("{}")
			ports[name] = nil
			local ok, failure = pcall(Backup.new, ports)
			helpers.assert_eq(ok, false, name)
			helpers.assert_true(tostring(failure):find("a backup job needs the port " .. name, 1, true) ~= nil, name)
		end
	end)
end

--- A computer whose purge of its ledger the copy has not received.
--- @param fields table|nil Fields that replace what is remembered.
local function owing(fields)
	local state = { folder = "/cloud", copied_at = NOW, purge_due = DEVICE }
	for name, value in pairs(fields or {}) do state[name] = value or nil end
	local ports, seen = ports_of(env.json.encode(state))
	seen.told = 0
	return Backup.new(ports), seen, ports
end

local function refresh_cases()
	helpers.it("(metrics-backup-purge) owes nothing to a device folder of no device, nor without a chosen folder", function()
		for name, fields in pairs({ ["no device"] = { purge_due = "../x" }, ["no folder"] = { folder = false } }) do
			local job, seen = owing(fields)
			job.daily()
			helpers.assert_eq({ job.owes_refresh(), #seen.runs, seen.told, seen.log }, { false, 0, 0, {} }, name)
		end
	end)

	helpers.it("(metrics-backup-purge) says why the copy still holds the old history, once", function()
		local job, seen, ports = owing()
		ports.devices = function() return { { id = "0a1b2c3d-4e5f-4061-8a7b-9c0d1e2f3a4b", folder = "live/two", bytes = 3 } } end
		for _ = 1, 2 do
			job.daily()
			seen.now = seen.now + Backup.RETRY_SECONDS
		end
		helpers.assert_eq({ #seen.runs, seen.told }, { 0, 1 })
		helpers.assert_eq(seen.log, { "Statistics copy still holds the history a purge erased: copy-failed:no-ledger." })
		local again, told_before = owing({ purge_told = true })
		told_before.reply = { false, "!folder\n" }
		again.daily()
		helpers.assert_eq({ #told_before.runs, told_before.told }, { 1, 0 }, "said before the restart")
	end)

	helpers.it("(metrics-backup-purge) forgets the purge once the copy received it", function()
		local job, seen = owing({ purge_told = true })
		job.daily()
		helpers.assert_eq(seen.runs[1].args, { "/cloud", "1", "live/one/data.sql",
			"metrics/by_device/" .. DEVICE .. "/data.sql", "12" })
		helpers.assert_eq(env.json.decode(seen.state), { folder = "/cloud", copied_at = NOW })
	end)

	helpers.it("(metrics-backup-purge) leaves the day's copy to the next call", function()
		local job, seen = owing({ copied_at = false })
		job.daily()
		helpers.assert_eq(#seen.runs, 1)
		job.daily()
		helpers.assert_eq({ #seen.runs, seen.runs[2].args[2] }, { 2, "0" })
	end)

	helpers.it("(metrics-backup-purge) refreshes at once a folder chosen during a refresh", function()
		local job, seen = owing()
		seen.reply = nil
		job.daily()
		assert(job.set_folder("/other"))
		seen.reply = { true, "" }
		seen.done(true, "")
		helpers.assert_eq(job.owes_refresh(), true)
		job.daily()
		helpers.assert_eq({ #seen.runs, seen.runs[2].args[1], seen.runs[2].args[2] }, { 2, "/other", "1" })
		helpers.assert_eq(job.owes_refresh(), false)
	end)

	helpers.it("(metrics-backup-purge) refuses a purge of what is no device folder", function()
		local job = owing()
		local ok, failure = pcall(job.purged, "../x")
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(failure):find("a purged ledger names its device folder", 1, true) ~= nil, tostring(failure))
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
--- @param test_env table { json = { encode, decode } }
function M.register(test_helpers, test_env)
	helpers, env = test_helpers, test_env
	Backup = require("metrics.engine.transfer.backup_job")
	helpers.describe("statistics backup decisions (metrics-backup)", function()
		memory_cases()
		copy_cases()
		daily_cases()
		refresh_cases()
	end)
end

return M
