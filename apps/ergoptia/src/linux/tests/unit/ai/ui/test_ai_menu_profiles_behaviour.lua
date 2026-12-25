--- tests/unit/ai/ui/test_ai_menu_profiles_behaviour.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu Profiles Behaviour
--- DESCRIPTION:
--- The built-in, custom and per-application profile rows of the AI submenu and
--- the editor drafts they open and save.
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

local function profiles(w) return w.settings("profile_settings") end

--- The profile parent row.
local function profile_group(w) return must(w.build(), head("menu.profiles.profile_label_prefix")) end

local function parent_label(effective_label)
	return string.format(tr("menu.profiles.profile_label_prefix"), effective_label)
end

local function label_of(w, id, count)
	return profiles(w).menu_label(profiles(w).resolve_id(id), count or 3)
end

helpers.describe("AI submenu (linux): the built-in profiles", function()
	helpers.it("names and ticks the profile in force", function()
		with_menu({}, function(w)
			local group = profile_group(w)
			local effective = profiles(w).effective_profile(nil)
			helpers.assert_eq(group.title, parent_label(label_of(w, effective)))
			helpers.assert_nil(group.disabled)
			helpers.assert_eq(choice(group, label_of(w, effective)).checked, true)
			for _, profile in ipairs(profiles(w).list_built_in()) do
				helpers.assert_eq(choice(group, label_of(w, profile.id)).checked, profile.id == effective, profile.id)
			end
		end)
	end)

	helpers.it("labels the profiles with the saved suggestion count", function()
		with_menu({ config = "[llm]\nenabled = true\n[llm.profiles]\nnum_predictions = 5\n" }, function(w)
			local group = profile_group(w)
			for _, profile in ipairs(profiles(w).list_built_in()) do
				must(group.menu, label_of(w, profile.id, 5))
			end
		end)
	end)

	helpers.it("selects another profile for the running model and redraws", function()
		with_menu({ llm = { get_live = function() return nil end, set_live = function() return true end,
			get_prediction_model = function() return "qwen:4b" end } }, function(w)
			local group = profile_group(w)
			choice(group, label_of(w, "raw")).fn()
			helpers.assert_contains(w.text(), "raw")
			helpers.assert_eq(profiles(w).effective_profile("qwen:4b"), "raw")
			helpers.assert_eq(w.changed, 1)
		end)
	end)

	helpers.it("retires a live override before selecting", function()
		local live, sets = "tone", {}
		with_menu({ llm = { get_live = function() return live end,
			set_live = function(value) sets[#sets + 1] = { value }; live = value; return true end } }, function(w)
			local row = choice(profile_group(w), label_of(w, "raw"))
			row.fn()
			helpers.assert_eq(#sets, 1)
			helpers.assert_nil(sets[1][1])
			helpers.assert_eq(profiles(w).effective_profile(nil), "raw")
			helpers.assert_eq(w.changed, 1)
		end)
	end)
end)

local REFUSALS = {
	["the override refuses to retire"] = { get_live = function() return "tone" end, set_live = function() return false end },
	["the override stays after retiring"] = { get_live = function() return "tone" end, set_live = function() return true end },
	["the override raises while retiring"] = { get_live = function() return nil or "tone" end, set_live = function() error("busy") end },
	["the override cannot be read"] = { get_live = function() error("unreadable") end, set_live = function() return true end },
	["the engine has no override owner"] = { get_live = function() return nil end },
	["the engine has no override reader"] = { set_live = function() return true end },
}

helpers.describe("AI submenu (linux): the built-in profiles, part 2", function()
	for name, engine in pairs(REFUSALS) do
		helpers.it("selects nothing when " .. name, function()
			with_menu({ llm = engine }, function(w)
				choice(profile_group(w), label_of(w, "raw")).fn()
				helpers.assert_eq(w.text(), DEFAULT_CONFIG)
				helpers.assert_eq(w.changed, 0)
			end)
		end)
	end

	helpers.it("selects nothing once the configuration it was drawn from changed", function()
		with_menu({ llm = { get_live = function() return nil end, set_live = function() return true end } }, function(w)
			local row = choice(profile_group(w), label_of(w, "raw"))
			helpers.assert_eq(w.settings("settings").set("temperature", 0.5), true)
			local before = w.text()
			row.fn()
			helpers.assert_eq(w.text(), before)
			helpers.assert_eq(w.changed, 0)
		end)
	end)

	helpers.it("does not claim a selection the file refused", function()
		with_menu({ llm = { get_live = function() return nil end, set_live = function() return true end } }, function(w)
			local row = choice(profile_group(w), label_of(w, "raw"))
			w.refuse_writes(function() row.fn() end)
			helpers.assert_eq(w.changed, 0)
			helpers.assert_eq(w.text(), DEFAULT_CONFIG)
		end)
	end)

	helpers.it("toggles the automatic profile detection", function()
		with_menu({}, function(w)
			local row = choice(profile_group(w), tr("menu.profiles.auto_detect"))
			helpers.assert_eq(row.checked, true)
			helpers.assert_eq(row.fn(), true)
			helpers.assert_eq(profiles(w).get("auto_profile_for_model"), false)
			helpers.assert_eq(w.changed, 1)
			helpers.assert_eq(choice(profile_group(w), tr("menu.profiles.auto_detect")).checked, false)
		end)
	end)

	helpers.it("keeps the detection when the pause is unreadable or the write fails", function()
		for _, broken in ipairs({ function() return nil end, function() error("no pause owner") end }) do
			local pause = function() return false end
			with_menu({ is_paused = function() return pause() end }, function(w)
				local row = choice(profile_group(w), tr("menu.profiles.auto_detect"))
				pause = broken
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(w.text(), DEFAULT_CONFIG)
				helpers.assert_eq(w.changed, 0)
			end)
		end
		with_menu({}, function(w)
			local row = choice(profile_group(w), tr("menu.profiles.auto_detect"))
			helpers.assert_eq(w.refuse_writes(function() return row.fn() end), false)
			helpers.assert_eq(w.changed, 0)
		end)
	end)

	helpers.it("greys the profile group while the AI is off", function()
		with_menu({ enabled = false, config = "[llm]\nenabled = false\n" }, function(w)
			helpers.assert_eq(profile_group(w).disabled, true)
		end)
	end)
end)

local function create_row(w) return choice(profile_group(w), tr("menu.profiles.create_profile")) end

local function clone_row(w) return choice(profile_group(w), tr("menu.profiles.clone_builtin")) end

helpers.describe("AI submenu (linux): the profile editor", function()
	helpers.it("opens an empty draft under a new identity and saves it as the active one", function()
		with_menu({}, function(w)
			create_row(w).fn()
			local call = w.editor[1]
			helpers.assert_nil(call.existing)
			helpers.assert_contains(call.opts.profile_id, "user_")
			local id = call.opts.profile_id
			helpers.assert_eq(call.on_save({ id = id, label = "Mine", batch = false, system_single = "Do it" }), true)
			helpers.assert_eq(w.changed, 1)
			helpers.assert_eq(profiles(w).is_user_profile(id), true)
			helpers.assert_eq(profiles(w).effective_profile(nil), id)
		end)
	end)

	helpers.it("does not claim a draft the file refused", function()
		with_menu({}, function(w)
			create_row(w).fn()
			local call = w.editor[1]
			local saved = w.refuse_writes(function()
				return call.on_save({ id = call.opts.profile_id, label = "Mine", batch = false, system_single = "Do it" })
			end)
			helpers.assert_eq(saved, false)
			helpers.assert_eq(w.changed, 0)
		end)
	end)

	helpers.it("clones the profile in force with its templates", function()
		with_menu({ config = "[llm]\nenabled = true\n[llm.profiles]\nnum_predictions = 3\n" }, function(w)
			local row = clone_row(w)
			local effective = profiles(w).effective_profile(nil)
			local source
			for _, profile in ipairs(profiles(w).list_built_in()) do
				if profile.id == effective then source = profile end
			end
			row.fn()
			local call = w.editor[1]
			helpers.assert_eq(call.existing, {
				label = label_of(w, effective) .. " " .. tr("menu.profiles.copy_suffix"),
				system_single = source.system_single,
				system_multi_template = source.system_multi_template,
				batch = source.batch == true,
			})
			helpers.assert_eq(call.opts.as_new, true)
			helpers.assert_contains(call.opts.profile_id, "user_")
		end)
	end)

	helpers.it("opens nothing once the configuration changed or the pause is unreadable", function()
		with_menu({}, function(w)
			local row = create_row(w)
			helpers.assert_eq(w.settings("settings").set("temperature", 0.5), true)
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(#w.editor, 0)
		end)
		local pause = function() return false end
		with_menu({ is_paused = function() return pause() end }, function(w)
			local create, clone = create_row(w), clone_row(w)
			pause = function() return "?" end
			helpers.assert_eq(create.fn(), false)
			helpers.assert_eq(clone.fn(), false)
			helpers.assert_eq(#w.editor, 0)
		end)
	end)
end)

helpers.describe("AI submenu (linux): the profile editor, part 2", function()
	helpers.it("greys creation and cloning under an unreadable pause, not while paused", function()
		with_menu({ paused = true }, function(w)
			helpers.assert_nil(create_row(w).disabled)
			helpers.assert_nil(clone_row(w).disabled)
		end)
		with_menu({ ctx_without = { "is_paused" } }, function(w)
			helpers.assert_eq(create_row(w).disabled, true)
			helpers.assert_eq(clone_row(w).disabled, true)
		end)
	end)

	helpers.it("says no when the editor cannot load", function()
		with_menu({}, function(w)
			local row = create_row(w)
			package.loaded["ai.ui.prompt_editor.bridge"] = {}
			helpers.assert_eq(row.fn(), false)
		end)
	end)
end)

local CUSTOM = DEFAULT_CONFIG

--- Saves two user profiles, then returns the row of one of them.
local function with_custom(options, body)
	with_menu(options, function(w)
		local settings = profiles(w)
		helpers.assert_eq(settings.save_user_profile({ id = "user_a", label = "Alpha", batch = false, system_single = "A" }, true, false), true)
		helpers.assert_eq(settings.save_user_profile({ id = "user_b", label = "Beta", batch = false, system_single = "B" }, false, false), true)
		body(w, profile_group(w))
	end)
end

helpers.describe("AI submenu (linux): the profile editor, part 3", function()
	helpers.it("lists the user's profiles and names the active one", function()
		with_custom({}, function(w, group)
			helpers.assert_eq(group.title, parent_label("Alpha"))
			local alpha, beta = choice(group, "Alpha"), choice(group, "Beta")
			helpers.assert_eq(choice(alpha, tr("menu.profiles.use_profile")).checked, true)
			helpers.assert_eq(choice(beta, tr("menu.profiles.use_profile")).checked, false)
			helpers.assert_nil(choice(alpha, tr("menu.profiles.edit_profile")).disabled)
		end)
	end)

	helpers.it("uses, edits and saves one of them", function()
		with_custom({ llm = { get_live = function() return nil end, set_live = function() return true end } }, function(w, group)
			choice(choice(group, "Beta"), tr("menu.profiles.use_profile")).fn()
			helpers.assert_eq(profiles(w).effective_profile(nil), "user_b")
			group = profile_group(w)
			choice(choice(group, "Alpha"), tr("menu.profiles.edit_profile")).fn()
			local call = w.editor[1]
			helpers.assert_eq(call.existing.id, "user_a")
			helpers.assert_nil(call.opts)
			helpers.assert_eq(call.on_save({ id = "user_a", label = "Alpha 2", batch = false, system_single = "A2" }), true)
			helpers.assert_eq(profiles(w).resolve_id("user_a").label, "Alpha 2")
			helpers.assert_eq(profiles(w).effective_profile(nil), "user_b", "an edit does not activate")
		end)
	end)

	helpers.it("deletes only what the user confirmed", function()
		with_custom({}, function(w, group)
			local delete = choice(choice(group, "Beta"), tr("menu.profiles.delete_profile"))
			w.confirm = false
			helpers.assert_eq(delete.fn(), false)
			helpers.assert_eq(profiles(w).is_user_profile("user_b"), true)
			helpers.assert_eq(w.questions[1], { title = string.format(tr("menu.profiles.delete_confirm_title"), "Beta"),
				text = tr("menu.profiles.delete_confirm_body"), yes = tr("button.delete"), no = tr("button.cancel") })
			w.confirm = true
			helpers.assert_eq(delete.fn(), true)
			helpers.assert_eq(profiles(w).is_user_profile("user_b"), false)
			helpers.assert_eq(w.changed, 1)
		end)
	end)

	helpers.it("asks the host's own confirmation when the context carries one", function()
		local asked = {}
		with_custom({ ctx = { confirm_profile_delete = function(id, label) asked[#asked + 1] = { id, label }; return true end } },
			function(w, group)
				helpers.assert_eq(choice(choice(group, "Beta"), tr("menu.profiles.delete_profile")).fn(), true)
				helpers.assert_eq(asked, { { "user_b", "Beta" } })
				helpers.assert_eq(#w.questions, 0)
			end)
	end)

	helpers.it("refuses a retained deletion once the configuration changed, and a refused write", function()
		with_custom({}, function(w, group)
			local delete = choice(choice(group, "Beta"), tr("menu.profiles.delete_profile"))
			helpers.assert_eq(w.refuse_writes(function() return delete.fn() end), false)
			helpers.assert_eq(w.changed, 0)
			helpers.assert_eq(w.settings("settings").set("temperature", 0.5), true)
			local asked = #w.questions
			helpers.assert_eq(delete.fn(), false)
			helpers.assert_eq(#w.questions, asked, "a stale row does not even ask")
			helpers.assert_eq(profiles(w).is_user_profile("user_b"), true)
		end)
	end)
end)

local function overrides(w) return must(profile_group(w).menu, tr("menu.profiles.per_app_overrides")) end

helpers.describe("AI submenu (linux): the per-application profiles", function()
	helpers.it("maps the last application to the profile in force, then clears it", function()
		with_menu({ llm = { get_agent_last_app = function() return "Firefox" end } }, function(w)
			local rows = overrides(w).menu
			local add = rows[#rows]
			helpers.assert_eq(add.fn(), true)
			helpers.assert_eq(w.changed, 1)
			local effective = profiles(w).effective_profile(nil)
			helpers.assert_eq(profiles(w).resolve_for_app("Firefox").id, effective)
			local mapped = must(overrides(w).menu, "firefox  →  ")
			helpers.assert_eq(mapped.title, "firefox  →  " .. label_of(w, effective))
			helpers.assert_eq(mapped.fn(), true)
			helpers.assert_nil(find(overrides(w).menu, "firefox  →  "))
			helpers.assert_eq(w.changed, 2)
		end)
	end)

	helpers.it("maps nothing without an application, a pause owner or a durable write", function()
		with_menu({}, function(w)
			local rows = overrides(w).menu
			local row = rows[#rows]
			if row.fn then helpers.assert_eq(row.fn(), false) end
			helpers.assert_eq(w.changed, 0)
			helpers.assert_eq(w.text(), DEFAULT_CONFIG)
		end)
		local pause = function() return false end
		with_menu({ llm = { get_agent_last_app = function() return "Firefox" end },
			is_paused = function() return pause() end }, function(w)
			local rows = overrides(w).menu
			local add = rows[#rows]
			helpers.assert_eq(w.refuse_writes(function() return add.fn() end), false)
			helpers.assert_eq(w.changed, 0)
			helpers.assert_eq(add.fn(), true)
			rows = overrides(w).menu
			local mapped = must(rows, "firefox  →  ")
			helpers.assert_eq(w.refuse_writes(function() return mapped.fn() end), false)
			pause = function() return nil end
			helpers.assert_eq(mapped.fn(), false)
			helpers.assert_eq(rows[#rows].fn(), false)
			helpers.assert_eq(w.changed, 1)
		end)
	end)
end)
