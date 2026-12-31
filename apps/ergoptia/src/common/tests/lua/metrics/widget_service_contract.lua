--- common/tests/lua/metrics/widget_service_contract.lua

--- What the service of the desktop widgets costs and does on macOS and Linux
--- (metrics/engine/view/widgets/widget_service.lua), and the contract of the session of
--- their page (widget_session.lua). Windows tests its own twins.
local Json = require("core.text.engine.json")
local Host = require("metrics.engine.view.widgets.widget_host")

local HEADER = "ergopti-widgets\t1\t0\t0\t1\n"
local WIDGET = "speed\tspeed\t2\t1\t7\t60\tblue\t100\t100\t0\t\t1\t0\t12\t12\n"
local Service = require("metrics.engine.view.widgets.widget_service")
local Session = require("metrics.engine.view.widgets.widget_session")

--- A computer whose widgets are the ones of a file.
local function computer(text)
	local world = { ports = 0, shown = {}, written = nil, screens = nil, changes = 0 }
	Service._reset()
	Service.bind({
		read = function() return text end,
		write = function(written)
			world.written = written
			return true
		end,
		timings = { ms = function() return 0 end },
		on_change = function() world.changes = world.changes + 1 end,
		ports = function()
			world.ports = world.ports + 1
			return {
				screens = function()
					if world.screens then error(world.screens) end
					return { { name = "A", zoom = 100, area = { x = 0, y = 0, w = 1000, h = 700 } } }
				end,
				show = function(id, spec) world.shown[id] = spec end,
				close = function(id) world.shown[id] = nil end,
				appearance = function() return "light" end,
				is_on = function() return true end,
				query = function() end,
				typed = function() return 1 end,
				live = function() return 0 end,
				letters = function() return {} end,
				is_shared = function() return false end,
				language = function() return "en" end,
				text = function(key) return key end,
				now_ms = function() return 0 end,
				today = function() return "2027-01-01", 5 end,
				shortcut = function(stored) return stored end,
				application = function(stored) return stored end,
			}
		end,
	})
	return world
end

--- A test that forgets the service afterwards.
local function tester(helpers)
	return function(name, run)
		helpers.it(name, function()
			local passed, failure = pcall(run)
			Host.set_texts(nil)
			Service._reset()
			if not passed then error(failure, 0) end
		end)
	end
end

local function service(helpers)
	local it = tester(helpers)
	helpers.describe("the service of the desktop widgets", function()
		it("keeps the widgets under the name every system uses", function()
			helpers.assert_eq(Service.FILE, require("metrics.engine.view.widgets.widget_board").kept_as() .. ".txt")
		end)
		it("loads nothing for a user without a widget", function()
			for _, text in ipairs({ false, "", HEADER }) do
				local world = computer(text or nil)
				helpers.assert_eq(Service.restore(), false)
				helpers.assert_eq(world.ports, 0)
				helpers.assert_eq(Service.is_needed(), false)
				helpers.assert_eq(Service.is_visible(), false)
				Service.tick()
				helpers.assert_eq(world.ports, 0, "a turn creates nothing either")
			end
		end)

		it("puts the widgets back at the start, once", function()
			local world = computer(HEADER .. WIDGET)
			helpers.assert_eq(Service.restore(), true)
			helpers.assert_eq(Service.restore(), true)
			helpers.assert_eq(world.ports, 1)
			helpers.assert_true(world.shown[1] ~= nil)
			helpers.assert_true(Service.is_needed() and Service.is_visible() and Service.has_widgets())
		end)

		it("keeps a turn that fails to itself", function()
			local world = computer(HEADER .. WIDGET)
			Service.restore()
			world.screens = "no display"
			Service.tick()
			world.screens = nil
			Service.tick()
			helpers.assert_true(Service.is_visible())
		end)

		it("shows and hides them, or opens their page when there is none", function()
			local opened = 0
			local toggle = Session.toggler(function()
				opened = opened + 1
				return true
			end)
			computer(nil)
			helpers.assert_eq(toggle(), true)
			helpers.assert_eq(opened, 1)
			computer(HEADER .. WIDGET)
			Service.restore()
			helpers.assert_eq(toggle(), true)
			helpers.assert_eq(Service.is_visible(), false)
			helpers.assert_eq(toggle(), true)
			helpers.assert_eq(Service.is_visible(), true)
			helpers.assert_eq(opened, 1)
		end)

		it("is bound once", function()
			computer(nil)
			helpers.assert_eq(pcall(Service.bind, {}), false)
		end)
	end)
end

local function session_of_the_page(helpers)
	local it = tester(helpers)
	helpers.describe("the session of the page of the desktop widgets", function()
		local function ask(session, action, more)
			local message = { session = session.token, action = action }
			for name, value in pairs(more or {}) do message[name] = value end
			local reply, is_closed = session:handle(message)
			return reply and Json.decode(reply.state) or nil, is_closed
		end

		it("answers each change with the whole state", function()
			local world = computer(nil)
			local session = Session.new(function() end)
			local first = Json.decode(session:handle("ready").state)
			helpers.assert_eq(first.session, session.token)
			helpers.assert_eq(#first.widgets, 0)
			local state = ask(session, "add", { field = "speed" })
			helpers.assert_eq(state.notice, "added")
			helpers.assert_eq(#state.widgets, 1)
			helpers.assert_true(world.shown[1] ~= nil)
			state = ask(session, "set", { id = 1, field = "hue", value = "pink" })
			helpers.assert_eq(state.widgets[1].hue, "pink")
			helpers.assert_true(world.written:find("pink", 1, true) ~= nil)
			state = ask(session, "remove", { id = 1 })
			helpers.assert_eq(state.notice, "removed")
			helpers.assert_eq(next(world.shown), nil)
		end)

		it("ignores what is not a message of its page", function()
			computer(nil)
			local session = Session.new(function() end)
			for _, payload in ipairs({ 7, "other", {}, { session = "another", action = "add", field = "speed" },
				{ session = session.token }, { session = "another", action = "cancel" } }) do
				local reply, is_closed = session:handle(payload)
				helpers.assert_eq(reply, nil)
				helpers.assert_eq(is_closed, false)
			end
			local state = ask(session, "add", { field = 12 })
			helpers.assert_eq(#state.widgets, 0)
		end)

		it("closes from the page, even before its first state, then says nothing more", function()
			computer(nil)
			local pushed = 0
			local session = Session.new(function() pushed = pushed + 1 end)
			local _, is_closed = session:handle({ session = "", action = "cancel" })
			helpers.assert_eq(is_closed, true)
			session:close()
			session:close()
			helpers.assert_eq(session:handle("ready"), nil)
			local before = pushed
			Service.tick()
			helpers.assert_eq(pushed, before)
			helpers.assert_eq(Service.is_needed(), false, "nothing runs for a page that is gone")
		end)
	end)
end

return function(helpers)
	service(helpers)
	session_of_the_page(helpers)
end
