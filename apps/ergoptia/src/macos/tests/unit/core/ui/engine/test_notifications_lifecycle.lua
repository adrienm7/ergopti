--- tests/unit/core/ui/engine/test_notifications_lifecycle.lua

--- ==============================================================================
--- MODULE: Notification Content, Ownership and Clicks
--- DESCRIPTION:
--- What a notice shows for each kind, how long it is kept alive for its click,
--- what the click does, and what each native refusal answers. A notice that is
--- collected before the click does nothing, and one whose failure is logged as an
--- error would ask for another notice: both are asserted through the native calls
--- and the level of each log line.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.ui.window_ports")
local Identifiers = require("core.text.engine.identifiers")

local OWNERS = { "hs", "tests.stubs.hs", "core.ui.engine.notifications", "core.logger.engine.logger",
	"core.events.timer_scheduler", "platform.focus.running_application", "platform.focus.application_notifier",
	"core.timing.engine.timings", "core.fs.engine.paths" }
local LOGO = "tray/data/ergopti_tray.png"





-- ==========================
-- ==========================
-- ======= 1/ Fixture =======
-- ==========================
-- ==========================

--- Loads the real module over recorded ports.
--- @param ports table { create?, send?, after?, cancel?, launcher?, current?, focus?, image?, print? }
--- @param callback function Receives the module and the record.
local function with_notifications(ports, callback)
	return helpers.with_stub_scope(OWNERS, function()
		local record, event = Ports.start_record({ notices = {}, timers = {}, cancels = {}, images = {} })
		package.loaded["platform.focus.running_application"] = {
			by_bundle_id = function(bundle)
				event("launcher " .. bundle)
				return ports.launcher and ports.launcher(event) or nil
			end,
			current = function()
				event("current")
				return ports.current and ports.current(event) or nil
			end,
		}
		package.loaded["platform.focus.application_notifier"] = { new = function(click, properties)
			if ports.create then return ports.create(click, properties) end
			local notice = { click = click, properties = properties, sent = 0 }
			function notice:send()
				self.sent = self.sent + 1
				if ports.send then return ports.send(self) end
				return self
			end
			record.notices[#record.notices + 1] = notice
			return notice
		end }
		package.loaded["core.events.timer_scheduler"] = {
			after = ports.after or function(seconds, work)
				local timer = { seconds = seconds, work = work }
				record.timers[#record.timers + 1] = timer
				return timer, true
			end,
			cancel = function(timer)
				record.cancels[#record.cancels + 1] = timer or "no timer"
				if ports.cancel then return ports.cancel(timer) end
				return true
			end,
		}
		local module = helpers.load_with_stubs("core.ui.engine.notifications", {
			focus = ports.focus or function() event("focus") end,
			image = { imageFromPath = function(path)
				record.images[#record.images + 1] = path
				if ports.image then return ports.image(#record.images) end
				return "logo"
			end },
			console = { printStyledtext = function(text)
				record.printed = text
				if ports.print then return ports.print() end
			end },
		})
		return callback(module, record)
	end)
end

local levels = Ports.levels

local function acting(name, answer)
	return function(event)
		return { activate = function(_, all) event(name .. " " .. tostring(all)); return answer end }
	end
end





-- ==========================
-- ==========================
-- ======= 2/ Content =======
-- ==========================
-- ==========================

helpers.describe("notifications.notify content", function()
	local CASES = {
		{ { "Only text" }, title = "", body = "Only text", shape = "(default): title 0 byte(s), body 9 byte(s)" },
		{ { 42 }, title = "", body = "42", shape = "(default): title 0 byte(s), body 2 byte(s)" },
		{ { "Title", "Body" }, title = "Title", body = "Body", shape = "(default): title 5 byte(s), body 4 byte(s)" },
		{ { 1, false }, title = "1", body = "false", shape = "(default): title 1 byte(s), body 5 byte(s)" },
		{ { "Title", "Body", "success" }, title = "✅ Title", body = "Body",
			shape = "(success): title 9 byte(s), body 4 byte(s)" },
		{ { "Title", "Body", "error" }, title = "❌ Title", body = "Body",
			shape = "(error): title 9 byte(s), body 4 byte(s)" },
		{ { "Title", "Body", "warning" }, title = "⚠️ Title", body = "Body",
			shape = "(warning): title 12 byte(s), body 4 byte(s)" },
		{ { "Title", "Body", "info" }, title = "ℹ️ Title", body = "Body",
			shape = "(info): title 12 byte(s), body 4 byte(s)" },
		{ { "Text", nil, "info" }, title = "ℹ️ ", body = "Text", shape = "(info): title 7 byte(s), body 4 byte(s)" },
		{ { "Title", "Body", "other" }, title = "Title", body = "Body",
			shape = "(other): title 5 byte(s), body 4 byte(s)" },
	}
	for index, case in ipairs(CASES) do
		helpers.it("shows its title, body, logo and duration, case " .. index, function()
			with_notifications({}, function(Notifications, record)
				local results = table.pack(Notifications.notify(case[1][1], case[1][2], case[1][3]))
				helpers.assert_eq({ results.n, results[1] }, { 1, true })
				helpers.assert_eq(#record.notices, 1)
				helpers.assert_eq(record.notices[1].properties, { title = case.title, informativeText = case.body,
					contentImage = "logo", withdrawAfter = 5 })
				helpers.assert_eq(record.notices[1].sent, 1)
				helpers.assert_eq(record.timers[1].seconds, 5, "kept for as long as it stays up")
				helpers.assert_eq(record.logs, { { "info", "notifications",
					"Notification dispatched " .. case.shape .. "." } })
			end)
		end)
	end

	helpers.it("reads the logo once, again while it cannot be read, and never without a path", function()
		with_notifications({}, function(Notifications, record)
			Notifications.notify("a")
			Notifications.notify("b")
			helpers.assert_eq(record.images, { helpers.shared(LOGO) })
			helpers.assert_eq(record.notices[2].properties.contentImage, "logo")
		end)
		for _, unreadable in ipairs({ function() return nil end, function() error("no image", 0) end }) do
			with_notifications({ image = function(count) if count == 1 then return unreadable() end; return "late" end },
				function(Notifications, record)
					helpers.assert_eq((Notifications.notify("a")), true)
					helpers.assert_eq(record.notices[1].properties.contentImage, nil)
					Notifications.notify("b")
					helpers.assert_eq(record.notices[2].properties.contentImage, "late")
				end)
		end
	end)
end)

helpers.describe("notifications without a logo path", function()
	helpers.it("still sends the notice, without asking for an image", function()
		for _, shared in ipairs({ function() return nil end, function() error("no shared tree", 0) end }) do
			helpers.with_fresh_modules({ "core.fs.engine.paths", "core.ui.engine.notifications",
				"platform.focus.application_notifier", "core.timing.engine.timings" }, function()
				helpers.provide_timings()
				local previous = _G.hs
				local images, properties = 0, nil
				_G.hs = setmetatable({ image = { imageFromPath = function() images = images + 1; return "logo" end } },
					{ __index = previous })
				package.loaded["core.fs.engine.paths"] = { shared = shared }
				package.loaded["platform.focus.application_notifier"] = { new = function(_, given)
					properties = given
					return { send = function(self) return self end }
				end }
				local ok, sent = pcall(function() return (require("core.ui.engine.notifications").notify("a")) end)
				_G.hs = previous
				helpers.assert_eq({ ok, sent }, { true, true })
				helpers.assert_eq(images, 0)
				helpers.assert_eq(properties.contentImage, nil)
			end)
		end
	end)
end)





-- ===========================
-- ===========================
-- ======= 3/ Refusals =======
-- ===========================
-- ===========================

helpers.describe("notifications.notify refusals", function()
	helpers.it("answers why, without any native call, for a request that cannot be shown", function()
		with_notifications({}, function(Notifications, record)
			helpers.assert_eq({ Notifications.notify(nil, "body") }, { false, "notification title is required" })
			helpers.assert_eq({ Notifications.notify("t", nil, nil, "open") },
				{ false, "notification click action must be a function" })
			helpers.assert_eq({ #record.notices, #record.timers, #record.logs }, { 0, 0, 0 })
		end)
	end)

	--- One refusal: its answer is the logged warning, never an error, which
	--- would ask for another notice and recurse.
	local function refused(ports, detail, timers)
		with_notifications(ports, function(Notifications, record)
			helpers.assert_eq({ Notifications.notify("t") }, { false, detail })
			helpers.assert_eq(record.logs, { { "warn", "notifications", detail .. "." } })
			helpers.assert_eq(#record.timers, timers)
		end)
	end

	helpers.it("answers a constructor that gives nothing", function()
		refused({ create = function() return nil end }, "Notification construction failed: nil", 0)
		refused({ create = function() return false end }, "Notification construction failed: false", 0)
		with_notifications({ create = function() error("no center", 0) end }, function(Notifications, record)
			local sent, detail = Notifications.notify("t")
			helpers.assert_eq({ sent, detail:match("^[^\n]+") }, { false, "Notification construction failed: no center" })
			helpers.assert_eq({ levels(record), #record.timers }, { { "warn" }, 0 })
		end)
	end)

	helpers.it("answers a notice that cannot be sent", function()
		refused({ create = function() return { send = "send" } end }, "Notification object has no send capability", 0)
		refused({ create = function()
			return setmetatable({}, { __index = function() error("gone", 0) end })
		end }, "Notification object has no send capability", 0)
	end)

	helpers.it("answers a send that did not return its own notice", function()
		refused({ send = function() return nil end }, "Notification send failed: nil", 1)
		refused({ send = function() return "sent" end }, "Notification send failed: sent", 1)
		with_notifications({ send = function() error("refused", 0) end }, function(Notifications, record)
			local sent, detail = Notifications.notify("t")
			helpers.assert_eq(sent, false)
			helpers.assert_eq(detail:match("^[^\n]+"), "Notification send failed: refused")
			helpers.assert_eq(levels(record), { "warn" })
		end)
	end)

	helpers.it("sends nothing that no deadline would release", function()
		for _, committed in ipairs({ false, 1 }) do
			with_notifications({ after = function() return {}, committed end }, function(Notifications, record)
				helpers.assert_eq({ Notifications.notify("t") },
					{ false, "Notification retention deadline did not commit" })
				helpers.assert_eq(record.notices[1].sent, 0)
				helpers.assert_eq(levels(record), { "warn" })
				record.notices[1].click()
				helpers.assert_eq(record.events, {}, "a click on it does nothing")
			end)
		end
	end)
end)





-- =========================
-- =========================
-- ======= 4/ Clicks =======
-- =========================
-- =========================

local LAUNCHER = "launcher " .. Identifiers.bundle_ids.launcher

helpers.describe("notification clicks", function()
	helpers.it("brings the launcher to the front, once, and releases its deadline", function()
		with_notifications({ launcher = acting("launcher activated", true), current = acting("current activated", true) },
			function(Notifications, record)
				Notifications.notify("t")
				record.logs = {}
				record.notices[1].click()
				record.notices[1].click()
				helpers.assert_eq(record.events, { "focus", LAUNCHER, "launcher activated true" })
				helpers.assert_eq(record.cancels, { record.timers[1] })
				helpers.assert_eq(record.logs, {})
			end)
	end)

	helpers.it("falls back to this process, and accepts that none can be activated", function()
		with_notifications({ current = acting("current activated", true) }, function(Notifications, record)
			Notifications.notify("t")
			record.notices[1].click()
			helpers.assert_eq(record.events, { "focus", LAUNCHER, "current", "current activated true" })
		end)
		for _, current in ipairs({ function() return nil end, function() return { activate = true } end }) do
			with_notifications({ current = current }, function(Notifications, record)
				Notifications.notify("t")
				record.notices[1].click()
				helpers.assert_eq(record.events, { "focus", LAUNCHER, "current" })
				helpers.assert_eq(levels(record), { "info" }, "no application to activate is not a failure")
			end)
		end
	end)

	helpers.it("warns when a step refuses or raises, and still runs the next one", function()
		with_notifications({ focus = function() return false end, launcher = acting("activated", false) },
			function(Notifications, record)
				Notifications.notify("t")
				record.logs = {}
				record.notices[1].click()
				helpers.assert_eq(record.logs, {
					{ "warn", "notifications", "Notification click global focus failed: false." },
					{ "warn", "notifications", "Notification click application activation failed: false." },
				})
			end)
		with_notifications({}, function(Notifications, record)
			Notifications.notify("t", nil, nil, function() error("no settings", 0) end)
			record.logs = {}
			record.notices[1].click()
			helpers.assert_eq(levels(record), { "warn" })
			helpers.assert_eq(record.logs[1][3]:match("^[^\n]+"), "Notification click action failed: no settings")
			helpers.assert_eq(record.events, {}, "a supplied action replaces the focus even when it fails")
		end)
	end)
end)

helpers.describe("notification clicks around their deadline", function()
	helpers.it("skips a missing native focus", function()
		with_notifications({ focus = true, launcher = acting("activated", true) }, function(Notifications, record)
			Notifications.notify("t")
			record.notices[1].click()
			helpers.assert_eq(record.events, { LAUNCHER, "activated true" })
			helpers.assert_eq(levels(record), { "info" })
		end)
	end)

	helpers.it("ignores a click delivered before the notice is sent or after its deadline", function()
		local early
		with_notifications({ create = function(click)
			click()
			early = click
			return { send = function(self) return self end }
		end }, function(Notifications, record)
			helpers.assert_eq((Notifications.notify("t")), true)
			helpers.assert_eq(record.events, {})
			record.timers[1].work()
			early()
			helpers.assert_eq(record.events, {})
			helpers.assert_eq(#record.cancels, 0)
		end)
	end)

	helpers.it("keeps two notices apart", function()
		with_notifications({}, function(Notifications, record)
			local clicked = {}
			Notifications.notify("a", nil, nil, function() clicked[#clicked + 1] = "a" end)
			Notifications.notify("b", nil, nil, function() clicked[#clicked + 1] = "b" end)
			record.timers[1].work()
			record.notices[1].click()
			record.notices[2].click()
			helpers.assert_eq(clicked, { "b" })
			helpers.assert_eq(record.cancels, { record.timers[2] })
		end)
	end)

	helpers.it("runs the click although its deadline cannot be cancelled, and says so", function()
		for _, cancel in ipairs({ function() return false end, function() return "pending" end,
			function() error("stop refused", 0) end }) do
			with_notifications({ cancel = cancel }, function(Notifications, record)
				local clicks = 0
				Notifications.notify("t", nil, nil, function() clicks = clicks + 1 end)
				record.logs = {}
				record.notices[1].click()
				helpers.assert_eq(clicks, 1)
				helpers.assert_eq(levels(record), { "warn" })
			end)
		end
	end)

	helpers.it("handles a click that arrives while the deadline is being armed", function()
		local record_ref
		with_notifications({ after = function(_, work)
			record_ref.notices[1].click()
			return { work = work }, false
		end }, function(Notifications, record)
			record_ref = record
			local clicks = 0
			helpers.assert_eq((Notifications.notify("t", nil, nil, function() clicks = clicks + 1 end)), false)
			helpers.assert_eq(clicks, 1)
			helpers.assert_eq(#record.cancels, 0, "it has no deadline to cancel yet")
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 5/ Debug Console =======
-- ================================
-- ================================

helpers.describe("notifications.debugLog", function()
	--- Runs a callback with a fixed clock.
	local function at_fixed_time(callback)
		local real_date = os.date
		os.date = function(format) return "<" .. tostring(format) .. ">" end
		local ok, err = pcall(callback)
		os.date = real_date
		if not ok then error(err, 0) end
	end

	helpers.it("prints nothing until DEBUG is on, then every argument with its time", function()
		with_notifications({}, function(Notifications, record)
			helpers.assert_eq(Notifications.DEBUG, false)
			at_fixed_time(function()
				Notifications.debugLog("hidden")
				helpers.assert_eq(record.printed, nil)
				Notifications.DEBUG = true
				Notifications.debugLog("a", nil, 3, nil)
				local name, rest = tostring(record.printed):match("^%[(.-)%] (.*)$")
				local known = false
				for _, product in pairs(Identifiers.product_names) do known = known or product == name end
				helpers.assert_true(known, "the line starts with a name of the product manifest: " .. tostring(name))
				helpers.assert_eq(rest, "<%H:%M:%S> a nil 3 nil")
				helpers.assert_eq(record.logs, {})
			end)
		end)
	end)

	helpers.it("warns when the console refuses", function()
		with_notifications({ print = function() error("no console", 0) end }, function(Notifications, record)
			Notifications.DEBUG = true
			Notifications.debugLog("a")
			helpers.assert_eq(levels(record), { "warn" })
		end)
	end)
end)

return true
