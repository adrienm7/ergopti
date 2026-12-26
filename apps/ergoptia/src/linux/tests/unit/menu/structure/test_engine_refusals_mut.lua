--- tests/unit/menu/structure/test_engine_refusals_mut.lua

--- ==============================================================================
--- MODULE: Menu Admission Refusals
--- DESCRIPTION:
--- A reader that raised admits nothing, and a renderer the admission refuses
--- never has its readers run.
--- ==============================================================================

local helpers = require("tests.helpers")
local ParentSource = require("menu.engine.frames.parent_source")
local PersonalInfoSource = require("menu.engine.frames.personal_info_source")

local REGISTRATION = "menu.engine.manifest_menu"

--- A renderer declaring the personal information editor, counting its reads.
local function editor_renderer()
	local declaration = {
		type = "command", id = "personal_info_editor_open", i18n = "menu.shortcuts.edit_personal_info",
		platforms = { "hs", "linux" }, unavailable = "hide",
	}
	local root = { personal_info_editor_frame = { declaration } }
	local renderer = { reads = 0, template_rows = function() return {} end }
	renderer.get_root = function()
		renderer.reads = renderer.reads + 1
		return root
	end
	renderer.get_array = function(name) return root[name] end
	return renderer
end

--- Runs body with `registered` as the shared renderer module, then restores it.
local function with_registration(registered, body)
	local previous = package.loaded[REGISTRATION]
	package.loaded[REGISTRATION] = registered
	local ok, failure = pcall(body)
	package.loaded[REGISTRATION] = previous
	if not ok then error(failure, 0) end
end

helpers.describe("the menu admissions refuse a renderer", function()
	helpers.it("refuses a parent section whose protected reader raises, whatever it raises", function()
		local declared = {
			top_level = { { type = "group", id = "metrics", i18n = "menu.metrics.title", rows = {} } },
			metrics_menu = {},
		}
		local renderer = {
			get_root = function() error(declared) end,
			build = function() end,
			group_row = function() end,
		}
		helpers.assert_nil((ParentSource.read(renderer, "linux", "metrics")))
	end)

	helpers.it("never runs the readers of an unregistered or metatabled renderer", function()
		local unregistered = editor_renderer()
		with_registration({}, function()
			helpers.assert_nil((PersonalInfoSource.read(unregistered)))
		end)
		helpers.assert_eq(unregistered.reads, 0)
		local decorated = setmetatable(editor_renderer(), {})
		with_registration(decorated, function()
			helpers.assert_nil((PersonalInfoSource.read(decorated)))
		end)
		helpers.assert_eq(rawget(decorated, "reads"), 0)
	end)
end)
