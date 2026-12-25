--- tests/unit/ai/ui/test_ai_menu_profile_rows_gaps.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu Profile Rows Guards
--- DESCRIPTION:
--- The profile rows of the AI submenu at their edges: a duplicated or unreadable
--- user list, a mapping to a profile that is gone, an editor without its opening
--- call and a configuration that refuses writes.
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

local function group(w) return must(w.build(), head("menu.profiles.profile_label_prefix")) end

local function save_alpha(w)
	helpers.assert_eq(profiles(w).save_user_profile(
		{ id = "user_a", label = "Alpha", batch = false, system_single = "A" }, false, false), true)
end

local LIVE = { get_live = function() return nil end, set_live = function() return true end }

--- The controls of the saved profile, the user list answering `listed` afterwards.
local function controls(listed)
	local found
	with_menu({}, function(w)
		save_alpha(w)
		local settings = profiles(w)
		local list_user = settings.list_user
		local calls = 0
		settings.list_user = function(...)
			calls = calls + 1
			local real = list_user(...)
			if calls <= 2 then return real end
			return listed(real)
		end
		found = choice(group(w), "Alpha")
	end)
	return found
end

helpers.describe("AI profiles (linux): a user profile the list no longer holds once", function()
	for name, listed in pairs({
		["holds it twice"] = function(real) return { real[1], real[1] } end,
		["lost it"] = function() return {} end,
		["is no table"] = function() return "gone" end,
		["cannot be read"] = function() error("unreadable") end,
	}) do
		helpers.it("greys the controls when the list " .. name, function()
			local row = controls(listed)
			helpers.assert_eq(choice(row, tr("menu.profiles.use_profile")).disabled, true)
		end)
	end

	helpers.it("keeps them ready when the list still holds it once", function()
		local row = controls(function(real) return real end)
		helpers.assert_nil(choice(row, tr("menu.profiles.use_profile")).disabled)
	end)
end)

helpers.describe("AI profiles (linux): the per-application mappings", function()
	helpers.it("names a mapping to a profile that is gone by its identity", function()
		with_menu({}, function(w)
			profiles(w).app_overrides = function() return { firefox = "user_gone" } end
			local overrides = must(group(w).menu, tr("menu.profiles.per_app_overrides"))
			must(overrides.menu, "firefox  →  user_gone")
		end)
	end)

	helpers.it("maps the last application without a menu to redraw", function()
		with_menu({ ctx_without = { "on_menu_changed" }, llm = { get_agent_last_app = function() return "Firefox" end } },
			function(w)
				local rows = must(group(w).menu, tr("menu.profiles.per_app_overrides")).menu
				helpers.assert_eq(rows[#rows].fn(), true)
				helpers.assert_eq(profiles(w).resolve_for_app("Firefox").id, profiles(w).effective_profile(nil))
			end)
	end)

	helpers.it("keeps a mapping the owner did not clear", function()
		with_menu({ llm = { get_agent_last_app = function() return "Firefox" end } }, function(w)
			local rows = must(group(w).menu, tr("menu.profiles.per_app_overrides")).menu
			helpers.assert_eq(rows[#rows].fn(), true)
			local mapped = must(group(w).menu, "firefox  →  ")
			profiles(w).clear_app_override = function() return "pending" end
			helpers.assert_eq(mapped.fn(), false)
			helpers.assert_eq(w.changed, 1)
		end)
	end)
end)

helpers.describe("AI profiles (linux): selection edges", function()
	helpers.it("selects without a menu to redraw", function()
		with_menu({ ctx_without = { "on_menu_changed" }, llm = LIVE }, function(w)
			local settings = profiles(w)
			choice(group(w), settings.menu_label(settings.resolve_id("raw"), 3)).fn()
			helpers.assert_eq(settings.effective_profile(nil), "raw")
		end)
	end)

	helpers.it("toggles the detection without a menu to redraw", function()
		with_menu({ ctx_without = { "on_menu_changed" } }, function(w)
			helpers.assert_eq(choice(group(w), tr("menu.profiles.auto_detect")).fn(), true)
			helpers.assert_eq(profiles(w).get("auto_profile_for_model"), false)
		end)
	end)

	helpers.it("keeps a detection setting that is not a boolean", function()
		with_menu({}, function(w)
			local row = choice(group(w), tr("menu.profiles.auto_detect"))
			local settings, writes = profiles(w), 0
			settings.get = function() return "yes" end
			settings.set = function() writes = writes + 1; return true end
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(writes, 0)
		end)
	end)

	helpers.it("clones a batch profile as a batch one", function()
		with_menu({ config = "[llm]\nenabled = true\n[llm.profiles]\nnum_predictions = 3\n" }, function(w)
			local settings = profiles(w)
			local effective = settings.effective_profile(nil)
			local list = settings.list_built_in
			settings.list_built_in = function()
				local copies = {}
				for index, profile in ipairs(list()) do
					copies[index] = { id = profile.id, label = profile.label, system_single = profile.system_single,
						system_multi_template = profile.system_multi_template, batch = profile.id == effective }
					setmetatable(copies[index], { __index = profile })
				end
				return copies
			end
			choice(group(w), tr("menu.profiles.clone_builtin")).fn()
			helpers.assert_eq(w.editor[1].existing.batch, true)
		end)
	end)

	helpers.it("opens nothing when the pause becomes unreadable while the draft is named", function()
		local paused = function() return false end
		with_menu({ is_paused = function() return paused() end }, function(w)
			local row = choice(group(w), tr("menu.profiles.create_profile"))
			local settings = profiles(w)
			local next_id = settings.next_user_profile_id
			settings.next_user_profile_id = function()
				paused = function() return nil end
				return next_id()
			end
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(#w.editor, 0)
		end)
	end)
end)

helpers.describe("AI profiles (linux): a configuration refusing writes", function()
	local function guarded(options, reason, body)
		options.before = function()
			require("ai.ui.menu.config_guard").reason = function() return reason end
		end
		with_menu(options, body)
	end

	local function greyed_title(w) return group(w) end

	helpers.it("greys the group and names the cause while the AI runs", function()
		local named, plain
		guarded({}, "button.cancel", function(w)
			named = greyed_title(w)
			helpers.assert_eq(named.disabled, true)
		end)
		guarded({}, nil, function(w)
			plain = greyed_title(w)
			helpers.assert_nil(plain.disabled)
		end)
		helpers.assert_true(not helpers.deep_equal(named.title, plain.title)
			or named.tooltip ~= plain.tooltip, "the cause is drawn")
	end)

	helpers.it("names no cause on a group the switch already greys", function()
		local named, plain
		local off = "[llm]\nenabled = false\n"
		guarded({ enabled = false, config = off }, "button.cancel", function(w) named = group(w) end)
		guarded({ enabled = false, config = off }, nil, function(w) plain = group(w) end)
		helpers.assert_eq(named.disabled, true)
		helpers.assert_eq(named.title, plain.title)
		helpers.assert_eq(named.tooltip, plain.tooltip)
	end)
end)
