--- tests/unit/menu/linux_menu_mut/test_menu_rebuild_owner_part2_mut.lua

--- ==============================================================================
--- MODULE: Tray Publication Refusals And Held Clicks (Linux)
--- DESCRIPTION:
--- Every refusal reason of the menu rebuild owner, the lines it logs and the
--- exact rows, arguments and notices of its held clicks.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.menu.menu_rebuild_owner_mut_fixture")
local with_factory = Fixture.with_factory
local fixture = Fixture.fixture
local published = Fixture.published
local at_level = Fixture.at_level
local assert_pump = Fixture.assert_pump

helpers.describe("rebuild owner: held clicks", function()
	helpers.it("stops replaying once a replayed click asks for another refresh (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			local owner = published(Factory, world)
			local old = world.visible
			local tree = world.tree
			world.tree = function()
				local t = tree()
				t[3].fn = function() world.ran[#world.ran + 1] = { "refresh" }; owner.request() end
				return t
			end
			owner.request()
			old[3].fn()
			old[2].menu[1].fn()
			assert_pump(owner, true, nil)
			helpers.assert_eq(#world.ran, 1)
			assert_pump(owner, true, nil)
			helpers.assert_eq(world.ran[2][1], "leaf")
		end)
	end)

	helpers.it("holds eight clicks and drops the ninth aloud (menu-mut)", function()
		with_factory(function(Factory, lines)
			local world = fixture()
			local owner = published(Factory, world)
			local old = world.visible
			owner.request()
			for _ = 1, 9 do old[3].fn() end
			helpers.assert_eq(old[3].fn(), false, "a dropped click has not run")
			helpers.assert_eq(table.remove(lines):find("8 clicks already wait", 1, true) ~= nil, true)
			helpers.assert_eq(at_level(lines, "warn")[1],
				"Menu click on 'Plain' dropped: 8 clicks already wait for the refreshed menu.")
			helpers.assert_eq(#at_level(lines, "warn"), 1)
			assert_pump(owner, true, nil)
			helpers.assert_eq(#world.ran, 8)
		end)
	end)

	helpers.it("drops a click once the menu is stopped or withdrawn (menu-mut)", function()
		with_factory(function(Factory, lines)
			local answers = { function() return false end, function() return 1 end, function() error("gone") end }
			for _, answer in ipairs(answers) do
				local world = fixture()
				local withdrawn = false
				world.options.current = function()
					if withdrawn then return answer() end
					return true
				end
				local owner = published(Factory, world)
				local old = world.visible
				withdrawn = true
				owner.request()
				helpers.assert_eq(old[3].fn(), false)
				withdrawn = false
				assert_pump(owner, true, nil)
				helpers.assert_eq(#world.ran, 0, "a dropped click is not replayed")
			end
			local world = fixture()
			local owner = published(Factory, world)
			local old = world.visible
			owner.stop()
			helpers.assert_eq(old[3].fn(), false)
			local warns = at_level(lines, "warn")
			helpers.assert_eq(#warns, 4)
			for _, line in ipairs(warns) do
				helpers.assert_eq(line, "Menu click on 'Plain' dropped: the tray menu is stopped.")
			end
		end)
	end)
end)


helpers.describe("rebuild owner: held clicks", function()
	helpers.it("names each held click dropped by a stop, once (menu-mut)", function()
		with_factory(function(Factory, lines)
			local world = fixture()
			local owner = published(Factory, world)
			local old = world.visible
			owner.request()
			old[2].menu[1].fn()
			owner.stop()
			owner.stop()
			local warns = at_level(lines, "warn")
			helpers.assert_eq(#warns, 1)
			helpers.assert_eq(warns[1], "Held menu click on 'Group > Leaf' dropped: the tray menu stopped before it could run.")
			helpers.assert_eq(world.lost, 0)
		end)
	end)

	helpers.it("drops a Reload click made before a reload that already ran (menu-mut)", function()
		with_factory(function(Factory, lines)
			local world = fixture()
			local reloads = 0
			world.tree = function()
				return { { title = "Reload", joins_reload = true, fn = function() reloads = reloads + 1 end },
					{ title = "Other", fn = function() reloads = reloads + 100 end } }
			end
			local owner = published(Factory, world)
			local old = world.visible
			owner.request()
			old[1].fn()
			assert_pump(owner, true, nil)
			helpers.assert_eq(reloads, 1, "no reload ran since: the click is replayed")
			local second = world.visible
			owner.note_reload()
			owner.request()
			helpers.assert_eq(second[1].fn(), false)
			helpers.assert_eq(second[2].fn(), false)
			assert_pump(owner, true, nil)
			helpers.assert_eq(reloads, 101, "only the other row is replayed")
			local found = false
			for _, line in ipairs(at_level(lines, "info")) do
				found = found or line == "Menu click on 'Reload' joined the reload that already ran; no second reload."
			end
			helpers.assert_true(found)
			world.visible[1].fn()
			helpers.assert_eq(reloads, 102, "a row built after the reload runs")
		end)
	end)

	helpers.it("shows the localized lost-click notice by default (menu-mut)", function()
		with_factory(function(Factory, _, notices)
			local world = fixture()
			world.options.notify_lost = nil
			local owner = published(Factory, world)
			local old = world.visible
			world.tree = function() return {} end
			owner.request()
			old[3].fn()
			assert_pump(owner, true, nil)
			helpers.assert_eq(#notices, 1)
			helpers.assert_eq(notices[1][1], "<menu.reload_replay.lost>")
			helpers.assert_eq(notices[1][2].title, "<menu.reload_replay.lost_title>")
			helpers.assert_eq(notices[1][2].level, "warning")
		end)
	end)
end)


helpers.describe("rebuild owner: authority and leaks", function()
	helpers.it("stops replaying once a replayed click withdraws the authority (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			local owner = published(Factory, world)
			local old = world.visible
			local tree = world.tree
			world.tree = function()
				local t = tree()
				t[3].fn = function() world.ran[#world.ran + 1] = { "withdraw" }; world.active = false end
				return t
			end
			owner.request()
			old[3].fn()
			old[2].menu[1].fn()
			assert_pump(owner, true, nil)
			helpers.assert_eq(#world.ran, 1)
			world.active = true
			owner.request()
			assert_pump(owner, true, nil)
			helpers.assert_eq(#world.ran, 2, "the second click stayed held, then ran")
			helpers.assert_eq(world.ran[2][1], "leaf")
		end)
	end)

	helpers.it("holds a click on the new row while its appearance is applied (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			local during
			world.options.appearance = function()
				during = { result = world.visible[3].fn(), ran = #world.ran }
			end
			local owner = Factory.new(world.options)
			owner.request()
			assert_pump(owner, true, nil)
			helpers.assert_eq(during.result, false)
			helpers.assert_eq(during.ran, 0)
			helpers.assert_eq(#world.ran, 1)
		end)
	end)

	helpers.it("asks the authority once for a click on a retired row (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			local asked = 0
			world.options.current = function() asked = asked + 1; return true end
			local owner = published(Factory, world)
			local old = world.visible
			owner.request()
			asked = 0
			old[3].fn()
			helpers.assert_eq(asked, 1)
		end)
	end)

	helpers.it("refuses a build that raises a table and binds nothing once retired (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			world.options.build = function() error({ { title = "from an error" } }) end
			local owner = Factory.new(world.options)
			owner.request()
			assert_pump(owner, false, "build-refused")
			helpers.assert_eq(world.visible, nil)
			world = fixture()
			local carried = 0
			world.options.carry_ref = function() carried = carried + 1 end
			local build = world.options.build
			world.options.build = function() owner.request(); return build() end
			owner = Factory.new(world.options)
			owner.request()
			assert_pump(owner, false, "retired")
			helpers.assert_eq(carried, 0)
		end)
	end)
end)


helpers.describe("rebuild owner: authority and leaks", function()
	helpers.it("refuses a cycle at its first repeat (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			local cyclic = {}
			cyclic[1] = { title = "Loop", menu = cyclic }
			world.tree = function() return cyclic end
			local carried = 0
			world.options.carry_ref = function() carried = carried + 1 end
			local owner = Factory.new(world.options)
			owner.request()
			assert_pump(owner, false, "build-refused")
			helpers.assert_eq(carried, 1)
		end)
	end)

	helpers.it("keeps its state out of the globals (menu-mut)", function()
		rawset(_G, "published_rows", nil)
		rawset(_G, "replay", nil)
		with_factory(function(Factory)
			local world = fixture()
			local owner = published(Factory, world)
			owner.request()
			world.visible[3].fn()
			assert_pump(owner, true, nil)
			helpers.assert_eq(rawget(_G, "published_rows"), nil)
			helpers.assert_eq(rawget(_G, "replay"), nil)
		end)
	end)
end)


helpers.describe("rebuild owner: the tree a command reads", function()
	helpers.it("publishes a pending refresh before answering (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			local owner = Factory.new(world.options)
			helpers.assert_eq(owner.published_tree(), nil)
			owner.request()
			helpers.assert_true(rawequal(owner.published_tree(), world.visible))
			helpers.assert_eq(world.builds, 1)
			helpers.assert_true(rawequal(owner.published_tree(), world.visible))
			helpers.assert_eq(world.builds, 1)
		end)
	end)

	helpers.it("answers nothing while it cannot publish or lost its authority (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			local owner = published(Factory, world)
			world.accept = false
			owner.request()
			helpers.assert_eq(owner.published_tree(), nil)
			world.accept = true
			helpers.assert_true(owner.published_tree() ~= nil)
			world.active = false
			helpers.assert_eq(owner.published_tree(), nil)
		end)
	end)
end)
