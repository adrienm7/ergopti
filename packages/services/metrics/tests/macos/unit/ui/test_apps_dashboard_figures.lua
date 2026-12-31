--- tests/unit/metrics/ui/test_apps_dashboard_figures.lua

--- ==============================================================================
--- MODULE: Apps Dashboard Figures
--- DESCRIPTION:
--- What the user reads on the application time dashboard: the stored times with
--- the still-open interval, one icon per running application, the categories,
--- and the snapshot painted at the next open.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

local DAY = Desk.DAY
local TODAY = os.date("%Y-%m-%d")

--- Opens, lets every slice run, and returns the last publication.
local function first_paint(desk)
	desk.settle()
	local publications = Desk.publications(desk)
	helpers.assert_true(#publications > 0, "the dashboard published its figures")
	return publications[#publications]
end

--- Opens with an open foreground interval and returns today's published cells.
local function published_today(interval, manifest)
	local cells
	Desk.open(function(_, desk)
		cells = first_paint(desk).manifest[TODAY]
	end, { open_interval = interval, manifest = manifest or { [DAY] = {} } })
	return cells
end

helpers.describe("apps dashboard figures: stored and open time", function()
	helpers.it("shows the stored time, category and score of an application", function()
		Desk.open(function(_, desk)
			local paint = first_paint(desk)
			helpers.assert_eq(paint.manifest[DAY].Code.app_time_ms, 1000)
			helpers.assert_eq(paint.categories, { Code = { type = "Work", score = 1 } })
			helpers.assert_eq(paint.code:find("manifest_incomplete", 1, true), nil)
		end)
	end)

	helpers.it("adds the still-open interval once, on top of the stored time", function()
		local cells = published_today({ app = "Code", duration_ms = 250 },
			{ [TODAY] = { Code = { app_time_ms = 1000, chars = 3 }, Mail = { app_time_ms = 7 } } })
		helpers.assert_eq(cells.Code, { app_time_ms = 1250, chars = 3 })
		helpers.assert_eq(cells.Mail, { app_time_ms = 7 })
	end)

	helpers.it("shows an application first seen today with exactly its open time", function()
		helpers.assert_eq(published_today({ app = "Fresh", duration_ms = 40 }).Fresh, { app_time_ms = 40 })
	end)

	for label, interval in pairs({
		["a nameless application"] = { duration_ms = 5 },
		["a duration that is not a number"] = { app = "Code", duration_ms = "5" },
		["an empty interval"] = { app = "Code", duration_ms = 0 },
		["no interval at all"] = false,
	}) do
		helpers.it("keeps the stored figures for " .. label, function()
			local cells = published_today(interval or nil, { [TODAY] = { Code = { app_time_ms = 9 } } })
			helpers.assert_eq(cells, { Code = { app_time_ms = 9 } })
		end)
	end

	for label, tracker in pairs({
		["a tracker that cannot report"] = {},
		["a tracker that is off"] = { is_initialized = function() return false end,
			get_active_app_snapshot = function() return { app = "Code", duration_ms = 5 } end },
		["a tracker whose read fails"] = { is_initialized = function() return true end,
			get_active_app_snapshot = function() error("unreadable") end },
	}) do
		helpers.it("publishes the stored history with " .. label, function()
			Desk.open(function(_, desk)
				helpers.assert_eq(first_paint(desk).manifest, { [DAY] = { Code = { app_time_ms = 1000 } } })
			end, { tracker = tracker })
		end)
	end
end)

helpers.describe("apps dashboard figures: icons", function()
	local manifest = { [DAY] = { Code = {}, Gone = {}, _system = {}, _sys = {} },
		["2026-09-02"] = { Code = {} } }

	helpers.it("shows the icon of each running application and none for the others", function()
		Desk.open(function(_, desk)
			helpers.assert_eq(first_paint(desk).icons, { Code = "data:code" })
		end, { manifest = manifest, icons = { Code = "data:code", _sys = "data:sys", _system = "data:system" } })
	end)

	helpers.it("looks an icon up once, then keeps the hit and the miss", function()
		Desk.open(function(dashboard, desk)
			helpers.assert_eq(first_paint(desk).icons, { Code = "data:code" })
			local lookups = desk.icon_lookups
			desk.revision = 2
			helpers.assert_eq(dashboard.push_live_update(), true)
			local paint = first_paint(desk)
			helpers.assert_eq(paint.icons, { Code = "data:code" }, "a miss never becomes an icon")
			helpers.assert_eq(desk.icon_lookups, lookups)
		end, { manifest = manifest, icons = { Code = "data:code" } })
	end)

	for label, encode in pairs({
		["raises"] = function() error("no representation") end,
		["yields nothing"] = function() return nil end,
	}) do
		helpers.it("shows no icon when its encoding " .. label, function()
			Desk.open(function(_, desk)
				helpers.assert_eq(first_paint(desk).icons, {})
			end, { icons = { Code = encode } })
		end)
	end

	helpers.it("bounds the icon lookups of one open and finishes the rest later", function()
		local day, icons = {}, {}
		for index = 1, 34 do day["App" .. index], icons["App" .. index] = {}, "data:" .. index end
		Desk.open(function(dashboard, desk)
			local function count(map)
				local total = 0
				for _ in pairs(map) do total = total + 1 end
				return total
			end
			helpers.assert_eq(count(first_paint(desk).icons), 30)
			desk.revision = 2
			dashboard.push_live_update()
			helpers.assert_eq(count(first_paint(desk).icons), 34)
		end, { manifest = { [DAY] = day }, icons = icons })
	end)
end)

helpers.describe("apps dashboard figures: daily goal", function()
	helpers.it("stores the goal of the page, then says the one in use", function()
		Desk.open(function(_, desk)
			first_paint(desk)
			desk.send({ action = "goal", minutes = 45 })
			desk.settle()
			helpers.assert_eq({ desk.goal, desk.evaluations[#desk.evaluations].code }, { 45, "window.takeDailyGoal(45);" })
			desk.goal_refused = true
			desk.send({ action = "goal", minutes = 60 })
			desk.settle()
			helpers.assert_eq({ desk.goal, desk.evaluations[#desk.evaluations].code }, { 45, "window.takeDailyGoal(45);" })
		end, { manifest = {} })
	end)
end)

helpers.describe("apps dashboard figures: disk snapshot", function()
	helpers.it("saves the stored time without the open interval", function()
		Desk.open(function(_, desk)
			first_paint(desk)
			helpers.assert_eq(#desk.cache_writes, 1)
			local Json = require("core.text.engine.json")
			local saved = Json.decode(Json.decode(desk.cache_writes[1]).manifest)
			helpers.assert_eq(saved[TODAY].Code.app_time_ms, 10)
		end, { manifest = { [TODAY] = { Code = { app_time_ms = 10 } } }, open_interval = { app = "Code", duration_ms = 90 } })
	end)

	helpers.it("paints the saved snapshot first, then the fresh figures over it", function()
		Desk.open(function(_, desk)
			desk.turn()
			desk.answer()
			local cached = Desk.publications(desk)[1]
			helpers.assert_eq(cached.manifest, { [DAY] = { Old = { app_time_ms = 3 } } })
			helpers.assert_true(cached.code:find("manifest_revision:0,categories_revision:0,goal_minutes:120}", 1, true) ~= nil)
			local fresh_delay = desk.timers[#desk.timers].delay
			helpers.assert_eq(fresh_delay, 0.40, "the snapshot stays on screen before the SQLite read")
			desk.settle()
			local publications = Desk.publications(desk)
			helpers.assert_eq(#publications, 2)
			helpers.assert_eq(publications[2].manifest, { [DAY] = { Code = { app_time_ms = 1000 } } })
			helpers.assert_true(publications[2].code:find("manifest_revision:1,categories_revision:1,goal_minutes:120}", 1, true) ~= nil)
		end, { cache = '{"manifest":"{\\"' .. DAY .. '\\":{\\"Old\\":{\\"app_time_ms\\":3}}}"}' })
	end)

	for label, cache in pairs({ ["no snapshot"] = false, ["a snapshot without figures"] = '{"user_cats":"{}"}' }) do
		helpers.it("reads SQLite at once with " .. label, function()
			Desk.open(function(_, desk)
				desk.turn()
				helpers.assert_eq(#Desk.publications(desk), 0)
				helpers.assert_eq(desk.timers[#desk.timers].delay, 0.05)
			end, { cache = cache or nil })
		end)
	end

	helpers.it("names a snapshot write that returns nothing", function()
		Desk.open(function(_, desk)
			first_paint(desk)
			helpers.assert_true(Desk.logged(desk, "warn", "save refused at write;"),
				table.concat(desk.logs.warn, " | "))
		end, { cache_write = function() return nil end })
	end)

	helpers.it("names a snapshot read that answers nothing readable", function()
		Desk.open(function(_, desk)
			desk.turn()
			helpers.assert_true(Desk.logged(desk, "warn", "read refused at decode;"))
		end, { cache = "not json" })
	end)
end)

helpers.describe("apps dashboard figures: reading the store", function()
	helpers.it("reuses a complete history until the store changes", function()
		Desk.open(function(dashboard, desk)
			first_paint(desk)
			dashboard.push_live_update()
			desk.settle()
			helpers.assert_eq(desk.manifest_reads, 1)
			desk.revision, desk.manifest = 2, { [DAY] = { Code = { app_time_ms = 2000 } } }
			desk.ingest()
			helpers.assert_eq(first_paint(desk).manifest[DAY].Code.app_time_ms, 2000)
			helpers.assert_eq(desk.manifest_reads, 2)
		end)
	end)

	helpers.it("warns once while the history stays incomplete and says when it returns", function()
		Desk.open(function(dashboard, desk)
			local function refresh(complete)
				desk.complete = complete
				dashboard.push_live_update()
				desk.settle()
			end
			desk.settle()
			refresh(false)
			helpers.assert_eq(#desk.logs.warn, 1)
			refresh(true)
			helpers.assert_true(Desk.logged(desk, "info", "complete again"))
			desk.revision = 2
			refresh(false)
			helpers.assert_eq(#desk.logs.warn, 2)
		end, { complete = false })
	end)

	helpers.it("publishes nothing and says so when the categories are unreadable", function()
		Desk.open(function(_, desk)
			desk.settle()
			helpers.assert_eq(#Desk.publications(desk), 0)
			helpers.assert_true(Desk.logged(desk, "warn", "categories are unreadable"))
		end, { categories = "{broken" })
	end)

	helpers.it("ignores a live refresh while no window is open", function()
		Desk.load(function(dashboard, desk)
			helpers.assert_eq(dashboard.push_live_update(), false)
			helpers.assert_eq(#desk.timers, 0)
		end)
	end)
end)

helpers.describe("apps dashboard figures: a page that is not ready", function()
	helpers.it("asks again until the page can take the figures", function()
		local probes = 0
		Desk.open(function(_, desk)
			desk.page = function(code)
				if code:sub(1, 7) ~= "typeof " then return true end
				probes = probes + 1
				return probes < 4 and "undefined" or "function"
			end
			desk.settle()
			helpers.assert_eq(#Desk.publications(desk), 1)
			helpers.assert_eq(probes, 4)
		end)
	end)

	helpers.it("gives up after a bounded number of probes and says so", function()
		local probes = 0
		Desk.open(function(dashboard, desk)
			desk.page = function() probes = probes + 1; return "undefined" end
			desk.settle()
			helpers.assert_eq(probes, 61)
			helpers.assert_true(Desk.logged(desk, "error", "readiness exhausted (manifest)"))
			helpers.assert_true(dashboard.window() ~= nil, "the window stays for a later refresh")
		end)
	end)

	helpers.it("records whether the page applied or discarded a publication", function()
		Desk.open(function(_, desk)
			desk.page = function(code)
				if code:sub(1, 7) == "typeof " then return "function" end
				return false
			end
			desk.settle()
			helpers.assert_true(Desk.logged(desk, "debug", "manifest publication obsolete"))
			helpers.assert_eq(#desk.logs.success, 1, "only the window opening succeeded")
		end)
	end)
end)
