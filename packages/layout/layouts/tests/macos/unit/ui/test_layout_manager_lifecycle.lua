--- tests/unit/layouts/ui/test_layout_manager_lifecycle.lua

--- ==============================================================================
--- MODULE: Layout Manager Window — Opening, Closing, Refusals
--- DESCRIPTION:
--- The manager and the editor each keep one window. A refused native step
--- leaves nothing behind, a window or channel that will not go is settled
--- before another one opens, and a late callback never reaches a successor.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.layout_manager_host")

--- The two windows and what names each of them.
local WINDOWS = {
	{ name = "manager", open = "open", close = "close", view = "window", app = "layout_manager",
		title = "t:layout_manager.window_title" },
	{ name = "editor", open = "open_studio", close = "close_editor", view = "editor_window",
		app = "layout_editor_window", title = "t:layout_editor.title" },
}

local function each_window(run)
	for _, window in ipairs(WINDOWS) do
		Fixture.with_host(function(host, world) run(window, host, world) end)
	end
end

helpers.describe("layout manager window: what is built", function()
	helpers.it("uses its own role, geometry, page folder and title", function()
		each_window(function(window, host, world)
			helpers.assert_eq(host[window.open](), true)
			helpers.assert_eq(world.leases[1].role, window.app)
			helpers.assert_eq(world.geometry, window.app)
			local options = world.options
			helpers.assert_eq(options.title, window.title)
			helpers.assert_eq(options.assets_dir, "/shared/ui/" .. window.app .. "/")
			helpers.assert_eq(options.style_masks, 112)
			helpers.assert_eq(options.delete_on_close, true)
			helpers.assert_eq(options.frame.geometry.id, window.app)
			helpers.assert_eq(options.usercontent.lease, world.leases[1])
			helpers.assert_eq(options.is_current(), true)
			helpers.assert_eq(world.leases[1].committed, true)
			helpers.assert_true(rawequal(host[window.view](), world.views[1]), window.name)
			helpers.assert_eq(world.native_new("a_port").name, "a_port", "the pool builds native channels")
		end)
	end)

	helpers.it("keeps the two windows apart", function()
		Fixture.with_host(function(host, world)
			host.open()
			host.open_studio()
			helpers.assert_eq(#world.views, 2)
			helpers.assert_eq(host.close_editor(), true)
			helpers.assert_true(rawequal(host.window(), world.views[1]), "the manager stays")
			helpers.assert_nil(host.editor_window())
		end)
	end)

	helpers.it("focuses the open window and answers what the focus answered", function()
		each_window(function(window, host, world)
			host[window.open]()
			helpers.assert_eq(host[window.open](), true)
			helpers.assert_eq(#world.views, 1, window.name)
			helpers.assert_true(rawequal(world.focused, world.views[1]))
			helpers.assert_eq(world.focus_minimized, false)
			helpers.assert_eq(world.focus_owner(), true)
			world.focus_result = false
			helpers.assert_eq(host[window.open](), false)
			local owner, options = world.focus_owner, world.options
			host[window.close]()
			helpers.assert_eq(owner(), false)
			helpers.assert_eq(options.is_current(), false)
		end)
	end)

	helpers.it("refuses a second open while the first is still building", function()
		each_window(function(window, host, world)
			local inner
			world.during_show = function()
				world.during_show = nil
				inner = host[window.open]()
			end
			helpers.assert_eq(host[window.open](), true)
			helpers.assert_eq(inner, false, window.name)
			helpers.assert_eq(#world.views, 1)
		end)
	end)

	helpers.it("accepts one native view only", function()
		each_window(function(window, host, world)
			host[window.open]()
			helpers.assert_eq(world.options.on_webview_created({}), false, window.name)
			helpers.assert_true(rawequal(host[window.view](), world.views[1]))
		end)
	end)
end)

helpers.describe("layout manager window: refused native steps", function()
	helpers.it("stays closed and opens on the next try", function()
		local refusals = { { "geometry", true, 0 }, { "reserve", true, 1 }, { "bind", true, 1 },
			{ "attach", true, 1 }, { "show", "nothing", 1 }, { "show", "throw", 1 }, { "show", "after", 1 },
			{ "show", "another", 1 }, { "commit", true, 0 } }
		for _, case in ipairs(refusals) do
			each_window(function(window, host, world)
				local label = window.name .. " " .. case[1] .. " " .. tostring(case[2])
				world.refuse[case[1]] = case[2]
				helpers.assert_eq(host[window.open](), false, label)
				helpers.assert_nil(host[window.view](), label)
				local reported = (case[1] == "geometry" or case[1] == "commit") and 0 or case[2] == "throw" and 2 or 1
				helpers.assert_eq(#world.errors, reported, label .. " is reported")
				helpers.assert_eq(world.told, { start = 1 }, label)
				if case[1] ~= "geometry" and case[1] ~= "reserve" then
					helpers.assert_eq(world.leases[1].released, 1, label .. " releases its channel")
				end
				world.refuse = {}
				helpers.assert_eq(host[window.open](), true, label .. ": then opens")
				helpers.assert_true(host[window.view]() ~= nil, label)
				helpers.assert_eq(world.told, { start = 2, success = 1 }, label)
			end)
		end
	end)

	helpers.it("deletes the candidate of a build that failed after it appeared", function()
		for _, refusal in ipairs({ "after", "another" }) do
			each_window(function(window, host, world)
				world.refuse.show = refusal
				host[window.open]()
				helpers.assert_eq(world.views[1].deletions, 1, window.name .. " " .. refusal)
			end)
		end
		each_window(function(window, host, world)
			world.refuse.commit = true
			host[window.open]()
			helpers.assert_eq(world.views[1].deletions, 1, window.name .. " uncommitted")
		end)
	end)

end)

helpers.describe("layout manager window: pending and repeated retirements", function()
	helpers.it("settles a window that will not go before opening another", function()
		for _, refusal in ipairs({ "delete", "release" }) do
			for _, how in ipairs({ "throw", "false" }) do
				each_window(function(window, host, world)
					host[window.open]()
					world.refuse[refusal] = how
					helpers.assert_eq(host[window.close](), false, window.name .. " " .. refusal)
					helpers.assert_true(#world.errors >= 1, "the pending cleanup is reported")
					helpers.assert_nil(host[window.view](), "the window loses its authority at once")
					helpers.assert_eq(host[window.open](), false, "no successor while it is pending")
					helpers.assert_eq(#world.views, 1)
					world.refuse = {}
					helpers.assert_eq(host[window.open](), true)
					helpers.assert_eq(world.leases[1].released, 1)
					helpers.assert_eq(#world.views, 2)
				end)
			end
		end
	end)

	helpers.it("does not settle one retirement inside itself", function()
		each_window(function(window, host, world)
			host[window.open]()
			local nested_close, nested_open
			world.on_delete = function()
				world.on_delete = nil
				nested_close, nested_open = host[window.close](), host[window.open]()
			end
			helpers.assert_eq(host[window.close](), true)
			helpers.assert_eq(nested_close, false, window.name)
			helpers.assert_eq(nested_open, false)
			helpers.assert_eq(world.views[1].deletions, 1)
			helpers.assert_eq(world.leases[1].released, 1)
		end)
	end)

	helpers.it("closes once and leaves nothing to settle", function()
		each_window(function(window, host, world)
			host[window.open]()
			helpers.assert_eq(host[window.close](), true)
			helpers.assert_eq(host[window.close](), true)
			helpers.assert_eq(world.views[1].deletions, 1, window.name)
			helpers.assert_eq(world.leases[1].released, 1)
			host[window.open]()
			host[window.close]()
			world.views, world.leases = { world.views[2] }, { world.leases[2] }
			host[window.open]()
			helpers.assert_eq(world.leases[1].released, 1, "a settled channel is not released again")
			helpers.assert_eq(world.views[1].deletions, 1)
		end)
	end)
end)

helpers.describe("layout manager window: late callbacks", function()
	helpers.it("releases the channel of a window the user closed, and only that one", function()
		each_window(function(window, host, world)
			host[window.open]()
			local first_close = world.options.on_close
			first_close()
			helpers.assert_nil(host[window.view](), window.name)
			helpers.assert_eq(world.leases[1].released, 1)
			helpers.assert_eq(world.views[1].deletions, 0, "the system already consumed it")
			host[window.open]()
			first_close()
			helpers.assert_true(rawequal(host[window.view](), world.views[2]))
			helpers.assert_eq(world.leases[2].released, 0)
		end)
	end)

	helpers.it("hands a message table to the controller of its own window only", function()
		each_window(function(window, host, world)
			host[window.open]()
			local first = world.leases[1].receiver
			first({ body = { action = "refresh" } })
			helpers.assert_eq(#world.controllers[1].messages, 1, window.name)
			first({ body = "ready" })
			first(nil)
			helpers.assert_eq(#world.controllers[1].messages, 1, "only tables are messages")
			host[window.close]()
			first({ body = { action = "refresh" } })
			host[window.open]()
			first({ body = { action = "refresh" } })
			helpers.assert_eq(#world.controllers[1].messages, 1)
			helpers.assert_eq(#world.controllers[2].messages, 0)
		end)
	end)

	helpers.it("sends ready after a finished navigation of the current window", function()
		each_window(function(window, host, world)
			host[window.open]()
			local navigate = world.options.on_navigation
			helpers.assert_eq(navigate("didStartNavigation"), true)
			helpers.assert_eq(#world.deferred, 0, window.name)
			helpers.assert_eq(navigate("didFinishNavigation"), true)
			helpers.assert_eq(world.deferred[1].delay, 7)
			helpers.assert_eq(world.deferred[1].name, window.app .. ".navigation")
			world.deferred[1].run()
			helpers.assert_eq(world.controllers[1].messages[1].action, "ready")
			navigate("didFinishNavigation")
			host[window.close]()
			host[window.open]()
			world.deferred[2].run()
			helpers.assert_eq(#world.controllers[1].messages, 1, "a replaced window gets no ready")
			helpers.assert_eq(#world.controllers[2].messages, 0)
			navigate("didFinishNavigation")
			helpers.assert_eq(#world.deferred, 2, "a replaced window schedules nothing")
		end)
	end)

	helpers.it("answers one ready per window, and tries again after a failed one", function()
		Fixture.with_host(function(host, world)
			host.open()
			local controller = host._controller_for(world.views[1])
			helpers.assert_eq(controller.on_message({ action = "refresh" }), "answered")
			world.raise = true
			local ok, err = pcall(controller.on_message, { action = "ready" })
			helpers.assert_eq(ok, false)
			helpers.assert_eq(select(2, err:gsub("%.lua:%d+:", "")), 1, "the failure keeps the place it came from, alone")
			world.raise = false
			helpers.assert_eq(controller.on_message({ action = "ready" }), "answered")
			helpers.assert_eq(controller.on_message({ action = "ready" }), false)
			helpers.assert_eq(controller.on_message({ action = "refresh" }), "answered")
			world.raise = true
			helpers.assert_true(not pcall(controller.on_message, { action = "refresh" }))
			world.raise = false
			helpers.assert_eq(controller.on_message({ action = "ready" }), false,
				"another message that fails does not reopen readiness")
			helpers.assert_eq(controller.on_message(nil), "answered")
		end)
	end)
end)

helpers.describe("layout manager window: windows the system consumed", function()
	helpers.it("does not delete a window again while its channel is pending", function()
		each_window(function(window, host, world)
			host[window.open]()
			world.refuse.release = true
			helpers.assert_eq(host[window.close](), false)
			world.refuse = {}
			helpers.assert_eq(host[window.open](), true)
			helpers.assert_eq(world.views[1].deletions, 1, window.name)
		end)
	end)

	helpers.it("counts a refused delete as done when the window is already gone", function()
		each_window(function(window, host, world)
			world.native_like = true
			host[window.open]()
			world.consume, world.refuse.delete = true, true
			helpers.assert_eq(host[window.close](), true, window.name)
			helpers.assert_eq(world.leases[1].released, 1)
		end)
	end)

	helpers.it("never calls a window the system consumed between two attempts", function()
		each_window(function(window, host, world)
			world.native_like = true
			host[window.open]()
			world.refuse.delete = true
			helpers.assert_eq(host[window.close](), false, window.name)
			setmetatable(world.views[1], nil)
			helpers.assert_eq(host[window.open](), true)
			helpers.assert_eq(world.views[1].deletions, 1)
		end)
	end)

	helpers.it("settles a consumed candidate of a failed build", function()
		each_window(function(window, host, world)
			world.native_like, world.consume = true, true
			world.refuse.show, world.refuse.delete = "after", true
			helpers.assert_eq(host[window.open](), false, window.name)
			helpers.assert_eq(world.leases[1].released, 1, "nothing is left pending")
		end)
	end)
end)

--- Runs `run` while the window factory module cannot be loaded.
local function without_factory(run)
	local loaded, preload = package.loaded["core.ui.ui.builder"], package.preload["core.ui.ui.builder"]
	package.loaded["core.ui.ui.builder"] = nil
	package.preload["core.ui.ui.builder"] = function() error("factory unavailable") end
	local ok, detail = xpcall(run, debug.traceback)
	package.loaded["core.ui.ui.builder"], package.preload["core.ui.ui.builder"] = loaded, preload
	if not ok then error(detail, 0) end
end

helpers.describe("layout manager window: unusual native answers", function()
	helpers.it("stays closed, quietly for a link, without a window factory", function()
		each_window(function(window, host, world)
			without_factory(function()
				helpers.assert_eq(host[window.open](), false, window.name)
				helpers.assert_eq(#world.errors, 1)
				host._controller_for({}).deps.open_url("https://example.test")
				helpers.assert_eq(#world.urls, 0)
			end)
		end)
	end)

	helpers.it("takes a focus with no answer as done", function()
		each_window(function(window, host, world)
			host[window.open]()
			world.focus_result = nil
			helpers.assert_eq(host[window.open](), true, window.name)
		end)
	end)

	helpers.it("falls back to the standard window style", function()
		each_window(function(window, host, world)
			hs.webview.windowMasks = {}
			host[window.open]()
			helpers.assert_eq(world.options.style_masks, 11, window.name)
		end)
	end)

	helpers.it("never takes a relative page folder for an unresolved one", function()
		each_window(function(window, host, world)
			package.loaded["core.fs.engine.paths"].shared = function() end
			host[window.open]()
			helpers.assert_eq(world.options.assets_dir, "/", window.name)
		end)
	end)

	helpers.it("keeps a navigation layer asked for before any editor window", function()
		Fixture.with_host(function(host, world)
			helpers.assert_eq(host.open_editor_on_nav({}), true)
			helpers.assert_eq(world.controllers[1].shown_nav, 0)
		end)
	end)
end)
