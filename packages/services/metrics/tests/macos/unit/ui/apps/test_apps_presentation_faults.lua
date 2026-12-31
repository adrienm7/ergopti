--- tests/unit/metrics/ui/apps/test_apps_presentation_faults.lua

--- ==============================================================================
--- MODULE: Apps Dashboard, Coming To The Front
--- DESCRIPTION:
--- The window, the bridge to its page and the steps that bring them forward.
--- When one of them fails the user is left with nothing on screen, so the log
--- must name the step, and the next click must open a dashboard.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

local function last_error(desk) return desk.logs.error[#desk.logs.error] or "" end

helpers.describe("apps dashboard: the window it asks for", function()
	helpers.it("is placed on the user's screen, with its title, its bridge and its buttons", function()
		Desk.load(function(dashboard, desk)
			hs.screen.mainScreen = function()
				return { frame = function() return { x = 1400, y = 25, w = 1200, h = 800 } end }
			end
			local bridge, new = nil, hs.webview.usercontent.new
			hs.webview.usercontent.new = function(name)
				bridge = name
				return new(name)
			end
			helpers.assert_eq(dashboard.show(), true)
			local options = desk.view().options
			helpers.assert_eq(options.frame, { x = 1450, y = 75, w = 1100, h = 700 })
			helpers.assert_eq(options.style_masks, 15, "titled, closable, minimizable and resizable")
			helpers.assert_eq(options.title, require("core.i18n.engine.i18n").get("metrics_apps.window_title"))
			helpers.assert_eq(bridge, "metrics_apps_bridge", "the page posts its clicks to this name")
			helpers.assert_type(options.usercontent, "table")
		end)
	end)

	helpers.it("is no longer wanted once it closes while it is being built", function()
		local before, after
		Desk.load(function(dashboard)
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_eq({ before, after }, { true, false }, "the builder stops presenting it")
		end, { during_create = function(options)
			before = options.is_current()
			options.on_close()
			after = options.is_current()
		end })
	end)

	helpers.it("stays wanted until it is closed, so that no late step brings it back", function()
		Desk.open(function(dashboard, desk)
			local wanted = desk.view().options.is_current
			helpers.assert_eq(wanted(), true)
			dashboard.close()
			helpers.assert_eq(wanted(), false)
			dashboard.show()
			helpers.assert_eq(wanted(), false, "the next window has its own answer")
			helpers.assert_eq(desk.view().options.is_current(), true)
		end)
	end)
end)

helpers.describe("apps dashboard: an open window brought forward", function()
	for label, case in pairs({
		["raises"] = { focus = function() error("no window server") end, said = "no window server" },
		["is refused"] = { focus = function() return false end, said = "focus failed: false." },
	}) do
		helpers.it("is named in the log when it " .. label, function()
			Desk.open(function(dashboard, desk)
				package.loaded["core.ui.ui.builder"].force_focus = case.focus
				helpers.assert_eq(dashboard.show(), false)
				helpers.assert_contains(last_error(desk), "Apps metrics dashboard focus failed: ")
				helpers.assert_contains(last_error(desk), case.said)
			end)
		end)
	end

	helpers.it("is presented as an existing window, for as long as it is open", function()
		Desk.open(function(dashboard, desk)
			local asked
			package.loaded["core.ui.ui.builder"].force_focus = function(...)
				asked = { ... }
			end
			helpers.assert_eq(dashboard.show(), true)
			helpers.assert_true(asked[1] == desk.view())
			helpers.assert_eq(asked[2], false)
			helpers.assert_eq(asked[3].is_current(), true)
			helpers.assert_true(Desk.logged(desk, "debug", "Dashboard already open, bringing to front…"))
			dashboard.close()
			helpers.assert_eq(asked[3].is_current(), false)
			dashboard.show()
			helpers.assert_eq(asked[3].is_current(), false, "a step of the closed window leaves the next one alone")
		end)
	end)

	helpers.it("answers no when the window closes meanwhile", function()
		Desk.open(function(dashboard)
			package.loaded["core.ui.ui.builder"].force_focus = function() dashboard.close() end
			helpers.assert_eq(dashboard.show(), false)
		end)
	end)
end)

helpers.describe("apps dashboard: an opening that fails", function()
	for _, case in ipairs({
		{ name = "there is no bridge", spec = { usercontent = function() return nil end },
			said = { "usercontent bridge acquisition: ", "usercontent candidate unavailable" } },
		{ name = "the bridge takes no callback", spec = { usercontent = function() return {} end },
			said = { "usercontent bridge acquisition: ", "usercontent candidate unavailable" } },
		{ name = "the bridge refuses the callback", spec = { usercontent = function()
			return { setCallback = function() return nil end }
		end }, said = { "usercontent bridge acquisition: ", "usercontent callback registration refused" } },
		{ name = "the window cannot be built", spec = { during_create = function() error("no window") end },
			said = { "webview acquisition: ", "no window" } },
		{ name = "the window closes while it is built", spec = { during_create = function(options) options.on_close() end },
			said = { "reentrant native close" } },
	}) do
		helpers.it("names the step when " .. case.name, function()
			Desk.load(function(dashboard, desk)
				helpers.assert_eq(dashboard.show(), false)
				local all = table.concat(desk.logs.error, "\n")
				helpers.assert_contains(all, "Apps metrics dashboard startup failed during ")
				for _, text in ipairs(case.said) do helpers.assert_contains(all, text) end
			end, case.spec)
		end)
	end

	for step, break_it in pairs({
		show = function(desk) desk.show_raises = true end,
		["application focus"] = function() hs.focus = function() error("no window server") end end,
	}) do
		helpers.it("names the step and leaves no window when the failed one is « " .. step .. " »", function()
			Desk.load(function(dashboard, desk)
				break_it(desk)
				helpers.assert_eq(dashboard.show(), false)
				helpers.assert_eq(desk.logs.error, { "Apps dashboard presentation failed at " .. step .. "." })
				helpers.assert_eq(desk.view().deleted, 1)
				helpers.assert_eq(desk.logs.success, {})
			end)
		end)
	end

	helpers.it("names the deletion a failed presentation could not make", function()
		Desk.load(function(dashboard, desk)
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_contains(last_error(desk), "window delete failed during native presentation failure;")
		end, { show_raises = true, delete_refused = true })
	end)

	helpers.it("answers no when the window closes while it is raised", function()
		Desk.load(function(dashboard, desk)
			desk.native_window = { id = function() return 7 end, raise = function() dashboard.close() end,
				focus = function() end }
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_eq({ #desk.logs.error, #desk.logs.success }, { 0, 0 })
			helpers.assert_eq(desk.view().deleted, 1)
		end)
	end)

	helpers.it("tells an opening that was closed by its last step from one that succeeded", function()
		Desk.load(function(dashboard, desk)
			local window = { id = function() return 7 end, raise = function() end, focus = function() end }
			desk.native_window = window
			hs.window.focusedWindow = function()
				dashboard.close()
				return window
			end
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_eq(desk.logs.error, { "Apps metrics dashboard closed during final publication." })
			helpers.assert_eq(desk.logs.success, {})
		end)
	end)
end)

helpers.describe("apps dashboard: a step refused once it is open", function()
	for nth, reason in ipairs({ "fresh-data timer refusal", "Apps dashboard icon collection timer refusal",
		"Apps dashboard payload publication timer refusal", "Apps dashboard disk cache save timer refusal" }) do
		helpers.it("is the reason given for the " .. reason, function()
			Desk.open(function(_, desk)
				local armed = 0
				desk.on_after = function()
					armed = armed + 1
					if armed == nth then
						desk.delete_refused = true
						return nil, false
					end
				end
				desk.settle()
				helpers.assert_contains(last_error(desk), "window delete failed during " .. reason .. ";")
			end)
		end)
	end

	helpers.it("is the reason given for a page that cannot be asked again", function()
		Desk.open(function(_, desk)
			desk.page = function() return "undefined" end
			desk.on_after = function(entry)
				if entry.delay == 0.15 then
					desk.delete_refused = true
					return nil, false
				end
			end
			desk.settle()
			helpers.assert_contains(last_error(desk), "window delete failed during bootstrap retry refusal;")
		end)
	end)
end)
