--- _shared/tests/lua/metrics/transfer_job_contract.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Job Contract
--- DESCRIPTION:
--- Runs the shared transfer job through the real shell, tar, gzip and openssl on
--- both Lua drivers: a file written on one computer brings its ledgers back on
--- another, holds none of their names in clear, and is refused whole when a byte
--- changed, before anything is written on the new computer.
--- ==============================================================================

local M = {}

local Quick = require("tests.lua.metrics.vault_quick")

local OLD = "f3c1a8e0-9b3d-4d2c-8a4f-2b6e1d9c0e3a"
local LEDGER = "-- ledger\nBEGIN TRANSACTION;\nINSERT INTO t VALUES ('sealed é');\nCOMMIT;\n"

local function quote(text) return "'" .. tostring(text):gsub("'", "'\\''") .. "'" end

local function read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	handle:write(text)
	handle:close()
	return true
end

--- Runs a command; its output and whether it exited with 0, on both interpreters.
local function capture(command)
	local pipe = assert(io.popen(command .. "; echo \"#$?\"", "r"))
	local output = pipe:read("*a")
	pipe:close()
	local body, code = output:match("^(.*)#(%d+)\n$")
	return code == "0", body
end

-- Set by register().
local helpers, env, Job, File, Keyring, digest

--- One computer over its own folder.
local function computer(root)
	assert(capture("mkdir -p " .. quote(root .. "/metrics/by_device") .. " " .. quote(root .. "/work")))
	local machine = { root = root, store = {}, log = {}, commands = {} }
	local function slot(name)
		return function() return machine.store[name] end, function(text) machine.store[name] = text return true end
	end
	local read_file, write_file = slot("file")
	local read_copy, write_copy = slot("copy")
	machine.keyring = Keyring.new({
		digest = digest, random = env.random, aes_encrypt = env.aes.encrypt, aes_decrypt = env.aes.decrypt,
		store_get = function() return machine.store.key end,
		store_put = function(_, raw) machine.store.key = raw return true end,
		read_file = read_file, write_file = write_file, read_copy = read_copy, write_copy = write_copy, warn = error,
	})
	machine.keyring.load()
	function machine.add(id, ledger, host)
		local folder = root .. "/metrics/by_device/" .. id
		assert(capture("mkdir -p " .. quote(folder)))
		write(folder .. "/data.sql", ledger)
		write(folder .. "/device.json", env.json.encode({ device_id = id, name = "Vieil ordinateur", host_signature = host }))
		write(folder .. "/today.log", "never transferred")
	end
	machine.ports = {
		keyring = function() return machine.keyring end,
		tool = function(name)
			local ok, path = capture("command -v " .. name)
			assert(ok, name)
			return quote((path:gsub("\n", "")))
		end,
		run = function(script, args, on_done)
			local command = "/bin/sh -c " .. quote(script) .. " sh"
			for _, value in ipairs(args) do command = command .. " " .. quote(value) end
			machine.commands[#machine.commands + 1] = command
			on_done(capture(command .. " 2>/dev/null"))
		end,
		work_folder = function()
			local path = root .. "/work/job"
			return capture("mkdir -m 700 " .. quote(path)) and path or nil
		end,
		remove_work = function(path) capture("rm -rf " .. quote(path)) end,
		write = write,
		read = function(path, count)
			local handle = io.open(path, "rb")
			if not handle then return nil end
			local bytes = handle:read(count) or ""
			handle:close()
			return bytes
		end,
		random = env.random,
		metrics_dir = function() return root .. "/metrics" end,
		devices = function()
			local devices = {}
			local _, names = capture("ls " .. quote(root .. "/metrics/by_device"))
			for id in names:gmatch("[^\n]+") do
				local folder = root .. "/metrics/by_device/" .. id
				devices[#devices + 1] = { id = id, folder = folder, bytes = #assert(read(folder .. "/data.sql")) }
			end
			return devices
		end,
		json = env.json,
		log = function(message) machine.log[#machine.log + 1] = message end,
	}
	machine.jobs = Job.new(machine.ports)
	return machine
end

--- Runs a case with a short derivation in its own folder.
local function it(name, body)
	helpers.it("(vault-transfer) " .. name, function()
		local root = os.tmpname()
		os.remove(root)
		root = root .. " l'été"
		local ok, failure = pcall(Quick.run, body, root)
		capture("rm -rf " .. quote(root))
		if not ok then error(failure, 0) end
	end)
end

--- What a job answers, called back at once by the test's runner.
local function outcome(start, ...)
	local called, result, reason = 0, nil, nil
	local args = { ... }
	args[#args + 1] = function(value, why) called, result, reason = called + 1, value, why end
	start((table.unpack or unpack)(args))
	helpers.assert_eq(called, 1, "a job answers once")
	return result, reason
end

--- Export and import.
local function transfer_cases()
	it("brings every ledger to another computer with the code alone", function(root)
		local old = computer(root .. "/old")
		local code = assert(old.keyring.create())
		old.add(OLD, LEDGER, "old-host")
		old.add("linux-tour", LEDGER .. "-- 2\n", "other-host")
		local path = root .. "/transfer file"
		helpers.assert_eq(outcome(old.jobs.export, path), 2)
		local bytes = assert(read(path))
		helpers.assert_nil(bytes:find("Vieil ordinateur", 1, true), "nothing readable without the code")
		helpers.assert_nil(bytes:find("by_device", 1, true))
		for _, command in ipairs(old.commands) do
			helpers.assert_nil(command:find("%x" .. ("%x"):rep(63)), "no key or password in an argument")
		end
		local new = computer(root .. "/new")
		local _, wrong = new.jobs.open(path, code:sub(1, -2) .. (code:sub(-1) == "0" and "1" or "0"))
		helpers.assert_eq(wrong, "check-mismatch")
		local result, reason = outcome(new.jobs.import, assert(new.jobs.open(path, code)))
		helpers.assert_true(result ~= nil, tostring(reason))
		helpers.assert_eq(result.added, 2)
		helpers.assert_eq(read(root .. "/new/metrics/by_device/" .. OLD .. "/data.sql"), LEDGER)
		helpers.assert_nil(read(root .. "/new/metrics/by_device/" .. OLD .. "/today.log"))
		local device = env.json.decode(read(root .. "/new/metrics/by_device/" .. OLD .. "/device.json"))
		helpers.assert_eq(device.host_signature, "transferred:old-host", "the folder claims no host any more")
		helpers.assert_eq(new.keyring.state(), "unlocked")
		helpers.assert_eq((new.keyring.active()), (old.keyring.active()))
		helpers.assert_eq((select(2, capture("ls " .. quote(root .. "/new/work")))), "", "no work folder is left")
		local again = outcome(new.jobs.import, assert(new.jobs.open(path, code)))
		helpers.assert_eq(again.added, 0)
		helpers.assert_eq(again.kept, 2, "what is there is never replaced")
	end)

	it("refuses a changed or cut file before writing anything", function(root)
		local old = computer(root .. "/old")
		local code = assert(old.keyring.create())
		old.add(OLD, LEDGER, "old-host")
		local path = root .. "/file"
		outcome(old.jobs.export, path)
		local bytes = read(path)
		local changed = bytes:sub(1, -2) .. string.char((bytes:byte(-1) + 1) % 256)
		for name, damaged in pairs({ changed = changed, cut = bytes:sub(1, -17) }) do
			write(path, damaged)
			local new = computer(root .. "/new-" .. name)
			local result, reason = outcome(new.jobs.import, assert(new.jobs.open(path, code)))
			helpers.assert_nil(result)
			helpers.assert_eq(reason, "damaged", name)
			helpers.assert_eq(new.keyring.state(), "absent", name)
			helpers.assert_eq((select(2, capture("ls " .. quote(new.root .. "/metrics/by_device")))), "", name)
		end
		write(path, "SQLite format 3")
		helpers.assert_eq((select(2, computer(root .. "/x").jobs.open(path, code))), "not-a-transfer")
	end)

	it("names why nothing could be transferred", function(root)
		local machine = computer(root)
		helpers.assert_eq((select(2, outcome(machine.jobs.export, root .. "/file"))), "locked")
		assert(machine.keyring.create())
		helpers.assert_eq((select(2, outcome(machine.jobs.export, root .. "/file"))), "nothing-to-transfer")
		machine.add(OLD, LEDGER, "host")
		helpers.assert_eq((select(2, outcome(machine.jobs.export, root .. "/no/such/folder/file"))), "publish-failed")
		helpers.assert_eq(#machine.log, 3)
	end)

	it("admits device folder names only", function()
		for _, name in ipairs({ OLD, "linux-tour", "a.b_c" }) do helpers.assert_true(File.is_device_folder(name), name) end
		for _, name in ipairs({ "", "..", "a..b", "../x", "a/b", ".hidden", "-rf", "a b", ("a"):rep(129) }) do
			helpers.assert_eq(File.is_device_folder(name), false, name)
		end
	end)
end

--- The copy into the chosen folder.
local function copy_cases()
	it("copies the ledgers, the key and the hotstrings into the chosen folder (metrics-backup)", function(root)
		local Backup = require("metrics.engine.transfer.backup_job")
		local machine = computer(root)
		assert(machine.keyring.create())
		machine.add(OLD, LEDGER, "host")
		write(root .. "/vault.key", "the key")
		write(root .. "/perso é.toml", "[a]\n")
		local state = { vault = "locked", sealed = false, now = 1000, text = nil }
		local job = Backup.new({
			read_state = function() return state.text end, write_state = function(text) state.text = text return true end,
			json = env.json, clock = function() return state.now end, vault_state = function() return state.vault end,
			is_sealed = function() return state.sealed end, vault_path = function() return root .. "/vault.key" end,
			devices = machine.ports.devices, tool = machine.ports.tool, run = machine.ports.run,
			hotstrings = function() return { { name = "perso é.toml", path = root .. "/perso é.toml" } } end,
			log = machine.ports.log,
			tell_stale = function() end,
		})
		helpers.assert_eq(outcome(job.now).reason, "no-backup-folder")
		helpers.assert_true(job.set_folder(root .. "/cloud/"))
		helpers.assert_eq(outcome(job.now).reason, "vault-locked")
		state.vault = "unlocked"
		helpers.assert_eq(outcome(job.now).reason, "copy-failed:ledger-not-sealed", "clear rows never leave")
		state.sealed = true
		helpers.assert_eq(outcome(job.now).reason, "copy-failed:folder", "a folder that is not there is not made")
		helpers.assert_nil(env.json.decode(state.text).copied_at)
		job.daily()
		local tries = #machine.log
		state.now = 1000 + Backup.RETRY_SECONDS - 1
		job.daily()
		helpers.assert_eq(#machine.log, tries, "a failed copy is not tried again at once")
		assert(capture("mkdir " .. quote(root .. "/cloud")))
		local result = outcome(job.now)
		helpers.assert_true(result.ok, tostring(result.reason))
		helpers.assert_eq(result.copied,
			{ "metrics/vault.key", "metrics/by_device/" .. OLD .. "/data.sql", "hotstrings/perso é.toml" })
		helpers.assert_eq(read(root .. "/cloud/metrics/by_device/" .. OLD .. "/data.sql"), LEDGER)
		helpers.assert_eq(read(root .. "/cloud/hotstrings/perso é.toml"), "[a]\n")
		helpers.assert_eq(env.json.decode(state.text).copied_at, state.now)
		local runs = #machine.commands
		job.daily()
		helpers.assert_eq(#machine.commands, runs, "one copy a day")
		state.now = state.now + Backup.INTERVAL_SECONDS
		job.daily()
		helpers.assert_eq(#machine.commands, runs + 1)
		-- A file that cannot be read keeps its previous copy
		assert(os.remove(root .. "/perso é.toml"))
		result = outcome(job.now)
		helpers.assert_eq(result.reason, "copy-failed:hotstrings/perso é.toml")
		helpers.assert_eq(#result.copied, 2)
		helpers.assert_eq(read(root .. "/cloud/hotstrings/perso é.toml"), "[a]\n")
		helpers.assert_eq((select(2, capture("find " .. quote(root .. "/cloud") .. " -name '*.part'"))), "")
	end)
end

--- What a copy never does, and when it runs alone.
local function copy_guard_cases()
	it("never replaces the live files when the configuration folder itself is chosen (metrics-backup)", function(root)
		local Backup = require("metrics.engine.transfer.backup_job")
		local machine = computer(root)
		assert(machine.keyring.create())
		machine.add(OLD, LEDGER, "host")
		write(root .. "/metrics/vault.key", "the key")
		local job = Backup.new({
			read_state = function() return nil end, write_state = function() return true end, json = env.json,
			clock = function() return 1 end, vault_state = function() return "unlocked" end,
			is_sealed = function() return true end, vault_path = function() return root .. "/metrics/vault.key" end,
			devices = machine.ports.devices, tool = machine.ports.tool, run = machine.ports.run,
			hotstrings = function() return {} end, log = machine.ports.log, tell_stale = function() end,
			tell_stale = function() end,
		})
		job.set_folder(root)
		helpers.assert_eq(outcome(job.now).reason, "copy-failed:same-folder")
		helpers.assert_eq(read(root .. "/metrics/vault.key"), "the key")
	end)

	it("makes an automatic copy once a day (metrics-backup)", function()
		local Backup = require("metrics.engine.transfer.backup_job")
		helpers.assert_true(Backup.is_due(nil, 1000))
		helpers.assert_eq(Backup.is_due(1000, 1000 + Backup.INTERVAL_SECONDS - 1), false)
		helpers.assert_true(Backup.is_due(1000, 1000 + Backup.INTERVAL_SECONDS))
		helpers.assert_true(Backup.is_due(5000, 1000), "a clock set back does not stop the copies")
	end)
end

--- A destination that is already a folder.
local function folder_cases()
	--- What a folder holds, hidden files included.
	local function listing(path) return (select(2, capture("ls -A " .. quote(path)))) end

	it("refuses to export onto a folder, or a link to one, and leaves nothing in it", function(root)
		local machine = computer(root)
		assert(machine.keyring.create())
		machine.add(OLD, LEDGER, "host")
		assert(capture("mkdir " .. quote(root .. "/taken") .. " && ln -s " .. quote(root .. "/taken") .. " " .. quote(root .. "/link")))
		for _, name in ipairs({ "taken", "link" }) do
			local result, reason = outcome(machine.jobs.export, root .. "/" .. name)
			helpers.assert_eq({ result, reason }, { nil, "publish-failed" }, name)
			helpers.assert_eq(listing(root .. "/taken"), "", name)
			helpers.assert_eq(listing(root):find(".part", 1, true), nil, name)
		end
	end)

	it("does not count a file as copied when a folder has its name (metrics-backup)", function(root)
		local Backup = require("metrics.engine.transfer.backup_job")
		local cases = { folder = "", link = "", ["part folder"] = ".part" }
		for name, suffix in pairs(cases) do
			local machine = computer(root .. "/" .. name)
			local cloud = machine.root .. "/cloud"
			local taken = cloud .. "/metrics/vault.key" .. suffix
			assert(capture("mkdir -p " .. quote(cloud .. "/metrics")))
			if name == "link" then
				assert(capture("mkdir " .. quote(cloud .. "/elsewhere") .. " && ln -s " .. quote(cloud .. "/elsewhere")
					.. " " .. quote(taken)))
			else
				assert(capture("mkdir " .. quote(taken)))
			end
			write(machine.root .. "/vault.key", "the key")
			local remembered = false
			local job = Backup.new({
				read_state = function() return env.json.encode({ folder = cloud }) end,
				write_state = function() remembered = true return true end, json = env.json,
				clock = function() return 1 end, vault_state = function() return "unlocked" end,
				is_sealed = function() return true end, vault_path = function() return machine.root .. "/vault.key" end,
				devices = function() return {} end, tool = machine.ports.tool, run = machine.ports.run,
				hotstrings = function() return {} end, log = machine.ports.log, tell_stale = function() end,
				tell_stale = function() end,
			})
			local result = outcome(job.now)
			helpers.assert_eq({ result.ok, result.reason, result.copied }, { false, "copy-failed:metrics/vault.key", {} }, name)
			helpers.assert_eq(remembered, false, name .. ": the day's copy is not recorded")
			helpers.assert_eq(listing(taken), "", name .. ": nothing was put inside")
		end
	end)
end

--- A transfer file damaged before its payload.
local function header_cases()
	it("calls a file cut or changed inside its header damaged, not a mistyped code", function(root)
		local old = computer(root .. "/old")
		local code = assert(old.keyring.create())
		old.add(OLD, LEDGER, "old-host")
		local path = root .. "/file"
		outcome(old.jobs.export, path)
		local bytes = read(path)
		local header = assert(bytes:find("\n\n", 1, true))
		for name, damaged in pairs({
			["cut after its first line"] = bytes:sub(1, #File.HEADER + 1),
			["cut inside the header"] = bytes:sub(1, header - 40),
			["a payload line lost"] = (bytes:gsub("\npayload:", "\nload:", 1)),
			["a vault line spoiled"] = (bytes:gsub("\nfolder:", "\nfolder:x", 1)),
		}) do
			write(path, damaged)
			local opened, reason = computer(root .. "/new " .. name).jobs.open(path, code)
			helpers.assert_nil(opened, name)
			helpers.assert_eq(reason, "damaged", name)
		end
		write(path, bytes)
		local _, reason = computer(root .. "/typo").jobs.open(path, code:sub(1, -6))
		helpers.assert_eq(reason, "malformed", "a code with characters missing stays a typing mistake")
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
--- @param test_env table { aes = { encrypt, decrypt }, json = { encode, decode }, random = function }
function M.register(test_helpers, test_env)
	helpers = test_helpers
	env = test_env
	Job = require("metrics.engine.transfer.transfer_job")
	File = require("metrics.engine.transfer.transfer_file")
	Keyring = require("metrics.engine.privacy.vault_keyring")
	digest = require("core.crypto.engine.sha256").digest
	helpers.describe("statistics transfer job (vault-transfer)", function()
		transfer_cases()
		header_cases()
		copy_cases()
		copy_guard_cases()
		folder_cases()
	end)
	require("tests.lua.metrics.backup_refresh_contract").register(helpers,
		{ computer = computer, it = it, env = env, read = read, write = write, capture = capture, quote = quote })
end

return M
