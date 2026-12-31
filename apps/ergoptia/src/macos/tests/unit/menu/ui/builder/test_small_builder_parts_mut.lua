--- tests/unit/menu/ui/builder/test_small_builder_parts_mut.lua

--- ==============================================================================
--- MODULE: Small Menu Builder Parts
--- DESCRIPTION:
--- The provider row helpers, the branch-local rebuild, the keep-awake rows and
--- the reading font of the tray, each driven through its own ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.menu.builder_recorder_mut")





-- =========================
-- =========================
-- ======= 1/ Utils ========
-- =========================
-- =========================

helpers.describe("menu utils: provider rows", function()
	helpers.it("frames a disabled section header", function()
		Recorder.with_modules({ "menu.ui.builder.utils" }, {
			["core.i18n.engine.i18n"] = { decorate_section = function(text) return "<" .. text .. ">" end },
		}, function()
			helpers.assert_eq(require("menu.ui.builder.utils").build_section_header("Timing"),
				{ label = "<Timing>", disabled = true })
		end)
	end)

	helpers.it("converts one row or a tree and passes what is no row through", function()
		Recorder.with_modules({ "menu.ui.builder.utils" }, { ["core.i18n.engine.i18n"] = {} }, function()
			local Utils = require("menu.ui.builder.utils")
			local fn = function() end
			helpers.assert_eq(Utils.as_provider_row({ title = "A", menu = { { title = "B", fn = fn } } }),
				{ label = "A", items = { { label = "B", action = fn } } })
			helpers.assert_eq(Utils.as_provider_row("text"), "text")
			helpers.assert_eq(Utils.as_provider_row(false), false)
			helpers.assert_eq(Utils.rows_from_menu({ { title = "A" }, { title = "B" } }), { { label = "A" }, { label = "B" } })
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Branch Rows ========
-- ===============================
-- ===============================

--- Runs a body over fresh menu modules whose builds are counted.
local function with_branches(body)
	local recorder = Recorder.new("menu.branch_rows")
	Recorder.with_modules({ "menu.ui.builder.branch_rows" }, { ["core.logger.engine.logger"] = recorder.logger }, function()
		local BranchRows = require("menu.ui.builder.branch_rows")
		local f = { take = recorder.take, builds = {}, mods = {}, rows = {} }
		for _, key in ipairs({ "keystats", "shortcuts", "tap_holds", "gestures", "apps", "keyboard_layout", "about", "llm" }) do
			f.mods[key] = { extra = key .. " extra", build = function(...)
				f.builds[#f.builds + 1] = key
				f.arguments = table.pack(...)
				if f.rows[key] ~= nil then return f.rows[key] or nil end
				return { label = key .. " title", count = #f.builds }
			end }
		end
		f.branches = BranchRows.new()
		f.proxy = f.branches.wrap(f.mods)
		--- Builds every module and answers the ones really built, sorted.
		function f.rebuild(paused)
			f.builds = {}
			for _, mod in pairs(f.proxy) do mod.build({ paused = paused }) end
			table.sort(f.builds)
			return f.builds
		end
		body(BranchRows, f)
	end)
end

local EVERY = { "about", "apps", "gestures", "keyboard_layout", "keystats", "llm", "shortcuts", "tap_holds" }

helpers.describe("branch rows: rebuilding one branch alone", function()
	helpers.it("admits the modules whose choices stay in their own rows", function()
		with_branches(function(BranchRows)
			helpers.assert_eq(BranchRows.BRANCH_LOCAL,
				{ keystats = true, shortcuts = true, tap_holds = true, gestures = true, apps = true, widgets = true })
			helpers.assert_eq(BranchRows.REUSED, { keystats = true, shortcuts = true, tap_holds = true, gestures = true,
				apps = true, widgets = true, keyboard_layout = true, about = true })
		end)
	end)

	helpers.it("rebuilds the requested branch and the modules it may not reuse, until settled", function()
		with_branches(function(_, f)
			f.branches.request("apps")
			helpers.assert_eq(f.take(), { "debug menu.branch_rows: The next menu build rebuilds the 'apps' branch alone." })
			helpers.assert_eq(f.rebuild(false), EVERY, "nothing is remembered yet")
			helpers.assert_eq(f.rebuild(false), { "apps", "llm" })
			helpers.assert_eq(f.rebuild(nil), { "apps", "llm" }, "an absent pause is no pause")
			f.branches.settle()
			helpers.assert_eq(f.rebuild(false), EVERY)
		end)
	end)

	helpers.it("answers the remembered rows themselves", function()
		with_branches(function(_, f)
			local kept = f.proxy.gestures.build({}, "second", nil)
			helpers.assert_eq(f.arguments, { {}, "second", nil, n = 3 })
			f.branches.request("apps")
			helpers.assert_true(rawequal(f.proxy.gestures.build({}), kept))
			helpers.assert_true(rawequal(f.proxy.gestures.build("no context"), kept))
		end)
	end)

	helpers.it("remembers a module that built nothing", function()
		with_branches(function(_, f)
			f.rows.gestures = false
			f.rebuild(false)
			f.branches.request("apps")
			helpers.assert_eq(f.rebuild(false), { "apps", "llm" })
		end)
	end)

	helpers.it("rebuilds everything under another pause state", function()
		with_branches(function(_, f)
			f.rebuild(false)
			f.branches.request("apps")
			helpers.assert_eq(f.rebuild(true), EVERY)
			helpers.assert_eq(f.rebuild(true), { "apps", "llm" }, "the paused rows are remembered in turn")
			helpers.assert_eq(f.rebuild(1), EVERY)
		end)
	end)

	helpers.it("keeps the rest of a module and what is no buildable module", function()
		with_branches(function(_, f)
			helpers.assert_eq(f.proxy.apps.extra, "apps extra")
			helpers.assert_true(rawequal(f.proxy.llm, f.mods.llm))
			local plain = { apps = "text", shortcuts = { build = "text" }, keystats = false }
			helpers.assert_eq(f.branches.wrap(plain), plain)
			helpers.assert_true(rawequal(f.branches.wrap(plain).shortcuts, plain.shortcuts))
			local ok, err = pcall(f.branches.wrap, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "branch_rows.wrap needs the menu modules")
		end)
	end)

	helpers.it("refuses to rebuild alone a branch that reaches the whole tray", function()
		with_branches(function(_, f)
			local ok, err = pcall(f.branches.request, "about")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "not a branch-local menu module: about")
		end)
	end)
end)

helpers.describe("branch rows: rebuilding one branch alone", function()
	helpers.it("finds a branch by the title of any of its rows", function()
		with_branches(function(_, f)
			f.rows.gestures = { { label = "Swipes" }, "no row", { label = 5 }, { label = "Taps" } }
			f.rows.shortcuts = { { label = "Only" } }
			f.rebuild(false)
			f.rebuild(false)
			helpers.assert_eq(f.branches.branch_of("apps title"), "apps")
			helpers.assert_eq(f.branches.branch_of("Swipes"), "gestures")
			helpers.assert_eq(f.branches.branch_of("Taps"), "gestures")
			helpers.assert_eq(f.branches.branch_of("Only"), "shortcuts")
			helpers.assert_eq(f.branches.branch_of("about title"), nil, "its choices reach the whole tray")
			helpers.assert_eq(f.branches.branch_of("llm title"), nil)
			helpers.assert_eq(f.branches.branch_of(5), nil)
			helpers.assert_eq(f.branches.branch_of(nil), nil)
		end)
	end)

	helpers.it("gives a title two modules share to neither, for good", function()
		with_branches(function(_, f)
			f.rows.gestures, f.rows.apps = { label = "Shared" }, { label = "Shared" }
			f.proxy.gestures.build({})
			helpers.assert_eq(f.branches.branch_of("Shared"), "gestures")
			f.proxy.apps.build({})
			helpers.assert_eq(f.branches.branch_of("Shared"), nil)
			f.proxy.apps.build({})
			helpers.assert_eq(f.branches.branch_of("Shared"), nil)
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 3/ Keep Awake ========
-- ==============================
-- ==============================

helpers.describe("keep-awake rows: declared switches, lists and library", function()
	helpers.it("binds each declared row to its owner", function()
		local calls, declared, admitted = {}, nil, { "admitted" }
		local mode = {
			toggle_switch = function(name) calls[#calls + 1] = "toggle " .. name; return "toggled " .. name end,
			switch_on = function(name) return name .. " on" end,
			auto_click_available = function() return "available" end,
			preset_rows = function() return "presets" end,
			status_rows = function() return "status" end,
		}
		Recorder.with_modules({ "menu.ui.builder.keep_awake" }, {
			["shortcuts.engine.actions.auto_click"] = mode,
			["menu.ui.keep_awake_library"] = { open = function() return "opened" end },
			["menu.engine.manifest_menu"] = {
				template_rows = function(key, commands, getters, children)
					declared = { key = key, commands = commands, getters = getters, children = children }
					return admitted
				end,
				render_rows = function(rows, key)
					helpers.assert_true(rawequal(rows, admitted))
					return { "rendered", key }
				end,
			},
		}, function()
			local KeepAwake = require("menu.ui.builder.keep_awake")
			helpers.assert_eq(KeepAwake.build(), { "rendered", "keep_awake_menu" })
			helpers.assert_eq(declared.key, "keep_awake_menu")
			helpers.assert_eq(declared.commands.keep_awake_switch(), "toggled keep_awake")
			helpers.assert_eq(declared.commands.keep_awake_auto_click(), "toggled auto_click")
			helpers.assert_eq(declared.commands.keep_awake_library(), "opened")
			helpers.assert_eq(calls, { "toggle keep_awake", "toggle auto_click" })
			helpers.assert_eq(declared.getters.keep_awake_switch_on(), "keep_awake on")
			helpers.assert_eq(declared.getters.keep_awake_auto_click_on(), "auto_click on")
			helpers.assert_eq(declared.getters.keep_awake_auto_click_available(), "available")
			helpers.assert_eq(declared.children.keep_awake_presets(), "presets")
			helpers.assert_eq(declared.children.keep_awake_status(), "status")
			admitted = nil
			helpers.assert_eq(KeepAwake.build(), nil, "a refused template draws nothing")
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 4/ Reading Font ========
-- ================================
-- ================================

--- Runs a body over the reading font with its default ports doubled.
local function with_reading_font(body)
	local recorder = Recorder.new("menu.reading_font")
	local f = { take = recorder.take, font = "luciole", face = { postscript = "Luciole-Regular" },
		attributes = { name = "Luciole-Regular", size = 13 }, restyled = 4 }
	--- An adapter that names itself in what it answers to.
	local function adapter(name)
		return {
			read_file = name .. " reader",
			font_attributes = function(postscript)
				f.asked = name .. " " .. postscript
				return f.attributes, "no such face"
			end,
			restyle = function(items, attributes)
				f.styled = { name, items, attributes }
				return f.restyled, "no such row"
			end,
		}
	end
	f.adapter = adapter
	Recorder.with_modules({ "menu.ui.builder.reading_font" }, {
		["core.logger.engine.logger"] = recorder.logger,
		["core.fs.engine.paths"] = { shared = function(relative) return "/shared/" .. relative end },
		["core.ui.engine.webview.reading_preferences"] = {
			menu_face = function(...)
				f.requested = { ... }
				return f.face, "no face file"
			end,
		},
		["core.ui.engine.webview.reading_font"] = { get = function() return f.font end },
		["tray.adapters.menu_font"] = adapter("native"),
	}, function() body(require("menu.ui.builder.reading_font"), f) end)
end

helpers.describe("menu reading font: naming the face", function()
	helpers.it("names nothing for the default font", function()
		with_reading_font(function(Reading, f)
			f.font = "default"
			helpers.assert_eq(Reading.font(), nil)
			helpers.assert_eq(Reading.apply({ "rows" }), 0)
			helpers.assert_eq({ f.requested, f.styled }, {})
			helpers.assert_eq(f.take(), {})
		end)
	end)

	helpers.it("reads the chosen face through the native ports, or the ports it is given", function()
		with_reading_font(function(Reading, f)
			helpers.assert_eq(Reading.font(), { name = "Luciole-Regular", size = 13 })
			helpers.assert_eq(f.requested, { "luciole", "/shared/ui/fonts", "native reader" })
			helpers.assert_eq(f.asked, "native Luciole-Regular")
			Reading.font({ font = "atkinson", fonts_dir = "/fonts", read_file = "given reader", adapter = f.adapter("given") })
			helpers.assert_eq(f.requested, { "atkinson", "/fonts", "given reader" })
			helpers.assert_eq(f.asked, "given Luciole-Regular")
			helpers.assert_eq(f.take(), {})
		end)
	end)

	helpers.it("keeps the system font and says why when the face cannot be named", function()
		with_reading_font(function(Reading, f)
			f.face = nil
			helpers.assert_eq(Reading.font(), nil)
			helpers.assert_eq(f.take(), { "error menu.reading_font: The tray menu keeps the system font: no face file." })
			helpers.assert_eq(f.asked, nil)
			f.face, f.attributes = { postscript = "X" }, nil
			helpers.assert_eq(Reading.font(), nil)
			helpers.assert_eq(f.take(), { "error menu.reading_font: The tray menu keeps the system font: no such face." })
		end)
	end)
end)

helpers.describe("menu reading font: drawing the titles", function()
	helpers.it("restyles the tree in the chosen face", function()
		with_reading_font(function(Reading, f)
			helpers.assert_eq(Reading.apply({ "rows" }), 4)
			helpers.assert_eq(f.styled, { "native", { "rows" }, { name = "Luciole-Regular", size = 13 } })
			helpers.assert_eq(f.take(), { "debug menu.reading_font: Tray menu drawn in Luciole-Regular (4 title(s))." })
		end)
	end)

	helpers.it("takes the attributes and ports it is given", function()
		with_reading_font(function(Reading, f)
			helpers.assert_eq(Reading.apply({ "rows" }, { font_attributes = { name = "Given" }, adapter = f.adapter("given") }), 4)
			helpers.assert_eq(f.styled, { "given", { "rows" }, { name = "Given" } })
			helpers.assert_eq(f.requested, nil)
			f.take()
			Reading.apply({ "rows" }, { font = "atkinson" })
			helpers.assert_eq(f.requested[1], "atkinson")
		end)
	end)

	helpers.it("reports titles it could not restyle", function()
		with_reading_font(function(Reading, f)
			f.restyled = nil
			helpers.assert_eq(Reading.apply({ "rows" }), nil)
			helpers.assert_eq(f.take(), { "error menu.reading_font: The tray menu keeps the system font: no such row." })
		end)
	end)
end)
