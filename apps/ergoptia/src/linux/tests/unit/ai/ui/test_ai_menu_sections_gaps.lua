--- tests/unit/ai/ui/test_ai_menu_sections_gaps.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu Sections
--- DESCRIPTION:
--- What the AI submenu draws when a settings owner or prompt cannot load, the
--- generation choices, the trigger rows and the context it hands the renderer.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ai_menu_world")
local tr = World.tr
local head = World.head
local find = World.find
local must = World.must
local choice = World.choice
local with_menu = World.with_menu
local DEFAULT_CONFIG = World.DEFAULT_CONFIG

--- Runs `body` while requiring `name` fails.
local function unloadable(name, body)
	local loaded, preload = package.loaded[name], package.preload[name]
	package.loaded[name] = nil
	package.preload[name] = function() error("cannot load " .. name) end
	local ok, failure = pcall(body)
	package.loaded[name], package.preload[name] = loaded, preload
	if not ok then error(failure, 0) end
end

--- Builds the menu with one settings owner unable to load.
local function without_owner(owner, body)
	with_menu({}, function(w)
		unloadable("ai.engine.settings." .. owner, function() body(w, w.build()) end)
	end)
end

local TEMPERATURE = "menu.llm.generation.temperature"

helpers.describe("AI submenu (linux): an owner that cannot load", function()
	helpers.it("leaves out the trigger rows only", function()
		without_owner("trigger_settings", function(_, rows)
			helpers.assert_nil(find(rows, head("menu.llm.debounce_label")))
			must(rows, tr(TEMPERATURE))
		end)
	end)

	helpers.it("leaves out the display rows only", function()
		without_owner("display_settings", function(_, rows)
			helpers.assert_nil(find(rows, tr("menu.llm.show_streaming")))
			must(rows, tr(TEMPERATURE))
		end)
	end)

	helpers.it("leaves out the navigation chords only", function()
		without_owner("navigation_settings", function(_, rows)
			helpers.assert_nil(find(rows, head("menu.llm.nav_label")))
			must(rows, tr(TEMPERATURE))
		end)
	end)

	helpers.it("leaves out the generation values without their owner", function()
		without_owner("settings", function(_, rows)
			helpers.assert_nil(find(rows, tr(TEMPERATURE)))
			helpers.assert_nil(find(rows, head("menu.llm.num_predictions_label")))
			must(rows, tr("menu.llm.enable"))
		end)
	end)
end)

helpers.describe("AI submenu (linux): the absent engine", function()
	helpers.it("says why the AI is absent", function()
		with_menu({ ctx_without = { "llm" } }, function(w)
			local rows = w.build()
			local manifest = require("menu.engine.manifest_menu")
			local expected = manifest.render_rows(
				manifest.template_rows("linux_llm_absent_rows", {}, {}, {}), "linux_llm_absent_rows")
			helpers.assert_true(#expected > 0, "the manifest explains the absence")
			for _, row in ipairs(expected) do
				if row.title then must(rows, row.title) end
			end
		end)
	end)
end)

helpers.describe("AI submenu (linux): the suggestion counts and presets", function()
	helpers.it("offers one to ten suggestions under the right plural", function()
		with_menu({}, function(w)
			local row = must(w.build(), head("menu.llm.num_predictions_label"))
			helpers.assert_eq(#row.menu, 10)
			helpers.assert_eq(row.menu[1].title, string.format(tr("menu.llm.prediction_count_label_one"), 1))
			for value = 2, 10 do
				helpers.assert_eq(row.menu[value].title, string.format(tr("menu.llm.prediction_count_label_other"), value))
			end
		end)
	end)

	helpers.it("writes a count and a preset without a menu to redraw", function()
		with_menu({ ctx_without = { "on_menu_changed" } }, function(w)
			local rows = w.build()
			helpers.assert_eq(must(rows, head("menu.llm.num_predictions_label")).menu[2].fn(), true)
			helpers.assert_eq(w.settings("profile_settings").get("num_predictions"), 2)
		end)
	end)

	helpers.it("offers no free entry for a value without bounds", function()
		with_menu({}, function(w)
			local settings = w.settings("settings")
			local bounded = #must(w.build(), tr(TEMPERATURE)).menu
			settings.bounds = function() return nil end
			local row = must(w.build(), tr(TEMPERATURE))
			helpers.assert_eq(#row.menu, #settings.presets("temperature"))
			helpers.assert_true(bounded > #row.menu, "the bounded row had a free entry")
		end)
	end)

	helpers.it("asks nothing when the number prompt cannot load", function()
		with_menu({}, function(w)
			local rows = w.build()
			local temperature = must(rows, tr(TEMPERATURE))
			local delay = must(rows, head("menu.llm.debounce_label"))
			unloadable("core.ui.ui.numeric_prompt", function()
				temperature.menu[#temperature.menu].fn()
				delay.menu[#delay.menu].fn()
			end)
			helpers.assert_eq(#w.numeric, 0)
		end)
	end)

	helpers.it("opens no prompt over a broken owner", function()
		with_menu({}, function(w)
			local rows = w.build()
			local temperature = must(rows, tr(TEMPERATURE))
			local delay = must(rows, head("menu.llm.debounce_label"))
			require("ai.engine.preferences").generation = nil
			helpers.assert_eq(temperature.menu[#temperature.menu].fn(), false)
			helpers.assert_eq(delay.menu[#delay.menu].fn(), false)
			helpers.assert_eq(#w.numeric, 0)
		end)
	end)
end)

local CHECKS = {
	{ key = "menu.llm.auto_raise_temp", name = "auto_raise_temp" },
	{ key = "menu.llm.reset_on_nav", name = "reset_on_nav" },
}

local function check_row(w, key)
	local rows = w.build()
	return find(rows, head(key)) or must(rows, "  " .. head(key))
end

helpers.describe("AI submenu (linux): the generation checks", function()
	for _, check in ipairs(CHECKS) do
		helpers.it("flips " .. check.name .. " both ways without a menu to redraw", function()
			with_menu({ ctx_without = { "on_menu_changed" } }, function(w)
				local settings = w.settings("settings")
				local before = settings.get(check.name)
				helpers.assert_eq(check_row(w, check.key).fn(), true)
				helpers.assert_eq(settings.get(check.name), not before)
				helpers.assert_eq(check_row(w, check.key).fn(), true)
				helpers.assert_eq(settings.get(check.name), before)
			end)
		end)

		helpers.it("refuses a retained " .. check.name .. " once the engine lost its switch", function()
			with_menu({}, function(w)
				local row = check_row(w, check.key)
				w.llm.is_enabled = nil
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(w.text(), DEFAULT_CONFIG)
			end)
		end)
	end

	helpers.it("refuses a retained temperature raise once one suggestion is left", function()
		with_menu({}, function(w)
			local row = check_row(w, "menu.llm.auto_raise_temp")
			helpers.assert_eq(w.settings("profile_settings").set("num_predictions", 1), true)
			local before = w.text()
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(w.text(), before)
			helpers.assert_eq(w.changed, 0)
		end)
	end)
end)

helpers.describe("AI submenu (linux): the trigger rows", function()
	local INSTANT = "menu.llm.instant_on_word_end"

	helpers.it("commits its checks and bubble choice without a menu to redraw", function()
		with_menu({ ctx_without = { "on_menu_changed" } }, function(w)
			helpers.assert_eq(must(w.build(), tr(INSTANT)).fn(), true)
			local bubble = must(w.build(), head("menu.llm.while_hotstring_tooltip"))
			helpers.assert_eq(bubble.menu[2].fn(), true)
		end)
	end)

	helpers.it("refuses to flip a value that is not a boolean", function()
		with_menu({}, function(w)
			local row = must(w.build(), tr(INSTANT))
			local settings = w.settings("trigger_settings")
			local calls = 0
			settings.get = function() return "yes" end
			settings.set_with_reason_notice = function() calls = calls + 1; return true end
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(calls, 0)
		end)
	end)

	helpers.it("commits an excluded list without a menu to redraw", function()
		local spec
		local function recorder()
			package.loaded["apps.ui.menu.exclusion_rows"] = {
				caption = function() return "EXCLUDED" end,
				rows = function(given) spec = given; return {} end,
			}
		end
		with_menu({ before = recorder, ctx_without = { "on_menu_changed" } }, function(w)
			must(w.build(), "EXCLUDED")
			spec.changed()
			helpers.assert_eq(spec.set({ "kate" }), true)
		end)
	end)

	for _, missing in ipairs({ "llm_trigger", "" }) do
		helpers.it("asks for no delay when the trigger group has no caption: " .. missing, function()
			with_menu({}, function(w)
				local row = must(w.build(), head("menu.llm.debounce_label"))
				local manifest = require("menu.engine.manifest_menu")
				local get_array = manifest.get_array
				manifest.get_array = function(name)
					if name == "llm_menu" then return { { id = missing, i18n = "" } } end
					return get_array(name)
				end
				local ok, failure = pcall(row.menu[#row.menu].fn)
				manifest.get_array = get_array
				helpers.assert_true(ok, tostring(failure))
				helpers.assert_eq(#w.numeric, 0)
			end)
		end)
	end
end)

helpers.describe("AI submenu (linux): the navigation declarations", function()
	local function declared(entries, body)
		with_menu({}, function(w)
			local manifest = require("menu.engine.manifest_menu")
			local get_array = manifest.get_array
			manifest.get_array = function(name)
				if name == "llm_navigation_rows" then return entries(get_array(name)) end
				return get_array(name)
			end
			local ok, failure = pcall(function() body(w.build()) end)
			manifest.get_array = get_array
			if not ok then error(failure, 0) end
		end)
	end

	for name, change in pairs({
		["is not a list"] = function(entry) entry.type = "action" end,
		["has an empty caption"] = function(entry) entry.i18n = "" end,
		["has no caption"] = function(entry) entry.i18n = nil end,
	}) do
		helpers.it("draws no chord for a declaration that " .. name, function()
			declared(function(real)
				local copies = {}
				for index, entry in ipairs(real) do
					local copy = {}
					for key, value in pairs(entry) do copy[key] = value end
					change(copy)
					copies[index] = copy
				end
				return copies
			end, function(rows)
				helpers.assert_nil(find(rows, head("menu.llm.val_label")))
				helpers.assert_nil(find(rows, tr("menu.llm.nav_label"):match("^[^%%]*")))
			end)
		end)
	end

	helpers.it("ignores entries that are no declaration", function()
		declared(function(real)
			local entries = { "separator", false }
			for _, entry in ipairs(real) do entries[#entries + 1] = entry end
			return entries
		end, function(rows)
			must(rows, head("menu.llm.val_label"))
		end)
	end)
end)

helpers.describe("AI submenu (linux): the context it was given", function()
	helpers.it("adds its commands and getters to a copy", function()
		local commands, getters = {}, {}
		with_menu({ ctx = { commands = commands, state_getters = getters } }, function(w)
			w.build()
			helpers.assert_eq(next(commands), nil)
			helpers.assert_eq(next(getters), nil)
		end)
	end)

	helpers.it("restores and toggles without a menu to redraw", function()
		with_menu({ ctx_without = { "on_menu_changed" } }, function(w)
			local rows = w.build()
			package.loaded["ai.engine.scope"] = { apply = function() return true end }
			helpers.assert_eq(must(rows, tr("common.restore_recommended")).fn(), true)
			must(rows, tr("menu.llm.enable")).fn()
			helpers.assert_eq(w.toggles, 1)
		end)
	end)

	helpers.it("turns a running AI off while paused", function()
		with_menu({ paused = true }, function(w)
			local row = must(w.build(), tr("menu.llm.enable"))
			helpers.assert_nil(row.disabled)
			row.fn()
			helpers.assert_eq(w.toggles, 1)
		end)
	end)

	helpers.it("greys the switch of a paused engine that cannot say it runs", function()
		with_menu({ paused = true, without = { "is_enabled" } }, function(w)
			helpers.assert_eq(must(w.build(), tr("menu.llm.enable")).disabled, true)
		end)
	end)

	helpers.it("deletes a model for a host that has no pause owner", function()
		local deleted = {}
		with_menu({ ctx_without = { "is_paused", "on_menu_changed" },
			llm = { delete_model = function(model, done) deleted[#deleted + 1] = model; done(true, model); return true end } },
			function(w)
				w.build()
				helpers.assert_eq(w.bound[1].options.delete_model("a"), true)
				helpers.assert_eq(deleted, { "a" })
			end)
	end)

	helpers.it("keeps a model whose page answers something else than yes", function()
		with_menu({ llm = { delete_model = function() return true end } }, function(w)
			w.build()
			helpers.assert_eq(w.bound[1].options.delete_model("a", function() return "yes" end), false)
			helpers.assert_eq(#w.questions, 0)
		end)
	end)

	helpers.it("uninstalls for a host with no menu to redraw", function()
		with_menu({ ctx_without = { "on_menu_changed" }, before = function(w) w.installed = true end }, function(w)
			local group = must(w.build(), tr("menu.llm.ollama_runtime.title"))
			helpers.assert_eq(group.menu[#group.menu].fn(), true)
			w.uninstalls[1][6]()
		end)
	end)
end)
