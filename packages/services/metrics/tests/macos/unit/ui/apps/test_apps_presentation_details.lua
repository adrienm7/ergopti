--- tests/unit/metrics/ui/apps/test_apps_presentation_details.lua

--- ==============================================================================
--- MODULE: Apps Dashboard Presentation Details
--- DESCRIPTION:
--- What the application time dashboard asks of its window, how it names the
--- step that failed in the log, and how it orders the category publications the
--- page receives.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

--- A native window whose named call raises.
local function native_window(failing)
	local window = { id = function() return 7 end }
	for _, name in ipairs({ "raise", "focus" }) do
		window[name] = function()
			if failing == name then error(name .. " refused") end
		end
	end
	return window
end

helpers.describe("apps dashboard window: what it asks for", function()
	helpers.it("opens inset from the screen and destroys the window the user closes", function()
		Desk.open(function(_, desk)
			local options = desk.view().options
			helpers.assert_eq(options.frame, { x = 50, y = 50, w = 1300, h = 800 })
			helpers.assert_eq(options.delete_on_close, true,
				"a window the user closes must not stay alive behind the screen")
		end)
	end)
end)

helpers.describe("apps dashboard window: the log names the failed step", function()
	for label, spec in pairs({
		["window lookup"] = { native_window = "unreadable" },
		["window raise"] = { native_window = native_window("raise") },
		["window focus"] = { native_window = native_window("focus") },
	}) do
		helpers.it("names the " .. label, function()
			Desk.load(function(dashboard, desk)
				if label == "window lookup" then
					local builder = package.loaded["core.ui.ui.builder"]
					local create = builder.show_webview
					builder.show_webview = function(options)
						local view = create(options)
						view.hswindow = function() error("native window unavailable") end
						return view
					end
				end
				helpers.assert_eq(dashboard.show(), false)
				helpers.assert_true(Desk.logged(desk, "error", "presentation failed at " .. label .. "."),
					table.concat(desk.logs.error, " | "))
			end, label ~= "window lookup" and spec or nil)
		end)
	end

	helpers.it("names the refused bootstrap timer", function()
		Desk.load(function(dashboard, desk)
			local armed = 0
			desk.on_after = function()
				armed = armed + 1
				if armed == 5 then return nil, false end
			end
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_true(Desk.logged(desk, "error", "Apps dashboard bootstrap timer was not committed"),
				table.concat(desk.logs.error, " | "))
		end)
	end)
end)

helpers.describe("apps dashboard publications: category ordering", function()
	helpers.it("never publishes categories older than the ones an edit just pushed", function()
		Desk.open(function(dashboard, desk)
			desk.settle()
			-- Two edits: one push alone would stay below the initial publication.
			for _, score in ipairs({ "1", "2" }) do
				desk.answers = { { text = score } }
				dashboard.prompt_category("Code", "Work", 1)
				desk.choose({ _kind = "pick", _value = "Work" })
				desk.settle()
			end
			local pushed
			for _, evaluation in ipairs(desk.evaluations) do
				pushed = evaluation.code:match("^window%.publishMetricsAppsCategories%(.*,(%d+)%);$") or pushed
			end
			helpers.assert_true(pushed ~= nil, "the edit pushes the new categories")
			dashboard.push_live_update()
			desk.settle()
			local published = Desk.publications(desk)
			local revision = published[#published].code:match("categories_revision:(%d+)")
			helpers.assert_true(tonumber(revision) > tonumber(pushed),
				"the page drops a revision it already passed: " .. revision .. " after " .. pushed)
		end)
	end)
end)
