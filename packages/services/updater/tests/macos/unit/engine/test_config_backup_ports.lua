--- tests/unit/updater/engine/test_config_backup_ports.lua

--- ==============================================================================
--- MODULE: Configuration Backup Ports (macOS)
--- DESCRIPTION:
--- What the macOS binding answers the shared backup owner for each outcome of
--- the FileSystem adapter, hs.fs.mkdir, the clock, the shared defaults and
--- hs.settings, and the sentence it logs when no backup can be made. A refusal
--- read as a success would report a configuration saved that is not.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.config_backup_world")

--- The driver's file ports, over a fresh world.
local function with_io(files, body)
	World.with({ files = files }, function(Backup, world, ports) body(ports().io, world, Backup) end)
end

helpers.describe("macOS backup listing (mac-backup-list)", function()
	helpers.it("lists the children only, however the folder is spelled", function()
		World.with({ files = { ["/cfg/a.toml"] = "a", ["/cfg/sub/b.toml"] = "b" } }, function(Backup)
			local entries = assert(Backup._list("/cfg///"))
			table.sort(entries, function(a, b) return a.name < b.name end)
			helpers.assert_eq(entries, { { name = "a.toml", kind = "file" }, { name = "sub", kind = "dir" } })
		end)
	end)

	helpers.it("keeps an entry that vanished since it was listed as not a file", function()
		World.with({ files = { ["/cfg/a.toml"] = "a" } }, function(Backup)
			local fs = package.loaded["core.fs.adapters.file_system"]
			fs.path_status = function() return "absent" end
			helpers.assert_eq(Backup._list("/cfg"), { { name = "a.toml", kind = "other" } })
		end)
	end)

	helpers.it("says why a link target cannot be known", function()
		World.with({ files = { ["/cfg/a.toml"] = "a" } }, function(Backup)
			local fs = package.loaded["core.fs.adapters.file_system"]
			fs.path_status = function() return "present", { mode = "link" } end
			fs.followed_mode = function() return "error", "Permission denied" end
			helpers.assert_eq({ Backup._list("/cfg") }, { nil, "cannot classify /cfg/a.toml: Permission denied" })
			fs.followed_mode = function() return "error" end
			helpers.assert_eq({ Backup._list("/cfg") }, { nil, "cannot classify /cfg/a.toml: error" })
		end)
	end)

	helpers.it("refuses a folder whose enumeration failed, never an empty listing", function()
		World.with({ files = { ["/cfg/a.toml"] = "a" } }, function(Backup, world)
			world.fail.entries = function() return "Operation not permitted" end
			helpers.assert_eq({ Backup._list("/cfg") }, { nil, "Operation not permitted" })
		end)
	end)
end)

helpers.describe("macOS backup file ports (mac-backup-ports)", function()
	helpers.it("gives the identity of a directory only", function()
		with_io({ ["/cfg/a.toml"] = "a" }, function(io_port, world)
			helpers.assert_eq(io_port.directory_identity("/cfg"), { dev = 7, ino = world.dirs["/cfg"] })
			for _, path in ipairs({ "/cfg/a.toml", "/cfg/nothing" }) do
				local identity, why = io_port.directory_identity(path)
				helpers.assert_nil(identity, path)
				helpers.assert_true(type(why) == "string" and why ~= "", path)
			end
			helpers.assert_eq({ io_port.directory_identity("/cfg/nothing") }, { nil, "absent" })
		end)
	end)

	helpers.it("refuses an identity the adapter did not prove", function()
		with_io({}, function(io_port)
			local fs = package.loaded["core.fs.adapters.file_system"]
			local directory = { mode = "directory", dev = 1, ino = 2 }
			local cases = {
				{ { directory, "error", "lstat failed" }, "lstat failed" },
				{ { directory, "absent" }, "absent" },
				{ { nil, "ok" }, "ok" },
				{ {}, "not a directory" },
			}
			for _, case in ipairs(cases) do
				fs.classify_no_follow = function() return table.unpack(case[1], 1, 3) end
				helpers.assert_eq({ io_port.directory_identity("/cfg") }, { nil, case[2] })
			end
		end)
	end)

	helpers.it("tells a file that is absent from one it cannot read", function()
		with_io({ ["/cfg/a.toml"] = "bytes" }, function(io_port, world)
			helpers.assert_eq({ io_port.read("/cfg/a.toml") }, { "bytes" })
			helpers.assert_eq({ io_port.read("/cfg/b.toml") }, { nil, "absent" })
			world.fail.read = function() return "Permission denied" end
			helpers.assert_eq({ io_port.read("/cfg/a.toml") }, { nil, "Permission denied" })
			-- The owner skips an "absent" root file: a diagnostic must not replace that word.
			package.loaded["core.fs.adapters.file_system"].read_with_status = function()
				return nil, "absent", "no such file"
			end
			helpers.assert_eq({ io_port.read("/cfg/a.toml") }, { nil, "absent" })
			package.loaded["core.fs.adapters.file_system"].read_with_status = function() return nil, "error" end
			helpers.assert_eq({ io_port.read("/cfg/a.toml") }, { nil, "error" })
		end)
	end)

	helpers.it("reports a folder it could not create", function()
		with_io({}, function(io_port, world)
			helpers.assert_eq({ io_port.make_dir("/cfg/new") }, { true })
			helpers.assert_true(world.dirs["/cfg/new"] ~= nil, "the named folder is the one created")
			package.loaded["settings.engine.paths"].ensure_dir = function() return "yes" end
			helpers.assert_eq({ io_port.make_dir("/cfg/x") }, { nil, "cannot create the folder" })
			package.loaded["settings.engine.paths"].ensure_dir = function() return false end
			helpers.assert_eq({ io_port.make_dir("/cfg/x") }, { nil, "cannot create the folder" })
		end)
	end)
end)

helpers.describe("macOS backup folder creation (mac-backup-mkdir)", function()
	helpers.it("creates a folder exclusively or says why not", function()
		with_io({}, function(io_port, world)
			helpers.assert_eq({ io_port.make_dir_exclusive("/cfg/one") }, { true })
			helpers.assert_true(world.dirs["/cfg/one"] ~= nil)
			helpers.assert_eq({ io_port.make_dir_exclusive("/cfg/one") }, { nil, "File exists" })
			hs.fs.mkdir = function() return "yes", "not a boolean" end
			helpers.assert_eq({ io_port.make_dir_exclusive("/cfg/two") }, { nil, "not a boolean" })
			hs.fs.mkdir = function() error("native failure", 0) end
			helpers.assert_eq({ io_port.make_dir_exclusive("/cfg/two") }, { nil, "native failure" })
		end)
	end)

	helpers.it("refuses an exclusive folder without a native mkdir", function()
		with_io({}, function(io_port)
			local stub = hs
			for _, shape in ipairs({ "no hs", "no fs", "no mkdir" }) do
				_G.hs = shape == "no fs" and {} or (shape == "no mkdir" and { fs = {} } or nil)
				local answer = table.pack(pcall(io_port.make_dir_exclusive, "/cfg/one"))
				_G.hs = stub
				helpers.assert_eq({ answer[1], answer[2], answer[3] }, { true, nil, "mkdir unavailable" }, shape)
			end
		end)
	end)
end)

helpers.describe("macOS backup file publication (mac-backup-publish)", function()
	helpers.it("creates a file once and names why it did not", function()
		with_io({}, function(io_port, world)
			helpers.assert_eq({ io_port.create("/cfg/a.toml", "one") }, { true })
			helpers.assert_eq({ io_port.create("/cfg/a.toml", "two") }, { nil, "exists" })
			helpers.assert_eq(world.files["/cfg/a.toml"], "one")
			world.fail.create = function() return "No space left on device" end
			helpers.assert_eq({ io_port.create("/cfg/b.toml", "x") }, { nil, "No space left on device" })
		end)
	end)

	helpers.it("replaces a file only against the bytes it has just read", function()
		with_io({ ["/cfg/a.toml"] = "old" }, function(io_port, world)
			helpers.assert_eq({ io_port.replace("/cfg/a.toml", "new") }, { true })
			helpers.assert_eq(world.writes[1],
				{ path = "/cfg/a.toml", content = "new", expected = { status = "ok", content = "old" } })
			helpers.assert_eq({ io_port.replace("/cfg/b.toml", "born") }, { true })
			helpers.assert_eq(world.writes[2].expected, { status = "absent" })
			helpers.assert_eq(world.files["/cfg/b.toml"], "born")
			world.fail.write = function() return "locked" end
			helpers.assert_eq({ io_port.replace("/cfg/a.toml", "newer") }, { false, "locked" })
		end)
	end)

	helpers.it("never writes over a file it cannot read", function()
		with_io({ ["/cfg/a.toml"] = "precious" }, function(io_port, world)
			world.fail.read = function() return "Input/output error" end
			helpers.assert_eq({ io_port.replace("/cfg/a.toml", "new") }, { nil, "Input/output error" })
			package.loaded["core.fs.adapters.file_system"].read_with_status = function() return nil, "error" end
			helpers.assert_eq({ io_port.replace("/cfg/a.toml", "new") }, { nil, "error" })
			helpers.assert_eq(#world.writes, 0)
			helpers.assert_eq(world.files["/cfg/a.toml"], "precious")
		end)
	end)

	helpers.it("dates a backup in UTC, as a folder stamp and an ISO time", function()
		World.with({}, function(_, _, ports)
			local clock, real = ports().clock, os.time
			os.time = function(fields) if fields then return real(fields) end return World.EPOCH end
			local ok, time = pcall(clock)
			os.time = real
			helpers.assert_true(ok, tostring(time))
			helpers.assert_eq(time, { stamp = World.STAMP, iso = World.ISO })
		end)
	end)
end)

helpers.describe("macOS backup refusals (mac-backup-refusals)", function()
	--- The owner must refuse with this reason and log it under the module's tag.
	local function refused(Backup, world, reason, logged)
		helpers.assert_eq({ Backup.owner() }, { nil, reason })
		helpers.assert_true(world.said("error " .. World.LOG .. " " .. logged), table.concat(world.lines, "\n"))
	end
	local function unavailable(Backup, world, reason)
		refused(Backup, world, reason, "Configuration backup unavailable: " .. reason .. ".")
	end

	helpers.it("says the shared defaults are unreadable", function()
		World.with({}, function(Backup, world)
			package.loaded["core.fs.engine.paths"].shared = function() return nil end
			unavailable(Backup, world, "the shared updater defaults are unreadable")
			package.loaded["core.fs.engine.paths"].shared = function() return "/nowhere/defaults.json" end
			unavailable(Backup, world, "the shared updater defaults are unreadable")
		end)
	end)

	helpers.it("says the shared defaults are not JSON, with the decoder's reason when it has one", function()
		World.with({ decode = function() return nil, "bad token" end }, function(Backup, world)
			unavailable(Backup, world, "bad token")
		end)
		World.with({ decode = function() return nil end }, function(Backup, world)
			unavailable(Backup, world, "the shared updater defaults are not JSON")
		end)
	end)

	helpers.it("refuses a configuration folder that is not absolute", function()
		for _, folder in ipairs({ false, "", "relative/cfg" }) do
			World.with({}, function(Backup, world)
				world.config_dir = folder or nil
				refused(Backup, world, "configuration folder unknown",
					"Configuration backup refused: the configuration folder is unknown.")
			end)
		end
	end)
end)

helpers.describe("macOS backup of hs.settings entries (mac-backup-api)", function()
	helpers.it("says hs.settings could not be read", function()
		World.with({}, function(Backup, world)
			world.fail.settings_read = function() return true end
			helpers.assert_eq({ Backup._api_entries_port().read() },
				{ nil, "the API entries could not be read from hs.settings" })
		end)
	end)

	helpers.it("says a stored value cannot be written as JSON", function()
		local Json = require("core.text.engine.json")
		local encode = Json.encode
		World.with({ store = { llm_api_state_v1 = { version = 1 } } }, function(Backup)
			Json.encode = function() return nil end
			local answer = table.pack(pcall(Backup._api_entries_port().read))
			Json.encode = encode
			helpers.assert_eq({ answer[1], answer[2], answer[3] },
				{ true, nil, "the API entries cannot be written as JSON" })
		end)
	end)

	helpers.it("refuses a damaged copy and a refused write, keeping the stored value", function()
		World.with({ store = { llm_api_state_v1 = { version = 1 } } }, function(Backup, world)
			local port = Backup._api_entries_port()
			for _, damaged in ipairs({ "{", "3" }) do
				helpers.assert_eq({ port.replace(damaged) }, { nil, "the backed-up API entries are not JSON" })
			end
			world.fail.settings_set = function() return true end
			helpers.assert_eq({ port.replace('{"version":2}') }, { nil, "hs.settings refused the API entries" })
			helpers.assert_eq(world.store.llm_api_state_v1, { version = 1 })
		end)
	end)
end)
