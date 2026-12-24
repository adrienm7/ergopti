--- tests/unit/menu/linux_menu_mut/test_menu_rebuild_owner_mut.lua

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

helpers.describe("rebuild owner: required ports", function()
	helpers.it("refuses a missing or uncallable port with its reason (menu-mut)", function()
		with_factory(function(Factory)
			local cases = {
				{ nil, nil, "menu rebuild options are required" },
				{ "build", "x", "menu rebuild ports are required" },
				{ "publish", "x", "menu rebuild ports are required" },
				{ "current", "x", "menu rebuild ports are required" },
				{ "appearance", "x", "menu appearance port must be callable" },
				{ "on_error", "x", "menu error port must be callable" },
				{ "notify_lost", "x", "menu lost-click notice port must be callable" },
				{ "carry_ref", "x", "menu reference port must be callable" },
			}
			for _, case in ipairs(cases) do
				local options = case[1] and fixture().options or "nothing"
				if case[1] then options[case[1]] = case[2] end
				local ok, err = pcall(Factory.new, options)
				helpers.assert_eq(ok, false, case[3])
				helpers.assert_eq(tostring(err):sub(-#case[3]), case[3])
			end
			local bare = fixture().options
			bare.on_error, bare.notify_lost = nil, nil
			helpers.assert_eq(type(Factory.new(bare).pump), "function")
		end)
	end)
end)


helpers.describe("rebuild owner: publication verdicts", function()
	helpers.it("is idle until asked and publishes a copy with its appearance state (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			local applied, carried, original = {}, {}, nil
			local tree = world.tree
			world.tree = function() original = tree(); return original end
			world.options.appearance = function(state) applied[#applied + 1] = state end
			world.options.carry_ref = function(copy, row) carried[#carried + 1] = { copy, row } end
			local owner = Factory.new(world.options)
			assert_pump(owner, false, "idle")
			helpers.assert_eq(owner.request(), true)
			assert_pump(owner, true, nil)
			assert_pump(owner, false, "idle")
			helpers.assert_eq(table.concat(applied, ","), "state-1")
			helpers.assert_eq(#world.visible, 3)
			helpers.assert_true(world.visible[1] ~= original[1], "native rows are copies")
			helpers.assert_eq(world.visible[1].title, "Check")
			helpers.assert_eq(world.visible[1].checked, false)
			helpers.assert_eq(world.visible[2].menu[1].title, "Leaf")
			helpers.assert_true(world.visible[2].menu ~= original[2].menu)
			helpers.assert_true(rawequal(carried[1][1], world.visible[1]) and rawequal(carried[1][2], original[1]))
			helpers.assert_eq(#carried, 4)
			helpers.assert_eq(world.visible[3].fn(1, nil, 3), "plain-result")
			helpers.assert_eq(world.ran[1].n, 3)
			helpers.assert_eq(#world.errors, 0)
		end)
	end)

	helpers.it("publishes a subtree shared by two rows but refuses a cycle (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			local shared = { { title = "Shared" } }
			world.tree = function() return { { title = "A", menu = shared }, { title = "B", menu = shared } } end
			local owner = published(Factory, world)
			helpers.assert_eq(world.visible[2].menu[1].title, "Shared")
			local cyclic = {}
			cyclic[1] = { title = "Loop", menu = cyclic }
			for _, bad in ipairs({ cyclic, "not rows", { "not a row" } }) do
				world.tree = function() return bad end
				owner.request()
				assert_pump(owner, false, "build-refused")
			end
			helpers.assert_eq(world.errors[1], "build-refused")
			helpers.assert_eq(#world.errors, 3)
		end)
	end)

	helpers.it("reports each refusal once per request and stays dirty (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			world.accept = false
			local owner = Factory.new(world.options)
			owner.request()
			assert_pump(owner, false, "publication-refused")
			assert_pump(owner, false, "publication-refused")
			helpers.assert_eq(table.concat(world.errors, ","), "publication-refused")
			world.accept = "truthy"
			assert_pump(owner, false, "publication-refused")
			world.accept = true
			world.options.publish = nil
			owner.request()
			assert_pump(owner, true, nil)
			helpers.assert_eq(#world.errors, 1)
		end)
	end)
end)


helpers.describe("rebuild owner: publication verdicts", function()
	helpers.it("reports a second reason of the same request (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			world.options.appearance = function() return false end
			world.accept = false
			local owner = Factory.new(world.options)
			owner.request()
			assert_pump(owner, false, "publication-refused")
			world.accept = true
			assert_pump(owner, true, nil)
			helpers.assert_eq(table.concat(world.errors, ","), "publication-refused,appearance-refused")
		end)
	end)

	helpers.it("survives a raising publisher, appearance and error port (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			world.options.publish = function() error("gtk") end
			world.options.on_error = function() error("observer") end
			local owner = Factory.new(world.options)
			owner.request()
			assert_pump(owner, false, "publication-refused")
			world = fixture()
			world.options.appearance = function() error("theme") end
			owner = Factory.new(world.options)
			owner.request()
			assert_pump(owner, true, nil)
			helpers.assert_eq(table.concat(world.errors, ","), "appearance-refused")
		end)
	end)

	helpers.it("retires unless the authority answers exactly true (menu-mut)", function()
		with_factory(function(Factory)
			for _, answer in ipairs({ function() return false end, function() return 1 end,
				function() error("gone") end }) do
				local world = fixture()
				world.options.current = answer
				local owner = Factory.new(world.options)
				owner.request()
				assert_pump(owner, false, "retired")
				assert_pump(owner, false, "retired")
				helpers.assert_eq(world.builds, 0)
			end
		end)
	end)

	helpers.it("retires a generation replaced by its builder, publisher or appearance (menu-mut)", function()
		with_factory(function(Factory)
			for _, stage in ipairs({ "build", "publish", "appearance" }) do
				local world = fixture()
				local owner, armed = nil, true
				local function request_once() if armed then armed = false; owner.request() end end
				local build, publish = world.options.build, world.options.publish
				if stage == "build" then world.options.build = function() request_once(); return build() end end
				if stage == "publish" then world.options.publish = function(items) request_once(); return publish(items) end end
				local applied = 0
				world.options.appearance = function()
					applied = applied + 1
					if stage == "appearance" then request_once() end
				end
				owner = Factory.new(world.options)
				owner.request()
				assert_pump(owner, false, "retired")
				helpers.assert_eq(applied, stage == "appearance" and 1 or 0, stage)
				assert_pump(owner, true, nil)
			end
		end)
	end)
end)


helpers.describe("rebuild owner: publication verdicts", function()
	helpers.it("retires when the authority drops during the builder or publisher (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			world.options.build = function() world.active = false; error("late") end
			local owner = Factory.new(world.options)
			owner.request()
			assert_pump(owner, false, "retired")
			helpers.assert_eq(#world.errors, 0)
			world = fixture()
			world.options.publish = function() world.active = false; return false end
			owner = Factory.new(world.options)
			owner.request()
			assert_pump(owner, false, "retired")
			helpers.assert_eq(#world.errors, 0)
		end)
	end)

	helpers.it("answers busy to a pump inside its own ports (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			local owner, inner = nil, nil
			local build = world.options.build
			world.options.build = function() inner = { owner.pump() }; return build() end
			owner = Factory.new(world.options)
			owner.request()
			assert_pump(owner, true, nil)
			helpers.assert_eq(inner[1], false)
			helpers.assert_eq(inner[2], "busy")
		end)
	end)

	helpers.it("answers stopped and refuses requests after a stop (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			local owner = published(Factory, world)
			helpers.assert_eq(owner.stop(), true)
			helpers.assert_eq(owner.request(), false)
			assert_pump(owner, false, "stopped")
			helpers.assert_eq(owner.published_tree(), nil)
			helpers.assert_eq(owner.stop(), true)
		end)
	end)
end)


helpers.describe("rebuild owner: held clicks", function()
	helpers.it("holds a retired click, then replays it with its arguments (menu-mut)", function()
		with_factory(function(Factory, lines)
			local world = fixture()
			local owner = published(Factory, world)
			local old = world.visible
			owner.request()
			helpers.assert_eq(old[3].fn("a", nil, "c"), false)
			helpers.assert_eq(#world.ran, 0)
			assert_pump(owner, true, nil)
			helpers.assert_eq(world.ran[1][1], "plain")
			helpers.assert_eq(world.ran[1].n, 3)
			helpers.assert_eq(world.ran[1][2], "a")
			helpers.assert_eq(world.ran[1][4], "c")
			helpers.assert_eq(#world.ran, 1)
			local info = at_level(lines, "info")
			helpers.assert_eq(info[1], "Menu click on 'Plain' held while the menu refreshes; it runs on the refreshed menu.")
			helpers.assert_eq(info[2], "Held menu click on 'Plain' replayed on the refreshed menu.")
			helpers.assert_eq(#at_level(lines, "error"), 0)
			helpers.assert_eq(world.lost, 0)
		end)
	end)

	helpers.it("replays at once a click on an older row whose successor is live (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			local owner = published(Factory, world)
			local old = world.visible
			owner.request()
			assert_pump(owner, true, nil)
			helpers.assert_eq(old[3].fn(), false)
			helpers.assert_eq(#world.ran, 1)
		end)
	end)

	helpers.it("keeps a click made during a publication for after it (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			local during, armed = nil, true
			local inner = world.options.publish
			local current
			world.options.publish = function(items)
				if armed and current then
					armed = false
					during = { result = current[3].fn(), ran = #world.ran }
				end
				return inner(items)
			end
			local owner = published(Factory, world)
			current = world.visible
			owner.request()
			assert_pump(owner, true, nil)
			helpers.assert_eq(during.result, false, "the old row does not run inside the publication")
			helpers.assert_eq(during.ran, 0)
			helpers.assert_eq(#world.ran, 1)
		end)
	end)

	helpers.it("does not replay while the refreshed menu is still pending (menu-mut)", function()
		with_factory(function(Factory)
			local world = fixture()
			local owner = published(Factory, world)
			local old = world.visible
			world.accept = false
			owner.request()
			assert_pump(owner, false, "publication-refused")
			old[3].fn()
			helpers.assert_eq(#world.ran, 0)
			helpers.assert_eq(world.lost, 0)
			world.accept = true
			assert_pump(owner, true, nil)
			helpers.assert_eq(#world.ran, 1)
		end)
	end)
end)


helpers.describe("rebuild owner: held clicks", function()
	helpers.it("skips a replay whose row already shows the asked state (menu-mut)", function()
		with_factory(function(Factory, lines)
			local world = fixture()
			local owner = published(Factory, world)
			local old = world.visible
			local checked = true
			local tree = world.tree
			world.tree = function() local t = tree(); t[1].checked = checked; return t end
			owner.request()
			old[1].fn()
			assert_pump(owner, true, nil)
			helpers.assert_eq(#world.ran, 0)
			helpers.assert_eq(at_level(lines, "info")[2], "Held menu click on 'Check' skipped: the row is already checked, "
				.. "the state its click asked for.")
			local ticked = world.visible
			checked = false
			owner.request()
			ticked[1].fn()
			assert_pump(owner, true, nil)
			helpers.assert_eq(#world.ran, 0)
			helpers.assert_eq(at_level(lines, "info")[4], "Held menu click on 'Check' skipped: the row is already unchecked, "
				.. "the state its click asked for.")
			helpers.assert_eq(world.lost, 0)
		end)
	end)

	helpers.it("reports every click whose row is gone, greyed or not runnable, in one notice (menu-mut)", function()
		with_factory(function(Factory, lines)
			local world = fixture()
			local owner = published(Factory, world)
			local old = world.visible
			world.tree = function()
				return { { title = "Group", disabled = true, menu = { { title = "Leaf", fn = function()
					world.ran[#world.ran + 1] = { "leaf" }
				end } } }, { title = "Plain" } }
			end
			owner.request()
			old[1].fn()
			old[2].menu[1].fn()
			old[3].fn()
			assert_pump(owner, true, nil)
			helpers.assert_eq(#world.ran, 0)
			helpers.assert_eq(world.lost, 1)
			helpers.assert_eq(#at_level(lines, "error"), 0, "a delivered notice is no failure")
			helpers.assert_eq(at_level(lines, "warn")[1], "Held menu click(s) on Check, Group > Leaf, Plain not replayed: "
				.. "the refreshed row is unavailable.")
		end)
	end)

	helpers.it("logs a replay that raises and a notice that fails (menu-mut)", function()
		with_factory(function(Factory, lines)
			local world = fixture()
			world.options.notify_lost = function() error("no bus", 0) end
			local owner = published(Factory, world)
			local old = world.visible
			world.tree = function() return { { title = "Plain", fn = function() error("kaput", 0) end } } end
			owner.request()
			old[3].fn()
			old[1].fn()
			assert_pump(owner, true, nil)
			local errors = at_level(lines, "error")
			helpers.assert_eq(errors[1], "Held menu click on 'Plain' failed: kaput.")
			helpers.assert_eq(errors[2], "Lost menu click notice failed: no bus.")
		end)
	end)
end)
