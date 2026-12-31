--- common/tests/lua/metrics/transfer/backup_ports_contract.lua

--- ==============================================================================
--- MODULE: Daily Copy Decisions Contract
--- DESCRIPTION:
--- Plays the shared daily copy over scripted ports: what it remembers of the chosen
--- folder, when it writes, the name it gives and what it answers when the write or the
--- disk fails. The refresh a purge owes is in backup_refresh_contract.lua, and the file
--- itself is tests/lua/backup/backup_job_contract.lua's.
--- ==============================================================================

local M = {}

local NOW = 100000
local NAME = "app-system-01020304.backup"

-- Set by register().
local helpers, env, Backup

--- Ports over values the case changes. `seen.reply` answers the write; without
--- one it stays running until the case calls `seen.done`.
local function ports_of(state_text)
	local seen = { runs = {}, log = {}, state = state_text, now = NOW, reply = { {} }, writes = true,
		vault = "unlocked", sealed = true, name = NAME }
	local ports = {
		read_state = function() return seen.state end,
		write_state = function(text)
			if not seen.writes then return false end
			seen.state = text
			return true
		end,
		json = env.json,
		clock = function() return seen.now end,
		vault_state = function() return seen.vault end,
		is_sealed = function() return seen.sealed end,
		save_copy = function(path, on_done)
			seen.runs[#seen.runs + 1] = path
			seen.done = on_done
			if seen.reply then on_done(seen.reply[1], seen.reply[2]) end
		end,
		holds = function() error("no purge is due here") end,
		new_name = function() return seen.name end,
		log = function(message) seen.log[#seen.log + 1] = message end,
		tell_stale = function() error("no purge is due here") end,
	}
	return ports, seen
end

local function state_of(folder, copied_at)
	return env.json.encode({ folder = folder, name = NAME, copied_at = copied_at })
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
			{ '{"folder":"","name":"a"}', nil },
			-- Without its name, the copy could be another computer's
			{ '{"folder":"/cloud"}', nil },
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
		helpers.assert_eq(seen.log, { "Daily copy refused: copy-failed:state." })
	end)
end

local function copy_cases()
	helpers.it("(metrics-backup) writes one file of this computer's name, kept when the folder changes", function()
		local ports, seen = ports_of(nil)
		local job = Backup.new(ports)
		helpers.assert_true(job.set_folder("/cloud//"))
		local result = copy(job)
		helpers.assert_eq({ result.ok, result.folder }, { true, "/cloud//" })
		seen.name = "another.backup"
		helpers.assert_true(job.set_folder("/"))
		copy(job)
		helpers.assert_eq(seen.runs, { "/cloud/" .. NAME, "/" .. NAME })
		helpers.assert_eq(seen.log, {})
		helpers.assert_eq(env.json.decode(seen.state), { folder = "/", name = NAME, copied_at = NOW })
	end)

	helpers.it("(metrics-backup) chooses no folder without a name of its own", function()
		local ports, seen = ports_of(nil)
		seen.name = nil
		helpers.assert_eq({ Backup.new(ports).set_folder("/cloud"), seen.state }, { false, nil })
	end)

	helpers.it("(metrics-backup) writes nothing without a folder, an open vault or every row sealed", function()
		local ports, seen = ports_of("{}")
		helpers.assert_eq(copy(Backup.new(ports)).reason, "no-backup-folder")
		ports, seen = ports_of(state_of("/cloud"))
		local job = Backup.new(ports)
		seen.vault = "locked"
		helpers.assert_eq(copy(job).reason, "vault-locked")
		seen.vault, seen.sealed = "unlocked", false
		helpers.assert_eq(copy(job).reason, "copy-failed:ledger-not-sealed", "clear rows never leave")
		helpers.assert_eq(#seen.runs, 0)
	end)

	helpers.it("(metrics-backup) reports why the file was not written, and keeps the day's copy due", function()
		local ports, seen = ports_of(state_of("/cloud"))
		seen.reply = { nil, "publish-failed" }
		local result = copy(Backup.new(ports))
		helpers.assert_eq({ result.ok, result.reason }, { false, "copy-failed:publish-failed" })
		helpers.assert_eq(seen.log, { "Daily copy refused: copy-failed:publish-failed." })
		helpers.assert_nil(env.json.decode(seen.state).copied_at)
	end)

	helpers.it("(metrics-backup) does not count a copy for a folder chosen meanwhile", function()
		local ports, seen = ports_of(state_of("/cloud"))
		seen.reply = nil
		local job = Backup.new(ports)
		job.now(function() end)
		job.set_folder("/other")
		seen.done({})
		helpers.assert_nil(env.json.decode(seen.state).copied_at)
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
		seen.done({})
		seen.reply = { {} }
		helpers.assert_true(copy(job).ok, "free again once it is written")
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
		seen.reply = { nil, "publish-failed" }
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

	helpers.it("(metrics-backup) makes an automatic copy once a day", function()
		helpers.assert_true(Backup.is_due(nil, 1000))
		helpers.assert_eq(Backup.is_due(1000, 1000 + Backup.INTERVAL_SECONDS - 1), false)
		helpers.assert_true(Backup.is_due(1000, 1000 + Backup.INTERVAL_SECONDS))
		helpers.assert_true(Backup.is_due(5000, 1000), "a clock set back does not stop the copies")
	end)

	helpers.it("(metrics-backup) stops, and starts again under the same name", function()
		local ports, seen = ports_of(state_of("/cloud", 5))
		local job = Backup.new(ports)
		helpers.assert_true(job.stop())
		job.daily()
		helpers.assert_eq({ job.folder(), #seen.runs }, { nil, 0 })
		seen.name = "another.backup"
		job.set_folder("/cloud")
		job.daily()
		helpers.assert_eq(seen.runs, { "/cloud/" .. NAME })
	end)

	helpers.it("(metrics-backup) remembers that it was offered, through a restart", function()
		local ports, seen = ports_of(nil)
		local job = Backup.new(ports)
		helpers.assert_eq(job.was_offered(), false)
		helpers.assert_true(job.set_offered())
		helpers.assert_true(Backup.new((ports_of(seen.state))).was_offered())
		local refused = ports_of(nil)
		refused.read_state = function() return nil, "unreadable" end
		helpers.assert_true(Backup.new(refused).was_offered(), "nothing is asked twice on a disk that refuses")
	end)

	helpers.it("(metrics-backup) refuses to be built without one of its ports", function()
		for _, name in ipairs({ "read_state", "write_state", "clock", "vault_state", "is_sealed", "save_copy", "holds",
			"new_name", "log", "tell_stale" }) do
			local ports = ports_of("{}")
			ports[name] = nil
			local ok, failure = pcall(Backup.new, ports)
			helpers.assert_eq(ok, false, name)
			helpers.assert_true(tostring(failure):find("a backup job needs the port " .. name, 1, true) ~= nil, name)
		end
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
	end)
end

return M
