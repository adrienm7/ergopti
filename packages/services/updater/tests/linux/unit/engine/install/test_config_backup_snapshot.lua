--- tests/unit/updater/engine/install/test_config_backup_snapshot.lua

--- ==============================================================================
--- MODULE: Configuration Backup Snapshot Edges
--- DESCRIPTION:
--- What a backup takes from the disk, what it leaves, and every write that can
--- fail: a partial or unverified copy is never announced as a backup.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.backup_world")
local Json = require("core.text.engine.json")

local ID = "pre-install-" .. World.STAMP
local DIR = "/cfg/backups/" .. ID

local function paths(record)
	local out = {}
	for index, file in ipairs(record.files) do out[index] = file.root .. ":" .. file.path end
	return out
end

local function refused(options, reason, line)
	local w = World.world(options)
	local record, err = w.owner.create("pre_install")
	helpers.assert_nil(record, reason)
	helpers.assert_eq(err, reason)
	if line then helpers.assert_true(w.said("error tag " .. line), line .. "\n" .. table.concat(w.logs, "\n")) end
	return w
end

helpers.describe("configuration backup snapshot", function()
	helpers.it("(backup-walk) takes the included files in name order and says what it did", function()
		local tree = World.tree({ ["/cfg/b.toml"] = "b", ["/cfg/a.toml"] = "a", ["/cfg/sub/c.json"] = "c",
			["/cfg/note.txt"] = "no", ["/cfg/.toml"] = "no", ["/cfg/metrics/m.toml"] = "no" })
		tree.others["/cfg/link"] = true
		local w = World.world({ tree = tree })
		local record = assert(w.owner.create("pre_install"))
		helpers.assert_eq(paths(record), { "config:a.toml", "config:b.toml", "config:sub/c.json" })
		helpers.assert_true(w.said("start tag Backing up the configuration (pre_install)…"))
		helpers.assert_true(w.said("warn tag Backup skips 'config/link': it is neither a file nor a folder of its own."))
		helpers.assert_true(w.said("success tag Configuration backed up to " .. DIR .. " (3 file(s))."))
		helpers.assert_eq({ record.path, record.tag, record.from_version, record.created_at, record.schema_version },
			{ DIR, "", "", World.ISO, 1 })
	end)

	helpers.it("(backup-walk) refuses a folder it cannot list", function()
		refused({ io = { list = function(real, dir) if dir == "/cfg" then return nil, "denied" end; return real(dir) end } },
			"cannot list /cfg: denied", "Configuration backup refused: cannot list /cfg: denied.")
		local tree = World.tree({ ["/cfg/sub/a.toml"] = "a" })
		refused({ tree = tree, io = { list = function(real, dir) if dir == "/cfg/sub" then return nil, "absent" end; return real(dir) end } },
			"cannot list /cfg/sub: absent")
	end)

	helpers.it("(backup-walk) refuses a name that is not one entry", function()
		for _, name in ipairs({ 7, "..", "" }) do
			refused({ io = { list = function(real, dir) if dir == "/cfg" then return { { name = name, kind = "file" } } end; return real(dir) end } },
				"unexpected entry name in /cfg")
		end
	end)

end)

helpers.describe("configuration backup excluded folders and roots", function()
	helpers.it("(backup-walk) only asks about a folder whose name is a case alias of an excluded one", function()
		local function asked(files)
			local w = World.world({ tree = World.tree(files), io = {
				directory_status = function() return "error", "asked" end } })
			return w.owner.create("pre_install")
		end
		helpers.assert_true(asked({ ["/cfg/other/a.toml"] = "a" }) ~= nil, "an ordinary folder")
		local record = assert(World.world({ tree = World.tree({ ["/cfg/Metrics/a.toml"] = "a" }) }).owner.create("pre_install"))
		helpers.assert_eq(paths(record), { "config:Metrics/a.toml" }, "no canonical folder exists")
		-- A nested folder of that name is the user's own.
		local nested = World.world({ tree = World.tree({ ["/cfg/sub/Metrics/a.toml"] = "a", ["/cfg/metrics/m.toml"] = "m" }),
			io = { directory_identity = function() return nil, "asked" end } })
		helpers.assert_true(nested.owner.create("pre_install") ~= nil)
	end)

	helpers.it("(backup-walk) refuses an alias it cannot identify, saying why", function()
		-- A case-insensitive disk lists one spelling and still answers for the other.
		local function disk(ports)
			ports.list = function(real, dir)
				local kept = {}
				for _, entry in ipairs(real(dir) or {}) do
					if entry.name ~= "metrics" then kept[#kept + 1] = entry end
				end
				return kept
			end
			return { tree = World.tree({ ["/cfg/Metrics/a.toml"] = "a", ["/cfg/metrics/m.toml"] = "m" }), io = ports }
		end
		for _, failing in ipairs({ "/cfg/Metrics", "/cfg/metrics" }) do
			refused(disk({ directory_identity = function(real, path)
				if path == failing then return nil, "no inode " .. failing end
				return real(path)
			end }), "cannot establish excluded folder identity: no inode " .. failing)
		end
		refused(disk({ directory_status = function() return "error", "denied" end }),
			"cannot classify excluded folder metrics: denied")
	end)

	helpers.it("(backup-read) refuses one unreadable file, port or store", function()
		refused({ io = { read = function() return nil, "denied" end } }, "cannot read /cfg/a.toml: denied")
		local function port(status) return { remove = function() return true end, read = function() return nil, status end, replace = function() end } end
		local config = { id = "config", dir = "/cfg" }
		refused({ roots = { config, { id = "api", name = "api.json", port = port("locked") } } },
			"cannot read api: locked")
		local w = World.world({ roots = { config, { id = "api", name = "api.json", port = port("absent") },
			{ id = "store", file = "/x/store.json" } } })
		helpers.assert_eq(paths(assert(w.owner.create("pre_install"))), { "config:a.toml" }, "nothing to copy")
		refused({ roots = { config, { id = "store", file = "/x/store.json" } }, io = { read = function(real, path)
			if path == "/x/store.json" then return nil, "denied" end
			return real(path)
		end } }, "cannot read /x/store.json: denied")
	end)

	helpers.it("(backup-read) copies a store file and a native value beside the folder", function()
		local tree = World.tree({ ["/cfg/a.toml"] = "a", ["/x/store.json"] = "s" })
		local w = World.world({ tree = tree, roots = { { id = "config", dir = "/cfg" }, { id = "store", file = "/x/store.json" },
			{ id = "api", name = "api.json", port = { remove = function() return true end, read = function() return "native" end, replace = function() end } } } })
		local record = assert(w.owner.create("pre_install"))
		helpers.assert_eq(paths(record), { "config:a.toml", "store:store.json", "api:api.json" })
		helpers.assert_eq({ tree.files[record.path .. "/store/store.json"], tree.files[record.path .. "/api/api.json"] },
			{ "s", "native" })
	end)
end)

helpers.describe("configuration backup publication", function()
	helpers.it("(backup-kind) refuses a kind it does not know", function()
		local w = World.world()
		for _, call in ipairs({ w.owner.create, w.owner.latest }) do
			local ok, reason = pcall(call, "other")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(reason, "unknown config_backup kind")
		end
	end)

	helpers.it("(backup-id) keeps only safe bytes of the release tag", function()
		local record = assert(World.world().owner.create("pre_install", { tag = "v1/2 é_3-x", from_version = "1.0" }))
		helpers.assert_eq({ record.id, record.tag, record.from_version },
			{ ID .. "-v12_3-x", "v1/2 é_3-x", "1.0" })
		for _, meta in ipairs({ { tag = 7, from_version = 7 }, { tag = "/" } }) do
			local other = assert(World.world().owner.create("pre_install", meta))
			helpers.assert_eq(other.id, ID)
			helpers.assert_eq(other.from_version, "")
		end
		helpers.assert_eq(assert(World.world().owner.create("pre_install", { tag = 7 })).tag, "")
		helpers.assert_eq(assert(World.world().owner.create("pre_restore", "x")).kind, "pre_restore")
	end)

	helpers.it("(backup-id) follows the highest suffix whatever the listing order", function()
		local w = World.world({ io = { list = function(real, dir)
			if dir == "/cfg/backups" then
				return { { name = ID .. "-3", kind = "dir" }, { name = ID .. "-2", kind = "dir" },
					{ name = 7, kind = "dir" }, { name = ID .. "-04", kind = "dir" } }
			end
			return real(dir)
		end } })
		helpers.assert_eq(assert(w.owner.create("pre_install")).id, ID .. "-4")
	end)

	helpers.it("(backup-write) a folder that cannot be made or listed stops the backup", function()
		refused({ io = { make_dir = function() return nil, "denied" end } }, "cannot create /cfg/backups",
			"Configuration backup refused: cannot create /cfg/backups: denied.")
		refused({ io = { list = function(real, dir) if dir == "/cfg/backups" then return nil, "denied" end; return real(dir) end } },
			"cannot list /cfg/backups: denied", "Configuration backup refused: cannot list its backup folder.")
		refused({ io = { make_dir_exclusive = function() return nil, "taken" end } }, "cannot create " .. DIR,
			"Configuration backup refused: cannot create " .. DIR .. ": taken.")
	end)

	helpers.it("(backup-write) a copy that is not written or differs is no backup", function()
		local copy = DIR .. "/config/a.toml"
		local dirless = refused({ io = { make_dir = function(real, path)
			if path == DIR .. "/config" then return nil, "quota" end
			return real(path)
		end } }, "cannot write " .. copy, "Configuration backup failed writing " .. copy .. ": quota.")
		helpers.assert_nil(dirless.tree.files[copy], "nothing is written into a folder that was not made")
		refused({ io = { create = function() return nil, "disk full" end } }, "cannot write " .. copy,
			"Configuration backup failed writing " .. copy .. ": disk full.")
		refused({ io = { read = function(real, path) if path == copy then return "other" end; return real(path) end } },
			"verification failed for " .. copy,
			"Configuration backup failed: " .. copy .. " does not read back as written.")
	end)

	helpers.it("(backup-write) a manifest that is not written or differs is no backup", function()
		local manifest = DIR .. "/manifest.json"
		refused({ json = { encode = function() return nil, "no codec" end, decode = Json.decode } },
			"cannot encode the manifest", "Configuration backup failed encoding its manifest: no codec.")
		refused({ io = { create = function(real, path, content)
			if path == manifest then return nil, "disk full" end
			return real(path, content)
		end } }, "cannot write the manifest", "Configuration backup failed writing its manifest: disk full.")
		refused({ io = { read = function(real, path) if path == manifest then return "{}" end; return real(path) end } },
			"verification failed for the manifest",
			"Configuration backup failed: its manifest does not read back as written.")
	end)
end)
