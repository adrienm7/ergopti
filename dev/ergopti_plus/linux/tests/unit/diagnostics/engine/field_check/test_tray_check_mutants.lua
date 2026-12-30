--- tests/unit/diagnostics/engine/field_check/test_tray_check_mutants.lua

--- ==============================================================================
--- MODULE: Tray Check Requests And Failures (Linux)
--- DESCRIPTION:
--- The exact bus requests of the « tray » check, the reply shapes it refuses,
--- and what each step does when one read or click fails on the way.
--- ==============================================================================

local helpers = require("tests.helpers")
local Panel = require("tests.support.diagnostics.tray_check_panel")
local Check = require("diagnostics.engine.field_check.tray_check")

local make_world = Panel.make_world
local row = Panel.row
local variant = Panel.variant
local run = Panel.run
local steps_of = Panel.steps_of

--- Calls `act(args, done)` on the `nth` request that `matches`; a true result
--- means it answered in the panel's place.
local function on_request(world, matches, nth, act)
	local seen = 0
	world.intercept = function(args, done)
		if not matches(args) then return end
		seen = seen + 1
		if seen == nth and act(args, done) then return true, true end
	end
	return world
end

local function root_read(args) return args[5] == "GetLayout" and args[7] == "0" end
local function click(args) return args[5] == "Event" and args[8] == "clicked" end
local function fail(_, done) done(nil, "exit"); return true end

helpers.describe("tray check bus requests", function()
	helpers.it("sends each method with its signature and arguments", function()
		local _, _, world = run()
		local prefix = "call " .. Panel.NAME .. " /org/x/menu " .. Check.MENU_INTERFACE .. " "
		local asked = {}
		for _, call in ipairs(world.calls) do asked[call] = true end
		helpers.assert_true(asked[prefix .. "Event isvu 2 hovered i 0 0"])
		helpers.assert_true(asked[prefix .. "AboutToShow i 2"])
		helpers.assert_true(asked[prefix .. "GetGroupProperties aias 1 2 1 toggle-state"])
	end)

	helpers.it("reads an absent toggle-state as unticked", function()
		local steps = steps_of({ tweak = function(rows) rows[2].state = 0; rows[3].state = 0 end,
			intercept = function(args, done)
				if args[5] == "GetGroupProperties" then
					done({ data = { { { tonumber(args[8]), {} } } } })
					return true, true
				end
			end })
		helpers.assert_eq(steps.hover_keeps_checks, { "pass", "2" })
	end)

	helpers.it("refuses the state of another row", function()
		local steps = steps_of({ intercept = function(args, done)
			if args[5] == "GetGroupProperties" then
				done({ data = { { { 999, { ["toggle-state"] = variant(1) } } } } })
				return true, true
			end
		end })
		helpers.assert_eq(steps.hover_keeps_checks, { "fail", "changed:1" })
	end)

	helpers.it("names a layout reply without a node", function()
		local steps = steps_of({ intercept = function(args, done)
			if args[5] == "GetLayout" then done({ data = { 1, "junk" } }); return true, true end
		end })
		helpers.assert_eq(steps.tray_layout, { "fail", "bad_reply" })
	end)

	helpers.it("names why a submenu could not be read", function()
		local steps = steps_of({ intercept = function(args, done)
			if args[5] == "GetLayout" and args[7] == "5" then done(nil, "timeout"); return true, true end
		end })
		helpers.assert_eq(steps.configuration_titles, { "fail", "timeout" })
	end)

	helpers.it("says why it did not run without busctl", function()
		local steps = steps_of({ intercept = function() return true, nil, "not_found" end })
		helpers.assert_eq(steps.tray_exported, { "skip", "no_busctl" })
	end)
end)

helpers.describe("tray check menu readings", function()
	helpers.it("reads the properties beside the id, with or without children", function()
		local node = Check.decode_node({ 1, { label = "A" } })
		helpers.assert_eq(node.label, "A")
	end)

	helpers.it("matches a caption as text, not as a pattern", function()
		local node = { children = { { visible = true, kind = "standard", label = "z a+b" } } }
		local found = Check.find_row(node, "a+b")
		helpers.assert_eq(found and found.label, "z a+b")
	end)

	helpers.it("counts rows of a dot that reads as any other text", function()
		local steps = steps_of({ expect = { problem_dot = "mutated", problem_count = 1 },
			tweak = function(rows) table.insert(rows, row("mutated row")) end })
		helpers.assert_eq(steps.problem_rows, { "pass", "1" })
	end)

	helpers.it("takes no separator for a title, and wants the titles in order", function()
		helpers.assert_eq(steps_of({ expect = { configuration_titles = { "" } } }).configuration_titles,
			{ "fail", "missing_title:1" })
		helpers.assert_eq(steps_of({ expect = { configuration_titles = { "T2", "T1" } } }).configuration_titles,
			{ "fail", "missing_title:2" })
	end)
end)

helpers.describe("tray check emulation search", function()
	helpers.it("goes past a group it cannot open", function()
		local steps = steps_of({ intercept = function(args, done)
			if args[5] == "AboutToShow" and args[7] == "4" then return fail(args, done), true end
		end })
		helpers.assert_eq(steps.emulation_radio, { "fail", "no_emulation_row" })
	end)

	helpers.it("opens only submenus, one level deeper, whichever holds the row", function()
		local world = make_world({ tweak = function(rows)
			local emulated = rows[4].children[1]
			rows[4].children = { row("leaf"), row("First", { children = { row("x") } }),
				row("Second", { children = { emulated } }) }
		end })
		local steps = run(world)
		helpers.assert_eq(steps.emulation_radio, { "pass", "2" })
		for _, call in ipairs(world.calls) do
			helpers.assert_true(not call:find("AboutToShow i 401", 1, true), "a leaf is never opened")
		end
	end)

	helpers.it("searches as deep as the configured depth", function()
		local Doubles = require("tests.support.diagnostics.module_doubles")
		local timings = { count = function(_, key) return key == "field_tray_search_depth" and 3 or 12 end,
			ms = function() return 250 end }
		local module = "diagnostics.engine.field_check.tray_check"
		Doubles.with({ ["core.timing.engine.timings"] = timings },
			{ module, "tests.support.diagnostics.tray_check_panel" }, function()
				local deep = require("tests.support.diagnostics.tray_check_panel")
				local steps = deep.steps_of({ tweak = function(rows)
					local emulated = rows[4].children[1]
					rows[4].children = { row("Sub", { children = { row("Sub2", { children = { emulated } }) } }) }
				end })
				helpers.assert_eq(steps.emulation_radio, { "pass", "2" })
			end)
	end)
end)

helpers.describe("tray check interrupted live change", function()
	--- One run where the `nth` matching request misbehaves.
	local function broken(matches, nth, act, change)
		local world = on_request(make_world(change), matches, nth, act or fail)
		local steps = run(world)
		return steps, world
	end

	helpers.it("counts a click it could not read the menu for as not ticked, without waiting", function()
		-- The third root read opens the first click, the fourth confirms it.
		for _, nth in ipairs({ 3, 4 }) do
			local steps, world = broken(root_read, nth)
			helpers.assert_eq(steps.emulation_live, { "fail", "not_ticked" })
			helpers.assert_eq(world.timers, {})
		end
	end)

	helpers.it("counts a refused click as not ticked, without waiting", function()
		local steps, world = broken(click, 1)
		helpers.assert_eq(steps.emulation_live, { "fail", "not_ticked" })
		helpers.assert_eq(world.timers, {})
	end)

	helpers.it("counts a choice that left the menu as not ticked", function()
		local world = make_world()
		world.tweak = function(rows)
			if world.gone then table.remove(rows[4].children[1].children, 2) end
		end
		on_request(world, root_read, 3, function() world.gone = true end)
		helpers.assert_eq(run(world).emulation_live, { "fail", "not_ticked" })
	end)

	helpers.it("names a choice not put back, by the menu or by the emulation", function()
		local world = make_world()
		on_request(world, root_read, 5, function(args, done)
			world.emulated = "None"
			return fail(args, done)
		end)
		helpers.assert_eq(run(world).emulation_live, { "fail", "not_put_back" })
		world = make_world()
		on_request(world, root_read, 6, function() world.emulation = "other" end)
		helpers.assert_eq(run(world).emulation_live, { "fail", "not_put_back" })
	end)

	helpers.it("keeps the first reading when a later root read fails", function()
		helpers.assert_eq(broken(root_read, 2).emulation_radio, { "pass", "2" })
		helpers.assert_eq(broken(root_read, 7).suspend_toggle, { "pass" })
	end)
end)

helpers.describe("tray check suspend header", function()
	helpers.it("names « Suspendre » not ticked when its row is gone before the click", function()
		local world = make_world()
		world.tweak = function(rows)
			if world.gone then table.remove(rows, 7) end
		end
		on_request(world, root_read, 8, function() world.gone = true end)
		helpers.assert_eq(run(world).suspend_toggle, { "fail", "not_ticked" })
	end)

	--- The suspend step of a menu whose pause changes `change(rows, paused)`.
	local function paused_menu(change)
		local world = make_world()
		world.tweak = function(rows) change(rows, world.paused) end
		return run(world).suspend_toggle
	end

	helpers.it("does not count the « Suspendre » row or a separator as the header", function()
		helpers.assert_eq(paused_menu(function(rows, paused)
			rows[1].label = "Header"
			if paused then rows[7].label = "Suspend again" end
		end), { "fail", "header_unchanged" })
		helpers.assert_eq(paused_menu(function(rows, paused)
			rows[1].label = "Header"
			if paused then table.insert(rows, row("", { sep = true })) end
		end), { "fail", "header_unchanged" })
	end)

	helpers.it("keeps the rows apart when it compares headers", function()
		helpers.assert_eq(paused_menu(function(rows, paused)
			rows[8].label = paused and "ab" or "a"
			rows[9].label = paused and "c" or "bc"
		end), { "pass" })
	end)
end)
