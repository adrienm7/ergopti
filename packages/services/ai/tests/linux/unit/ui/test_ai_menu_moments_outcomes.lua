--- tests/unit/ai/ui/test_ai_menu_moments_outcomes.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu Between Two Checks
--- DESCRIPTION:
--- Clicks and builds the AI submenu while an owner fails for one read only, or
--- goes away between two reads: a refused check stays refused, and nothing is
--- told, written or half drawn because the next one would have passed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ai_menu_world")

local tr = World.tr
local head = World.head
local find = World.find
local must = World.must
local choice = World.choice
local with_menu = World.with_menu
local with_log = World.with_log

local PROFILES = "ai.engine.settings.profile_settings"
local SETTINGS = "ai.engine.settings.settings"

local function preferences() return require("ai.engine.preferences") end
local function paths() return require("settings.engine.paths") end
local function profiles(w) return w.settings("profile_settings") end
local function profile_group(w) return must(w.build(), head("menu.profiles.profile_label_prefix")) end

--- The free entry of the temperature.
local function custom_row(w)
	local row = must(w.build(), tr("menu.llm.generation.temperature"))
	return row.menu[#row.menu]
end

helpers.describe("AI submenu (linux): a typed value whose file has no name for one read", function()
	for name, fault in pairs({
		["raises"] = function() error("no home", 0) end,
		["answers no text"] = function() return {} end,
		["replaces a port"] = function(config, file)
			local publish = preferences().set_many
			preferences().set_many = function(...) return publish(...) end
			return config(file)
		end,
	}) do
		helpers.it("opens nothing and tells nothing when the read " .. name, function()
			with_menu({}, function(w)
				local config, armed = paths().config, false
				paths().config = function(file)
					if armed then armed = false; return fault(config, file) end
					return config(file)
				end
				local row = custom_row(w)
				armed = true
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(armed, false, "the click read the file's name")
				helpers.assert_eq(#w.numeric, 0)
				helpers.assert_eq(w.notices, {})
			end)
		end)
	end
end)

helpers.describe("AI submenu (linux): an unconfirmed choice over a source gone for one read", function()
	helpers.it("tells nothing, even when the source is back at the reread", function()
		with_menu({}, function(w)
			local stale, writes = false, 0
			local current, read = preferences().is_current_revision, preferences().get_many
			preferences().is_current_revision = function(revision) return not stale and current(revision) end
			preferences().get_many = function(...) stale = false; return read(...) end
			profiles(w).set_with_reason_notice = function()
				writes, stale = writes + 1, true
				return false, "unconfirmed"
			end
			local row = must(w.build(), head("menu.llm.num_predictions_label"))
			helpers.assert_eq(row.menu[5].fn(), false)
			helpers.assert_eq(writes, 1)
			helpers.assert_eq(w.notices, {})
			helpers.assert_eq(w.changed, 0)
		end)
	end)
end)

helpers.describe("AI submenu (linux): a pause that cannot be read for one check", function()
	helpers.it("keeps the automatic profile as it was", function()
		local readable = true
		with_menu({ is_paused = function() if readable then return false end end }, function(w)
			local row = choice(profile_group(w), tr("menu.profiles.auto_detect"))
			local get = profiles(w).get
			profiles(w).get = function(...) readable = true; return get(...) end
			readable = false
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(w.changed, 0)
			helpers.assert_eq(w.text(), World.DEFAULT_CONFIG)
		end)
	end)

	for _, key in ipairs({ "menu.profiles.clone_builtin", "menu.profiles.create_profile" }) do
		helpers.it("opens no editor when it goes once the new profile is named: " .. key, function()
			local readable = true
			with_menu({ is_paused = function() if readable then return false end end }, function(w)
				local row = choice(profile_group(w), tr(key))
				local name = profiles(w).next_user_profile_id
				profiles(w).next_user_profile_id = function() readable = false; return name() end
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(readable, false, "the click named a new profile")
				helpers.assert_eq(#w.editor, 0)
			end)
		end)
	end
end)

helpers.describe("AI submenu (linux): what the profile submenu can list", function()
	helpers.it("grays the controls of a profile whose list is no function", function()
		with_menu({}, function(w)
			local settings = profiles(w)
			local saved = settings.save_user_profile(
				{ id = "user_a", label = "Alpha", batch = false, system_single = "A" }, true, false)
			helpers.assert_eq(saved, true)
			local use = tr("menu.profiles.use_profile")
			helpers.assert_nil(choice(choice(profile_group(w), "Alpha"), use).disabled)
			local list = settings.list_user
			settings.list_user = setmetatable({}, { __call = function() return list() end })
			helpers.assert_eq(choice(choice(profile_group(w), "Alpha"), use).disabled, true)
		end)
	end)

	helpers.it("draws the mapping command alone while no application is mapped", function()
		with_menu({}, function(w)
			local rows = must(profile_group(w).menu, tr("menu.profiles.per_app_overrides")).menu
			helpers.assert_eq(#rows, 1)
			helpers.assert_eq(rows[1].title, tr("menu.profiles.override_active_app_with_current"))
		end)
	end)
end)

helpers.describe("AI submenu (linux): the modifier rows", function()
	helpers.it("draws none for a declaration with an empty caption", function()
		with_menu({}, function(w)
			local Renderer = require("menu.engine.manifest_menu")
			local real = Renderer.get_array
			Renderer.get_array = function(key)
				if key ~= "llm_navigation_rows" then return real(key) end
				return { { type = "list", id = "llm_nav_modifiers", i18n = "" },
					{ type = "list", id = "llm_val_modifiers", i18n = "" } }
			end
			local ok, rows = pcall(w.build)
			Renderer.get_array = real
			helpers.assert_true(ok, tostring(rows))
			helpers.assert_eq(must(rows, tr("menu.llm.nav_menu_title")).menu, {})
		end)
	end)
end)

--- Builds the menu while the profile settings stop loading, right away or once
--- the generation rows have loaded theirs.
local function without_profiles(late, body)
	with_log(function(logged)
		with_menu({}, function(w)
			local load, last, gone = require, nil, not late
			_G.require = function(name)
				if name == SETTINGS and last == PROFILES then gone = true end
				last = name
				if gone and name == PROFILES then error("gone in this case", 0) end
				return load(name)
			end
			local ok, rows = pcall(w.build)
			_G.require = load
			helpers.assert_true(ok, tostring(rows))
			helpers.assert_true(gone)
			body(rows, logged)
		end)
	end)
end

helpers.describe("AI submenu (linux): generation rows without the profile settings", function()
	local COUNT_ROW = "error: LLM profile settings unavailable — the suggestion count row cannot be built: gone in this case."

	helpers.it("draws none, for that one reason", function()
		without_profiles(false, function(rows, logged)
			helpers.assert_true(logged("generation controls cannot read their current count: gone in this case."))
			helpers.assert_eq(logged(COUNT_ROW), false)
			helpers.assert_nil(find(rows, tr("menu.llm.generation.temperature")))
		end)
	end)

	helpers.it("leaves out only the suggestion count when they go away meanwhile", function()
		without_profiles(true, function(rows, logged)
			helpers.assert_true(logged(COUNT_ROW))
			helpers.assert_nil(find(rows, head("menu.llm.num_predictions_label")))
			must(rows, tr("menu.llm.generation.temperature"))
		end)
	end)
end)

helpers.describe("AI submenu (linux): the rows of an AI that is off", function()
	helpers.it("grays its own rows and says that the AI is off", function()
		with_menu({ enabled = false, config = "[llm]\nenabled = false\n" }, function(w)
			local rows, reason = w.build(), tr("menu.category_off_reason")
			for _, title in ipairs({ tr("menu.llm.trigger_menu_title"), tr("menu.llm.display_menu_title"),
				tr("menu.llm.nav_menu_title"), tr("menu.llm.ollama_runtime.title"),
				string.format(tr("menu.llm.num_predictions_label"),
					tostring(profiles(w).get("num_predictions"))) }) do
				local row = must(rows, title)
				helpers.assert_eq({ row.title, row.disabled, row.tooltip },
					{ title .. " — " .. reason:match("^(.-)%s*:"), true, reason })
				helpers.assert_nil(row.menu, title)
			end
		end)
	end)
end)
