--- tests/unit/ai/ui/test_agent_rows_edges.lua

--- ==============================================================================
--- MODULE: AI Agent Tray Rows Edges
--- DESCRIPTION:
--- Clicks the rows of the agent submenu in states that leave them nothing to do:
--- a system that is off, an unusable stored application, an engine without the
--- mode switch and a blank typed application.
--- ==============================================================================

local helpers = require("tests.helpers")
local i18n = require("core.i18n.engine.i18n")
local with_world = require("tests.support.ai.ui.agent_rows_world").with

helpers.describe("agent rows: nothing to do", function()
	helpers.it("asks no model name for a system that is off", function()
		with_world(function(w)
			w.build()
			local model_row = w.system2.menu[#w.system2.menu]
			model_row.fn()
			helpers.assert_eq(w.prompts, {})
			helpers.assert_eq(w.errors, {})
		end)
	end)

	helpers.it("answers false to a mode an engine cannot switch", function()
		with_world(function(w)
			w.llm.set_agent_mode = nil
			w.build()
			helpers.assert_eq(w.mode_row.menu[1].fn(), false)
			helpers.assert_eq(w.redraws, 0)
		end)
	end)

	helpers.it("offers no removal while nothing is excluded", function()
		with_world(function(w)
			w.apps = {}
			w.build()
			local listed = #w.excluded.menu
			w.apps = { "editor" }
			w.build()
			helpers.assert_true(#w.excluded.menu > listed)
		end)
	end)
end)

--- Runs body while recording the warnings and errors the driver logs.
--- @return table lines Each "level tag text".
local function logged(body)
	local Logger = require("core.logger.engine.shim")
	local held, lines = { warn = Logger.warn, error = Logger.error }, {}
	for level in pairs(held) do
		Logger[level] = function(tag, text, ...) lines[#lines + 1] = level .. " " .. tag .. " " .. text:format(...) end
	end
	local ok, err = pcall(body)
	for level, fn in pairs(held) do Logger[level] = fn end
	if not ok then error(err, 0) end
	return lines
end

helpers.describe("agent rows: what is refused", function()
	helpers.it("says which system's model name it refused", function()
		with_world(function(w)
			w.build()
			local rows = w.system1.menu
			local lines = logged(function()
				rows[#rows].fn()
				w.prompts[1].answer("bad name")
			end)
			helpers.assert_eq(lines, { "warn ai.ui.menu.agent_rows Agent system1 model refused: not a model name." })
		end)
	end)

	helpers.it("stores nothing for a blank application name", function()
		with_world(function(w)
			w.build()
			w.excluded.menu[#w.excluded.menu].fn()
			w.prompts[1].answer("   ")
			helpers.assert_eq(w.stored_apps, {})
		end)
	end)

	for _, part in ipairs({ "agent_linux_system_backend_record", "agent_system_model_controls",
		"agent_linux_disabled_app_remove", "agent_linux_disabled_apps_children" }) do
		helpers.it("leaves a refused part out without an error: " .. part, function()
			with_world(function(w)
				local ManifestMenu = require("menu.engine.manifest_menu")
				local held = ManifestMenu.template_rows
				ManifestMenu.template_rows = function(id, ...)
					if id == part then return nil end
					return held(id, ...)
				end
				local ok, lines = pcall(logged, function() w.build() end)
				ManifestMenu.template_rows = held
				helpers.assert_true(ok, tostring(lines))
				helpers.assert_eq(lines, {})
			end)
		end)
	end
end)

helpers.describe("agent rows: a stored application that names nothing", function()
	helpers.it("lists the excluded applications without an error", function()
		with_world(function(w)
			w.apps = { "" }
			helpers.assert_eq(logged(function() w.build() end), {})
			helpers.assert_true(w.excluded ~= nil and #w.excluded.menu > 1)
		end)
	end)
end)

helpers.describe("agent rows: a choice that is not saved", function()
	helpers.it("tells the user once per click, and nothing once saved", function()
		with_world(function(w)
			w.build()
			local clicks = {
				{ "an application kept excluded", w.excluded.menu[1].fn },
				{ "an application not excluded", w.excluded.menu[3].fn },
				{ "a system switched off", w.system1.menu[1].fn },
				{ "a backend", w.system2.menu[2].fn },
			}
			for _, accepted in ipairs({ false, true }) do
				w.accept = accepted
				for _, click in ipairs(clicks) do
					w.notices = {}
					click[2]()
					helpers.assert_eq(w.notices, not accepted
						and { { message = i18n.get("dialog.personal_info.save_failed_title"), level = "error" } } or {}, click[1])
				end
			end
		end)
	end)
end)
