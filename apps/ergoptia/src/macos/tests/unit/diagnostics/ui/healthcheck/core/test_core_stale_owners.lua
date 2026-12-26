--- tests/unit/diagnostics/ui/healthcheck/core/test_core_stale_owners.lua

--- ==============================================================================
--- MODULE: Diagnostics Window Stale Owners (macOS)
--- DESCRIPTION:
--- A window that lost its place is left alone: a rollback cannot delete twice,
--- an action whose window closed under it refreshes nothing, and the page of a
--- replaced window is not obeyed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.healthcheck_core_fixture")

local with_core, with_window, post = Fixture.with_core, Fixture.with_window, Fixture.post

local function count(list, wanted)
	local found = 0
	for _, entry in ipairs(list) do
		if entry == wanted then found = found + 1 end
	end
	return found
end

helpers.describe("diagnostics window: owners that lost their place", function()
	helpers.it("deletes a half-opened window once though the deletion asks to close", function()
		with_core(function(core, w)
			w.policy = "stuck"
			local inner
			w.delete = function(view)
				if inner == nil then inner = core.close_window() end
				setmetatable(view, nil)
			end
			helpers.assert_eq(core.show_window(), false)
			helpers.assert_eq(inner, false)
			helpers.assert_eq(Fixture.native_count(w, "delete"), 1)
		end)
	end)

	helpers.it("keeps the successor when the replaced opening then fails", function()
		with_core(function(core, w)
			local new, reopened = hs.webview.new, false
			hs.webview.new = function(...)
				local view = new(...)
				if not reopened then
					view.html = function()
						reopened = true
						core.show_window()
						error("load refused", 0)
					end
				end
				return view
			end
			core.show_window()
			helpers.assert_eq(Fixture.native_count(w, "delete"), 1, "only the replaced window is deleted")
			helpers.assert_eq(core.window(), w.views[2])
			helpers.assert_eq(w.controllers[2].released, 0)
		end)
	end)

	helpers.it("refreshes nothing for an action whose window closed under it", function()
		with_window(function(core, w)
			w.report.perform = function()
				return { cancel = function() core.close_window() end }
			end
			post(w, { action = "copy" })
			local refreshed = count(w.events, "refresh")
			post(w, { action = "copy" })
			helpers.assert_nil(core.window())
			helpers.assert_eq(count(w.events, "refresh"), refreshed)
		end)
	end)

	helpers.it("ignores the page of a window that has been replaced", function()
		with_window(function(core, w)
			local replaced = w.controller.callback
			core.show_window()
			replaced({ body = { action = "open_path" } })
			helpers.assert_nil(w.validated)
		end)
	end)

	helpers.it("ignores the page while its own window is being deleted", function()
		with_window(function(core, w)
			w.delete = function(view)
				w.controller.callback({ body = { action = "open_path" } })
				setmetatable(view, nil)
			end
			core.close_window()
			helpers.assert_nil(w.validated)
		end)
	end)
end)
