--- tests/unit/metrics/ui/apps/test_apps_refused_deletions.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, A Window macOS Keeps
--- DESCRIPTION:
--- A window macOS refuses to delete stays owned, so that closing can be tried
--- again and no second window opens over it. The log names what is held and
--- the step that was being made.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

--- Replaces the deletion of every window built from now on; `false` removes it.
local function windows_deleted_by(delete)
	local builder = package.loaded["core.ui.ui.builder"]
	local create = builder.show_webview
	builder.show_webview = function(options)
		local view = create(options)
		view.delete = delete or nil
		return view
	end
end

local function errors_with(desk, text)
	local found = 0
	for _, line in ipairs(desk.logs.error) do if line:find(text, 1, true) then found = found + 1 end end
	return found
end

local REFUSALS = {
	["answers no"] = { delete = function() return false end, said = "false." },
	["raises"] = { delete = function() error("the window server is gone") end, said = "the window server is gone" },
}

helpers.describe("apps dashboard: closing a window macOS keeps", function()
	for label, case in pairs(REFUSALS) do
		helpers.it("fails and keeps the window when the deletion " .. label, function()
			Desk.open(function(dashboard, desk)
				local view = desk.view()
				local delete = view.delete
				view.delete = case.delete
				helpers.assert_eq(dashboard.close(), false)
				helpers.assert_true(dashboard.window() == view)
				helpers.assert_eq(#desk.logs.error, 1)
				helpers.assert_contains(desk.logs.error[1],
					"Apps dashboard window delete failed during explicit close; exact owner retained: ")
				helpers.assert_contains(desk.logs.error[1], case.said)
				-- The kept window does nothing more by itself, and its deletion can be tried again.
				desk.settle()
				helpers.assert_eq(#desk.evaluations, 0)
				view.delete = delete
				helpers.assert_eq(dashboard.close(), true)
				helpers.assert_nil(dashboard.window())
			end)
		end)
	end

	helpers.it("still notices when the user closes the window it could not delete", function()
		Desk.open(function(dashboard, desk)
			local view = desk.view()
			view.delete = function() return false end
			helpers.assert_eq(dashboard.close(), false)
			view.options.on_close()
			helpers.assert_nil(dashboard.window())
			helpers.assert_eq(dashboard.show(), true)
		end)
	end)

	helpers.it("says once that the user closed the window", function()
		Desk.open(function(_, desk)
			local close = desk.view().options.on_close
			close()
			close()
			helpers.assert_eq(desk.logs.info, { "Apps time dashboard closed." })
			helpers.assert_eq(desk.logs.error, {})
		end)
	end)
end)

helpers.describe("apps dashboard: a refused opening whose window macOS keeps", function()
	for label, case in pairs(REFUSALS) do
		helpers.it("is named, and opens no second window, when the deletion " .. label, function()
			Desk.load(function(dashboard, desk)
				windows_deleted_by(case.delete)
				desk.on_after = function() return nil, false end
				helpers.assert_eq(dashboard.show(), false)
				helpers.assert_eq(errors_with(desk, "startup cleanup did not commit; exact WebView retained: "), 1)
				helpers.assert_true(errors_with(desk, case.said) > 0)
				helpers.assert_eq(errors_with(desk, "candidate delete failed during focus timer 1 acquisition"), 1)
				desk.on_after = nil
				helpers.assert_eq(dashboard.show(), false)
				helpers.assert_eq(errors_with(desk, "startup refused: prior WebView cleanup remains pending."), 1)
				helpers.assert_eq(#desk.views, 1)
			end)
		end)
	end

	helpers.it("is named when the window cannot be deleted at all", function()
		Desk.load(function(dashboard, desk)
			windows_deleted_by(false)
			desk.on_after = function() return nil, false end
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_eq(dashboard.close(), false)
			helpers.assert_eq(errors_with(desk, "startup cleanup refused; WebView has no delete method."), 2)
		end)
	end)

	helpers.it("names the timers and the lists it could not give back either", function()
		Desk.load(function(dashboard, desk)
			local armed = 0
			desk.on_after = function()
				armed = armed + 1
				if armed < 3 then return end
				desk.cancel_refused, desk.chooser_delete_refused = true, true
				return nil, false
			end
			-- A list is open when the timers are refused.
			desk.during_create = function() dashboard.prompt_category("Code", "Work", 1) end
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_eq(errors_with(desk, "startup rollback retained timer cleanup debt."), 1)
			helpers.assert_eq(errors_with(desk, "startup rollback retained chooser cleanup debt."), 1)
			helpers.assert_eq(errors_with(desk, "startup failed during focus timer 3 acquisition."), 1)
		end)
	end)

	helpers.it("names only the failure when everything was given back", function()
		Desk.load(function(dashboard, desk)
			local armed = 0
			desk.on_after = function()
				armed = armed + 1
				if armed == 3 then return nil, false end
			end
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_eq(desk.logs.error, { "Apps dashboard focus step 3 timer was not committed: false.",
				"Apps metrics dashboard startup failed during focus timer 3 acquisition." })
			helpers.assert_eq(desk.released, 1)
			desk.settle()
			helpers.assert_eq(#desk.evaluations, 0)
		end)
	end)
end)
