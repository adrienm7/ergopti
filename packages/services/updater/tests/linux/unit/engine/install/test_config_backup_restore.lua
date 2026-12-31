--- tests/unit/updater/engine/install/test_config_backup_restore.lua

--- ==============================================================================
--- MODULE: Configuration Backup Restore Edges
--- DESCRIPTION:
--- Which backup is offered back, which manifest is believed, and every way a
--- restore can fail without claiming that the old configuration returned.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.backup_world")
local Json = require("core.text.engine.json")

local ID = "pre-install-" .. World.STAMP

--- Writes one backup by hand into a world's tree.
local function seed(w, id, change, contents)
	local record = { schema_version = 1, id = id, kind = "pre_install", created_at = World.ISO, tag = "",
		from_version = "1.0", files = { { root = "config", path = "a.toml" } } }
	if change then change(record) end
	local dir = "/cfg/backups/" .. id
	w.tree.add_dir(dir .. "/config")
	w.tree.files[dir .. "/manifest.json"] = Json.encode(record)
	for path, content in pairs(contents or { ["config/a.toml"] = "old " .. id }) do
		w.tree.files[dir .. "/" .. path] = content
	end
end

local function refuses(w, id, why)
	local restored, reason, pre = w.owner.restore(id)
	helpers.assert_eq({ restored, reason, pre }, { false, "missing" }, why)
	helpers.assert_true(w.said("error tag Restore refused: backup " .. tostring(id) .. " is " .. why .. "."),
		why .. "\n" .. table.concat(w.logs, "\n"))
	helpers.assert_eq(w.tree.files["/cfg/a.toml"], "one", "nothing is written back")
end

helpers.describe("configuration backup manifest", function()
	helpers.it("(backup-id) refuses an id that is not one folder of the backups", function()
		for _, id in ipairs({ "", "..", "a/b", "/a" }) do
			refuses(World.world(), id, "invalid id")
		end
		local w = World.world()
		helpers.assert_eq({ w.owner.restore(7) }, { false, "missing" })
		helpers.assert_true(w.said("start tag Restoring the configuration backup 7…"))
	end)

	helpers.it("(backup-manifest) refuses an absent or unreadable manifest", function()
		refuses(World.world(), "nothing", "no manifest (absent)")
		for _, raw in ipairs({ "[", "7" }) do
			local w = World.world()
			w.tree.files["/cfg/backups/x/manifest.json"] = raw
			refuses(w, "x", "unreadable manifest")
		end
		local w = World.world({ json = { encode = Json.encode, decode = function() return {}, "trailing bytes" end } })
		w.tree.files["/cfg/backups/x/manifest.json"] = "{}"
		refuses(w, "x", "unreadable manifest")
	end)

	helpers.it("(backup-manifest) refuses any field that is not the one written", function()
		for _, change in ipairs({
			function(r) r.schema_version = 2 end,
			function(r) r.id = "another" end,
			function(r) r.files = "a.toml" end,
			function(r) r.kind = "other" end,
			function(r) r.created_at = "2026-13-01T00:00:00Z" end,
			function(r) r.tag = 7 end,
			function(r) r.from_version = 7 end,
			function(r) r.files = { [1.5] = r.files[1] } end,
			function(r) r.files = { [0] = r.files[1] } end,
			function(r) r.files = { name = r.files[1] } end,
		}) do
			-- A codec that keeps number keys as they are, as a lossless decoder may.
			local held
			local w = World.world({ json = { encode = Json.encode, decode = function() return held end } })
			held = { schema_version = 1, id = "x", kind = "pre_install", created_at = World.ISO, tag = "",
				from_version = "", files = { { root = "config", path = "a.toml" } } }
			change(held)
			w.tree.files["/cfg/backups/x/manifest.json"] = "x"
			refuses(w, "x", "unexpected manifest")
		end
	end)

	helpers.it("(backup-manifest) refuses a file it could not put back, or listed twice", function()
		for _, file in ipairs({ "a.toml", { root = "nowhere", path = "a.toml" }, { root = "config", path = "../a" },
			{ root = "config" } }) do
			local w = World.world()
			seed(w, "x", function(r) r.files = { file } end)
			refuses(w, "x", "manifest names a file outside the configuration")
		end
		local function other(path) return { id = "other", file = path } end
		local store = World.world({ roots = { { id = "config", dir = "/cfg" }, other("/x/store.json") } })
		seed(store, "x", function(r) r.files = { { root = "other", path = "else.json" } } end)
		refuses(store, "x", "manifest names a file outside the configuration")
		local port = World.world({ roots = { { id = "config", dir = "/cfg" },
			{ id = "api", name = "api.json", port = { remove = function() return true end, read = function() end, replace = function() end } } } })
		seed(port, "x", function(r) r.files = { { root = "api", path = "else.json" } } end)
		refuses(port, "x", "manifest names a file outside the configuration")
		local twice = World.world()
		seed(twice, "x", function(r) r.files = { r.files[1], { root = "config", path = "a.toml" } } end)
		refuses(twice, "x", "manifest repeats a configuration file")
	end)

	helpers.it("(backup-manifest) tells apart two roots whose names run into their paths", function()
		local w = World.world({ roots = { { id = "config", dir = "/cfg" }, { id = "a", dir = "/one" }, { id = "ab", dir = "/two" } } })
		seed(w, "x", function(r) r.files = { { root = "a", path = "b.toml" }, { root = "ab", path = ".toml" } } end,
			{ ["a/b.toml"] = "1", ["ab/.toml"] = "2" })
		helpers.assert_eq(w.owner.restore("x"), true)
		helpers.assert_eq({ w.tree.files["/one/b.toml"], w.tree.files["/two/.toml"] }, { "1", "2" })
	end)
end)

helpers.describe("configuration backup selection", function()
	local function latest(records, change)
		local w = World.world()
		for _, record in ipairs(records) do seed(w, record[1], record[2]) end
		if change then change(w) end
		local found = w.owner.latest("pre_install")
		return found and found.id, w
	end

	helpers.it("(backup-latest) prefers the newest time over the greater name", function()
		local function at(iso) return function(r) r.created_at = iso end end
		for _, order in ipairs({ { "a", "z" }, { "z", "a" } }) do
			local newer, older = "pre-install-" .. order[1], "pre-install-" .. order[2]
			helpers.assert_eq(latest({ { newer, at("2026-03-05T00:00:00Z") }, { older, at("2026-03-04T00:00:00Z") } }), newer)
		end
	end)

	helpers.it("(backup-latest) reads suffixes as numbers only between backups of one release", function()
		local function tagged(tag) return function(r) r.tag = tag end end
		helpers.assert_eq(latest({ { ID .. "-v1-9", tagged("v1") }, { ID .. "-v1-10", tagged("v1") } }), ID .. "-v1-10")
		helpers.assert_eq(latest({ { ID .. "-v1-9", tagged("v1") }, { ID .. "-v1-10", tagged("v1+") } }), ID .. "-v1-9")
		helpers.assert_eq(latest({ { ID .. "-b" }, { ID .. "-a" }, { ID .. "-c" } }), ID .. "-c")
	end)

	helpers.it("(backup-latest) offers only a folder of that kind", function()
		local restore = function(r) r.kind = "pre_restore" end
		helpers.assert_nil(latest({ { "pre-install-x", restore } }))
		helpers.assert_nil(latest({ { "pre-install-x" } }, function(w)
			local list = w.tree.io.list
			w.tree.io.list = function(dir)
				local entries = list(dir)
				for _, entry in ipairs(entries or {}) do entry.kind = "file" end
				return entries
			end
		end))
		for _, name in ipairs({ "other-x", "pre-installx" }) do
			helpers.assert_nil(latest({ { name } }))
		end
		helpers.assert_nil(latest({ { "pre-install-x" } }, function(w)
			w.tree.io.list = function() return nil, "denied" end
		end))
		helpers.assert_nil(latest({ { "pre-install-x" } }, function(w)
			w.tree.io.list = function() return { { name = 7, kind = "dir" } } end
		end))
	end)
end)

helpers.describe("configuration backup restore", function()
	local COPY = "/cfg/backups/x/config/a.toml"
	local PRE = "/cfg/backups/pre-restore-" .. World.STAMP

	local function world(options)
		local w = World.world(options)
		seed(w, "x")
		return w
	end

	local function failed(w, detail)
		local restored, reason, pre = w.owner.restore("x")
		helpers.assert_eq({ restored, reason, pre and pre.path }, { false, "write", PRE }, detail)
		helpers.assert_true(w.said("error tag Restore failed writing " .. detail .. "; the replaced configuration is in "
			.. PRE .. "."), detail .. "\n" .. table.concat(w.logs, "\n"))
	end

	helpers.it("(backup-restore) puts the files back and keeps what it replaced", function()
		local w = world()
		local restored, reason, pre = w.owner.restore("x")
		helpers.assert_eq({ restored, reason, pre.from_version, pre.kind }, { true, nil, "1.0", "pre_restore" })
		helpers.assert_eq({ w.tree.files["/cfg/a.toml"], w.tree.files[pre.path .. "/config/a.toml"] }, { "old x", "one" })
		helpers.assert_true(w.said("start tag Restoring the configuration backup x…"))
		helpers.assert_true(w.said("success tag Configuration restored from /cfg/backups/x (1 file(s))."))
	end)

	helpers.it("(backup-restore) stops before writing when a copy or the current backup is missing", function()
		local w = world()
		w.tree.files[COPY] = nil
		helpers.assert_eq({ w.owner.restore("x") }, { false, "missing" })
		helpers.assert_true(w.said("error tag Restore refused: config/a.toml is missing from the backup."))
		local blocked = world({ io = { make_dir_exclusive = function() return nil, "denied" end } })
		helpers.assert_eq({ blocked.owner.restore("x") }, { false, "backup" })
		helpers.assert_true(blocked.said("error tag Restore refused: the current configuration could not be backed up (cannot create "
			.. PRE .. ")."))
		helpers.assert_eq(blocked.tree.files["/cfg/a.toml"], "one")
	end)

	helpers.it("(backup-restore) says why a file did not return", function()
		local dirless = world({ io = { make_dir = function(real, path)
			if path == "/cfg" then return nil, "read-only" end
			return real(path)
		end } })
		failed(dirless, "/cfg/a.toml: read-only")
		helpers.assert_eq(dirless.tree.files["/cfg/a.toml"], "one", "nothing is written into a folder that was not made")
		failed(world({ io = { replace = function(real, path, content)
			if path == "/cfg/a.toml" then return nil, "disk full" end
			return real(path, content)
		end } }), "/cfg/a.toml: disk full")
		failed(world({ io = { read = function(real, path)
			if path == "/cfg/a.toml" then return "one" end
			return real(path)
		end } }), "/cfg/a.toml: the published file does not hold the restored bytes")
	end)

	helpers.it("(backup-restore) says why a native value did not return", function()
		local function native(replace)
			local w = World.world({ roots = { { id = "config", dir = "/cfg" },
				{ id = "api", name = "api.json", port = { remove = function() return true end, read = function() return "now" end, replace = replace } } } })
			seed(w, "x", function(r) r.files = { { root = "api", path = "api.json" } } end, { ["api/api.json"] = "then" })
			return w
		end
		failed(native(function() return nil, "locked" end), "api: locked")
		failed(native(function() return true end), "api: the native store does not hold the restored value")
	end)
end)
