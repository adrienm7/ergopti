--- tests/unit/updater/engine/install/test_config_backup_ports.lua

--- ==============================================================================
--- MODULE: Configuration Backup Ports (Linux)
--- DESCRIPTION:
--- What the backup reads and writes on a real disk, what it refuses to open, and
--- the sentence logged when no backup can be made.
--- ==============================================================================

local helpers = require("tests.helpers")
local Paths = require("core.fs.engine.paths")

local function quote(value) return "'" .. tostring(value):gsub("'", "'\\''") .. "'" end

local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(text))
	assert(handle:close())
end

--- Loads the driver's backup module with a recording logger and a view of the
--- ports it hands to the shared owner, over a scratch folder removed afterwards.
--- stubs replaces modules for the length of the test.
local function with_backup(callback, stubs)
	local uv = require("luv")
	local dir = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-backup-ports-XXXXXX"))
	local lines, seen = {}, {}
	local logger = {}
	for _, level in ipairs({ "trace", "debug", "info", "start", "success", "done", "warn", "error" }) do
		logger[level] = function(tag, message, ...)
			lines[#lines + 1] = level .. " " .. tag .. " " .. string.format(message, ...)
		end
	end
	local Core = require("updater.engine.config_backup.core")
	local replaced = { ["core.logger.engine.shim"] = logger,
		["updater.engine.config_backup.core"] = { rules = Core.rules, marker = Core.marker, SCHEMA_VERSION = Core.SCHEMA_VERSION,
			new = function(options) seen.options = options; return Core.new(options) end } }
	for name, stub in pairs(stubs or {}) do replaced[name] = stub end
	local held = {}
	for name, stub in pairs(replaced) do held[name] = { package.loaded[name] }; package.loaded[name] = stub end
	local held_binding = package.loaded["updater.engine.config_backup.binding"]
	package.loaded["updater.engine.config_backup.binding"] = nil
	local ok, err = pcall(function()
		local Backup = helpers.load_module("updater.engine.config_backup")
		callback({ Backup = Backup, dir = dir, lines = lines, seen = seen,
			ports = function()
				Backup._overrides = { roots = { { id = "config", dir = dir } } }
				assert(Backup.owner())
				Backup._overrides = nil
				return seen.options
			end,
			said = function(line)
				for _, held_line in ipairs(lines) do if held_line == line then return true end end
				return false
			end })
	end)
	for name, value in pairs(held) do package.loaded[name] = value[1] end
	package.loaded["updater.engine.config_backup.binding"] = held_binding
	package.loaded["updater.engine.config_backup"] = nil
	os.execute("chmod -R u+rwx " .. quote(dir) .. " && rm -rf " .. quote(dir))
	if not ok then error(err, 0) end
end

helpers.describe("configuration backup folder listing (Linux)", function()
	helpers.it("(backup-list) names what it will not open", function()
		with_backup(function(t)
			assert(os.execute("mkfifo " .. quote(t.dir .. "/pipe")))
			assert(require("luv").fs_symlink(t.dir .. "/gone", t.dir .. "/dangling"))
			assert(require("luv").fs_symlink(t.dir .. "/pipe", t.dir .. "/to-pipe"))
			local kinds = {}
			for _, entry in ipairs(assert(t.Backup._list(t.dir))) do kinds[entry.name] = entry.kind end
			helpers.assert_eq(kinds, { pipe = "other", dangling = "other", ["to-pipe"] = "other" })
		end)
	end)

	helpers.it("(backup-list) refuses a link whose target cannot be known, saying why", function()
		with_backup(function(t)
			assert(require("luv").fs_symlink(t.dir .. "/loop", t.dir .. "/loop"))
			local entries, reason = t.Backup._list(t.dir)
			helpers.assert_nil(entries)
			local prefix = "cannot classify " .. t.dir .. "/loop: "
			helpers.assert_eq(reason:sub(1, #prefix), prefix)
			helpers.assert_contains(reason:sub(#prefix + 1), "ELOOP")
		end)
	end)

	helpers.it("(backup-list) tells an absent folder from one it cannot list", function()
		with_backup(function(t)
			write(t.dir .. "/file", "x")
			helpers.assert_eq({ t.Backup._list(t.dir .. "/nothing") }, { nil, "absent" })
			helpers.assert_eq({ t.Backup._list(t.dir .. "/file") }, { nil, "not a folder" })
			local entries, reason = t.Backup._list(t.dir .. "/file/under")
			helpers.assert_nil(entries)
			helpers.assert_contains(reason, "ENOTDIR")
			assert(os.execute("mkdir " .. quote(t.dir .. "/closed") .. " && chmod 0 " .. quote(t.dir .. "/closed")))
			local closed, denied = t.Backup._list(t.dir .. "/closed")
			helpers.assert_nil(closed)
			helpers.assert_true(type(denied) == "string" and denied ~= "" and denied ~= "cannot list", tostring(denied))
		end)
	end)
end)

helpers.describe("configuration restore cut in the middle (Linux)", function()
	helpers.it("(config-cut) undoes at the start a restore the power cut, reads the store again and tells it", function()
		local dir
		local told = {}
		with_backup(function(t)
			dir = t.dir
			local io_port = t.ports().io
			t.Backup._overrides = { roots = { { id = "config", dir = t.dir } }, io = io_port }
			local owner = assert(t.Backup.owner())
			local config = t.dir .. "/config.toml"
			local function write(path, text)
				local handle = assert(io.open(path, "wb"))
				handle:write(text)
				handle:close()
			end
			local function read(path)
				local handle = assert(io.open(path, "rb"))
				local text = handle:read("*a")
				handle:close()
				return text
			end
			write(config, "old\n")
			local pre = assert(owner.create("pre_restore", {}))
			write(config, "half\n")
			write(owner.folder .. "/restore-unfinished.json", '{"schema_version":1,"pre":"' .. pre.id .. '","added":[]}')
			t.Backup.recover()
			helpers.assert_eq(read(config), "old\n")
			write(config, "mine\n")
			t.Backup.recover()
			helpers.assert_eq(read(config), "mine\n", "once only")
			t.Backup.recover()
			helpers.assert_eq(told, {}, "nothing is told before the language is known")
			t.Backup.tell_undone()
			t.Backup.tell_undone()
			helpers.assert_eq(told, { { require("core.i18n.engine.i18n").get("dialog.backup.restore_undone"), { level = "warning" } } })
		end, { ["platform.system.notifier"] = { send = function(...) told[#told + 1] = { ... }; return true end },
			 ["settings.engine.paths"] = setmetatable({ get_config_dir = function() return dir end },
			{ __index = require("settings.engine.paths") }) })
	end)
end)

helpers.describe("configuration backup file ports (Linux)", function()
	helpers.it("knows what Linux runs (config-code-here)", function()
		with_backup(function(t) helpers.assert_eq(t.ports().rules.personal_code.system, "linux") end)
	end)

	helpers.it("(backup-ports) classifies a folder, a missing one and anything else", function()
		with_backup(function(t)
			local port = t.ports().io
			write(t.dir .. "/file", "x")
			helpers.assert_eq({ port.directory_status(t.dir) }, { "present" })
			helpers.assert_eq({ port.directory_status(t.dir .. "/nothing") }, { "absent" })
			helpers.assert_eq({ port.directory_status(t.dir .. "/file") }, { "error", "not a folder" })
			local status, detail = port.directory_status(t.dir .. "/file/under")
			helpers.assert_eq(status, "error")
			helpers.assert_contains(detail, "ENOTDIR")
		end)
	end)

	helpers.it("(backup-ports) reads bytes, and says why there are none", function()
		with_backup(function(t)
			local port = t.ports().io
			write(t.dir .. "/file", "a\0b")
			helpers.assert_eq(port.read(t.dir .. "/file"), "a\0b")
			helpers.assert_eq({ port.read(t.dir .. "/nothing") }, { nil, "absent" })
			local content, reason = port.read(t.dir)
			helpers.assert_nil(content)
			helpers.assert_true(type(reason) == "string" and reason ~= "" and reason ~= "absent" and reason ~= "nil", tostring(reason))
		end)
	end)

	helpers.it("(backup-ports) makes folders and reports the ones it could not", function()
		with_backup(function(t)
			local port = t.ports().io
			write(t.dir .. "/file", "x")
			helpers.assert_eq(port.make_dir(t.dir .. "/a/b"), true)
			helpers.assert_eq(port.make_dir(t.dir .. "/a/b"), true)
			helpers.assert_eq({ port.make_dir(t.dir .. "/file/under") }, { nil, "mkdir failed" })
			helpers.assert_eq(port.make_dir_exclusive(t.dir .. "/new"), true)
			helpers.assert_eq({ port.make_dir_exclusive(t.dir .. "/new") }, { nil, "mkdir failed" })
		end)
	end)

	helpers.it("(backup-ports) creates only a new file and replaces only a readable one", function()
		with_backup(function(t)
			local port = t.ports().io
			helpers.assert_eq(port.create(t.dir .. "/file", "one"), true)
			helpers.assert_true(not port.create(t.dir .. "/file", "two"), "a backup copy is never overwritten")
			helpers.assert_eq(port.read(t.dir .. "/file"), "one")
			helpers.assert_eq(port.replace(t.dir .. "/file", "three"), true)
			helpers.assert_eq(port.replace(t.dir .. "/other", "four"), true)
			helpers.assert_eq({ port.read(t.dir .. "/file"), port.read(t.dir .. "/other") }, { "three", "four" })
			local done, reason = port.replace(t.dir, "five")
			helpers.assert_nil(done)
			helpers.assert_true(type(reason) == "string" and reason ~= "" and reason ~= "nil", tostring(reason))
		end)
	end)

	helpers.it("(backup-ports) stamps a backup in UTC and reads a manifest strictly", function()
		with_backup(function(t)
			local options = t.ports()
			local before = os.time()
			local time = options.clock()
			local year, month, day, hour, minute, second = time.iso:match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)Z$")
			helpers.assert_eq(time.stamp, year .. month .. day .. "-" .. hour .. minute .. second)
			local stamped = false
			for at = before, os.time() do stamped = stamped or time.iso == os.date("!%Y-%m-%dT%H:%M:%SZ", at) end
			helpers.assert_true(stamped, time.iso)
			helpers.assert_nil(options.json.decode("["), "broken text is no manifest")
			helpers.assert_eq({ options.json.decode('{"files":null}') }, { nil, "null file list" })
			helpers.assert_true(type(options.json.decode('{"files":{}}')) == "table")
			helpers.assert_eq(options.json.decode("7"), 7)
		end)
	end)
end)

helpers.describe("configuration backup refusals (Linux)", function()
	local function refused(t, reason, line)
		helpers.assert_eq({ t.Backup.owner() }, { nil, reason })
		helpers.assert_true(t.said("error updater.engine.config_backup " .. line), line .. "\n" .. table.concat(t.lines, "\n"))
	end

	helpers.it("(backup-defaults) says when the shared rules cannot be read", function()
		for _, case in ipairs({ { nil, "the shared updater defaults are unreadable" },
			{ "absent.json", "the shared updater defaults are unreadable" },
			{ "broken.json", "the shared updater defaults are not JSON" } }) do
			with_backup(function(t)
				write(t.dir .. "/broken.json", "[")
				local real = Paths.shared
				Paths.shared = function() return case[1] and (t.dir .. "/" .. case[1]) or nil end
				local ok, err = pcall(refused, t, case[2], "Configuration backup unavailable: " .. case[2] .. ".")
				Paths.shared = real
				if not ok then error(err, 0) end
			end)
		end
	end)

	helpers.it("(backup-roots) refuses when a store's path is unknown", function()
		for _, stub in ipairs({ {}, { path = "x" }, 7 }) do
			with_backup(function(t)
				refused(t, "settings store unavailable", "Configuration backup refused: the settings store path is unknown.")
			end, { ["core.fs.adapters.storage"] = stub })
			with_backup(function(t)
				refused(t, "API entries store unavailable", "Configuration backup refused: the API entries path is unknown.")
			end, { ["ai.engine.settings.api_entries"] = stub })
		end
	end)

	helpers.it("(backup-api-entries) refuses an entries file it cannot read", function()
		local at = {}
		with_backup(function(t)
			at.path = t.dir
			local count, reason = t.Backup._plaintext_api_keys(t.dir)
			helpers.assert_nil(count)
			helpers.assert_true(type(reason) == "string" and reason ~= "" and reason ~= "nil", tostring(reason))
			refused(t, "API entries unreadable",
				"Configuration backup refused: '" .. t.dir .. "' could not be read: " .. reason .. ".")
		end, { ["ai.engine.settings.api_entries"] = { path = function() return at.path end } })
	end)

	helpers.it("(backup-api-entries) counts only the keys written in plaintext", function()
		with_backup(function(t)
			local path = t.dir .. "/api_keys.json"
			for text, count in pairs({
				['{"entries":[{"token":"sk-1"},{"token":""},{"token":"secret-service:a#1"},{"token":7},"row",{"token":"sk-2"}]}'] = 2,
				['{"entries":7}'] = 1, ["7"] = 1, ['{"entries":[]}'] = 0,
			}) do
				write(path, text)
				helpers.assert_eq(t.Backup._plaintext_api_keys(path), count, text)
			end
		end)
	end)

	helpers.it("(backup-api-entries) warns that plaintext keys stay out, in the order of the roots", function()
		local at = {}
		with_backup(function(t)
			at.path = t.dir .. "/api_keys.json"
			write(at.path, '{"entries":[{"token":"sk-1"}]}')
			local ids = {}
			for _, root in ipairs(assert(t.Backup._default_roots())) do ids[#ids + 1] = root.id end
			helpers.assert_eq(ids, { "config", "settings_store", "desktop_widgets" })
			helpers.assert_true(t.said("warn updater.engine.config_backup The backup leaves '" .. at.path
				.. "' out: 1 API key(s) there are still plaintext."), table.concat(t.lines, "\n"))
		end, { ["ai.engine.settings.api_entries"] = { path = function() return at.path end } })
	end)
end)

helpers.describe("configuration backup failure words (Linux)", function()
	--- A writer that answers one classified result for every read.
	local function writer(...)
		local answer = { ... }
		local real = require("core.text.engine.toml_codec.writer")
		return { read_classified = function(path)
				if path:find("defaults.json", 1, true) then return real.read_classified(path) end
				return answer[1], answer[2], answer[3]
			end,
			publish_if_unchanged = real.publish_if_unchanged }
	end

	helpers.it("(backup-ports) says absent for an absent file, and the writer's detail for another failure", function()
		for _, case in ipairs({
			{ { nil, "absent", "no such file" }, "absent" },
			{ { nil, "error", "disk gone" }, "disk gone" },
			{ { nil, "error" }, "error" },
		}) do
			with_backup(function(t)
				local port = t.ports().io
				helpers.assert_eq({ port.read(t.dir .. "/any") }, { nil, case[2] })
			end, { ["core.text.engine.toml_codec.writer"] = writer(unpack(case[1], 1, 3)) })
		end
	end)

	helpers.it("(backup-ports) replaces nothing it could not read, saying the writer's detail", function()
		with_backup(function(t)
			local port = t.ports().io
			helpers.assert_eq({ port.replace(t.dir .. "/any", "new") }, { nil, "disk gone" })
			helpers.assert_eq({ t.Backup._plaintext_api_keys(t.dir .. "/any") }, { nil, "disk gone" })
		end, { ["core.text.engine.toml_codec.writer"] = writer(nil, "error", "disk gone") })
		with_backup(function(t)
			helpers.assert_eq({ t.Backup._plaintext_api_keys(t.dir .. "/any") }, { nil, "ok" })
		end, { ["core.text.engine.toml_codec.writer"] = writer(nil, "ok") })
	end)

	helpers.it("(backup-list) reports the system's sentence, not only its code", function()
		local function directory(change)
			local real = require("core.fs.engine.native_directory")
			return setmetatable(change, { __index = real })
		end
		with_backup(function(t)
			helpers.assert_eq({ t.Backup._list(t.dir) }, { nil, "cannot list" })
		end, { ["core.fs.engine.native_directory"] = directory({ entries = function() return nil end }) })
		with_backup(function(t)
			helpers.assert_eq({ t.Backup._list(t.dir) }, { nil, "EACCES: permission denied" })
		end, { ["core.fs.engine.native_directory"] = directory({
			target_kind = function() return nil, "EACCES: permission denied", "EACCES" end }) })
		with_backup(function(t)
			local entries, reason = t.Backup._list(t.dir)
			helpers.assert_nil(entries)
			helpers.assert_eq(reason, "cannot classify " .. t.dir .. "/link: EIO: input/output error")
		end, { ["core.fs.engine.native_directory"] = directory({
			entries = function() return { { name = "link", kind = "link" } } end,
			target_kind = function(path)
				if path:sub(-5) == "/link" then return nil, "EIO: input/output error", "EIO" end
				return "directory"
			end }) })
	end)
end)
