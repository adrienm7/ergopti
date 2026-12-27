--- tests/unit/updater/engine/install/test_config_backup_walk_edges.lua

--- ==============================================================================
--- MODULE: Configuration Backup Walk Edges
--- DESCRIPTION:
--- The folders the backup walks: subfolders, a root written with a trailing
--- slash, a folder named like an excluded one in another case, the bounds of a
--- folder identity, and names that are not one folder entry.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.backup_world")
local Core = require("updater.engine.config_backup.core")

--- The relative paths a fresh backup holds, in manifest order.
local function backed(world)
	local record, failure = world.owner.create("pre_install")
	if not record then return nil, failure end
	local paths = {}
	for index, file in ipairs(record.files) do paths[index] = file.path end
	return paths
end

helpers.describe("configuration backup walk", function()
	helpers.it("(backup-subfolders) copies each subfolder's files under its own path", function()
		local world = World.world({ tree = World.tree({ ["/cfg/a.toml"] = "one", ["/cfg/sub/b.toml"] = "two",
			["/cfg/sub/deeper/c.json"] = "three" }) })
		helpers.assert_eq(backed(world), { "a.toml", "sub/b.toml", "sub/deeper/c.json" })
	end)

	helpers.it("(backup-order) records the files by name whatever order the folder lists them", function()
		local world = World.world({
			tree = World.tree({ ["/cfg/a.toml"] = "1", ["/cfg/b.toml"] = "2", ["/cfg/c.toml"] = "3" }),
			io = { list = function(real, dir)
				local entries, failure = real(dir)
				if entries then table.sort(entries, function(left, right) return left.name > right.name end) end
				return entries, failure
			end },
		})
		helpers.assert_eq(backed(world), { "a.toml", "b.toml", "c.toml" })
	end)

	helpers.it("(backup-root-slash) reads a root written with trailing slashes as the same folder", function()
		local world = World.world({ roots = { { id = "config", dir = "/cfg//" } } })
		helpers.assert_eq(backed(world), { "a.toml" })
		helpers.assert_eq(world.owner.folder, "/cfg/backups")
	end)

	helpers.it("(backup-case-sibling) never questions a folder beside the excluded one it resembles", function()
		local world = World.world({
			tree = World.tree({ ["/cfg/Metrics/kept.toml"] = "kept", ["/cfg/metrics/skipped.toml"] = "skipped" }),
			io = { directory_identity = function() return nil, "identity unreadable" end },
		})
		helpers.assert_eq(backed(world), { "Metrics/kept.toml" })
	end)

	helpers.it("(backup-nameless) refuses an entry whose name is not text", function()
		local world = World.world({ io = { list = function(real, dir)
			if dir == "/cfg" then return { { name = 7, kind = "file" } } end
			return real(dir)
		end } })
		local paths, failure = backed(world)
		helpers.assert_eq({ paths, failure }, { nil, "unexpected entry name in /cfg" })
	end)
end)

--- A backup over "Metrics" alone, whose identity and that of the excluded
--- "metrics" spelling are both the given one.
local function aliased(identity)
	local world = World.world({
		tree = World.tree({ ["/cfg/a.toml"] = "one", ["/cfg/Metrics/data.toml"] = "data" }),
		io = {
			directory_status = function(real, path)
				if path == "/cfg/metrics" then return "present" end
				return real(path)
			end,
			directory_identity = function() return identity end,
		},
	})
	return backed(world)
end

helpers.describe("configuration backup identity", function()
	helpers.it("(backup-identity-bounds) takes a folder for the excluded one only on exact numbers", function()
		for _, identity in ipairs({ { dev = 0, ino = 0 }, { dev = 1, ino = 9007199254740991 } }) do
			helpers.assert_eq(aliased(identity), { "a.toml" })
		end
		for index, identity in ipairs({ { dev = -1, ino = 1 }, { dev = 1.5, ino = 1 }, { dev = "1", ino = 1 },
			{ dev = 1, ino = 9007199254740992 }, { dev = 1 }, { ino = 1 } }) do
			helpers.assert_nil(aliased(identity), "identity " .. index)
		end
	end)

	helpers.it("(backup-contained-first-byte) refuses a backslash or a NUL from the first byte", function()
		helpers.assert_eq({ Core._contained("\\a"), Core._contained("\0a"), Core._contained("a"), Core._contained("mutated") },
			{ false, false, true, true })
	end)
end)
