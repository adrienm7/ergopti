--- tests/unit/menu/ui/controller/test_menu_init_mut_context.lua

--- ==============================================================================
--- MODULE: Menu Controller Row Context Tests
--- DESCRIPTION:
--- The context the rows receive, the page openers and the layout appliers of
--- the menu controller, over recording doubles of every module it wires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")

--- Returns the opener registered for one page.
local function opener(w, page)
	for _, call in ipairs(w.find("set_opener")) do
		if call[1] == page then return call[2] end
	end
	error("no opener for " .. page, 2)
end





-- ==============================
-- ==============================
-- ======= 1/ Row Context =======
-- ==============================
-- ==============================

helpers.describe("menu controller row context", function()
	helpers.it("hands the rows the session's owners", function()
		World.run(function(w)
			w.start()
			local ctx = w.context()
			local build = w.last("Builder.generate")
			helpers.assert_true(build[2] == w.menu_mods)
			local engine = w.mods["shortcuts.engine"]
			for key, value in pairs({
				state = w.state, keymap = w.keymap, hotfiles = w.args.hotfiles, hotfile_paths = w.args.hotfile_paths,
				extension_packs = w.args.packs, module_sections = w.args.sections, gestures = w.gestures,
				hotstring_editor = w.mods["hotstrings.ui.hotstring_editor"], personal_info = w.dynamic,
				shortcuts = engine, script_control = engine, llm_handler = w.llm_handler, karabiner = w.karabiner,
				get_group_name = w.mods["settings.engine.preferences.preferences"].get_group_name,
				commit_program_parameter = w.program_parameter.apply, commit_preview = w.preview.toggle,
				commit_base_delay = w.base_delay.set, commit_chatgpt_url = w.chatgpt_url.set,
				commit_script_chords = w.script_chords.toggle, commit_script_action = w.script_action.assign,
				reload_from_menu = w.actions().reload,
			}) do
				helpers.assert_true(ctx[key] == value, "ctx." .. key)
			end
			helpers.assert_eq(ctx.base_dir, "/base/")
			helpers.assert_eq(ctx.personal_root, "/personal")
			helpers.assert_eq(ctx.personal_files, { { path = "/personal/a.toml" } })
			helpers.assert_true(ctx.personal_files ~= w.args.personal_files, "the records are a copy")
			helpers.assert_eq(ctx.save_prefs(), true)
			helpers.assert_eq(w.last("exclusive")[1], "Preference save")
			w.clear()
			ctx.updateMenu()
			helpers.assert_eq(w.count("set_extras"), 1)
			helpers.assert_true(w.last("set_extras")[1] == build[3])
			w.on["is_paused"] = true
			w.clear()
			ctx.refresh_icon()
			helpers.assert_eq(w.count("menubar.setIcon"), 1)
			helpers.assert_eq(ctx.do_reload("menu"), true)
			helpers.assert_eq(w.last("request_reload")[1], "menu")
		end)
	end)

	helpers.it("defaults the optional file records", function()
		World.run(function(w)
			w.args.hotfile_paths, w.args.personal_files = "text", nil
			w.start()
			local ctx = w.context()
			helpers.assert_eq(ctx.hotfile_paths, {})
			helpers.assert_eq(ctx.personal_files, {})
		end)
	end)

	helpers.it("reads the live pause, or nothing without its owner", function()
		World.run(function(w)
			w.start()
			local ctx = w.context()
			w.on["is_paused"] = "paused"
			helpers.assert_eq(ctx.is_paused(), "paused")
			w.mods["shortcuts.engine"].is_paused = nil
			helpers.assert_nil(ctx.is_paused())
			w.last("Preferences.build_initial_state")[3].shortcuts_mod = nil
			helpers.assert_nil(ctx.is_paused())
		end)
	end)

	helpers.it("shows the magic key in a text and leaves other values", function()
		World.run(function(w)
			w.start()
			local apply = w.context().applyTriggerChar
			helpers.assert_eq(apply("key"), "key/*")
			helpers.assert_eq(apply(4), 4)
			helpers.assert_eq(w.count("display_text"), 1)
		end)
	end)
end)

helpers.describe("menu controller row transactions", function()
	helpers.it("announces a feature toggled from a row", function()
		World.run(function(w)
			w.start()
			local notify = w.context().notify_feature
			w.clear()
			notify("Gestures", true)
			local call = w.last("notify")
			helpers.assert_eq({ call[1], call[2] == nil, call[3] }, { "Gestures", true, "success" })
			helpers.assert_eq(w.lines("info"), { "Feature toggled from the menu: 'Gestures' → enabled." })
			w.on["notify"] = false
			notify("Gestures", false)
			helpers.assert_eq(w.last("notify")[3], "error")
			helpers.assert_eq(w.lines("warn"), { "Feature toggle notification was not shown." })
		end)
	end)

	helpers.it("creates each row transaction under the fence, saving without a nested one", function()
		World.run(function(w)
			w.start()
			local engine = w.mods["shortcuts.engine"]
			w.on["is_paused"] = "paused"
			for _, case in ipairs({ { "preview", "keymap", w.keymap }, { "base_delay", "keymap", w.keymap },
				{ "chatgpt_url", "shortcuts", engine }, { "script_chords", "script_control", engine },
				{ "script_action", "script_control", engine }, { "program_parameter", "gestures", w.gestures } }) do
				local deps = w.options(case[1] .. ".new")
				helpers.assert_true(deps[case[2]] == case[3], case[1])
				local saves, fences = w.count("save"), w.count("exclusive")
				helpers.assert_eq(deps.save_prefs(), true)
				helpers.assert_eq({ w.count("save") - saves, w.count("exclusive") - fences }, { 1, 0 },
					case[1] .. " saves through the ordinary transaction")
				helpers.assert_eq(deps.paused(), "paused")
				helpers.assert_eq(deps.admission("Label", function() return case[1] end), case[1])
				if case[1] ~= "program_parameter" then helpers.assert_true(deps.state == w.state) end
			end
			local deps = w.options("program_parameter.new")
			helpers.assert_true(deps.preferences == w.mods["settings.engine.preferences.preferences"])
			helpers.assert_true(deps.checkpoint == w.checkpoint)
			helpers.assert_eq({ deps.path, deps.current_path() }, { "/cfg/ConfigTomlPath", "/cfg/ConfigTomlPath" })
			helpers.assert_true(deps.files == w.mods["core.fs.adapters.file_system"])
			local candidate = deps.capture_checkpoint_candidate()
			helpers.assert_eq(candidate.state, w.state)
			helpers.assert_true(candidate.state ~= w.state)
			helpers.assert_type(candidate.preferences.snapshot, "number")
			local call = w.last("Preferences.snapshot")
			helpers.assert_true(call[1] == w.state and call[2] == w.args.hotfiles
				and call[3] == w.last("Preferences.build_initial_state")[3])
		end)
	end)
end)





-- ========================
-- ========================
-- ======= 2/ Pages =======
-- ========================
-- ========================

helpers.describe("menu controller pages", function()
	helpers.it("opens each window with the session's context", function()
		World.run(function(w)
			w.start()
			helpers.assert_eq(opener(w, "studio_nav")(), "nav")
			helpers.assert_true(w.options("open_editor_on_nav").karabiner == w.karabiner)
			helpers.assert_eq(opener(w, "changelog")(), "changelog")
			helpers.assert_true(w.options("changelog.open").channel_owner == w.channel)
			helpers.assert_eq(opener(w, "healthcheck")(), "healthcheck")
			helpers.assert_true(w.options("healthcheck").state == w.state)
			helpers.assert_eq(w.count("set_opener"), 3)
		end)
	end)

	helpers.it("saves a navigation layer over the remap engine", function()
		World.run(function(w)
			w.start()
			helpers.assert_eq(w.last("set_nav_applier")[1]("text"), "nav saved")
			local call = w.last("nav.apply_text")
			helpers.assert_eq(call[1], "text")
			helpers.assert_true(call[2].karabiner == w.karabiner)
		end)
	end)

	helpers.it("stores an emulated layout, reloads the emulation, then redraws", function()
		World.run(function(w)
			w.start()
			local apply = w.last("set_emulation_applier")[1]
			w.clear()
			helpers.assert_eq(apply("bepo"), true)
			local call = w.last("emulation.choose")
			helpers.assert_true(call[1] == w.state)
			helpers.assert_eq(call[2](), true)
			helpers.assert_eq(call[3], "bepo")
			helpers.assert_eq(w.count("set_extras"), 1)

			w.on["emulation.reload_if_started"] = false
			helpers.assert_eq({ apply("bepo") },
				{ false, "emulate_failed", "the layout emulation did not reload the composed layout" })
			w.on["emulation.choose"] = false
			helpers.assert_eq({ apply("bepo") },
				{ false, "emulate_not_saved", "the layout emulation settings were not saved" })
			helpers.assert_eq(w.count("emulation.reload_if_started"), 2)
			helpers.assert_eq(w.count("set_extras"), 1)
		end)
	end)

	helpers.it("gives the layout switch this menu's preferences, notices and redraw", function()
		World.run(function(w)
			w.start()
			local bound = w.last("emulation.bind_switch")
			w.clear()
			helpers.assert_true(bound[1] == w.state)
			helpers.assert_eq(bound[2](), true)
			bound[4]()
			helpers.assert_eq(w.count("set_extras"), 1)
		end)
	end)

	helpers.it("reloads the emulation of the layout that changed alone", function()
		World.run(function(w)
			w.start()
			local changed = w.last("set_layout_change_handler")[1]
			w.clear()
			changed("other")
			helpers.assert_eq(w.count("emulation.reload_if_started"), 0)
			helpers.assert_eq(w.count("set_extras"), 0)
			changed("bepo")
			helpers.assert_eq(w.count("emulation.reload_if_started"), 1)
			helpers.assert_eq(w.count("set_extras"), 1)
		end)
	end)
end)

helpers.describe("menu controller layout extensions", function()
	helpers.it("follows an extension registered live, or falls back to the reload", function()
		World.run(function(w)
			w.start()
			local ctx = w.context()
			local apply = w.last("set_extension_applier")[1]
			w.state.hotstrings = { old = true, kept = true }
			w.on["keymap.list_groups"] = function() return { kept = false, new = true } end
			w.on["extension_live.apply"] = function(observer)
				observer({ packs = "new packs", removed = { "old" } })
				return true
			end
			w.clear()
			helpers.assert_eq(apply(), true)
			helpers.assert_eq(ctx.extension_packs, "new packs")
			helpers.assert_eq(w.state.hotstrings, { kept = false, new = true })
			helpers.assert_eq(w.count("set_extras"), 1)
			w.on["extension_live.apply"] = "odd"
			helpers.assert_eq(apply(), false)
		end)
	end)

	helpers.it("answers a layout change that comes before the menu is built", function()
		World.run(function(w)
			local early = {}
			w.on["set_emulation_applier"] = function(apply) early.emulated = apply("bepo") end
			w.on["set_layout_change_handler"] = function(changed) changed("bepo"); early.changed = true end
			w.on["extension_live.apply"] = function(observer) observer({ removed = {} }); return true end
			w.on["set_extension_applier"] = function(apply) early.applied = apply() end
			helpers.assert_true(w.start() == w.menubar)
			helpers.assert_eq(early, { emulated = true, changed = true, applied = true })
		end)
	end)

	helpers.it("reloads for an extension that needs it", function()
		World.run(function(w)
			w.start()
			local reload = w.last("set_extension_reloader")[1]
			helpers.assert_eq(reload(), true)
			helpers.assert_eq(w.last("request_reload")[1], "menu")
			w.on["exclusive"] = "odd"
			helpers.assert_eq(reload(), false)
		end)
	end)

	helpers.it("redraws when a pending install changes", function()
		World.run(function(w)
			w.start()
			local observer = w.last("set_pending_install_observer")[1]
			w.clear()
			observer()
			helpers.assert_eq(w.count("set_extras"), 1)
		end)
	end)
end)
