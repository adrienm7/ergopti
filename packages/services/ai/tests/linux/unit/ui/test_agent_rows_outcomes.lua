--- tests/unit/ai/ui/test_agent_rows_outcomes.lua

--- ==============================================================================
--- MODULE: AI Agent Tray Rows Outcomes
--- DESCRIPTION:
--- Builds the agent submenu through the real manifest renderer over a recording
--- settings owner, then clicks its rows and checks what is stored, what each
--- dialog is asked and when the menu redraws.
--- ==============================================================================

local helpers = require("tests.helpers")
local i18n = require("core.i18n.engine.i18n")
local SWAPPED = { "ai.engine.settings.agent_settings", "ai.ui.menu.agent_rows", "platform.focus.window_info" }

--- Builds a fake settings owner and runs a body against a private rows module.
local function with_world(body)
	local previous = {}
	for _, name in ipairs(SWAPPED) do previous[name] = package.loaded[name] end
	local preload = package.preload["platform.focus.window_info"]
	local w = { spec = { system1 = "cloud|m1", system2 = "" }, apps = { "editor" }, mode = "action",
		sets = {}, stored_apps = {}, redraws = 0, windows = {}, prompts = {}, errors = {}, modes = {},
		accept = true, opened = true, last = "term", resolved = {} }
	w.settings = {
		get_spec = function(system) return w.spec[system] end,
		set_spec = function(system, value)
			w.sets[#w.sets + 1] = { system, value }
			if w.accept == true then w.spec[system] = value end
			return w.accept
		end,
		is_valid_spec = function(value) return not value:find("bad", 1, true) end,
		resolve = function(system) return w.resolved[system] end,
		backend_choices = function()
			return { { value = "cloud", label = "Cloud" }, { value = "local", label = "Local" } }
		end,
		get_disabled_apps = function() return { unpack(w.apps) } end,
		set_disabled_apps = function(list)
			w.stored_apps[#w.stored_apps + 1] = list
			if w.accept == true then w.apps = list end
			return w.accept
		end,
		get_mode = function() return w.mode end,
	}
	package.loaded["ai.engine.settings.agent_settings"] = w.settings
	package.loaded["platform.focus.window_info"] = { getAll = function() return w.windows end }
	package.loaded["ai.ui.menu.agent_rows"] = nil
	w.module = require("ai.ui.menu.agent_rows")
	w.llm = {
		get_agent_last_app = function() return w.last end,
		set_agent_mode = function(id) w.modes[#w.modes + 1] = id; return w.mode_answer end,
	}
	w.dialogs = {
		prompt = function(title, text, initial, hidden, choices, on_answer)
			w.prompts[#w.prompts + 1] = { title = title, text = text, initial = initial, hidden = hidden,
				choices = choices, answer = on_answer }
			return w.opened
		end,
		error = function(text) w.errors[#w.errors + 1] = text end,
	}
	function w.build(ctx)
		ctx = ctx or { llm = w.llm, on_menu_changed = function() w.redraws = w.redraws + 1 end }
		local row = w.module.build(ctx, w.dialogs)
		if row then
			w.menu = row.submenu
			w.mode_row, w.system1, w.system2, w.excluded = w.menu[1], w.menu[3], w.menu[4], w.menu[6]
		end
		return row
	end
	local ok, err = xpcall(function() body(w) end, debug.traceback)
	for _, name in ipairs(SWAPPED) do package.loaded[name] = previous[name] end
	package.preload["platform.focus.window_info"] = preload
	if not ok then error(err, 0) end
end

--- The model row is the last one of a system's submenu.
local function model_row(system)
	return system.menu[#system.menu]
end
local function ends_with(text, suffix)
	return text:sub(-#suffix) == suffix
end

helpers.describe("agent rows: the systems (1/2)", function()
	helpers.it("names each system's current backend and checks it", function()
		with_world(function(w)
			w.build()
			helpers.assert_true(ends_with(w.system1.title, "Cloud"), w.system1.title)
			helpers.assert_true(ends_with(w.system2.title, i18n.get("menu.agent.off")), w.system2.title)
			helpers.assert_eq({ w.system1.menu[1].checked, w.system1.menu[2].checked, w.system1.menu[3].checked },
				{ false, true, false })
			helpers.assert_eq({ w.system2.menu[1].checked, w.system2.menu[2].checked, w.system2.menu[3].checked },
				{ true, false, false })
		end)
	end)

	helpers.it("names a stored backend the list no longer offers", function()
		with_world(function(w)
			w.spec.system1 = "retired|x"
			w.build()
			helpers.assert_true(ends_with(w.system1.title, "retired"), w.system1.title)
			helpers.assert_eq({ w.system1.menu[2].checked, w.system1.menu[3].checked }, { false, false })
		end)
	end)

	helpers.it("stores a picked backend and redraws only once it was saved", function()
		with_world(function(w)
			w.build()
			w.system1.menu[3].fn()
			helpers.assert_eq(w.sets, { { "system1", "local" } })
			helpers.assert_eq(w.redraws, 1)
			w.accept = false
			w.system2.menu[2].fn()
			helpers.assert_eq(w.sets[2], { "system2", "cloud" })
			helpers.assert_eq(w.redraws, 1)
		end)
	end)

	helpers.it("switches a system off, and reports a refused switch", function()
		with_world(function(w)
			w.build()
			w.accept = false
			helpers.assert_eq(w.system1.menu[1].fn(), false)
			helpers.assert_eq(w.redraws, 0)
			w.accept = "yes"
			helpers.assert_eq(w.system1.menu[1].fn(), false)
			helpers.assert_eq(w.redraws, 0)
			w.accept = true
			helpers.assert_eq(w.system1.menu[1].fn(), true)
			helpers.assert_eq(w.sets[3], { "system1", "" })
			helpers.assert_eq(w.redraws, 1)
		end)
	end)

	helpers.it("captions the model the system runs", function()
		with_world(function(w)
			local function caption(system) return model_row(system).title end
			w.build()
			local stored = caption(w.system1)
			helpers.assert_true(stored:find("m1", 1, true) ~= nil, stored)
			w.resolved.system1 = { model = "resolved-model" }
			w.build()
			helpers.assert_true(caption(w.system1):find("resolved-model", 1, true) ~= nil, caption(w.system1))
			helpers.assert_eq(model_row(w.system1).disabled == true, false)
			helpers.assert_eq(model_row(w.system2).disabled, true, "an off system has no model to set")
			model_row(w.system2).fn()
			helpers.assert_eq(#w.prompts, 0)
		end)
	end)
end)

helpers.describe("agent rows: the systems (2/2)", function()
	helpers.it("asks for another model showing the stored one", function()
		with_world(function(w)
			w.build()
			helpers.assert_eq(model_row(w.system1).fn(), true)
			local asked = w.prompts[1]
			helpers.assert_eq(asked.title, i18n.get("menu.agent.title"))
			helpers.assert_eq(asked.text, (i18n.get("dialog.agent.model_prompt"):gsub("{1}", "Cloud")))
			helpers.assert_eq(asked.initial, "m1")
			helpers.assert_eq(asked.hidden, false)
			helpers.assert_nil(asked.choices)
			w.opened = "yes"
			helpers.assert_eq(model_row(w.system1).fn(), false)
			w.spec.system1 = "cloud"
			w.build()
			model_row(w.system1).fn()
			helpers.assert_eq(w.prompts[3].initial, "")
		end)
	end)

	helpers.it("stores the typed model, the default for an empty one", function()
		with_world(function(w)
			w.build()
			model_row(w.system1).fn()
			local answer = w.prompts[1].answer
			answer(nil)
			helpers.assert_eq(#w.sets, 0)
			answer("  qwen ")
			answer("   ")
			helpers.assert_eq(w.sets, { { "system1", "cloud|qwen" }, { "system1", "cloud" } })
			helpers.assert_eq(w.redraws, 2)
			answer("bad name")
			helpers.assert_eq(#w.sets, 2)
			helpers.assert_eq(w.errors, { i18n.get("dialog.gestures.param_err_llm_vision") })
		end)
	end)

	helpers.it("falls back to the key of an empty translation", function()
		with_world(function(w)
			local get = i18n.get
			i18n.get = function(key, ...)
				if key == "menu.agent.title" then return "" end
				return get(key, ...)
			end
			local ok, err = pcall(function()
				w.build()
				model_row(w.system1).fn()
				helpers.assert_eq(w.prompts[1].title, "menu.agent.title")
			end)
			i18n.get = get
			helpers.assert_true(ok, tostring(err))
		end)
	end)
end)

helpers.describe("agent rows: excluded applications (1/2)", function()
	helpers.it("counts them and removes only the clicked one from the live list", function()
		with_world(function(w)
			w.apps = { "editor", "mail" }
			w.build()
			helpers.assert_true(w.excluded.title:find("2", 1, true) ~= nil, w.excluded.title)
			w.apps = { "editor", "mail", "added" }
			w.excluded.menu[1].fn()
			helpers.assert_eq(w.stored_apps[1], { "mail", "added" })
			helpers.assert_eq(w.redraws, 1)
			w.accept = false
			w.excluded.menu[2].fn()
			helpers.assert_eq(w.redraws, 1, "a refused write does not redraw")
		end)
	end)

	helpers.it("excludes the application last typed in", function()
		with_world(function(w)
			w.build()
			w.excluded.menu[3].fn()
			helpers.assert_eq(w.stored_apps, { { "editor", "term" } })
			w.excluded.menu[3].fn()
			helpers.assert_eq(#w.stored_apps, 1, "an application already excluded is not added twice")
		end)
	end)

	helpers.it("offers no current application when it is excluded or unknown", function()
		local cases = {
			function(w) w.last = "Editor" end,
			function(w) w.last = nil end,
			function(w) w.llm.get_agent_last_app = nil end,
		}
		for index, arrange in ipairs(cases) do
			with_world(function(w)
				arrange(w)
				w.build()
				helpers.assert_eq(#w.excluded.menu, 3, "case " .. index)
			end)
		end
	end)

	helpers.it("lists the running applications not yet excluded, once each and sorted", function()
		with_world(function(w)
			w.windows = { { appId = "zed" }, { appId = "Editor" }, "junk", {}, { appId = "Alpha" },
				{ appId = "alpha" }, { appId = "" } }
			w.build()
			helpers.assert_eq(model_row(w.excluded).fn(), true)
			local asked = w.prompts[1]
			helpers.assert_eq(asked.choices, { "Alpha", "zed" })
			helpers.assert_eq(asked.title, i18n.get("menu.agent.title"))
			helpers.assert_eq(asked.text, i18n.get("app_picker.search_placeholder"))
			helpers.assert_eq(asked.initial, "")
			helpers.assert_eq(asked.hidden, false)
			w.opened = 1
			helpers.assert_eq(model_row(w.excluded).fn(), false)
		end)
	end)

	helpers.it("still asks when the windows cannot be listed", function()
		with_world(function(w)
			package.loaded["platform.focus.window_info"] = nil
			package.preload["platform.focus.window_info"] = function() error("no compositor") end
			w.build()
			helpers.assert_eq(model_row(w.excluded).fn(), true)
			helpers.assert_eq(w.prompts[1].choices, {})
		end)
	end)
end)

helpers.describe("agent rows: excluded applications (2/2)", function()
	helpers.it("adds the typed application trimmed and ignores nothing typed", function()
		with_world(function(w)
			w.build()
			model_row(w.excluded).fn()
			local answer = w.prompts[1].answer
			answer(nil)
			answer("   ")
			answer("EDITOR")
			helpers.assert_eq(#w.stored_apps, 0)
			answer("  player ")
			helpers.assert_eq(w.stored_apps, { { "editor", "player" } })
			helpers.assert_eq(w.redraws, 1)
		end)
	end)
end)

helpers.describe("agent rows: the mode and the parent", function()
	helpers.it("redraws only when the engine took the mode", function()
		with_world(function(w)
			w.build()
			w.mode_answer = false
			helpers.assert_eq(w.mode_row.menu[3].fn(), false)
			helpers.assert_eq(w.redraws, 0)
			w.mode_answer = true
			helpers.assert_eq(w.mode_row.menu[1].fn(), true)
			helpers.assert_eq(w.modes, { "auto", "off" })
			helpers.assert_eq(w.redraws, 1)
		end)
	end)

	helpers.it("builds without a redraw callback", function()
		with_world(function(w)
			w.build({ llm = w.llm })
			w.mode_answer = true
			helpers.assert_eq(w.mode_row.menu[1].fn(), true)
			w.system1.menu[3].fn()
			helpers.assert_eq(w.sets, { { "system1", "local" } })
		end)
	end)

	helpers.it("greys the mode without an engine that can set it", function()
		for _, llm in ipairs({ false, {} }) do
			with_world(function(w)
				w.build({ llm = llm or nil })
				helpers.assert_eq(w.mode_row.disabled, true)
			end)
		end
	end)

	helpers.it("builds nothing from a context the parent refuses", function()
		with_world(function(w)
			helpers.assert_nil(w.build(setmetatable({}, {})))
		end)
	end)
end)

helpers.describe("agent rows: a renderer that refuses a part", function()
	--- Builds the menu with one declared part withheld by the renderer.
	local function without(part, body)
		with_world(function(w)
			local ManifestMenu = require("menu.engine.manifest_menu")
			local held = ManifestMenu.template_rows
			ManifestMenu.template_rows = function(id, ...)
				if id == part then return nil end
				return held(id, ...)
			end
			local ok, err = pcall(function()
				local row = w.build()
				body(w, row)
			end)
			ManifestMenu.template_rows = held
			helpers.assert_true(ok, tostring(err))
		end)
	end

	local function titles(menu)
		local out = {}
		for index, row in ipairs(menu) do out[index] = row.title end
		return table.concat(out, "|")
	end

	for _, part in ipairs({ "agent_linux_system_backend_record", "agent_system_model_controls",
		"agent_linux_system_children", "agent_linux_system1_frame" }) do
		helpers.it("leaves the system out rather than half built without " .. part, function()
			without(part, function(w)
				for _, row in ipairs(w.menu) do
					helpers.assert_true(not row.title:find("Cloud", 1, true), titles(w.menu))
				end
			end)
		end)
	end

	for _, part in ipairs({ "agent_linux_disabled_app_remove", "agent_linux_disabled_apps_children",
		"agent_linux_disabled_apps_frame" }) do
		helpers.it("leaves the excluded applications out without " .. part, function()
			without(part, function(w)
				helpers.assert_true(not titles(w.menu):find("(1)", 1, true), titles(w.menu))
				helpers.assert_true(w.system1 ~= nil)
			end)
		end)
	end
end)

helpers.describe("agent rows: small frames", function()
	helpers.it("heads each system's frame with its own number", function()
		with_world(function(w)
			w.build()
			helpers.assert_true(w.system1.title:find("1", 1, true) ~= nil, w.system1.title)
			helpers.assert_true(w.system2.title:find("2", 1, true) ~= nil, w.system2.title)
			helpers.assert_eq(w.mode_row.disabled == true, false)
		end)
	end)

	helpers.it("leaves a system out without its Off row", function()
		with_world(function(w)
			local ManifestMenu = require("menu.engine.manifest_menu")
			local held = ManifestMenu.check_row
			ManifestMenu.check_row = function() return nil end
			local ok, err = pcall(function()
				w.build()
				for _, row in ipairs(w.menu) do helpers.assert_true(not row.title:find("Cloud", 1, true), row.title) end
			end)
			ManifestMenu.check_row = held
			helpers.assert_true(ok, tostring(err))
		end)
	end)

	helpers.it("captions no model for an off system", function()
		with_world(function(w)
			w.build()
			local title = model_row(w.system2).title
			helpers.assert_true(ends_with(title, "()"), title)
		end)
	end)

	helpers.it("draws no separator when nothing is excluded", function()
		with_world(function(w)
			w.apps, w.last = {}, nil
			w.build()
			helpers.assert_eq(#w.excluded.menu, 1)
		end)
	end)

	helpers.it("ignores a typed identifier no window could have", function()
		with_world(function(w)
			w.build()
			model_row(w.excluded).fn()
			w.prompts[1].answer("a\1b")
			helpers.assert_eq(#w.stored_apps, 0)
		end)
	end)

	helpers.it("builds nothing without a context", function()
		with_world(function(w)
			helpers.assert_nil(w.module.build(nil, w.dialogs))
		end)
	end)
end)
