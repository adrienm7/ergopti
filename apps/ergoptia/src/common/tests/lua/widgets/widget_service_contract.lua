--- common/tests/lua/widgets/widget_service_contract.lua

--- What the service of the desktop widgets costs and does on macOS and Linux
--- (widgets/engine/widget_service.lua), and the contract of the session of
--- their page (widget_session.lua). Windows tests its own twins.
local Json = require("core.text.engine.json")
local Host = require("widgets.engine.widget_host")

local HEADER = "ergopti-widgets\t1\t0\t0\t1\n"
local WIDGET = "speed\tspeed\t2\t1\t7\t60\tblue\t100\t100\t0\t\t1\t0\t12\t12\n"
local Service = require("widgets.engine.widget_service")
local Session = require("widgets.engine.widget_session")
local WidgetMenu = require("widgets.engine.widget_menu")

--- A computer whose widgets are the ones of a file.
local function computer(text)
	local world = { ports = 0, shown = {}, file = text, copy = nil, written = nil, refuses = nil, screens = nil, changes = 0, is_on = true }
	Service._reset()
	Service.bind({
		read = function() return world.file end,
		write = function(written)
			if world.refuses == "write" and written == "" then return false end
			world.written, world.file = written, written
			return true
		end,
		keep_copy = function(kept)
			world.copy = kept
			return world.refuses ~= "copy"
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
				is_on = function() return world.is_on end,
				enable = function() world.is_on = true end,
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
			helpers.assert_eq(Service.FILE, require("widgets.engine.widget_board").kept_as() .. ".txt")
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
			local opened, target = 0, nil
			local function open(on)
				opened, target = opened + 1, on
				return true
			end
			local toggle, lock = Session.toggler(open, "hidden"), Session.toggler(open, "locked")
			computer(nil)
			helpers.assert_eq(toggle(), true)
			helpers.assert_eq(opened, 1)
			helpers.assert_eq(target, "gallery", "there is one to add")
			computer(HEADER .. WIDGET)
			Service.restore()
			helpers.assert_eq(toggle(), true)
			helpers.assert_eq(Service.is_visible(), false)
			helpers.assert_eq(toggle(), true)
			helpers.assert_eq(Service.is_visible(), true)
			helpers.assert_eq(opened, 1)
			helpers.assert_eq(Service.is_locked(), false)
			helpers.assert_eq(lock(), true)
			helpers.assert_eq(Service.is_locked(), true)
			helpers.assert_eq(Service.is_visible(), true)
		end)
	end)
end

local function resets(helpers)
	local it = tester(helpers)
	helpers.describe("the reset of the desktop widgets", function()
		--- What one request to the widgets' part of a reset settles with.
		local function settle(port, mode)
			local outcome = nil
			local function done(settled) outcome = settled end
			if mode then port(mode, done) else port(done) end
			return outcome
		end

		it("leaves no widget after a reset, and keeps a copy", function()
			local world = computer(HEADER .. WIDGET)
			Service.restore()
			local part = Service.scope_participant()
			helpers.assert_eq(settle(part.apply, "recommended"), true)
			helpers.assert_eq(next(world.shown), nil, "its window is gone at once")
			helpers.assert_eq(Service.has_widgets(), false)
			helpers.assert_true(not world.file:find("speed", 1, true))
			helpers.assert_eq(world.copy, HEADER .. WIDGET)
			helpers.assert_eq(settle(part.revert), true, "a reset refused elsewhere brings them back")
			helpers.assert_true(world.shown[1] ~= nil and Service.is_visible())
			helpers.assert_eq(world.file, HEADER .. WIDGET)
			helpers.assert_eq(settle(part.apply, "clear"), true)
			part.release()
			helpers.assert_eq(Service.has_widgets(), false)
		end)

		it("resets the widgets of a file nothing opened, and loads nothing for it", function()
			local world = computer(HEADER .. WIDGET)
			helpers.assert_eq(settle(Service.scope_participant().apply, "clear"), true)
			helpers.assert_eq(world.file, "")
			helpers.assert_eq(world.ports, 0)
			world = computer(nil)
			helpers.assert_eq(settle(Service.scope_participant().apply, "clear"), true)
			helpers.assert_eq(world.copy, nil, "a user without a widget has no file more")
			helpers.assert_eq(world.written, nil)
		end)

		it("refuses the reset it cannot carry out, and the widgets stay", function()
			for _, refused in ipairs({ "copy", "write" }) do
				local world = computer(HEADER .. WIDGET)
				world.refuses = refused
				local part = Service.scope_participant()
				helpers.assert_eq(settle(part.apply, "clear"), false, refused)
				helpers.assert_eq(world.file, HEADER .. WIDGET, refused)
				helpers.assert_eq(part.pending(), false, refused)
			end
		end)

		it("is bound once", function()
			computer(nil)
			helpers.assert_eq(pcall(Service.bind, {}), false)
		end)
	end)
end

--- Clicks the row of a menu that has this text.
local function click(rows, title)
	for _, row in ipairs(rows) do
		if row.title == title then return row.fn() end
	end
	error("no row says " .. title)
end

--- The menus are drawn by the real renderer of the system, from the shared manifest.
local function menus(helpers, renderer, text)
	local it = tester(helpers)
	helpers.describe("the menus of the desktop widgets", function()
		local function window()
			local seen = { asked = {} }
			local function open(target)
				seen.asked[#seen.asked + 1] = target
				return true
			end
			seen.open, seen.toggle, seen.lock = open, Session.toggler(open, "hidden"), Session.toggler(open, "locked")
			return seen
		end

		--- macOS and Linux do not name the rows of a branch alike.
		local function entry_rows(seen)
			local row = assert(WidgetMenu.entry(renderer, WidgetMenu.build(seen)))
			return assert(row.menu or row.submenu)
		end

		it("adds a widget from the first row of the entry, and opens the settings apart", function()
			computer(nil)
			local seen = window()
			local rows = entry_rows(seen)
			helpers.assert_eq(rows[1].title, text("menu.widgets.add"))
			rows[1].fn()
			click(rows, text("menu.widgets.settings"))
			click(rows, text("menu.widgets.show"))
			click(rows, text("widgets.locked"))
			helpers.assert_eq(table.concat(seen.asked, " "), "gallery settings gallery gallery")
		end)

		it("ticks what is shown and what is locked", function()
			computer(HEADER .. WIDGET)
			Service.restore()
			local seen = window()
			click(entry_rows(seen), text("widgets.locked"))
			local ticks = {}
			for _, row in ipairs(entry_rows(seen)) do
				if row.checked then ticks[#ticks + 1] = row.title end
			end
			helpers.assert_eq(table.concat(ticks, ", "), text("menu.widgets.show") .. ", " .. text("widgets.locked"))
		end)

		it("settles, adds, hides, locks and removes from a right click", function()
			local world = computer(HEADER .. WIDGET)
			Service.restore()
			local seen = window()
			local function choose(key) click(WidgetMenu.of_widget(renderer, WidgetMenu.build(seen, 1)), text(key)) end
			choose("menu.widgets.this_settings")
			choose("menu.widgets.add_another")
			helpers.assert_eq(table.concat(seen.asked, " "), "1 gallery")
			choose("widgets.locked")
			helpers.assert_eq(Service.is_locked(), true)
			choose("widgets.hide_all")
			helpers.assert_eq(Service.is_visible(), false)
			choose("menu.widgets.remove_this")
			helpers.assert_eq(Service.has_widgets(), false)
			helpers.assert_eq(next(world.shown), nil)
		end)
	end)
end

--- Sends an action of the page, as the page does.
local function ask(session, action, more)
	local message = { session = session.token, action = action }
	for name, value in pairs(more or {}) do message[name] = value end
	local reply, is_closed = session:handle(message)
	return reply and Json.decode(reply.state) or nil, is_closed
end

local function session_of_the_page(helpers)
	local it = tester(helpers)
	helpers.describe("the session of the page of the desktop widgets", function()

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

		it("turns the statistics on in one press, and the widget lives at once", function()
			local world = computer(HEADER .. WIDGET)
			world.is_on = false
			local session = Session.new(function() end)
			helpers.assert_eq(Json.decode(session:handle("ready").state).state, "off")
			helpers.assert_eq(ask(session, "enable").state, "loading")
			helpers.assert_eq(world.is_on, true)
		end)

		it("goes where it was asked to, once for each time", function()
			computer(HEADER .. WIDGET)
			local opened = {}
			local open = Session.opener({ open = function(_, make) opened[#opened + 1] = make() return true end, send = function() end })
			open("gallery")
			local first = opened[1].session:handle("ready")
			helpers.assert_eq(first.target, "gallery")
			open()
			helpers.assert_eq(opened[2].session:handle("ready").aim, first.aim, "a named action moves nothing")
			helpers.assert_eq(opened[2].session:handle("ready").target, "", "nor in a page just opened")
			open("1")
			helpers.assert_eq(opened[3].session:handle("ready").aim, first.aim + 1)
			helpers.assert_eq(opened[3].session:handle("ready").target, "1")
			for _, owner in ipairs(opened) do owner.session:close() end
		end)
	end)
end

local function end_of_the_page(helpers)
	local it = tester(helpers)
	helpers.describe("what the page of the desktop widgets cannot do", function()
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

--- @param helpers table
--- @param renderer table The manifest renderer of the system.
--- @param text function text(key) -> what the system shows for it.
return function(helpers, renderer, text)
	service(helpers)
	resets(helpers)
	menus(helpers, renderer, text)
	session_of_the_page(helpers)
	end_of_the_page(helpers)
end
