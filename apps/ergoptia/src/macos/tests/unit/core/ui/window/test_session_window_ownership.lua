--- tests/unit/core/ui/window/test_session_window_ownership.lua

--- ==============================================================================
--- MODULE: Session Window Ownership
--- DESCRIPTION:
--- The window a shared session drives: what it asks of the factory, which page
--- messages reach the session, and who is told when it closes. A native handle
--- that refuses to go blocks the next window until it is gone, and a page that
--- was replaced can neither answer nor be answered. Every native refusal is
--- injected through the real channel adapter.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.ui.window_ports")
local Json = require("core.text.engine.json")

local OWNERS = { "core.ui.ui.session_window", "core.ui.ui.builder", "core.ui.adapters.webview_channel",
	"core.ui.adapters.webview_result", "core.logger.engine.logger", "core.fs.engine.paths" }
local APP = "fixture_page"





-- ==========================
-- ==========================
-- ======= 1/ Fixture =======
-- ==========================
-- ==========================

--- Runs a callback on one real session window over recorded native owners.
--- @param ports table { controller?, bind?, show?, focus?, geometry? } functions replacing an answer.
--- @param callback function Receives the window, the record and an owner maker.
local function with_window(ports, callback)
	return helpers.with_fresh_modules(OWNERS, function()
		local record = { logs = {}, bridges = {}, controllers = {}, views = {}, shows = {}, focuses = {} }
		local logger = Ports.logger({ "start", "success", "info", "warn", "error" }, function(level, owner, text)
			record.logs[#record.logs + 1] = { level, owner, text:match("^[^\n]+") }
		end)
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.engine.paths"] = { shared = function(path) return "/Shared/" .. path end }
		package.loaded["core.ui.ui.builder"] = {
			get_app_geometry = function(app)
				record.geometry = app
				if ports.geometry then return ports.geometry() end
				return { width = 300, height = 200 }
			end,
			get_centered_frame = function(width, height) return { x = 1, y = 2, w = width, h = height } end,
			force_focus = function(view, is_new, lifecycle)
				record.focuses[#record.focuses + 1] = { view = view, is_new = is_new, lifecycle = lifecycle }
				if ports.focus then return ports.focus() end
				return true
			end,
			show_webview = function(options)
				record.shows[#record.shows + 1] = options
				if ports.show then return ports.show(options, record) end
				local view = record.new_view()
				record.created = options.on_webview_created(view)
				return view
			end,
		}
		function record.new_view()
			local view = { scripts = {}, deletes = 0 }
			function view:delete() self.deletes = self.deletes + 1; if self.refuse then return self.refuse() end end
			function view:evaluateJavaScript(script, done)
				self.scripts[#self.scripts + 1] = script
				self.done = done
				if self.evaluate then return self.evaluate(self) end
				return self
			end
			record.views[#record.views + 1] = view
			return view
		end
		local previous = _G.hs
		_G.hs = setmetatable({ webview = { windowMasks = { titled = 1, closable = 2, resizable = 8 },
			usercontent = { new = function(name)
				record.bridges[#record.bridges + 1] = name
				if ports.controller then return ports.controller() end
				local controller = { sets = 0 }
				function controller:setCallback(work)
					self.sets, self.work = self.sets + 1, work
					if ports.bind then return ports.bind(work) end
					return self
				end
				record.controllers[#record.controllers + 1] = controller
				return controller
			end } } }, { __index = previous })
		local ok, err = xpcall(function()
			local window = require("core.ui.ui.session_window").new({ app_id = APP, bridge = "fixture_bridge",
				name = "fixture", receive = "fixtureState" })
			callback(window, record, function(extra)
				local owner = { closes = 0, session = {} }
				function owner.session:close() owner.closes = owner.closes + 1; if owner.at_close then owner.at_close() end end
				function owner.session:handle(payload)
					owner.payload, owner.handled = payload, (owner.handled or 0) + 1
					return owner.reply, owner.close_window
				end
				for key, value in pairs(extra or {}) do owner[key] = value end
				return owner
			end)
		end, debug.traceback)
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

--- Opens a window that must open, and returns its owner.
local function opened(window, make, extra)
	local owner = make(extra)
	helpers.assert_eq(window:open(function() return owner end), true)
	return owner
end

--- The log lines after the opening ones, as "level: text".
local function lines(record, from)
	local found = {}
	for index = from or 1, #record.logs do
		helpers.assert_eq(record.logs[index][2], APP, "each line names its page")
		found[#found + 1] = record.logs[index][1] .. ": " .. record.logs[index][3]
	end
	return found
end

local OPENED = { "start: Opening the fixture…", "success: The fixture window opened." }





-- ==========================
-- ==========================
-- ======= 2/ Opening =======
-- ==========================
-- ==========================

helpers.describe("session window opening", function()
	helpers.it("asks the factory for its page, centred, resizable and owned", function()
		with_window({}, function(window, record, make)
			helpers.assert_eq({ window:is_open(), window:view() }, { false, nil })
			local owner = opened(window, make)
			helpers.assert_eq(record.geometry, APP)
			helpers.assert_eq(record.bridges, { "fixture_bridge" })
			local options = record.shows[1]
			helpers.assert_eq({ options.app_id, options.assets_dir, options.style_masks, options.delete_on_close,
				options.allow_new_windows }, { APP, "/Shared/ui/fixture_page/", 11, true, false })
			helpers.assert_eq(options.frame, { x = 1, y = 2, w = 300, h = 200 })
			helpers.assert_true(rawequal(options.usercontent, record.controllers[1]))
			helpers.assert_eq({ record.created, options.is_current() }, { true, true })
			helpers.assert_eq(window:is_open(), true)
			helpers.assert_true(rawequal(window:view(), record.views[1]))
			helpers.assert_eq(owner.closes, 0)
			helpers.assert_eq(lines(record), OPENED)
		end)
	end)

	helpers.it("uses the owner's own frame when it gives one", function()
		with_window({}, function(window, record, make)
			local asked
			opened(window, make, { frame = function(geometry) asked = geometry; return { x = 9 } end })
			helpers.assert_eq(asked, { width = 300, height = 200 })
			helpers.assert_eq(record.shows[1].frame, { x = 9 })
		end)
	end)

	helpers.it("focuses the window already open with the session it holds", function()
		for _, case in ipairs({ { true, true }, { false, false }, { 1, false } }) do
			with_window({ focus = function() return case[1] end }, function(window, record, make)
				local owner = opened(window, make)
				helpers.assert_eq(window:open(function() error("no second session", 0) end), case[2])
				helpers.assert_eq(#record.shows, 1)
				local focus = record.focuses[1]
				helpers.assert_true(rawequal(focus.view, owner.view))
				helpers.assert_eq({ focus.is_new, focus.lifecycle.is_current() }, { false, true })
				window:dismiss()
				helpers.assert_eq(focus.lifecycle.is_current(), false)
			end)
		end
	end)

	helpers.it("refuses a second opening while the first has no window yet", function()
		local nested
		with_window({ show = function(options, record)
			nested = record.window:open(function() error("no second session", 0) end)
			local view = record.new_view()
			options.on_webview_created(view)
			return view
		end }, function(window, record, make)
			record.window = window
			opened(window, make)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(#record.focuses, 0)
		end)
	end)
end)

helpers.describe("session window opening refusals", function()
	helpers.it("ends the session silently for its opener when the window cannot open", function()
		local cases = {
			{ { geometry = function() return nil end }, "fixture geometry is missing", 0 },
			{ { controller = function() error("no bridge", 0) end }, "fixture bridge creation failed: no bridge", 0 },
			{ { bind = function(work) return work == nil or false end }, "fixture bridge callback was refused", 0 },
			{ { show = function() return nil end }, "nil", 1 },
			{ { show = function() return false end }, "false", 1 },
			{ { show = function() error("no window", 0) end }, "no window", 1 },
		}
		for index, case in ipairs(cases) do
			with_window(case[1], function(window, record, make)
				local told = 0
				local owner = make({ on_closed = function() told = told + 1 end })
				helpers.assert_eq(window:open(function() return owner end), false, "case " .. index)
				helpers.assert_eq({ owner.closes, told, #record.shows }, { 1, 0, case[3] })
				helpers.assert_eq({ window:is_open(), owner.controller }, { false, nil }, "the bridge is released")
				local failure = record.logs[#record.logs]
				helpers.assert_eq({ #record.logs, failure[1] }, { 3, "error" })
				local reason = failure[3]:match("^The fixture window could not open: (.*)$"):gsub("%.$", "")
				helpers.assert_eq(reason:sub(-#case[2]), case[2])
			end)
		end
	end)

	helpers.it("reports a window its session closed while it opened, without closing it twice", function()
		with_window({ show = function(options, record)
			local view = record.new_view()
			record.window:dismiss()
			record.created = options.on_webview_created(view)
			record.current = options.is_current()
			return view
		end }, function(window, record, make)
			record.window = window
			local told = 0
			local owner = make({ on_closed = function() told = told + 1 end })
			helpers.assert_eq(window:open(function() return owner end), false)
			helpers.assert_eq({ record.created, record.current }, { false, false }, "the factory is told to stop")
			helpers.assert_eq({ owner.closes, told }, { 1, 1 })
			helpers.assert_eq(record.logs[#record.logs][1], "error")
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 3/ Closing =======
-- ==========================
-- ==========================

helpers.describe("session window closing", function()
	helpers.it("ends the session before the native window, and tells its opener once", function()
		with_window({}, function(window, record, make)
			helpers.assert_eq(window:dismiss(), false, "nothing is open")
			local told, deletes_then, open_then = 0, nil, nil
			local owner = make({ on_closed = function() told = told + 1 end })
			owner.at_close = function() deletes_then, open_then = record.views[1].deletes, window:view() ~= nil end
			window:open(function() return owner end)
			helpers.assert_eq(window:dismiss(), true)
			helpers.assert_eq({ deletes_then, open_then }, { 0, false }, "authority goes first")
			helpers.assert_eq({ owner.closes, told, record.views[1].deletes }, { 1, 1, 1 })
			helpers.assert_eq({ window:is_open(), window:view(), owner.view, owner.controller }, { false, nil, nil, nil })
			helpers.assert_eq({ record.controllers[1].sets, record.controllers[1].work }, { 2, nil })
			helpers.assert_eq(lines(record, 3), { "info: The fixture window closed." })
			helpers.assert_eq({ window:dismiss(), window:close(owner) }, { false, false })
			helpers.assert_eq(owner.closes, 1)
		end)
	end)

	helpers.it("deletes nothing after a native close, which happens once", function()
		with_window({}, function(window, record, make)
			local owner = opened(window, make)
			record.shows[1].on_close()
			helpers.assert_eq({ owner.closes, record.views[1].deletes, window:is_open() }, { 1, 0, false })
			record.shows[1].on_close()
			helpers.assert_eq(owner.closes, 1)
			local successor = opened(window, make)
			record.shows[1].on_close()
			helpers.assert_eq({ window:is_open(), successor.closes }, { true, 0 }, "an old window cannot close the new one")
			helpers.assert_eq({ record.shows[1].is_current(), record.shows[2].is_current() }, { false, true })
		end)
	end)

	helpers.it("keeps a window that refuses to go, and opens none until it is gone", function()
		for _, refuse in ipairs({ function() return false end, function() error("native", 0) end }) do
			with_window({}, function(window, record, make)
				opened(window, make)
				record.views[1].refuse = refuse
				helpers.assert_eq(window:dismiss(), false)
				helpers.assert_eq(lines(record, 3), { "error: The fixture retained native close ownership." })
				helpers.assert_eq({ window:is_open(), window:view() }, { true, nil }, "still closing")
				helpers.assert_eq(window:open(function() error("not yet", 0) end), false)
				helpers.assert_eq(record.views[1].deletes, 3, "each question tried again")
				record.views[1].refuse = nil
				helpers.assert_eq(window:is_open(), false)
				opened(window, make)
				helpers.assert_eq({ #record.shows, record.views[1].deletes }, { 2, 4 })
			end)
		end
	end)

	helpers.it("settles the retained window as part of the next opening", function()
		with_window({}, function(window, record, make)
			opened(window, make)
			record.views[1].refuse = function() return false end
			window:dismiss()
			record.views[1].refuse = nil
			opened(window, make)
			helpers.assert_eq({ record.views[1].deletes, #record.shows }, { 2, 2 })
			window:dismiss()
			helpers.assert_eq(window:is_open(), false)
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 4/ Messages =======
-- ===========================
-- ===========================

helpers.describe("session window messages", function()
	helpers.it("hands the page's body to the session and its state back to the page", function()
		with_window({}, function(window, record, make)
			local owner = opened(window, make, { reply = { rows = { "é" } } })
			record.controllers[1].work({ body = { kind = "ask" } })
			helpers.assert_eq(owner.payload, { kind = "ask" })
			local script = record.views[1].scripts[1]
			local state = script:match("^if%(window%.fixtureState%)window%.fixtureState%((.*)%)$")
			helpers.assert_eq(Json.decode(state), { rows = { "é" } })
			helpers.assert_eq(window:is_open(), true)
			owner.reply = "no state"
			record.controllers[1].work("no message")
			helpers.assert_eq({ owner.handled, owner.payload, #record.views[1].scripts }, { 2, nil, 1 })
			helpers.assert_eq(lines(record), OPENED)
		end)
	end)

	helpers.it("closes instead of answering when the session says so", function()
		with_window({}, function(window, record, make)
			local owner = opened(window, make, { reply = { rows = {} }, close_window = true })
			record.controllers[1].work({ body = 1 })
			helpers.assert_eq({ window:is_open(), owner.closes, #record.views[1].scripts }, { false, 1, 0 })
		end)
	end)

	helpers.it("contains a session that raises", function()
		with_window({}, function(window, record, make)
			local owner = opened(window, make)
			owner.session.handle = function() error("bad request", 0) end
			record.controllers[1].work({ body = 1 })
			helpers.assert_eq(lines(record, 3), { "error: A fixture request failed: bad request" })
			helpers.assert_eq({ window:is_open(), #record.views[1].scripts }, { true, 0 })
		end)
	end)

	helpers.it("ignores a page that is no longer the open one", function()
		with_window({}, function(window, record, make)
			local owner = opened(window, make, { reply = {} })
			window:receive_message({ session = owner.session }, { body = 1 })
			local work = record.controllers[1].work
			window:dismiss()
			work({ body = 1 })
			helpers.assert_eq(owner.handled, nil)
			helpers.assert_eq(window:send(owner, {}), false)
		end)
	end)
end)

helpers.describe("session window states", function()
	helpers.it("sends a state only to the current owner's window", function()
		with_window({}, function(window, record, make)
			local owner = opened(window, make)
			helpers.assert_eq(window:send(owner, { 1 }), true)
			helpers.assert_eq(window:send({ view = owner.view }, { 1 }), false)
			local view = owner.view
			owner.view = nil
			helpers.assert_eq(window:send(owner, { 1 }), false)
			helpers.assert_eq({ #view.scripts, #record.logs }, { 1, 2 })
		end)
	end)

	helpers.it("reports a state that cannot be encoded or delivered", function()
		with_window({}, function(window, record, make)
			local owner = opened(window, make)
			helpers.assert_eq(window:send(owner, { work = function() end }), false)
			helpers.assert_eq(#owner.view.scripts, 0)
			for _, evaluate in ipairs({ function() return nil end, function() return {} end,
				function() error("deleted", 0) end }) do
				owner.view.evaluate = evaluate
				helpers.assert_eq(window:send(owner, {}), false)
			end
			local lost = "error: The fixture state could not reach its page."
			helpers.assert_eq(lines(record, 3), { "error: The fixture state could not be encoded.", lost, lost, lost })
		end)
	end)

	helpers.it("answers false when the delivery closed or replaced the window", function()
		with_window({}, function(window, _, make)
			local owner = opened(window, make)
			owner.view.evaluate = function(view) window:dismiss(); return view end
			helpers.assert_eq(window:send(owner, {}), false)
			owner = opened(window, make)
			owner.view.evaluate = function(view) owner.view = {}; return view end
			helpers.assert_eq(window:send(owner, {}), false)
		end)
	end)

	helpers.it("reports a page that refused its state, and only then", function()
		with_window({}, function(window, record, make)
			local owner = opened(window, make)
			window:send(owner, {})
			owner.view.done(nil, nil)
			owner.view.done(nil, { code = 0 })
			helpers.assert_eq(#record.logs, 2)
			owner.view.done(nil, { code = 4 })
			helpers.assert_eq(lines(record, 3), { "error: The fixture page refused its state." })
		end)
	end)
end)

return true
