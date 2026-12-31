--- tests/unit/core/ui/webview/test_session_window.lua

--- ==============================================================================
--- MODULE: Session Window
--- DESCRIPTION:
--- One shared session per page, bound to the manager's exact page epoch: what
--- opens a session, which messages reach it and what closes it.
--- ==============================================================================

local h = require("tests.helpers")
local SessionWindow = h.load_module("core.ui.ui.session_window")
local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")

local MANAGER = "core.ui.ui.webview_manager"

--- Runs a case over a scripted page manager and a recording logger.
--- @param body function Receives (window, world).
local function with_window(body)
	local held = package.loaded[MANAGER]
	local levels = { "start", "success", "info", "warn", "error" }
	local held_log = {}
	local world = { epoch = nil, next_epoch = 7, shows = 0, scripts = {}, logs = {}, sessions = {} }
	world.manager = {
		current_epoch = function(app)
			h.assert_eq(app, "palette_app")
			return world.epoch
		end,
		show = function(app)
			h.assert_eq(app, "palette_app")
			world.shows = world.shows + 1
			if world.on_show then return world.on_show() end
			world.epoch = world.epoch or world.next_epoch
			return true
		end,
		eval_js = function(app, script)
			h.assert_eq(app, "palette_app")
			world.scripts[#world.scripts + 1] = script
		end,
	}
	--- A new owner whose session records what it is given.
	function world.create()
		local owner = { seen = {}, closed = 0 }
		owner.session = {
			handle = function(_, payload)
				owner.seen[#owner.seen + 1] = payload
				if world.on_handle then return world.on_handle(payload) end
			end,
			close = function() owner.closed = owner.closed + 1 end,
		}
		world.sessions[#world.sessions + 1] = owner
		return owner
	end
	for _, level in ipairs(levels) do
		held_log[level] = Logger[level]
		Logger[level] = function() world.logs[#world.logs + 1] = level end
	end
	package.loaded[MANAGER] = world.manager
	local window = SessionWindow.new({ app_id = "palette_app", name = "palette", receive = "onState" })
	local ok, failure = pcall(body, window, world)
	package.loaded[MANAGER] = held
	for _, level in ipairs(levels) do Logger[level] = held_log[level] end
	if not ok then error(failure, 0) end
end

h.describe("session window: opening", function()
	h.it("opens one session and binds it to the page epoch", function()
		with_window(function(window, world)
			h.assert_eq(window:is_open(), false)
			local open_during_show
			world.on_show = function()
				open_during_show = window:is_open()
				world.epoch = 7
				return true
			end
			h.assert_eq(window:open(world.create), true)
			h.assert_eq(open_during_show, true, "a page being created counts as open")
			h.assert_eq(window:is_open(), true)
			h.assert_eq(#world.sessions, 1)
			h.assert_eq(world.sessions[1].epoch, 7)
			h.assert_eq(world.sessions[1].closed, 0)
			h.assert_eq(world.logs, { "start", "success" })
			world.epoch = 8
			h.assert_eq(window:is_open(), false, "another page is not this session")
		end)
	end)

	h.it("brings an open window forward with the session it holds", function()
		with_window(function(window, world)
			window:open(world.create)
			world.on_show = function() return true end
			h.assert_eq(window:open(world.create), true)
			h.assert_eq(world.shows, 2)
			h.assert_eq(#world.sessions, 1, "no second session")
			world.on_show = function() return nil end
			h.assert_eq(window:open(world.create), false, "a refused show is reported")
			h.assert_eq(world.sessions[1].closed, 0, "and keeps the session")
		end)
	end)

	h.it("refuses a second open while the first is still creating its view", function()
		with_window(function(window, world)
			local nested
			world.on_show = function()
				nested = window:open(world.create)
				world.epoch = 7
				return true
			end
			h.assert_eq(window:open(world.create), true)
			h.assert_eq(nested, false)
			h.assert_eq(#world.sessions, 1)
			h.assert_eq(world.shows, 1)
		end)
	end)

	h.it("closes the session of a replaced page before opening a new one", function()
		with_window(function(window, world)
			window:open(world.create)
			world.epoch, world.next_epoch = nil, 9
			h.assert_eq(window:open(world.create), true)
			h.assert_eq(#world.sessions, 2)
			h.assert_eq(world.sessions[1].closed, 1)
			h.assert_eq(world.sessions[2].closed, 0)
			h.assert_eq(world.sessions[2].epoch, 9)
		end)
	end)
end)

h.describe("session window: opening (2)", function()
	h.it("closes the new session when the window cannot open", function()
		local refusals = {
			raises = function() error("no display") end,
			answers_false = function() return false end,
			answers_something_else = function() return "yes" end,
			has_no_epoch = function() return true end,
		}
		for name, on_show in pairs(refusals) do
			with_window(function(window, world)
				world.on_show = on_show
				if name ~= "has_no_epoch" then world.epoch = 3 end
				h.assert_eq(window:open(world.create), false, name)
				h.assert_eq(world.sessions[1].closed, 1, name)
				h.assert_eq(window:is_open(), false, name)
				h.assert_nil(window.active, name)
				h.assert_eq(world.logs, { "start", "error" }, name)
			end)
		end
	end)

	h.it("gives the session to the first epoch that speaks during show", function()
		with_window(function(window, world)
			world.on_show = function()
				world.epoch = 4
				window:on_message("early", { epoch = 4 })
				world.epoch = 5
				return true
			end
			h.assert_eq(window:open(world.create), true)
			h.assert_eq(world.sessions[1].seen, { "early" })
			h.assert_eq(world.sessions[1].epoch, 4, "show does not rebind a session that spoke")
		end)
	end)

	h.it("reports a session closed while its window was opening", function()
		with_window(function(window, world)
			world.on_show = function()
				world.epoch = 4
				window:on_message("early", { epoch = 4 })
				window:on_window_closed(4)
				return true
			end
			h.assert_eq(window:open(world.create), false)
			h.assert_eq(world.sessions[1].closed, 1)
			h.assert_eq(world.logs, { "start" })
		end)
	end)
end)

--- Opens a window over epoch 7 and clears what opening recorded.
local function opened(body)
	with_window(function(window, world)
		window:open(world.create)
		world.logs = {}
		body(window, world, world.sessions[1])
	end)
end

h.describe("session window: messages", function()
	h.it("ignores a message that is not from the owned current page", function()
		opened(function(window, world, owner)
			world.on_handle = function() return { a = 1 } end
			window:on_message("no context", nil)
			window:on_message("no epoch", {})
			window:on_message("old page", { epoch = 6 })
			world.epoch = 8
			window:on_message("replaced manager page", { epoch = 7 })
			window:on_message("another page", { epoch = 8 })
			h.assert_eq(owner.seen, {})
			h.assert_eq(world.scripts, {})
		end)
	end)

	h.it("ignores a message without a session", function()
		with_window(function(window, world)
			world.epoch = 7
			h.assert_nil(window:on_message("nobody", { epoch = 7 }))
			h.assert_eq(world.scripts, {})
		end)
	end)

	h.it("hands the page the state its session replies", function()
		opened(function(window, world, owner)
			world.on_handle = function() return { a = 1 } end
			window:on_message("ready", { epoch = 7 })
			h.assert_eq(owner.seen, { "ready" })
			h.assert_eq(world.scripts, { "if(window.onState)window.onState(" .. Json.encode({ a = 1 }) .. ")" })
			world.on_handle = function() return "not a state" end
			window:on_message("pick", { epoch = 7 })
			h.assert_eq(#world.scripts, 1, "only a table is a state")
		end)
	end)

	h.it("drops the reply when handling replaced the page or the session", function()
		for name, replace in pairs({
			page = function(_, world) world.epoch = 8 end,
			session = function(window) window:reset() end,
		}) do
			opened(function(window, world, owner)
				local closes = 0
				world.on_handle = function()
					replace(window, world)
					return { a = 1 }, true
				end
				window:on_message("pick", { epoch = 7, close_owned_window = function() closes = closes + 1; return true end })
				h.assert_eq(#owner.seen, 1, name)
				h.assert_eq(world.scripts, {}, name)
				h.assert_eq(closes, 0, name)
				h.assert_eq(owner.closed, 0, name)
			end)
		end
	end)

	h.it("closes the window its session asks to close, and keeps it on a refusal", function()
		opened(function(window, world, owner)
			world.on_handle = function() return { a = 1 }, true end
			window:on_message("close", { epoch = 7 })
			window:on_message("close", { epoch = 7, close_owned_window = function() return false end })
			window:on_message("close", { epoch = 7, close_owned_window = function() return "no" end })
			h.assert_eq(owner.closed, 0)
			h.assert_eq(window:is_open(), true)
			h.assert_eq(world.logs, { "warn", "warn", "warn" })
			h.assert_eq(world.scripts, {}, "a closing page receives no state")
			window:on_message("close", { epoch = 7, close_owned_window = function() return true end })
			h.assert_eq(owner.closed, 1)
			h.assert_eq(window:is_open(), false)
			h.assert_eq(world.logs[4], "info")
		end)
	end)
end)

h.describe("session window: messages (2)", function()
	h.it("sends a later state only to the session that still owns the page", function()
		opened(function(window, world, owner)
			window:send({}, { a = 1 })
			h.assert_eq(world.scripts, {})
			window:send(owner, { b = true })
			h.assert_eq(world.scripts, { "if(window.onState)window.onState(" .. Json.encode({ b = true }) .. ")" })
			h.assert_eq(pcall(window.send, window, owner, function() end), false, "an unencodable state fails")
			h.assert_eq(#world.scripts, 1)
		end)
	end)

	h.it("retires only the session of the closed page", function()
		opened(function(window, _, owner)
			window:on_window_closed(6)
			h.assert_eq(owner.closed, 0)
			window:on_window_closed(7)
			h.assert_eq(owner.closed, 1)
			window:on_window_closed(7)
			h.assert_eq(owner.closed, 1, "retired once")
		end)
	end)

	h.it("revokes a replaced session without touching its replacement", function()
		opened(function(window, world, owner)
			local replaced = world.create()
			window:retire(replaced)
			h.assert_eq(replaced.closed, 0)
			h.assert_eq(owner.closed, 0)
			h.assert_eq(window:is_open(), true)
		end)
	end)

	h.it("forgets a session without closing it on reset", function()
		opened(function(window, _, owner)
			window:reset()
			h.assert_eq(window:is_open(), false)
			h.assert_eq(owner.closed, 0)
		end)
	end)
end)

h.describe("session window: the page the manager calls", function()
	h.it("hands the page's messages, its close and its reset to the window", function()
		with_window(function(window, world)
			local page = SessionWindow.page(window, "paletteBridge")
			h.assert_eq(page.bridge_name, "paletteBridge")
			window:open(world.create)
			page.on_message({ pick = 3 }, {}, { epoch = 7 })
			page.on_message({ pick = 4 }, {}, { epoch = 6 })
			h.assert_eq(world.sessions[1].seen, { { pick = 3 } })
			page.on_window_closed(6)
			h.assert_eq(world.sessions[1].closed, 0)
			page.on_window_closed(7)
			h.assert_eq(world.sessions[1].closed, 1)
			world.epoch = nil
			window:open(world.create)
			page._reset()
			h.assert_eq({ window:is_open(), world.sessions[2].closed }, { false, 0 })
		end)
	end)
end)
