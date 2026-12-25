--- tests/unit/menu/linux_menu_mut/test_menu_profile_editor_request_mut.lua

--- ==============================================================================
--- MODULE: Profile Editor Request Admission (Linux)
--- DESCRIPTION:
--- Which registry and preference answers admit a profile editor request, and
--- what each retained port refuses once its source changed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.menu.menu_profile_editor_request_mut_fixture")
local fixture = Fixture.fixture
local capture = Fixture.capture
local admitted = Fixture.admitted

helpers.describe("profile editor request: capture admission", function()
	helpers.it("returns save, ready, select and delete ports for an agreeing source (menu-mut)", function()
		local world = fixture()
		capture(world, function(save, ready, select_profile, delete_profile)
			helpers.assert_eq(type(save), "function")
			helpers.assert_eq(type(ready), "function")
			helpers.assert_eq(type(select_profile), "function")
			helpers.assert_eq(type(delete_profile), "function")
			helpers.assert_eq(world.listed[1], true, "the registry is reread")
			helpers.assert_eq(world.config_name, "config.toml")
			helpers.assert_eq(#world.keys, 1)
			helpers.assert_eq(world.keys[1], "llm.user_profiles")
			helpers.assert_eq(ready(), true)
		end)
	end)

	helpers.it("refuses a missing port on the registry, preferences or paths (menu-mut)", function()
		local cases = {
			{ "owner", "list_user" }, { "owner", "configuration_snapshot" }, { "owner", "save_user_profile" },
			{ "owner", "set" }, { "owner", "delete_user_profile" }, { "paths", "config" }, { "prefs", "get_many" },
			{ "prefs", "generation" }, { "prefs", "is_current_revision" }, { "prefs", "set_many" },
		}
		for _, case in ipairs(cases) do
			local world = fixture()
			world[case[1]][case[2]] = "not callable"
			local ok, results = admitted(world)
			helpers.assert_eq(ok, false, case[2])
			helpers.assert_eq(results[1], nil, case[2])
			helpers.assert_eq(#world.listed, 0, case[2] .. " is refused before any read")
		end
	end)

	helpers.it("refuses an unusable configuration root before reading (menu-mut)", function()
		for _, config in ipairs({ function() return 5 end, function() error("no root") end }) do
			local world = fixture()
			world.paths.config = config
			helpers.assert_eq(admitted(world), false)
			helpers.assert_eq(#world.listed, 0)
		end
		local world = fixture()
		world.paths.config = function() world.owner.list_user = function() return {} end; return world.root end
		helpers.assert_eq(admitted(world), false)
		helpers.assert_eq(#world.listed, 0)
		helpers.assert_eq(world.keys, nil, "a replaced port stops the capture at once")
	end)

	helpers.it("refuses a registry or preference answer that does not agree (menu-mut)", function()
		local cases = {
			list_raises = function(w) w.owner.list_user = function() error("x") end end,
			snapshot_raises = function(w) w.owner.configuration_snapshot = function() error("x") end end,
			snapshot_not_table = function(w) w.owner.configuration_snapshot = function() return 5 end end,
			no_source = function(w) w.owner.configuration_snapshot = function() return {} end end,
			get_raises = function(w) w.prefs.get_many = function() error("x") end end,
			no_pref_source = function(w) w.prefs.get_many = function() return {}, nil, 7 end end,
			status_differs = function(w) w.prefs.get_many = function() return {}, { status = "absent", content = "body" }, 7 end end,
			content_differs = function(w) w.prefs.get_many = function() return {}, { status = "ok", content = "other" }, 7 end end,
			no_revision = function(w) w.prefs.get_many = function() return {}, { status = "ok", content = "body" }, "7" end end,
		}
		for name, change in pairs(cases) do
			local world = fixture()
			world.prefs.is_current_revision = function() return true end
			change(world)
			helpers.assert_eq(admitted(world), false, name)
		end
	end)

	helpers.it("refuses a revision that is already stale (menu-mut)", function()
		local world = fixture()
		world.current = false
		helpers.assert_eq(admitted(world), false)
		world = fixture()
		world.prefs.is_current_revision = function() return "yes" end
		helpers.assert_eq(admitted(world), false)
	end)
end)


helpers.describe("profile editor request: retained ports", function()
	helpers.it("forwards each write with the currentness port and returns a strict boolean (menu-mut)", function()
		local world = fixture()
		capture(world, function(save, _, select_profile, delete_profile)
			helpers.assert_eq(save("candidate", "activate", "existing"), true)
			helpers.assert_eq(select_profile("p1", "m1"), true)
			helpers.assert_eq(delete_profile("p2"), true)
			local saved, selected, deleted = world.saved[1], world.selected[1], world.deleted[1]
			helpers.assert_eq(saved.n, 4)
			helpers.assert_eq(table.concat({ saved[1], saved[2], saved[3] }, ","), "candidate,activate,existing")
			local current = saved[4]
			helpers.assert_eq(current(), true)
			helpers.assert_eq(selected.n, 4)
			helpers.assert_eq(table.concat({ selected[1], selected[2], selected[3] }, ","), "active,p1,m1")
			helpers.assert_true(rawequal(selected[4], current))
			helpers.assert_eq(deleted.n, 2)
			helpers.assert_eq(deleted[1], "p2")
			helpers.assert_true(rawequal(deleted[2], current))
		end)
	end)

	helpers.it("answers false when the owner does not confirm with true (menu-mut)", function()
		local world = fixture()
		world.owner.save_user_profile = function() return 1 end
		world.owner.set = function() return nil end
		world.owner.delete_user_profile = function() return "ok" end
		capture(world, function(save, _, select_profile, delete_profile)
			helpers.assert_eq(save({}), false)
			helpers.assert_eq(select_profile("p"), false)
			helpers.assert_eq(delete_profile("p"), false)
		end)
	end)

	helpers.it("writes nothing once the preference generation moved (menu-mut)", function()
		for _, generation in ipairs({ function() return 8 end, function() error("gone") end }) do
			local world = fixture()
			world.prefs.generation = generation
			capture(world, function(save, ready, select_profile, delete_profile)
				helpers.assert_eq(ready(), false)
				helpers.assert_eq(save({}), false)
				helpers.assert_eq(select_profile("p"), false)
				helpers.assert_eq(delete_profile("p"), false)
			end)
			helpers.assert_eq(#world.saved + #world.selected + #world.deleted, 0)
		end
	end)
end)


helpers.describe("profile editor request: retained ports", function()
	helpers.it("is no longer current once the source changed under it (menu-mut)", function()
		local changes = {
			root_moved = function(w) w.root = "/other/config.toml" end,
			root_raises = function(w) w.fail_root = true end,
			revision_retired = function(w) w.current = false end,
			list_replaced = function(w) w.owner.list_user = function() end end,
			snapshot_replaced = function(w) w.owner.configuration_snapshot = function() end end,
			save_replaced = function(w) w.owner.save_user_profile = function() end end,
			set_replaced = function(w) w.owner.set = function() end end,
			delete_replaced = function(w) w.owner.delete_user_profile = function() end end,
			owner_reloaded = function() package.loaded["ai.engine.settings.profile_settings"] = {} end,
			prefs_reloaded = function() package.loaded["ai.engine.preferences"] = {} end,
			paths_reloaded = function() package.loaded["settings.engine.paths"] = {} end,
			get_replaced = function(w) w.prefs.get_many = function() end end,
			generation_replaced = function(w) w.prefs.generation = function() return 7 end end,
			revision_replaced = function(w) w.prefs.is_current_revision = function() return true end end,
			publish_replaced = function(w) w.prefs.set_many = function() end end,
			config_replaced = function(w) w.paths.config = function() return w.root end end,
		}
		for name, change in pairs(changes) do
			local world = fixture()
			world.paths.config = function()
				if world.fail_root then error("x") end
				return world.root
			end
			capture(world, function(save, ready)
				helpers.assert_eq(ready(), true, name)
				change(world)
				helpers.assert_eq(ready(), false, name)
				helpers.assert_eq(save({}), false, name)
			end)
			helpers.assert_eq(#world.saved, 0, name)
		end
	end)

	helpers.it("reads nothing more once it is no longer current (menu-mut)", function()
		local world = fixture()
		local generations = 0
		world.prefs.generation = function() generations = generations + 1; return 7 end
		capture(world, function(_, ready)
			world.owner.set = function() end
			world.config_reads = 0
			helpers.assert_eq(ready(), false)
			helpers.assert_eq(world.config_reads, 0, "a replaced port is seen before the root is read")
			helpers.assert_eq(generations, 0)
		end)
		world = fixture()
		world.prefs.generation = function() generations = generations + 1; return 7 end
		capture(world, function(_, ready)
			world.current = false
			helpers.assert_eq(ready(), false)
			helpers.assert_eq(generations, 0, "a retired revision is seen before the generation is read")
		end)
	end)
end)


helpers.describe("profile editor request: retained ports", function()
	helpers.it("catches a port replaced while the root or the revision is read (menu-mut)", function()
		local function replace(world) world.owner.set = function() return true end end
		local world = fixture()
		local armed = false
		world.paths.config = function() if armed then replace(world) end; return world.root end
		capture(world, function(save)
			armed = true
			helpers.assert_eq(save({}), false)
			helpers.assert_eq(#world.saved, 0)
		end)
		world = fixture()
		local during = false
		local original = world.prefs.is_current_revision
		world.prefs.is_current_revision = function(revision)
			if during then replace(world) end
			return original(revision)
		end
		capture(world, function(_, ready)
			during = true
			helpers.assert_eq(ready(), false)
		end)
		world = fixture()
		local reading = false
		world.prefs.generation = function() if reading then replace(world) end; return 7 end
		capture(world, function(save)
			reading = true
			helpers.assert_eq(save({}), false)
			helpers.assert_eq(#world.saved, 0)
		end)
	end)

	helpers.it("does not ask for the revision once the root read replaced a port (menu-mut)", function()
		local world = fixture()
		local armed, asked = false, 0
		world.paths.config = function() if armed then world.owner.set = function() end end; return world.root end
		local original = world.prefs.is_current_revision
		world.prefs.is_current_revision = function(revision) asked = asked + 1; return original(revision) end
		capture(world, function(_, ready)
			armed, asked = true, 0
			helpers.assert_eq(ready(), false)
			helpers.assert_eq(asked, 0)
		end)
	end)
end)
