--- tests/unit/layouts/ui/test_keyboard_layout_commands.lua

--- ==============================================================================
--- MODULE: Keyboard Layout Menu — Rows And Commands
--- DESCRIPTION:
--- The input-source rows, the menubar icon, virtual keyboard and scope commands,
--- the emulation switches and the number-row options: what each stores, what it
--- redraws and what it says when something is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.layouts.keyboard_layout_ports")

local function keys()
	return require("settings._generated.keys")
end

--- Runs the deferred work named `name`, latest first.
local function deferred(world, name)
	for index = #world.deferred, 1, -1 do
		if world.deferred[index].name == name then return world.deferred[index] end
	end
end

helpers.describe("keyboard layout menu: the input-source rows", function()
	helpers.it("labels each source and switches to it out of the menu click", function()
		Ports.with_menu(function(world)
			world.records = {
				{ id = "org.example.sample", name = "Sample", selected = false },
				{ id = "com.apple.keylayout.Bare", name = "", selected = true },
				{ id = "same", name = "same", selected = false },
			}
			helpers.assert_eq(world.build().submenu, { "submenu" })
			local rows = world.providers.active_layouts()
			helpers.assert_eq({ rows[1].label, rows[2].label, rows[3].label }, { "Sample", "Bare", "same" })
			helpers.assert_eq({ rows[1].checked == true, rows[2].checked == true }, { false, true })
			rows[1].action()
			helpers.assert_eq(#Ports.calls(world, "set_source"), 0, "nothing inside the menu click")
			local tis = deferred(world, "menu_keyboard_layout.tis_call")
			helpers.assert_eq(tis.delay, 3)
			tis.run()
			local switch = Ports.calls(world, "set_source")[1]
			helpers.assert_eq({ switch[1], switch[2] }, { "Sample", "org.example.sample" })
			switch[3]()
			local refresh = deferred(world, "menu_keyboard_layout.refresh")
			helpers.assert_eq(refresh.delay, 5)
			helpers.assert_true(rawequal(refresh.run, world.update))
		end)
	end)

	helpers.it("adds the installed version to a source of ours that shows none", function()
		Ports.with_menu(function(world)
			world.records = { { id = "a.ergopti.plain", name = "n1" }, { id = "a.ergopti.versioned", name = "n2" },
				{ id = "a.ergopti.unknown", name = "n3" } }
			world.version = { 2, 3, 1 }
			world.pretty = { ["a.ergopti.plain"] = "Pretty", ["a.ergopti.versioned"] = "Pretty v1.0.0" }
			world.build()
			local rows = world.providers.active_layouts()
			helpers.assert_eq({ rows[1].label, rows[2].label, rows[3].label }, { "Pretty v2.3.1", "Pretty v1.0.0", "n3" })
			world.version = nil
			world.build()
			helpers.assert_eq(world.providers.active_layouts()[1].label, "Pretty")
		end)
	end)

	helpers.it("offers the keyboard settings when macOS lists no source", function()
		Ports.with_menu(function(world)
			world.records = {}
			world.build()
			local row = world.providers.active_layouts()[1]
			local open = row.action or row.fn
			for _, answer in ipairs({ false, "yes" }) do
				world.answers.open_url = answer
				helpers.assert_eq(open(), false)
			end
			helpers.assert_eq(world.errors, 2)
			world.answers.open_url = true
			helpers.assert_eq(open(), true)
			helpers.assert_eq(world.errors, 2)
			helpers.assert_contains(Ports.calls(world, "open_url")[1][1], "InputSources")
		end)
	end)
end)

helpers.describe("keyboard layout menu: what it is built from", function()
	helpers.it("draws nothing without a renderer that can build, and says so", function()
		local name = "menu.engine.manifest_menu"
		for label, loaded in pairs({ unbuilt = {}, unloadable = false }) do
			Ports.with_menu(function(world)
				local real, preload = package.loaded[name], package.preload[name]
				package.loaded[name] = loaded or nil
				package.preload[name] = function() error("no renderer") end
				local ok, menu = pcall(world.build)
				package.loaded[name], package.preload[name] = real, preload
				helpers.assert_eq({ ok, menu, world.errors }, { true, nil, 1 }, label)
			end)
		end
	end)

	helpers.it("builds without a context, and hands the renderer all of one it has", function()
		Ports.with_menu(function(world)
			world.build()
			helpers.assert_eq(world.layout.build().submenu, { "submenu" })
			local ctx = world.context_of()
			ctx.extra = "kept"
			world.build(ctx)
			helpers.assert_eq(world.context.extra, "kept")
		end)
	end)
end)

helpers.describe("keyboard layout menu: its commands", function()
	helpers.it("stores the menubar icon, then redraws the icon and the menu", function()
		Ports.with_menu(function(world)
			local icons = 0
			local ctx = world.context_of()
			ctx.refresh_icon = function() icons = icons + 1; error("no tray") end
			ctx.commands, ctx.state_getters = { kept = 1 }, { kept = 2 }
			world.build(ctx)
			local choose = world.context.commands[keys().COMMAND.MENUBAR_ICON]
			helpers.assert_eq({ world.context.commands.kept, world.context.state_getters.kept }, { 1, 2 })
			helpers.assert_eq(choose("v2"), true)
			helpers.assert_eq(world.context.state_getters[keys().KEY.UI_MENUBAR_ICON](), "v2")
			helpers.assert_eq({ icons, world.redraws }, { 1, 1 })
			world.saved = false
			helpers.assert_eq(choose("v1"), false)
			helpers.assert_eq({ icons, world.redraws }, { 1, 1 })
		end)
	end)

	helpers.it("stores the virtual keyboard and redeploys it, undoing a refused save", function()
		Ports.with_menu(function(world)
			local answers, deploys = { "ok", "raise" }, {}
			local ctx = world.context_of()
			ctx.karabiner = { regenerate = function(on_done)
				deploys[#deploys + 1] = on_done
				if answers[#deploys] == "raise" then error("no remapper") end
			end }
			world.build(ctx)
			local choose = world.context.commands[keys().COMMAND.VIRTUAL_KEYBOARD]
			local getter = world.context.state_getters[keys().KEY.LAYOUT_VIRTUAL_KEYBOARD]
			helpers.assert_eq(choose("iso"), true)
			helpers.assert_eq({ getter(), #deploys, world.redraws, world.errors }, { "iso", 1, 1, 0 })
			deploys[1](false, "busy")
			helpers.assert_eq(choose("ansi"), true)
			helpers.assert_eq({ world.redraws, world.errors }, { 2, 1 })
			world.saved = false
			helpers.assert_eq(choose("iso"), false)
			helpers.assert_eq({ getter(), #deploys, world.redraws }, { "ansi", 2, 2 })
		end)
	end)

	helpers.it("runs the scope through its owner and retypes what it restored", function()
		Ports.with_menu(function(world)
			local applied = {}
			local ctx = world.context_of()
			ctx.apply_preference_scope = function(scope, mode) applied[#applied + 1] = { scope, mode }; return "done" end
			world.build(ctx)
			helpers.assert_eq(world.context.commands.scope_restore(), "done")
			helpers.assert_eq(world.context.commands.scope_clear(), "done")
			helpers.assert_eq(applied, { { "keyboard_layout", "recommended" }, { "keyboard_layout", "clear" } })
			helpers.assert_eq(#Ports.calls(world, "reload"), 2)
			ctx.apply_preference_scope = nil
			helpers.assert_eq(world.context.commands.scope_clear(), false)
			helpers.assert_eq(#Ports.calls(world, "reload"), 2)
			helpers.assert_eq(world.context.commands[keys().COMMAND.LAYOUT_MANAGER], "manager command")
			helpers.assert_eq(world.context.commands[keys().COMMAND.NUMBER_ROW_MODE](), false)
			helpers.assert_eq(world.context.commands[keys().COMMAND.NUMBER_ROW_EDGES](), false)
		end)
	end)

	helpers.it("answers nothing to a missing state without storing", function()
		Ports.with_menu(function(world)
			world.build({})
			helpers.assert_eq(world.context.commands[keys().COMMAND.MENUBAR_ICON]("v2"), false)
			helpers.assert_eq(world.context.commands[keys().COMMAND.VIRTUAL_KEYBOARD]("iso"), false)
			helpers.assert_nil(world.context.state_getters[keys().KEY.UI_MENUBAR_ICON]())
			helpers.assert_eq(world.providers.layout_switching(), {})
			world.providers.number_row_policy()
			helpers.assert_nil(Ports.calls(world, "native_rows")[1][2], "no choice to read or store")
		end)
	end)
end)

helpers.describe("keyboard layout menu: the emulation rows", function()
	helpers.it("stores each switch and reloads, telling what failed", function()
		Ports.with_menu(function(world)
			world.switches["layout.emulate_top_row"] = true
			local ctx = world.context_of()
			ctx.feature_rows = { kept = "row" }
			world.build(ctx)
			local rows = world.context.feature_rows
			helpers.assert_eq(rows.kept, "row")
			for _, name in ipairs({ "number_row", "top_row", "home_row", "bottom_row" }) do
				local row = rows["layout.emulate_" .. name]()
				helpers.assert_eq(row.label_key, "menu.layout.emulate_" .. name)
				helpers.assert_eq(row.checked, name == "top_row")
			end
			local row = rows["layout.emulate_home_row"]()
			row.toggle(true)
			local set = Ports.calls(world, "set_switch")[1]
			helpers.assert_eq({ set[1], set[2] }, { "layout.emulate_home_row", true })
			helpers.assert_eq({ #Ports.calls(world, "reload"), #Ports.calls(world, "notify") }, { 1, 0 })
			helpers.assert_eq(deferred(world, "menu_keyboard_layout.refresh").delay, 5)
			local i18n = require("core.i18n.engine.i18n")
			world.answers.reload = false
			row.toggle(false)
			helpers.assert_eq(Ports.calls(world, "notify")[1][1], i18n.get("menu.layout.emulation_failed"))
			world.committed = false
			row.toggle(false)
			helpers.assert_eq(#Ports.calls(world, "notify"), 2)
			helpers.assert_eq(Ports.calls(world, "notify")[2][1], i18n.get("menu.layout.emulation_not_saved"))
			helpers.assert_eq(Ports.calls(world, "notify")[2][3], "error")
		end)
	end)

	helpers.it("draws the two layers and the emulated-rows submenu", function()
		Ports.with_menu(function(world)
			world.build()
			local base, altgr = world.providers.layout_features_base()[1], world.providers.layout_features_altgr()[1]
			helpers.assert_eq({ base.label_key, altgr.label_key }, { "layout.ergoptibase", "layout.ergoptialtgr" })
			altgr.toggle(true)
			helpers.assert_eq(Ports.calls(world, "set_switch")[1][1], keys().KEY.LAYOUT_ERGOPTI_ALT_GR)
			helpers.assert_eq(world.groups.layout_emulated_rows(), { items = { { "rendered" } } })
			world.child_rows = false
			helpers.assert_nil(world.groups.layout_emulated_rows())
			helpers.assert_eq(world.errors, 1)
		end)
	end)

	helpers.it("hands the choice rows one write for the menu, the saved layouts and the picker", function()
		Ports.with_menu(function(world)
			world.build()
			local rows = world.providers.layout_emulation()
			helpers.assert_eq({ rows.settings, rows.snapshot, rows.fold }, { "settings", "snapshot", "fold" })
			helpers.assert_true(rawequal(rows.status, world.status))
			helpers.assert_eq(rows.choose("sample"), true)
			helpers.assert_eq(rows.saved.choose("other"), true)
			helpers.assert_eq(Ports.calls(world, "choose")[2][1], "other")
			helpers.assert_eq(#Ports.calls(world, "reload"), 2)
			world.committed = false
			helpers.assert_eq(rows.choose("sample"), false)
			local opened = 0
			local others = rows.others_rows(function() opened = opened + 1 end)
			others[#others].action()
			helpers.assert_eq(opened, 1)
		end)
	end)

	helpers.it("answers no menu when the renderer cannot group it", function()
		Ports.with_menu(function(world)
			require("menu.engine.manifest_menu").group_row = nil
			helpers.assert_nil(world.build())
		end)
	end)
end)

helpers.describe("keyboard layout menu: the number-row options", function()
	--- Builds the number-row options over a choice that is available or not.
	local function options(world)
		world.build()
		helpers.assert_eq(world.providers.number_row_policy(), { "row" })
		local calls = Ports.calls(world, "native_rows")
		return calls[#calls][2]
	end

	helpers.it("reads the stored choice and follows the live or emulated row", function()
		Ports.with_menu(function(world)
			local row = options(world)
			helpers.assert_eq({ row.available, row.reason_key },
				{ true, "platform_reason.number_row_live_no_layout" })
			helpers.assert_eq({ row.get_order(), row.get_edges() }, { "native", false })
			world.state.layout_number_row_reorder_edges = true
			helpers.assert_eq(row.get_edges(), true)
			world.live = false
			helpers.assert_eq(options(world).available, false)
			world.status.number_row = true
			helpers.assert_eq(options(world).available, true)
		end)
	end)

	helpers.it("saves first, then applies, and says when the system refused", function()
		Ports.with_menu(function(world)
			local row = options(world)
			helpers.assert_eq(row.set_order("digits"), true)
			helpers.assert_eq(row.set_edges("yes"), true)
			helpers.assert_eq(world.state.layout_number_row_reorder_edges, false)
			helpers.assert_eq(#Ports.calls(world, "reload"), 0)
			local apply = Ports.calls(world, "apply")[2]
			helpers.assert_eq(apply[1], { order = "digits", edges = false })
			apply[2](true)
			apply[2](false, "no_source")
			helpers.assert_eq(#Ports.calls(world, "notify"), 0)
			apply[2](false, "refused")
			helpers.assert_eq(Ports.calls(world, "notify")[1][1],
				require("core.i18n.engine.i18n").get("layouts.rows_not_applied"))
			helpers.assert_eq(#world.deferred, 3, "each answer redraws")
			world.saved = false
			helpers.assert_eq(row.set_order("symbols"), false)
			helpers.assert_eq(world.state.layout_number_row_mode, "digits")
			helpers.assert_eq(#Ports.calls(world, "apply"), 2)
			world.status.number_row, world.saved = true, true
			helpers.assert_eq(options(world).set_edges(true), true)
			helpers.assert_eq(world.state.layout_number_row_reorder_edges, true)
			helpers.assert_eq(#Ports.calls(world, "reload"), 1)
		end)
	end)

	helpers.it("offers only the native commands without a state", function()
		Ports.with_menu(function(world)
			world.build({})
			helpers.assert_eq(world.providers.number_row_policy(), { "row" })
			local call = Ports.calls(world, "native_rows")[1]
			helpers.assert_eq({ call.n, rawequal(call[1], world.context.commands) }, { 2, true })
		end)
	end)
end)
