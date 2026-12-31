--- tests/unit/ai/ui/test_ai_menu_click_gates_outcomes.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu Click Gates
--- DESCRIPTION:
--- What the AI submenu grays while the AI is off, and what a retained click may
--- still do once the pause, the preferences or the engine changed under it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ai_menu_world")

local tr = World.tr
local head = World.head
local find = World.find
local must = World.must
local choice = World.choice
local with_menu = World.with_menu

local DISABLED_CONFIG = "[llm]\nenabled = false\n"

local function profiles(w) return w.settings("profile_settings") end
local function profile_group(w) return must(w.build(), head("menu.profiles.profile_label_prefix")) end
local function create_row(w) return choice(profile_group(w), tr("menu.profiles.create_profile")) end
local function clone_row(w) return choice(profile_group(w), tr("menu.profiles.clone_builtin")) end

local function titles(rows)
	local out = {}
	for index, row in ipairs(rows) do out[index] = row.title end
	return out
end

local function count_title(rows, title)
	local total = 0
	for _, row in ipairs(rows) do
		if row.title == title then total = total + 1 end
		if row.menu then total = total + count_title(row.menu, title) end
	end
	return total
end

helpers.describe("AI submenu (linux): the AI is off", function()
	helpers.it("grays every settings group and the trigger's own rows", function()
		with_menu({ enabled = false, config = DISABLED_CONFIG }, function(w)
			local rows = w.build()
			for _, key in ipairs({ "menu.llm.trigger_menu_title", "menu.llm.display_menu_title",
				"menu.llm.nav_menu_title", "menu.llm.ollama_runtime.title" }) do
				helpers.assert_eq(must(rows, tr(key)).disabled, true, key)
			end
			helpers.assert_eq(must(rows, head("menu.llm.num_predictions_label")).disabled, true)
		end)
	end)

	helpers.it("grays the excluded applications drawn while the AI was briefly off", function()
		with_menu({}, function(w)
			local settings = w.settings("trigger_settings")
			local real, reads = settings.disabled_apps, 0
			settings.disabled_apps = function()
				reads = reads + 1
				w.enabled = reads ~= 1
				return real()
			end
			helpers.assert_eq(must(w.build(), tr("menu.llm.exclude_from_ai")).disabled, true)
		end)
	end)

	helpers.it("grays none of them while it is on", function()
		with_menu({}, function(w)
			local rows = w.build()
			for _, key in ipairs({ "menu.llm.trigger_menu_title", "menu.llm.display_menu_title",
				"menu.llm.nav_menu_title", "menu.llm.ollama_runtime.title", "menu.llm.exclude_from_ai",
				"menu.llm.instant_on_word_end", "common.restore_recommended" }) do
				helpers.assert_nil(must(rows, tr(key)).disabled, key)
			end
			helpers.assert_nil(must(rows, head("menu.llm.num_predictions_label")).disabled)
		end)
	end)
end)

helpers.describe("AI submenu (linux): the trigger rows", function()
	helpers.it("lays out the delays, the switches and the excluded applications once each", function()
		with_menu({}, function(w)
			local group = must(w.build(), tr("menu.llm.trigger_menu_title"))
			local shown = titles(group.menu)
			helpers.assert_true(shown[1]:find(World.head("menu.llm.debounce_label"), 1, true) == 1)
			helpers.assert_true(shown[2]:find(World.head("menu.llm.min_interval_label"), 1, true) == 1)
			helpers.assert_eq(shown[3], "-")
			helpers.assert_eq(count_title(group.menu, tr("menu.llm.exclude_from_ai")), 1)
			helpers.assert_eq(count_title(group.menu, shown[1]), 1)
		end)
	end)

	helpers.it("offers every preset, Never and the free entry of the delay", function()
		with_menu({}, function(w)
			local settings = w.settings("trigger_settings")
			local keys = require("settings._generated.keys")
			local group = must(w.build(), tr("menu.llm.trigger_menu_title"))
			local presets = settings.presets(keys.LEAF.DEBOUNCE_MS)
			local debounce = group.menu[1].menu
			for index, value in ipairs(presets) do
				helpers.assert_eq(debounce[index].title, tostring(value) .. " ms")
			end
			helpers.assert_true(#debounce >= #presets + 2)
			helpers.assert_eq(count_title(debounce, tr("menu.settings.never")), 1)
		end)
	end)

	for key, config in pairs({ ["menu.llm.disable_url_bars"] = "url_bar_filter_enabled",
		["menu.llm.disable_password_fields"] = "secure_filter_enabled" }) do
		helpers.it("ticks " .. config .. " as it is stored", function()
			with_menu({}, function(w)
				local keys = require("settings._generated.keys")
				local leaf = config == "url_bar_filter_enabled" and keys.LEAF.URL_BAR_FILTER_ENABLED
					or keys.LEAF.SECURE_FILTER_ENABLED
				local stored = w.settings("trigger_settings").get(leaf)
				helpers.assert_eq(must(w.build(), tr(key)).checked == true, stored)
				must(w.build(), tr(key)).fn()
				helpers.assert_eq(w.settings("trigger_settings").get(leaf), not stored)
				helpers.assert_eq(must(w.build(), tr(key)).checked == true, not stored)
			end)
		end)
	end

	helpers.it("grays the privacy rows when the preference revision is not a number", function()
		with_menu({ before = function() require("ai.engine.preferences").generation = function() return "x" end end },
			function(w)
				helpers.assert_eq(must(w.build(), tr("menu.llm.disable_url_bars")).disabled, true)
			end)
	end)

	helpers.it("hands the running model to the profile in force", function()
		local asked = {}
		with_menu({ llm = { get_prediction_model = function() return "qwen:4b" end } }, function(w)
			local owner = profiles(w)
			local real = owner.effective_profile
			owner.effective_profile = function(model, ...)
				asked[#asked + 1] = tostring(model)
				return real(model, ...)
			end
			w.build()
			helpers.assert_eq(asked[1], "qwen:4b")
		end)
	end)
end)

--- An engine whose live override can be read and retired.
local function switching(extra)
	local llm = { get_live = function() return nil end, set_live = function() return true end }
	for key, value in pairs(extra or {}) do llm[key] = value end
	return llm
end

helpers.describe("AI submenu (linux): a retained profile click", function()
	helpers.it("retires no override when none is running", function()
		local retired = 0
		with_menu({ llm = switching({ set_live = function() retired = retired + 1; return true end }) }, function(w)
			local label = profiles(w).menu_label(profiles(w).resolve_id("raw"), 3)
			choice(profile_group(w), label).fn()
			helpers.assert_eq(retired, 0)
			helpers.assert_eq(w.changed, 1)
		end)
	end)

	helpers.it("selects nothing while the live override cannot be read", function()
		local retired = 0
		with_menu({ llm = switching({ get_live = function() error("unreadable") end,
			set_live = function() retired = retired + 1; return true end }) }, function(w)
			local label = profiles(w).menu_label(profiles(w).resolve_id("raw"), 3)
			choice(profile_group(w), label).fn()
			helpers.assert_eq(retired, 0)
			helpers.assert_eq(w.changed, 0)
			helpers.assert_eq(w.text(), World.DEFAULT_CONFIG)
		end)
	end)

	for name, row_of in pairs({ create = create_row, clone = clone_row }) do
		helpers.it("opens no editor to " .. name .. " while the pause cannot be read", function()
			local broken = false
			with_menu({ is_paused = function() if broken then error("unreadable") end; return false end }, function(w)
				local row = row_of(w)
				broken = true
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(#w.editor, 0)
			end)
		end)
	end

	helpers.it("opens no editor when the pause stops being readable during the click", function()
		local answers
		with_menu({ is_paused = function()
			if answers == nil then return false end
			answers = answers - 1
			if answers < 0 then error("unreadable") end
			return false
		end }, function(w)
			local row = create_row(w)
			answers = 1
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(#w.editor, 0)
		end)
	end)

end)

helpers.describe("AI submenu (linux): the profile section without custom profiles", function()
	helpers.it("activates the profile a clone saves", function()
		with_menu({ llm = switching() }, function(w)
			clone_row(w).fn()
			local call = w.editor[1]
			local id = call.opts.profile_id
			helpers.assert_eq(call.on_save({ id = id, label = "Copy", batch = false, system_single = "Do it" }), true)
			helpers.assert_eq(profiles(w).effective_profile(nil), id)
		end)
	end)

	helpers.it("shows neither a custom section nor per-application rows before there are any", function()
		with_menu({}, function(w)
			local group = profile_group(w)
			helpers.assert_nil(find(group.menu, tr("menu.profiles.header_custom_profiles")))
			helpers.assert_eq(count_title(group.menu, tr("menu.profiles.create_profile")), 1)
			helpers.assert_eq(count_title(group.menu, tr("menu.profiles.clone_builtin")), 1)
		end)
	end)

	helpers.it("maps no application while the pause cannot be read", function()
		local broken = false
		with_menu({ llm = { get_agent_last_app = function() return "firefox" end },
			is_paused = function() if broken then error("unreadable") end; return false end }, function(w)
			local row = must(profile_group(w).menu, tr("menu.profiles.override_active_app_with_current"))
			broken = true
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(w.text(), World.DEFAULT_CONFIG)
			helpers.assert_eq(w.changed, 0)
		end)
	end)
end)

helpers.describe("AI submenu (linux): an engine that moved on since the menu was drawn", function()
	local function display_row(w, key) return must(w.build(), key) end

	helpers.it("refuses a retained indentation and tells nothing", function()
		with_menu({}, function(w)
			local row = display_row(w, head("menu.llm.indent_label"))
			w.revision = 2
			helpers.assert_eq(row.menu[2].fn(), false)
			helpers.assert_eq(w.changed, 0)
			helpers.assert_eq(#w.notices, 0)
		end)
	end)

	for _, key in ipairs({ "menu.llm.show_info_bar", "menu.llm.show_streaming" }) do
		helpers.it("refuses a retained " .. key .. " and tells nothing", function()
			with_menu({}, function(w)
				local row = display_row(w, tr(key))
				w.revision = 2
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(w.changed, 0)
				helpers.assert_eq(#w.notices, 0)
			end)
		end)
	end

	helpers.it("offers the display rows however far the admission revision ran", function()
		with_menu({}, function(w)
			w.revision = 100000
			helpers.assert_nil(display_row(w, tr("menu.llm.show_info_bar")).disabled)
			helpers.assert_nil(display_row(w, head("menu.llm.indent_label")).disabled)
			helpers.assert_nil(display_row(w, tr("menu.llm.show_streaming")).disabled)
		end)
	end)

	helpers.it("grays the indentation while the admission revision moves during the build", function()
		with_menu({}, function(w)
			local calls = 0
			w.llm.streaming_revision = function() calls = calls + 1; return calls end
			helpers.assert_eq(display_row(w, head("menu.llm.indent_label")).disabled, true)
		end)
	end)

	helpers.it("still commits the modifier choice of a menu that is not redrawn", function()
		with_menu({ ctx_without = { "on_menu_changed" } }, function(w)
			local row = must(w.build(), tr("menu.llm.nav_label"))
			helpers.assert_eq(row.menu[2].fn(), true)
		end)
	end)

	helpers.it("grays the restore row for no configuration of this build", function()
		with_menu({}, function(w)
			local row = must(w.build(), tr("common.restore_recommended"))
			helpers.assert_nil(row.disabled)
			helpers.assert_nil(row.tooltip)
		end)
	end)
end)
