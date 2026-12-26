--- tests/unit/metrics/ui/test_typing_dashboard_figures.lua

--- ==============================================================================
--- MODULE: Typing Dashboard Figures
--- DESCRIPTION:
--- What the typing dashboard shows and how its window behaves: applications and
--- their icons, the keyboard layout, the incomplete-history notice, reopening,
--- closing and the refusals that must leave no half-open window.
--- ==============================================================================

local helpers = require("tests.helpers")
local Page = require("tests.support.metrics.ui.typing_page")
local ManifestKeys = require("metrics.engine.view.manifest_keys")

local DAY = "2026-09-01"

--- Lays running applications, their icons and a keycode map over the native stub.
--- @param icons table name → data URL, or a function raising or answering one.
local function native(icons)
	local lookups = { count = 0 }
	_G.hs.application.runningApplications = function()
		local apps = {}
		for name in pairs(icons) do
			apps[#apps + 1] = {
				name = function() return name end,
				kind = function() return 1 end,
				bundleID = function() return name end,
			}
		end
		return apps
	end
	_G.hs.image.imageFromAppBundle = function(name)
		lookups.count = lookups.count + 1
		if type(icons[name]) == "function" then return icons[name]() end
		return { setSize = function() end, encodeAsURLString = function() return icons[name] end }
	end
	_G.hs.keycodes.map = { [0] = "a", [12] = "q", a = 0 }
	return lookups
end

local function store(desk, names, range)
	local day = {}
	for _, name in ipairs(names) do
		-- The reader keys its own pseudo-applications as they are
		local key = name:sub(1, 1) == "_" and name or ManifestKeys.encode(name)
		day[key] = { chars = 1 }
	end
	desk.reader.read_manifest = function() return { [DAY] = day }, true end
	desk.reader.read_ngrams = function(_, start_date, _, apps)
		if range then range.start_date, range.apps = start_date, apps end
		return {}, true
	end
end

helpers.describe("typing dashboard figures: applications", function()
	helpers.it("publishes each application's icon and the keyboard layout", function()
		Page.run(function(desk)
			native({ Code = "data:code", Mail = "data:mail" })
			local range = {}
			store(desk, { "Mail", "Code", "Gone", "Unknown", "_sys", "_system" }, range)
			desk.open()
			local data = Page.publications(desk)[1].data
			helpers.assert_eq(data.app_icons, { Code = "data:code", Mail = "data:mail" })
			helpers.assert_eq(data.kc_layout, { ["0"] = "a", ["12"] = "q" })
			helpers.assert_eq(range.apps, { "Code", "Gone", "Mail" }, "pseudo-applications are never preselected")
			helpers.assert_eq(range.start_date, DAY)
		end)
	end)

	helpers.it("still publishes the figures when an icon cannot be read", function()
		Page.run(function(desk)
			native({ Code = function() error("no bundle") end })
			store(desk, { "Code" })
			desk.open()
			local data = Page.publications(desk)[1].data
			helpers.assert_eq(data.manifest[DAY].Code.chars, 1)
			helpers.assert_nil(data.app_icons.Code)
		end)
	end)

	helpers.it("looks icons up in bounded batches and keeps hits and misses", function()
		Page.run(function(desk)
			local icons, names = {}, {}
			for index = 1, 30 do names[index], icons["App" .. index] = "App" .. index, "data:" .. index end
			local lookups = native(icons)
			store(desk, names)
			desk.open()
			helpers.assert_eq(lookups.count, 24)
			local function open_again()
				desk.context.on_close()
				helpers.assert_eq(desk.dashboard.show(), true)
				desk.timers[#desk.timers]()
				desk.settle()
				local all = Page.publications(desk)
				local total = 0
				for _ in pairs(all[#all].data.app_icons) do total = total + 1 end
				return total
			end
			helpers.assert_eq(open_again(), 30)
			helpers.assert_eq(lookups.count, 30)
		end)
	end)
end)

helpers.describe("typing dashboard figures: incomplete history", function()
	helpers.it("warns once per outage and says when complete figures return", function()
		Page.run(function(desk)
			local complete = false
			desk.reader.read_manifest = function() return {}, complete end
			desk.open()
			desk.ingest()
			helpers.assert_eq(#desk.warn, 1)
			complete = true
			desk.ingest()
			local recovered = 0
			for _, line in ipairs(desk.info) do
				if line:find("complete again", 1, true) then recovered = recovered + 1 end
			end
			helpers.assert_eq(recovered, 1)
			complete = false
			desk.ingest()
			helpers.assert_eq(#desk.warn, 2)
		end)
	end)
end)

helpers.describe("typing dashboard window: opening", function()
	helpers.it("queues the first paint within a tenth of a second", function()
		Page.run(function(desk)
			local delay
			local after = desk.scheduler.after
			desk.context.on_close()
			desk.scheduler.after = function(seconds, run)
				delay = delay or seconds
				return after(seconds, run)
			end
			helpers.assert_eq(desk.dashboard.show(), true)
			helpers.assert_true(delay <= 0.1, "bootstrap delay " .. tostring(delay))
		end)
	end)

	helpers.it("logs only the failure when a refused opening cleans up entirely", function()
		Page.run(function(desk)
			desk.context.on_close()
			desk.scheduler.after = function() return nil, false end
			helpers.assert_eq(desk.dashboard.show(), false)
			helpers.assert_eq(#desk.errors, 2, table.concat(desk.errors, " | "))
			helpers.assert_true(desk.errors[1]:find("Dashboard bootstrap continuation timer", 1, true) ~= nil)
			helpers.assert_true(desk.errors[2]:find("startup failed: bootstrap timer unavailable", 1, true) ~= nil)
		end)
	end)

	helpers.it("answers false while an older request poller cannot be stopped", function()
		Page.run(function(desk)
			local cancel = desk.scheduler.cancel
			local poller = desk.dashboard._timer
			desk.scheduler.cancel = function(handle)
				if handle == poller then return false end
				return cancel(handle)
			end
			helpers.assert_eq(desk.dashboard.close(), false)
			helpers.assert_eq(desk.dashboard.show(), false)
		end)
	end)
end)

helpers.describe("typing dashboard window: reopening and closing", function()
	helpers.it("presents an open dashboard and replays its filters", function()
		Page.run(function(desk)
			helpers.assert_eq(desk.dashboard.show(), true)
			helpers.assert_eq(desk.context.presented, 1)
			helpers.assert_eq(desk.evaluations[#desk.evaluations].code, "window.apply_date_app_filters();")
		end)
	end)

	helpers.it("closes a dashboard that already has the focus", function()
		Page.run(function(desk)
			local window = { id = function() return 42 end }
			desk.context.webview.hswindow = function() return window end
			_G.hs.window.focusedWindow = function() return window end
			helpers.assert_eq(desk.dashboard.show(), true)
			helpers.assert_nil(desk.dashboard.window())
			helpers.assert_eq(desk.context.deleted, 1)
		end)
	end)

	helpers.it("lets the user close a window whose programmatic close was refused", function()
		Page.run(function(desk)
			local delete = desk.context.webview.delete
			desk.context.webview.delete = function() error("native refusal") end
			helpers.assert_eq(desk.dashboard.close(), false)
			desk.context.webview.delete = delete
			desk.context.on_close()
			helpers.assert_nil(desk.dashboard.window())
		end)
	end)

	helpers.it("reports the same delivery failure again in a new window", function()
		Page.run(function(desk)
			local function failing_reopen()
				desk.dashboard.show()
				desk.evaluations[#desk.evaluations].done(nil, { code = 1 })
			end
			failing_reopen()
			failing_reopen()
			helpers.assert_eq(#desk.errors, 1)
			desk.context.on_close()
			desk.dashboard.show()
			failing_reopen()
			helpers.assert_eq(#desk.errors, 2)
		end)
	end)
end)

helpers.describe("typing dashboard window: live refresh", function()
	helpers.it("coalesces ingests until the queued refresh starts", function()
		Page.run(function(desk)
			desk.open()
			local before = #desk.timers
			helpers.assert_eq(desk.dashboard.push_live_update(), true)
			helpers.assert_eq(desk.dashboard.push_live_update(), false)
			helpers.assert_eq(#desk.timers, before + 1)
		end)
	end)

	helpers.it("ignores an ingest with no window", function()
		Page.run(function(desk)
			desk.context.on_close()
			local before = #desk.timers
			desk.context.on_ingest()
			helpers.assert_eq(desk.dashboard.push_live_update(), false)
			helpers.assert_eq(#desk.timers, before)
		end)
	end)

	helpers.it("answers false and can retry after a refused refresh timer", function()
		Page.run(function(desk)
			local after = desk.scheduler.after
			desk.scheduler.after = function() return nil, false end
			helpers.assert_eq(desk.dashboard.push_live_update(), false)
			desk.scheduler.after = after
			helpers.assert_eq(desk.dashboard.push_live_update(), true)
		end)
	end)

	helpers.it("names the publication whose readiness retry is refused", function()
		Page.run(function(desk)
			desk.reply = function(code, result)
				if code:sub(1, 7) == "typeof " then return "undefined" end
				return result
			end
			desk.timers[1]()
			desk.scheduler.after = function() return nil, false end
			desk.answer()
			helpers.assert_true(desk.errors[1]:find("Typing metrics publication readiness", 1, true) ~= nil,
				table.concat(desk.errors, " | "))
		end)
	end)
end)
