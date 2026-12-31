--- tests/unit/layouts/ui/test_keyboard_layout_pickers.lua

--- ==============================================================================
--- MODULE: Keyboard Layout Menu — Pause And Resume Pickers
--- DESCRIPTION:
--- The switch and the two pickers of layouts/ui/menu/keyboard_layout.lua: what each
--- choice stores, a declared frame the manifest withdraws at any moment, and the
--- log lines and timings the menu leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.layouts.keyboard_layout_ports")

local function t(key) return require("core.i18n.engine.i18n").get(key) end
local function keys() return require("settings._generated.keys") end

--- Builds the menu over two sources and answers the rows of the switch.
local function switching(world, ctx)
	world.records = { { id = "Alpha_one v2", name = "Alpha" }, { id = "Beta", name = "Beta layout" } }
	world.build(ctx)
	return world.providers.layout_switching()
end

--- Makes the renderer answer `wrong` from the nth time it draws `section`.
--- @return function drawn How many times the section was asked for.
local function withdraw(section, nth, wrong)
	local renderer = require("menu.engine.manifest_menu")
	local real, count = renderer.template_rows, 0
	renderer.template_rows = function(name, ...)
		local rows = real(name, ...)
		if name ~= section then return rows end
		count = count + 1
		if count < nth then return rows end
		return wrong(rows)
	end
	return function() return count end
end

--- The answers of a renderer whose manifest no longer declares the frame whole.
local WRONG = {
	nothing = function() return nil end, text = function() return "rows" end,
	short = function(rows) return { table.unpack(rows, 1, #rows - 1) } end,
	long = function(rows)
		local more = { table.unpack(rows) }
		more[#more + 1] = { label = "extra" }
		return more
	end,
}

local function choice_cases()
	helpers.it("ticks the stored choice of each picker, or no change", function()
		Ports.with_menu(function(world)
			world.state.layout_pause_switch_enabled = true
			world.state.layout_on_pause, world.state.layout_on_resume = "Beta", ""
			local rows = switching(world)
			helpers.assert_eq({ rows[1].checked, rows[2].disabled, rows[3].disabled }, { true })
			local function ticks(row)
				local seen = {}
				for _, item in ipairs(row.items) do if not item.separator then seen[#seen + 1] = { item.label, item.checked } end end
				return seen
			end
			local none = t("menu.layout.layout_auto")
			helpers.assert_eq(ticks(rows[2]), { { none, false }, { "Alpha", false }, { "Beta layout", true } })
			helpers.assert_eq(ticks(rows[3]), { { none, true }, { "Alpha", false }, { "Beta layout", false } })
			helpers.assert_contains(rows[3].label, none)
		end)
		Ports.with_menu(function(world)
			world.state.layout_on_pause = "Alpha_one v2"
			local rows = switching(world)
			helpers.assert_eq({ rows[1].checked, rows[2].disabled, rows[3].disabled }, { false, true, true })
			helpers.assert_eq(rows[2].label:match(": (.*)$"), "Alpha one", "its stored name, without its version")
		end)
	end)

	helpers.it("stores what is picked, saves it, then redraws", function()
		Ports.with_menu(function(world)
			world.state.layout_pause_switch_enabled = true
			local rows = switching(world)
			local picks = { { 1, "layout_pause_switch_enabled", false }, { 2, "layout_on_pause", "Alpha_one v2", 3 },
				{ 3, "layout_on_resume", "Beta", 4 }, { 2, "layout_on_pause", nil, 1 }, { 3, "layout_on_resume", nil, 1 } }
			for index, pick in ipairs(picks) do
				local row = pick[4] and rows[pick[1]].items[pick[4]] or rows[pick[1]]
				helpers.assert_eq(row.action(), nil)
				helpers.assert_eq(world.state[pick[2]], pick[3], "pick " .. index)
				helpers.assert_eq({ #Ports.calls(world, "save"), world.redraws }, { index, index })
			end
			world.saved = false
			helpers.assert_eq({ rows[1].action(), rows[2].items[3].action(), rows[3].items[3].action() }, { false, false, false })
			helpers.assert_eq(world.redraws, #picks, "a refused save redraws nothing")
		end)
	end)

	helpers.it("offers only « no change » where macOS lists no source", function()
		Ports.with_menu(function(world)
			world.records = {}
			world.build()
			local rows = world.providers.layout_switching()
			helpers.assert_eq({ #rows, #rows[2].items, #rows[3].items }, { 3, 1, 1 })
			helpers.assert_eq(rows[2].items[1].action(), nil)
		end)
	end)

	helpers.it("needs no redraw port", function()
		Ports.with_menu(function(world)
			local ctx = world.context_of()
			ctx.updateMenu = nil
			local rows = switching(world, ctx)
			helpers.assert_eq(rows[1].action(), nil)
			helpers.assert_eq(world.state.layout_pause_switch_enabled, true)
			for _, row in ipairs({ rows[2], rows[3] }) do helpers.assert_eq(row.items[3].action(), nil) end
			helpers.assert_eq({ world.state.layout_on_pause, world.state.layout_on_resume }, { "Alpha_one v2", "Alpha_one v2" })
			helpers.assert_eq(world.context.commands[keys().COMMAND.MENUBAR_ICON]("v2"), true)
			world.providers.active_layouts()[1].action()
			world.deferred[1].run()
			Ports.calls(world, "set_source")[1][3]()
			helpers.assert_eq(#world.deferred, 1, "no redraw to defer")
		end)
	end)
end

local function withdrawal_cases()
	helpers.it("publishes no menu once a declared frame is not whole, at any of its uses", function()
		for _, section in ipairs({ "layout_switching_frame", "layout_switch_picker_frame", "layout_native_record_choice" }) do
			for label, wrong in pairs(WRONG) do
				local nth = 1
				repeat
					local reached = nil
					Ports.with_menu(function(world)
						world.records = { { id = "Beta", name = "Beta layout" } }
						local drawn = withdraw(section, nth, wrong)
						local menu = world.build()
						reached = drawn() >= nth
						helpers.assert_eq(menu == nil, reached, section .. ", " .. label .. ", use " .. nth)
						if reached and section ~= "layout_native_record_choice" then helpers.assert_eq(world.errors, 1, section) end
					end)
					nth = nth + 1
				until not reached
				helpers.assert_true(nth > 3, section .. " is drawn more than once")
			end
		end
	end)

	helpers.it("draws no choice under a picker that was not admitted, and none after a refused one", function()
		local function choices_after(section)
			local drawn
			Ports.with_menu(function(world)
				world.records = { { id = "Alpha", name = "Alpha" }, { id = "Beta", name = "Beta layout" } }
				if section ~= "layout_native_record_choice" then drawn = withdraw("layout_native_record_choice", 99) end
				local refused = withdraw(section, 1, WRONG.nothing)
				helpers.assert_nil(world.build())
				drawn = (drawn or refused)()
			end)
			return drawn
		end
		helpers.assert_eq(choices_after("layout_switch_picker_frame"), 0)
		helpers.assert_eq(choices_after("layout_native_record_choice"), 2, "one for each picker")
	end)

	helpers.it("stores nothing for a menu whose frame is withdrawn while it is open", function()
		for _, section in ipairs({ "layout_switching_frame", "layout_switch_picker_frame" }) do
			for label, wrong in pairs(WRONG) do
				Ports.with_menu(function(world)
					local rows = switching(world)
					withdraw(section, 1, wrong)
					for _, row in ipairs({ rows[2].items[3], rows[3].items[4] }) do
						helpers.assert_eq(row.action(), false, section .. ", " .. label)
					end
					helpers.assert_eq({ #Ports.calls(world, "save"), world.state.layout_on_pause }, { 0 })
				end)
			end
		end
	end)
end

local function trace_cases()
	helpers.it("logs each stored option once, and why the number row is grayed", function()
		Ports.with_menu(function(world)
			world.live = false
			world.build()
			world.providers.number_row_policy()
			helpers.assert_eq(#Ports.calls(world, "debug"), 1)
			helpers.assert_contains(Ports.calls(world, "debug")[1][1], "why")
			world.live = true
			world.providers.number_row_policy()
			helpers.assert_eq(#Ports.calls(world, "debug"), 1)
			local options = Ports.calls(world, "native_rows")
			options[#options][2].set_order("digits")
			world.context.commands[keys().COMMAND.MENUBAR_ICON]("v2")
			world.context.commands[keys().COMMAND.VIRTUAL_KEYBOARD]("iso")
			helpers.assert_eq(#Ports.calls(world, "info"), 3)
			helpers.assert_contains(Ports.calls(world, "info")[1][1], "digits")
		end)
	end)

	helpers.it("warns when a redeploy is not done yet, only then", function()
		Ports.with_menu(function(world)
			local answers = {}
			local ctx = world.context_of()
			ctx.karabiner = { regenerate = function(on_done) answers[#answers + 1] = on_done end }
			world.build(ctx)
			world.context.commands[keys().COMMAND.VIRTUAL_KEYBOARD]("iso")
			answers[1](true)
			helpers.assert_eq(#Ports.calls(world, "warn"), 0)
			for _, answer in ipairs({ false, "yes" }) do answers[1](answer, "busy") end
			helpers.assert_eq(#Ports.calls(world, "warn"), 2)
			helpers.assert_contains(Ports.calls(world, "warn")[1][1], "busy")
			for _, karabiner in ipairs({ "absent", {} }) do
				ctx.karabiner = karabiner
				helpers.assert_eq(world.context.commands[keys().COMMAND.VIRTUAL_KEYBOARD]("ansi"), true)
			end
			helpers.assert_eq(world.errors, 0)
		end)
	end)

	helpers.it("times the reading of the sources apart from the drawing of the rows", function()
		local PHASES = "metrics.engine.perf.phase_stats"
		helpers.with_stub_scope({ PHASES }, function()
			local clock, stops = 0, {}
			package.loaded[PHASES] = { now = function() clock = clock + 1; return clock end,
				stop = function(name, started) stops[name:match("[^.]+$")] = started end }
			Ports.with_menu(function(world)
				world.build()
				helpers.assert_eq({ stops.sources, stops.rows }, { 1, 2 })
			end)
		end)
	end)
end

helpers.describe("keyboard layout menu: the pause and resume pickers", choice_cases)
helpers.describe("keyboard layout menu: a frame the manifest withdraws", withdrawal_cases)
helpers.describe("keyboard layout menu: what it leaves in the log", trace_cases)
