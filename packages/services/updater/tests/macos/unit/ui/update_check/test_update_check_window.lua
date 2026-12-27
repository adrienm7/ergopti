--- tests/unit/updater/ui/update_check/test_update_check_window.lua

--- ==============================================================================
--- MODULE: Update Check Window Host (macOS)
--- DESCRIPTION:
--- One window at a time: what it is created with, how a second click reuses it,
--- which messages reach its session, how it closes, and what a refused or
--- superseded creation leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.updater.ui.update_check.update_check_fixture")

local with_host, logged = Fixture.with_host, Fixture.logged

helpers.describe("update-check window: creation", function()
	helpers.it("creates the centered window over its bridge, then checks", function()
		with_host(function(Host, world, lines)
			helpers.assert_eq(Host.open(world.ctx), true)
			local options = world.options
			helpers.assert_eq(world.geometry_asked, "update_check")
			helpers.assert_eq(world.bridge, "update_check_bridge")
			helpers.assert_eq(options.delete_on_close, true)
			helpers.assert_eq(options.allow_new_windows, false)
			helpers.assert_eq(options.frame, { w = 520, h = 610 })
			helpers.assert_eq(options.title, "update_check.window_title")
			helpers.assert_eq(options.style_masks, 48)
			helpers.assert_true(options.usercontent == world.controllers[1])
			helpers.assert_eq(options.assets_dir,
				require("core.fs.engine.paths").shared("ui/update_check") .. "/")
			helpers.assert_true(options.is_current())
			helpers.assert_eq(world.sessions[1].started, 1)
			helpers.assert_true(Host._session() == world.sessions[1])
			logged(lines, "start", { "Opening the update-check window…" })
			logged(lines, "success", { "Update-check window opened." })
			helpers.assert_eq(lines[1].tag, "update_check")
		end)
	end)

	helpers.it("defers the page's work under its own label unless one is given", function()
		with_host(function(Host, world)
			Host.open(world.ctx)
			local fn = function() end
			helpers.assert_eq(world.options.schedule_after(2, fn), "timer")
			world.options.schedule_after(3, fn, "flush")
			helpers.assert_eq({ world.deferred[1][1], world.deferred[1][3] }, { 2, "update_check.webview" })
			helpers.assert_eq(world.deferred[2][3], "flush")
			helpers.assert_true(world.deferred[1][2] == fn)
		end)
	end)

	helpers.it("needs the menu session's channel owner", function()
		with_host(function(Host, world, lines)
			for _, ctx in ipairs({ false, "ctx", {}, { channel_owner = "dev" } }) do
				helpers.assert_eq(Host.open(ctx or nil), false)
			end
			local line = "The update-check window needs the menu session's channel owner."
			logged(lines, "error", { line, line, line, line })
			helpers.assert_eq(#world.controllers, 0)
		end)
	end)
end)

helpers.describe("update-check window: the window builder", function()
	helpers.it("cannot open without the window builder", function()
		with_host(function(Host, world, lines)
			package.loaded["core.ui.ui.builder"] = nil
			local searchers = package.searchers
			table.insert(searchers, 1, function(name)
				if name == "core.ui.ui.builder" then return function() error("broken build") end end
			end)
			local ok, opened = pcall(Host.open, world.ctx)
			table.remove(searchers, 1)
			helpers.assert_true(ok, tostring(opened))
			helpers.assert_eq(opened, false)
			logged(lines, "error", { "The update-check window cannot open: ui_builder is unavailable." })
		end)
	end)

	helpers.it("gives up when loading the builder opened a window or replaced this module", function()
		for _, effect in ipairs({ "newer_click", "reloaded" }) do
			with_host(function(Host, world)
				local builder = package.loaded["core.ui.ui.builder"]
				package.loaded["core.ui.ui.builder"] = nil
				table.insert(package.searchers, 1, function(name)
					if name ~= "core.ui.ui.builder" then return nil end
					return function()
						if effect == "reloaded" then
							package.loaded["updater.ui.update_check"] = {}
						else
							package.loaded[name] = builder
							assert(Host.open(world.ctx))
						end
						return builder
					end
				end)
				local ok, opened = pcall(Host.open, world.ctx)
				table.remove(package.searchers, 1)
				helpers.assert_true(ok, tostring(opened))
				helpers.assert_eq(opened, false, effect)
				helpers.assert_eq(#world.sessions, effect == "reloaded" and 0 or 1, effect)
				helpers.assert_eq(#world.focused, 0, effect)
			end)
		end
	end)

	helpers.it("uses the titled and closable masks a host does not name", function()
		with_host(function(Host, world)
			hs.webview.windowMasks = {}
			Host.open(world.ctx)
			helpers.assert_eq(world.options.style_masks, 3)
		end)
	end)
end)

helpers.describe("update-check window: refused channel and geometry", function()
	helpers.it("cannot open without a geometry", function()
		with_host(function(Host, world, lines)
			world.geometry = false
			helpers.assert_eq(Host.open(world.ctx), false)
			logged(lines, "error",
				{ "No geometry for 'update_check' in apps.manifest.json; the window cannot open." })
			helpers.assert_eq(#world.controllers, 0)
		end)
	end)

	for _, mode in ipairs({ "raise", "nil" }) do
		helpers.it("cannot open without a message channel (" .. mode .. ")", function()
			with_host(function(Host, world, lines)
				world.controller = mode
				helpers.assert_eq(Host.open(world.ctx), false)
				logged(lines, "error", { "The update-check message channel could not be created." })
				helpers.assert_nil(world.options)
			end)
		end)
	end

	for label, bind in pairs({
		raised = function(_, fn) if fn then error("native", 0) end end,
		refused = function(_, fn) if fn then return nil end end,
	}) do
		helpers.it("releases a callback whose binding did not commit (" .. label .. ")", function()
			with_host(function(Host, world, lines)
				world.bind = function(self, fn)
					if fn then return bind(self, fn) end
					return self
				end
				helpers.assert_eq(Host.open(world.ctx), false)
				helpers.assert_eq(world.controllers[1].bindings[2], false, "the callback is cleared")
				logged(lines, "error", { "The update-check callback binding did not commit: "
					.. (label == "raised" and "native" or "nil") .. "." })
				helpers.assert_nil(world.options)
			end)
		end)
	end
end)

helpers.describe("update-check window: one open window", function()
	helpers.it("focuses the open window and checks again with a fresh session", function()
		with_host(function(Host, world)
			Host.open(world.ctx)
			helpers.assert_eq(Host.open(world.ctx), true)
			helpers.assert_eq(#world.views, 1)
			local focus = world.focused[1]
			helpers.assert_true(focus.view == world.views[1])
			helpers.assert_eq(focus.activate, false)
			helpers.assert_true(focus.options.is_current())
			helpers.assert_eq(world.sessions[1].retired, 1)
			helpers.assert_eq(world.sessions[2].started, 1)
			helpers.assert_true(Host._session() == world.sessions[2])
		end)
	end)

	helpers.it("leaves a window closed while it was focused", function()
		with_host(function(Host, world)
			Host.open(world.ctx)
			world.on_focus = function() Host._set_window(nil, world.sessions[1]) end
			helpers.assert_eq(Host.open(world.ctx), false)
			helpers.assert_eq(world.sessions[1].retired, 0)
			helpers.assert_eq(#world.sessions, 1)
			helpers.assert_eq(world.focused[1].options.is_current(), false)
		end)
	end)

	helpers.it("stops a click superseded while it focused or retired", function()
		for _, hook in ipairs({ "on_focus", "on_retire" }) do
			with_host(function(Host, world)
				Host.open(world.ctx)
				local nested
				world[hook] = function()
					world[hook] = nil
					nested = Host.open(world.ctx)
				end
				helpers.assert_eq(Host.open(world.ctx), false, hook)
				helpers.assert_eq(nested, true)
				helpers.assert_eq(#world.sessions, 2, "only the newest click starts a session")
				helpers.assert_eq(world.sessions[2].started, 1)
				helpers.assert_eq(world.sessions[2].retired, 0, hook)
			end)
		end
	end)

	helpers.it("sends the current window's messages to its session, only the body", function()
		with_host(function(Host, world)
			Host.open(world.ctx)
			local receive = world.controllers[1].fn
			receive({ body = "one" })
			receive("not a table")
			helpers.assert_eq(world.sessions[1].messages, { { "one" }, {} })
			Host._set_window(world.views[1], nil)
			receive({ body = "no session" })
			Host._set_window({}, world.sessions[1])
			receive({ body = "stale window" })
			helpers.assert_eq(#world.sessions[1].messages, 2)
		end)
	end)
end)

helpers.describe("update-check window: the close of a window", function()
	helpers.it("retires the session and releases the callback when the window closes", function()
		with_host(function(Host, world)
			Host.open(world.ctx)
			world.options.on_close()
			helpers.assert_eq(world.sessions[1].retired, 1)
			helpers.assert_nil(Host._session())
			helpers.assert_eq(world.controllers[1].bindings[2], false)
			helpers.assert_eq(world.options.is_current(), false)
			world.options.on_close()
			helpers.assert_eq(world.sessions[1].retired, 1, "a second close retires nothing")
			helpers.assert_eq(Host.open(world.ctx), true)
			helpers.assert_eq(#world.views, 2)
		end)
	end)

	helpers.it("ignores the close of a window that is no longer current", function()
		with_host(function(Host, world)
			Host.open(world.ctx)
			local session = world.sessions[1]
			Host._set_window(Fixture.window(world), session)
			world.options.on_close()
			helpers.assert_eq(session.retired, 0)
			helpers.assert_eq(#world.controllers[1].bindings, 1)
		end)
	end)
end)

helpers.describe("update-check window: closing and releasing", function()
	helpers.it("closes its window on the session's request and says so", function()
		with_host(function(Host, world, lines)
			Host.open(world.ctx)
			world.sessions[1].ports.close()
			helpers.assert_eq(world.views[1].deletes, 1)
			helpers.assert_eq(world.sessions[1].retired, 1)
			helpers.assert_eq(world.controllers[1].bindings[2], false)
			logged(lines, "info", { "Update-check window closed." })
			logged(lines, "error", {})
			world.sessions[1].ports.close()
			helpers.assert_eq(world.views[1].deletes, 1)
			Host.open(world.ctx)
			helpers.assert_eq(#world.controllers[1].bindings, 2, "a released callback is not released again")
			world.sessions[1].ports.close()
			helpers.assert_eq(world.views[2].deletes, 0, "a closed window's session closes no successor")
		end)
	end)

	helpers.it("logs a window that refuses to close and still releases its callback", function()
		with_host(function(Host, world, lines)
			Host.open(world.ctx)
			world.delete = function() error("busy", 0) end
			world.sessions[1].ports.close()
			logged(lines, "error", { "The update-check window did not close: busy." })
			helpers.assert_eq(world.controllers[1].bindings[2], false)
		end)
	end)

	helpers.it("releases a callback once when the release closes the window again", function()
		with_host(function(Host, world)
			Host.open(world.ctx)
			local reentered = false
			world.bind = function(self, fn)
				if not fn and not reentered then
					reentered = true
					Host._set_window(world.views[1], nil)
					world.options.on_close()
				end
				return self
			end
			world.options.on_close()
			helpers.assert_eq(#world.controllers[1].bindings, 2)
		end)
	end)

	helpers.it("keeps a callback that refuses release and opens no window until it does", function()
		with_host(function(Host, world, lines)
			Host.open(world.ctx)
			local nested
			world.bind = function(self, fn)
				if fn then return self end
				nested = Host.open(world.ctx)
				return nil
			end
			world.options.on_close()
			helpers.assert_eq(nested, false, "no window opens during a release")
			logged(lines, "error",
				{ "The update-check callback release did not commit; exact controller retained: nil." })
			world.bind = function() error("still held", 0) end
			helpers.assert_eq(Host.open(world.ctx), false)
			helpers.assert_eq(#world.controllers, 1)
			world.bind = nil
			helpers.assert_eq(Host.open(world.ctx), true)
			helpers.assert_eq(#world.controllers, 2)
		end)
	end)
end)
