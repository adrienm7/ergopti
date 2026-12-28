--- tests/unit/updater/ui/update_check/test_update_check_refused_window.lua

--- ==============================================================================
--- MODULE: Update Check Window Refused Creation (macOS)
--- DESCRIPTION:
--- A creation that raises, answers another window, loses its session or is
--- superseded leaves no window, session or callback behind, and the next one
--- waits until the refused candidate is deleted.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.updater.ui.update_check.update_check_fixture")

local with_host, logged = Fixture.with_host, Fixture.logged

--- A factory that publishes a candidate and then fails as the case says.
local function failing(world, finish)
	return function(options)
		local view = Fixture.window(world)
		world.views[#world.views + 1] = view
		options.on_webview_created(view)
		return finish(view, options)
	end
end

local CREATION = "The update-check window could not be created: "

helpers.describe("update-check window: refused creation", function()
	for label, finish in pairs({
		nothing = function() return nil end,
		another_window = function() return {} end,
		raised = function() error("factory failed") end,
	}) do
		helpers.it("deletes the candidate and releases the callback (" .. label .. ")", function()
			with_host(function(Host, world, lines)
				world.factory = failing(world, finish)
				helpers.assert_eq(Host.open(world.ctx), false)
				helpers.assert_eq(world.views[1].deletes, 1)
				helpers.assert_eq(world.sessions[1].retired, 1)
				helpers.assert_eq(world.sessions[1].started, 0)
				helpers.assert_eq(world.controllers[1].bindings[2], false)
				helpers.assert_nil(Host._session())
				local errors = require("tests.unit.updater.engine.updater_log_fixture").texts(lines, "error")
				helpers.assert_eq(errors[1]:sub(1, #CREATION), CREATION)
				helpers.assert_eq(#errors, 1)
				world.factory = nil
				helpers.assert_eq(Host.open(world.ctx), true)
				helpers.assert_eq(#world.views, 2, "the refused window is not reused")
				helpers.assert_eq(#world.focused, 0)
			end)
		end)
	end

	helpers.it("refuses a window whose session was replaced during creation", function()
		with_host(function(Host, world)
			world.factory = failing(world, function(view)
				Host._set_window(view, { retire = function() end })
				return view
			end)
			helpers.assert_eq(Host.open(world.ctx), false)
			helpers.assert_eq(world.views[1].deletes, 1)
			helpers.assert_true(Host._session() ~= nil, "the replacement's session is not forgotten")
		end)
	end)

	helpers.it("admits no candidate while another window is current", function()
		with_host(function(Host, world)
			local answer
			world.factory = function(options)
				Host._set_window({}, nil)
				answer = options.on_webview_created(Fixture.window(world))
				return nil
			end
			helpers.assert_eq(Host.open(world.ctx), false)
			helpers.assert_eq(answer, false)
			helpers.assert_eq(#world.sessions, 0)
			Host.open(world.ctx)
			helpers.assert_eq(#world.focused, 1, "the current window is left as it is")
		end)
	end)

	helpers.it("gives way to a newer click made during creation", function()
		with_host(function(Host, world, lines)
			local nested, refused
			world.factory = function(options)
				world.factory = nil
				nested = Host.open(world.ctx)
				refused = options.on_webview_created(Fixture.window(world))
				return nil
			end
			helpers.assert_eq(Host.open(world.ctx), false)
			helpers.assert_eq(nested, true)
			helpers.assert_eq(refused, false)
			logged(lines, "error", {})
			helpers.assert_true(Host._session() == world.sessions[1])
			helpers.assert_eq(world.sessions[1].retired, 0)
		end)
	end)
end)

helpers.describe("update-check window: deleting a refused candidate", function()
	helpers.it("opens nothing until the refused candidate is deleted", function()
		for label, refusal in pairs({ raised = function() error("busy", 0) end,
			refused = function() return false end }) do
			with_host(function(Host, world, lines)
				world.factory = failing(world, function() return nil end)
				world.delete = refusal
				helpers.assert_eq(Host.open(world.ctx), false)
				local cleanup = "The update-check candidate cleanup raised: "
					.. (label == "raised" and "busy" or "false") .. "."
				local errors = require("tests.unit.updater.engine.updater_log_fixture").texts(lines, "error")
				helpers.assert_eq(errors[1], cleanup)
				world.factory = nil
				helpers.assert_eq(Host.open(world.ctx), false, label)
				helpers.assert_eq(#world.controllers, 1)
				world.delete = nil
				helpers.assert_eq(Host.open(world.ctx), true, label)
				helpers.assert_eq(world.views[1].deletes, 3)
				world.options.on_close()
				helpers.assert_eq(Host.open(world.ctx), true)
				helpers.assert_eq(world.views[1].deletes, 3, "a deleted candidate is forgotten")
			end)
		end
	end)

	helpers.it("never calls a candidate the native side already collected", function()
		with_host(function(Host, world, lines)
			world.factory = failing(world, function(view)
				setmetatable(view, nil)
				return nil
			end)
			helpers.assert_eq(Host.open(world.ctx), false)
			helpers.assert_eq(world.views[1].deletes, 0)
			local errors = require("tests.unit.updater.engine.updater_log_fixture").texts(lines, "error")
			helpers.assert_eq(#errors, 1, "only the refused creation is an error")
		end)
	end)

	helpers.it("treats a deletion that raised after collecting as done", function()
		with_host(function(Host, world, lines)
			world.factory = failing(world, function() return nil end)
			world.delete = function(view)
				setmetatable(view, nil)
				error("gone", 0)
			end
			helpers.assert_eq(Host.open(world.ctx), false)
			local errors = require("tests.unit.updater.engine.updater_log_fixture").texts(lines, "error")
			helpers.assert_eq(errors[1], "The update-check candidate cleanup raised: gone.")
			world.factory, world.delete = nil, nil
			helpers.assert_eq(Host.open(world.ctx), true)
			helpers.assert_eq(world.views[1].deletes, 1)
		end)
	end)
end)

helpers.describe("update-check window: reentrancy during the cleanup", function()
	helpers.it("opens nothing while the refused candidate's session retires", function()
		with_host(function(Host, world)
			local nested, deletes
			world.factory = failing(world, function() return nil end)
			world.on_retire = function()
				world.on_retire, world.factory = nil, nil
				nested = Host.open(world.ctx)
				deletes = world.views[1].deletes
			end
			helpers.assert_eq(Host.open(world.ctx), false)
			helpers.assert_eq({ nested, deletes }, { false, 0 })
			helpers.assert_eq(world.views[1].deletes, 1)
		end)
	end)

	helpers.it("deletes no candidate during a callback release", function()
		with_host(function(Host, world)
			local nested, deletes
			world.factory = failing(world, function() return nil end)
			world.delete = function() return false end
			world.bind = function(self, fn)
				if not fn and not deletes then
					local before = world.views[1].deletes
					nested = Host.open(world.ctx)
					deletes = world.views[1].deletes - before
				end
				return self
			end
			helpers.assert_eq(Host.open(world.ctx), false)
			helpers.assert_eq({ nested, deletes }, { false, 0 })
		end)
	end)

	helpers.it("settles one candidate at a time", function()
		with_host(function(Host, world)
			local nested
			world.factory = failing(world, function() return nil end)
			world.delete = function()
				world.delete = nil
				world.factory = nil
				nested = Host.open(world.ctx)
			end
			helpers.assert_eq(Host.open(world.ctx), false)
			helpers.assert_eq(nested, false, "no window opens while the refused one is deleted")
			helpers.assert_eq(world.views[1].deletes, 1)
		end)
	end)
end)
