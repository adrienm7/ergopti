--- common/tests/lua/backup/backup_job_contract.lua

--- ==============================================================================
--- MODULE: Backup Job Contract
--- DESCRIPTION:
--- Runs the shared backup job through the real shell, tar, gzip and openssl on
--- both Lua drivers: what one computer saved comes back on another with the
--- password or the recovery code alone, nothing of it is readable without one, and
--- a damaged file changes nothing.
--- ==============================================================================

local M = {}

local Computer = require("tests.lua.metrics.transfer.shell_computer")
local Quick = require("tests.lua.metrics.vault_quick")

local quote, read, write, capture = Computer.quote, Computer.read, Computer.write, Computer.capture

local DEVICE = "f3c1a8e0-9b3d-4d2c-8a4f-2b6e1d9c0e3a"
local LEDGER = "-- ledger\nBEGIN TRANSACTION;\nCOMMIT;\n"
local PASSWORD = "l'été, \"$HOME\" 100 %"
local SETTINGS = "[hotstrings]\nsecret = true\n"
local WORDS = "# learned words, version 1\nergoptique\t4\n"
local ROUNDS = 4

-- Set by register().
local helpers, env, Job, File

--- One computer over its own folder, with settings and learned words.
local function computer(root)
	local machine = Computer.new(env, root)
	machine.words, machine.ready, machine.order = WORDS, true, {}
	local ports, tool, devices = machine.ports, machine.ports.tool, machine.ports.devices
	ports.system, ports.old_openssl = "linux", false
	ports.cipher = function() return machine.cipher end
	ports.app_version = function() return "2.0.0" end
	function ports.now() return "2026-12-30T17:00:00Z" end
	function ports.tool(name) return name == "openssl" and machine.openssl or tool(name) end
	function ports.devices() return devices(), machine.listed end
	function ports.make_folder(path) return (capture("mkdir " .. quote(path))) end
	function ports.save_settings(folder)
		if machine.no_settings then return false, "settings-failed" end
		return capture("mkdir -p " .. quote(folder .. "/config")) and write(folder .. "/config/config.toml", SETTINGS)
	end
	function ports.holds_code(folder)
		if machine.code == "unreadable" then return nil, "settings-failed" end
		return read(folder .. "/config/config.toml") ~= nil and machine.code or false
	end
	function ports.restore_settings(folder, system, with_code)
		machine.order[#machine.order + 1] = "settings"
		machine.with_code = with_code
		machine.settings, machine.system = read(folder .. "/config/config.toml"), system
		return true, nil, { path = "/kept" }
	end
	function ports.words_ready() return machine.ready end
	function ports.words()
		if machine.ready then return machine.words end
		return nil, "words-not-ready"
	end
	function ports.bring_words(text)
		machine.order[#machine.order + 1] = "words"
		machine.brought = text
		return { added = 1 }
	end
	machine.jobs = Job.new(ports)
	return machine
end

--- Makes one program of a computer stop on a full disk, after it did part of its work.
local function fill_disk(machine, name)
	local real, script = machine.ports.tool(name), machine.root .. "/full " .. name
	write(script, "#!/bin/sh\n" .. real .. " \"$@\"\nexit 1\n")
	assert(capture("chmod 700 " .. quote(script)))
	local tool = machine.ports.tool
	function machine.ports.tool(asked) return asked == name and quote(script) or tool(asked) end
end

--- What a job answers, called back at once by the test's runner.
local answer = require("tests.lua.metrics.transfer.outcome")
local function outcome(start, ...) return answer(helpers, start, ...) end

--- Runs a case with short derivations in its own folder.
local function it(name, body)
	helpers.it("(backup-file) " .. name, function()
		local root = os.tmpname()
		os.remove(root)
		root = root .. " l'été"
		local rounds = File.PASSWORD_ITERATIONS
		File.PASSWORD_ITERATIONS = ROUNDS
		local ok, failure = pcall(Quick.run, body, root)
		File.PASSWORD_ITERATIONS = rounds
		capture("rm -rf " .. quote(root))
		if not ok then error(failure, 0) end
	end)
end

--- A computer with a vault, a ledger and one saved file.
local function saved(root, request)
	local old = computer(root .. "/old")
	local code = assert(old.keyring.create())
	old.add(DEVICE, LEDGER, "old")
	request.path = root .. "/backup file"
	local result, reason = outcome(old.jobs.save, request)
	helpers.assert_nil(reason)
	return old, code, request.path, result
end

--- Opens a file on another computer and restores it.
local function restored(root, path, secret, prepare)
	local new = computer(root)
	if prepare then prepare(new) end
	local opened, reason = outcome(new.jobs.open, path, secret)
	helpers.assert_true(opened ~= nil, tostring(reason))
	helpers.assert_nil(new.settings, "opening changes nothing")
	return new, assert(outcome(new.jobs.restore, opened)), opened
end

--- One entry of a tar archive.
local function tar_entry(name, kind, content, link)
	local head = name .. ("\0"):rep(100 - #name) .. "0000644\0" .. "0000000\0" .. "0000000\0"
		.. string.format("%011o\0", #content) .. "00000000000\0"
	local tail = kind .. link .. ("\0"):rep(100 - #link) .. "ustar\00000" .. ("\0"):rep(247)
	local sum = 8 * 32
	for char in (head .. tail):gmatch(".") do sum = sum + char:byte() end
	return head .. string.format("%06o\0 ", sum) .. tail .. content .. ("\0"):rep(-#content % 512)
end

--- A backup file whose archive holds these entries beside the settings.
local function forged(root, name, entries)
	local machine = computer(root .. "/forger " .. name)
	local archive, script = root .. "/archive " .. name, root .. "/tar " .. name
	write(archive, tar_entry("settings/config/config.toml", "0", SETTINGS, "") .. entries .. ("\0"):rep(1024))
	-- Called as: tar -C <folder> -cf <archive> <names>
	write(script, "#!/bin/sh\ncp " .. quote(archive) .. " \"$4\"\n")
	assert(capture("chmod 700 " .. quote(script)))
	local tool = machine.ports.tool
	function machine.ports.tool(asked) return asked == "tar" and quote(script) or tool(asked) end
	machine.words = ""
	local path = root .. "/file " .. name
	assert(outcome(machine.jobs.save, { path = path, password = PASSWORD }))
	return path
end

local function round_trip_cases()
	it("brings everything back with the password or the recovery code", function(root)
		local old, code, path, result = saved(root, { password = PASSWORD, statistics = true })
		helpers.assert_eq(result.computers, 1)
		helpers.assert_eq(result.words_bytes, #WORDS)
		local bytes = read(path)
		for _, clear in ipairs({ "Vieil ordinateur", "ergoptique", "hotstrings", "by_device", "2026" }) do
			helpers.assert_nil(bytes:find(clear, 1, true), clear .. " is not readable")
		end
		for _, command in ipairs(old.commands) do
			helpers.assert_nil(command:find("%x" .. ("%x"):rep(63)), "no key in an argument")
			helpers.assert_nil(command:find("100 %", 1, true), "no password in an argument")
		end
		for name, secret in pairs({ password = PASSWORD, code = code }) do
			local new, back, opened = restored(root .. "/" .. name, path, secret)
			helpers.assert_eq(opened.note.system, "linux")
			helpers.assert_eq(opened.note.made_at, "2026-12-30T17:00:00Z")
			helpers.assert_eq(back.computers.added, 1)
			helpers.assert_eq(back.words.added, 1)
			helpers.assert_eq(new.brought, WORDS)
			helpers.assert_eq(new.settings, SETTINGS)
			helpers.assert_eq(new.system, "linux")
			helpers.assert_eq(table.concat(new.order, " "), "words settings", "the settings start the program again: last")
			helpers.assert_eq(read(new.root .. "/metrics/by_device/" .. DEVICE .. "/data.sql"), LEDGER)
			helpers.assert_eq((new.keyring.active()), (old.keyring.active()), "the statistics can be read here")
			helpers.assert_eq((select(2, capture("ls " .. quote(new.root .. "/work")))), "", "nothing is left in clear")
		end
	end)

	it("leaves the statistics out unless they are asked for", function(root)
		local _, _, path, result = saved(root, { password = PASSWORD, statistics = false })
		helpers.assert_eq(result.computers, 0)
		local new, back = restored(root .. "/new", path, PASSWORD)
		helpers.assert_eq(back.computers.added, 0)
		helpers.assert_eq(new.keyring.state(), "absent", "a key nothing here needs stays out")
		helpers.assert_eq(new.settings, SETTINGS)
	end)

	it("opens a file without a password with the recovery code alone", function(root)
		local _, code, path = saved(root, { statistics = true })
		restored(root .. "/new", path, code)
		helpers.assert_eq((select(2, outcome(computer(root .. "/x").jobs.open, path, PASSWORD))), "wrong-secret")
	end)

	it("saves without a vault under the password, and says what needs one", function(root)
		local old = computer(root .. "/old")
		old.words = ""
		local path = root .. "/file"
		helpers.assert_eq((select(2, outcome(old.jobs.save, { path = path }))), "vault-locked")
		helpers.assert_eq((select(2, outcome(old.jobs.save, { path = path, password = PASSWORD, statistics = true }))), "vault-locked")
		assert(outcome(old.jobs.save, { path = path, password = PASSWORD }))
		local new = restored(root .. "/new", path, PASSWORD)
		helpers.assert_nil(new.brought, "no word to bring")
	end)

	it("derives the same key where openssl knows no PBKDF2", function(root)
		local _, _, path = saved(root, { password = PASSWORD, statistics = false })
		local new = computer(root .. "/new")
		local old_openssl = root .. "/openssl"
		write(old_openssl, "#!/bin/sh\nfor word in \"$@\"; do [ \"$word\" = -pbkdf2 ] && exit 1; done\nexec openssl \"$@\"\n")
		assert(capture("chmod 700 " .. quote(old_openssl)))
		new.openssl = quote(old_openssl)
		helpers.assert_eq((select(2, outcome(new.jobs.open, path, PASSWORD))), "derive-failed")
		new.ports.old_openssl = true
		assert(outcome(new.jobs.open, path, PASSWORD))
	end)
end

local function vector_cases()
	it("opens the file every system opens", function(root)
		local vector = env.vectors
		local path = root .. " vector"
		write(path, env.decode_base64(vector.file_base64))
		for name, secret in pairs({ password = vector.password, code = vector.recovery_code }) do
			local new, back, opened = restored(root .. "/" .. name, path, secret)
			for field, value in pairs(vector.note) do helpers.assert_eq(opened.note[field], value, field) end
			helpers.assert_eq(back.computers.added, 1)
			helpers.assert_eq(new.brought, vector.words)
			helpers.assert_eq(new.settings, vector.settings)
			helpers.assert_eq(read(new.root .. "/metrics/by_device/" .. vector.device .. "/data.sql"), vector.data_sql)
			helpers.assert_eq((new.keyring.active()), vector.folder_key)
		end
		os.remove(path)
	end)
end

local function full_disk_cases()
	-- Every program of the scripts exits with an error when a write is refused
	it("keeps the earlier file when the disk fills during any step of a save", function(root)
		for _, name in ipairs({ "mkdir", "cp", "head", "tar", "gzip", "openssl", "cat" }) do
			local machine = computer(root .. "/" .. name)
			assert(machine.keyring.create())
			machine.add(DEVICE, LEDGER, "old")
			local path = machine.root .. "/file"
			write(path, "the earlier backup")
			fill_disk(machine, name)
			local result = outcome(machine.jobs.save, { path = path, statistics = true })
			helpers.assert_nil(result, name)
			helpers.assert_eq(read(path), "the earlier backup", name)
			helpers.assert_nil(read(path .. ".part"), name)
			helpers.assert_eq((select(2, capture("ls " .. quote(machine.root .. "/work")))), "", name)
		end
	end)

	it("keeps the earlier file when the password cannot be handed to its derivation", function(root)
		local machine = computer(root)
		assert(machine.keyring.create())
		local path = root .. "/file"
		write(path, "the earlier backup")
		local store = machine.ports.write
		machine.ports.write = function(target, text)
			if target:sub(-#"/secret") == "/secret" then return false end
			return store(target, text)
		end
		local result, reason = outcome(machine.jobs.save, { path = path, password = PASSWORD })
		helpers.assert_eq({ result, reason, read(path) }, { nil, "write-failed", "the earlier backup" })
	end)

	it("changes nothing when the disk fills during a restore, and restores once there is room", function(root)
		local _, _, path = saved(root, { password = PASSWORD, statistics = true })
		for _, name in ipairs({ "tail", "gzip", "tar", "cp" }) do
			local new = computer(root .. "/" .. name)
			local opened = assert(outcome(new.jobs.open, path, PASSWORD))
			local tool = new.ports.tool
			fill_disk(new, name)
			helpers.assert_nil((outcome(new.jobs.restore, opened)), name)
			helpers.assert_eq(#new.order, 0, name)
			helpers.assert_eq((select(2, capture("ls -A " .. quote(new.root .. "/metrics")))), "by_device\n", name)
			helpers.assert_eq((select(2, capture("ls -A " .. quote(new.root .. "/metrics/by_device")))), "", name)
			new.ports.tool = tool
			helpers.assert_eq(assert(outcome(new.jobs.restore, opened)).computers.added, 1, name)
		end
	end)
end

local function code_cases()
	it("brings nothing back before someone answered about the code", function(root)
		local _, _, path = saved(root, { password = PASSWORD, statistics = true })
		for name, with_code in pairs({ without = false, with = true }) do
			local new = computer(root .. "/" .. name)
			new.code = { code = true, elsewhere = {}, launchers = 2 }
			local opened = assert(outcome(new.jobs.open, path, PASSWORD))
			helpers.assert_eq(assert(outcome(new.jobs.restore, opened)), { asks_code = { code = true, elsewhere = {}, launchers = 2 } })
			helpers.assert_eq(#new.order, 0)
			helpers.assert_eq(new.keyring.state(), "absent")
			helpers.assert_eq((select(2, capture("ls " .. quote(new.root .. "/work")))), "", "nothing waits in clear")
			assert(outcome(function(on_done) new.jobs.restore(opened, on_done, with_code) end))
			helpers.assert_eq(new.with_code, with_code)
			helpers.assert_eq(new.settings, SETTINGS)
		end
		local new = computer(root .. "/unreadable")
		new.code = "unreadable"
		local _, reason = outcome(new.jobs.restore, assert(outcome(new.jobs.open, path, PASSWORD)))
		helpers.assert_eq(reason, "settings-failed")
		helpers.assert_eq(#new.order, 0)
	end)

	it("refuses an archive that leaves its folder or holds a link", function(root)
		assert(capture("mkdir -p " .. quote(root)))
		local fine = restored(root .. "/fine", forged(root, "fine", tar_entry("settings/config/a..b.toml", "0", "x", "")), PASSWORD)
		helpers.assert_eq(fine.settings, SETTINGS)
		local outside = root .. "/outside.toml"
		for name, entries in pairs({
			parent = tar_entry("../outside.toml", "0", "x", ""),
			climbing = tar_entry("settings/../../outside.toml", "0", "x", ""),
			ending = tar_entry("settings/..", "5", "", ""),
			absolute = tar_entry("/outside.toml", "0", "x", ""),
			link = tar_entry("settings/config/link.toml", "2", "", outside),
			["hard link"] = tar_entry("settings/config/hard.toml", "1", "", "settings/config/config.toml"),
		}) do
			local path = forged(root, name, entries)
			local new = computer(root .. "/" .. name)
			local result, reason = outcome(new.jobs.restore, assert(outcome(new.jobs.open, path, PASSWORD)))
			helpers.assert_nil(result, name)
			helpers.assert_eq(reason, "unpack-failed", name)
			helpers.assert_eq(#new.order, 0, name)
		end
		helpers.assert_nil(read(outside))
	end)
end

local function refusal_cases()
	it("changes nothing from a file that is damaged, cut or not one", function(root)
		local _, _, path = saved(root, { password = PASSWORD, statistics = true })
		local bytes = read(path)
		local changed = bytes:sub(1, -2) .. string.char((bytes:byte(-1) + 1) % 256)
		for name, damaged in pairs({ changed = changed, cut = bytes:sub(1, -17) }) do
			write(path, damaged)
			local new = computer(root .. "/" .. name)
			local _, reason = outcome(new.jobs.restore, assert(outcome(new.jobs.open, path, PASSWORD)))
			helpers.assert_eq(reason, "damaged", name)
			helpers.assert_eq(#new.order, 0, name)
			helpers.assert_eq(new.keyring.state(), "absent", name)
		end
		local machine = computer(root .. "/x")
		for reason, text in pairs({
			["not-a-backup"] = "SQLite format 3", newer = "ergopti-backup-v2\nanything\n\n",
			damaged = bytes:sub(1, 200), ["wrong-secret"] = bytes,
		}) do
			write(path, text)
			helpers.assert_eq((select(2, outcome(machine.jobs.open, path, "another password"))), reason)
		end
		helpers.assert_eq((select(2, outcome(machine.jobs.open, root .. "/nowhere", PASSWORD))), "unreadable")
	end)

	it("says why nothing was saved, and leaves no file", function(root)
		local machine = computer(root)
		assert(machine.keyring.create())
		machine.add(DEVICE, LEDGER, "old")
		local request = { path = root .. "/file", password = PASSWORD, statistics = true }
		local function refused(reason)
			helpers.assert_eq((select(2, outcome(machine.jobs.save, request))), reason)
			helpers.assert_nil(read(request.path), reason)
		end
		machine.no_settings = true
		refused("settings-failed")
		machine.no_settings, machine.ready = nil, false
		refused("words-not-ready")
		machine.ready, machine.listed = true, false
		refused(require("metrics.engine.transfer.transfer_file").UNREADABLE_FOLDER)
		machine.listed, request.password = nil, "été été"
		refused("short-password")
		request.password, request.path = PASSWORD, root .. "/no/such/folder/file"
		refused("publish-failed")
	end)

	it("puts nothing in a folder that has the file's name, nor behind a link to one", function(root)
		local machine = computer(root)
		assert(capture("mkdir " .. quote(root .. "/taken") .. " && ln -s " .. quote(root .. "/taken") .. " " .. quote(root .. "/link")))
		for _, name in ipairs({ "taken", "link" }) do
			local _, reason = outcome(machine.jobs.save, { path = root .. "/" .. name, password = PASSWORD })
			helpers.assert_eq(reason, "publish-failed", name)
			helpers.assert_eq((select(2, capture("ls -A " .. quote(root .. "/taken")))), "", name)
			helpers.assert_nil((select(2, capture("ls -A " .. quote(root)))):find(".part", 1, true), name)
		end
	end)

	it("waits for the learned words before anything comes back", function(root)
		local _, _, path = saved(root, { password = PASSWORD, statistics = true })
		local new = computer(root .. "/new")
		new.ready = false
		local _, reason = outcome(new.jobs.restore, assert(outcome(new.jobs.open, path, PASSWORD)))
		helpers.assert_eq(reason, "words-not-ready")
		helpers.assert_eq(new.keyring.state(), "absent")
	end)
end

--- Registers the contract.
--- @param test_helpers table The driver's test helpers.
--- @param test_env table { aes = { encrypt, decrypt }, json = { encode, decode }, random,
---   decode_base64, vectors = decoded backup_vectors.json }
function M.register(test_helpers, test_env)
	helpers, env = test_helpers, test_env
	Job, File = require("settings.engine.backup.backup_job"), require("settings.engine.backup.backup_file")
	helpers.describe("the backup job", function()
		round_trip_cases()
		vector_cases()
		full_disk_cases()
		code_cases()
		refusal_cases()
	end)
end

return M
