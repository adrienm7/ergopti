--- tests/unit/ai/ui/test_ai_menu_refused_writes_outcomes.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu Refused Writes
--- DESCRIPTION:
--- A click the configuration or its owner refuses says so in the log and leaves
--- config.toml as it was, and the rows around it keep what their context gave.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ai_menu_world")

local tr = World.tr
local head = World.head
local find = World.find
local must = World.must
local choice = World.choice
local with_menu = World.with_menu

--- Runs `body` with every logger warning and error recorded.
local function with_log(body)
	local Logger = require("core.logger.engine.shim")
	local original = { warn = Logger.warn, error = Logger.error }
	local lines = {}
	for level in pairs(original) do
		Logger[level] = function(_, format, ...)
			lines[#lines + 1] = level .. ": " .. string.format(format, ...)
		end
	end
	local function logged(fragment)
		for _, line in ipairs(lines) do
			if line:find(fragment, 1, true) then return true end
		end
		return false
	end
	local ok, err = pcall(body, logged)
	Logger.warn, Logger.error = original.warn, original.error
	if not ok then error(err, 0) end
end

--- Saves one user profile and hands its removal row and the stored configuration.
local function with_profile(body)
	with_menu({}, function(w)
		helpers.assert_eq(w.settings("profile_settings").save_user_profile(
			{ id = "user_a", label = "Alpha", batch = false, system_single = "A" }, false, false), true)
		local function delete_row()
			local group = must(w.build(), head("menu.profiles.profile_label_prefix"))
			return choice(must(group.menu, "Alpha"), tr("menu.profiles.delete_profile"))
		end
		body(w, delete_row, w.text())
	end)
end

helpers.describe("AI submenu (linux): removing a custom profile", function()
	helpers.it("removes it once confirmed, without complaint", function()
		with_log(function(logged)
			with_profile(function(w, delete_row)
				helpers.assert_eq(delete_row().fn(), true)
				helpers.assert_eq(logged("Profile deletion"), false)
				helpers.assert_eq(w.changed, 1)
			end)
		end)
	end)

	helpers.it("keeps it when the question is declined", function()
		with_profile(function(w, delete_row, stored)
			local row = delete_row()
			w.confirm = false
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(w.text(), stored)
			helpers.assert_eq(w.changed, 0)
		end)
	end)

	helpers.it("says a removal the file refused was not committed", function()
		with_log(function(logged)
			with_profile(function(w, delete_row)
				local row = delete_row()
				helpers.assert_eq(w.refuse_writes(row.fn), false)
				helpers.assert_true(logged("error: Profile deletion was not committed."))
				helpers.assert_eq(w.changed, 0)
			end)
		end)
	end)

	helpers.it("says a removal from a replaced configuration is refused", function()
		with_log(function(logged)
			with_profile(function(w, delete_row)
				local row = delete_row()
				w.root = w.path .. ".other"
				helpers.assert_eq(row.fn(), false)
				helpers.assert_true(logged("error: Profile deletion refused: its originating configuration"))
				helpers.assert_eq(#w.questions, 0)
			end)
		end)
	end)

	helpers.it("greys the rows of a profile whose list can no longer be read", function()
		with_profile(function(w)
			local owner = w.settings("profile_settings")
			local real, reads = owner.list_user, 0
			owner.list_user = function(...)
				reads = reads + 1
				local list = real(...)
				if reads > 1 then owner.list_user = nil end
				return list
			end
			local group = must(w.build(), head("menu.profiles.profile_label_prefix"))
			local row = choice(must(group.menu, "Alpha"), tr("menu.profiles.delete_profile"))
			owner.list_user = real
			helpers.assert_eq(row.disabled, true)
		end)
	end)
end)

helpers.describe("AI submenu (linux): other refused writes", function()
	helpers.it("says a modifier choice the file refused was not acknowledged", function()
		with_log(function(logged)
			with_menu({}, function(w)
				local row = must(w.build(), tr("menu.llm.nav_label"))
				helpers.assert_eq(w.refuse_writes(row.menu[2].fn), false)
				helpers.assert_true(logged("error: Prediction modifier choice was not durably acknowledged."))
			end)
		end)
	end)

	helpers.it("says a retained restore is refused once the configuration is protected", function()
		with_log(function(logged)
			with_menu({}, function(w)
				local row = must(w.build(), tr("common.restore_recommended"))
				require("ai.engine.preferences").admit = function() return false end
				helpers.assert_eq(row.fn(), false)
				helpers.assert_true(logged("warn: AI settings restore refused"))
			end)
		end)
	end)

	helpers.it("shows the automatic temperature and the reset on navigation together", function()
		with_menu({}, function(w)
			local rows = w.build()
			helpers.assert_not_nil(find(rows, tr("menu.llm.reset_on_nav")))
			local auto = tr("menu.llm.auto_raise_temp")
			helpers.assert_not_nil(find(rows, auto))
		end)
	end)

	helpers.it("decorates the settings heading with what the context says", function()
		with_menu({ ctx = { section_label = function() return "Decorated" end } }, function(w)
			helpers.assert_not_nil(find(w.build(), "Decorated"))
		end)
	end)

	helpers.it("refuses an indentation whose second read states another source", function()
		with_menu({}, function(w)
			local row = must(w.build(), head("menu.llm.indent_label"))
			local Preferences = require("ai.engine.preferences")
			local real = Preferences.get_many
			Preferences.get_many = function(list)
				local values, source, revision = real(list)
				if #list == 2 then source = { status = source.status, content = source.content .. "\n" } end
				return values, source, revision
			end
			local result = row.menu[2].fn()
			Preferences.get_many = real
			helpers.assert_eq(result, false)
			helpers.assert_eq(w.text(), World.DEFAULT_CONFIG)
		end)
	end)
end)
