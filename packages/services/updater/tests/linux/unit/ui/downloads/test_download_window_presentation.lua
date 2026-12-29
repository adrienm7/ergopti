--- tests/unit/updater/ui/downloads/test_download_window_presentation.lua

--- ==============================================================================
--- MODULE: Download Window Presentation Tests
--- DESCRIPTION:
--- Which page may still be drawn on, how a closed window is focused and drawn
--- again, and that a change reentered from the host never reports a success.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.downloads.download_window_world")

local function ready_session(body)
	World.with(function(world)
		world.open()
		world.ready()
		body(world)
	end)
end

--- Replaces the current session with a finished successor.
local function replace(world)
	world.bridge._reset()
	world.open({ label = "Successor" })
end

helpers.describe("download window drawing admission", function()
	helpers.it("draws only on a page the host still calls current", function()
		local changes = {
			function(world) world.owner.current = false end,
			function(world) world.on_current = function() return "yes" end end,
			function(world) world.on_current = function() error("gone") end end,
			function(world) world.host.document_owner_current = nil end,
			function(world) world.host.eval_owned_js = nil end,
			function(world)
				package.loaded["core.ui.ui.webview_manager"] = {
					document_owner_current = function() return true end,
					eval_owned_js = function() return true end }
			end,
		}
		for _, change in ipairs(changes) do
			ready_session(function(world)
				change(world)
				local drawn = #world.codes
				helpers.assert_eq(world.bridge.update(1, 5), false)
				helpers.assert_eq(#world.codes, drawn, "nothing is sent to that page")
			end)
		end
	end)

	helpers.it("refuses a frame when the session changes while the page is checked", function()
		local changes = {
			replace,
			function(world) world.bridge.retire(1) end,
			function() package.loaded["core.ui.ui.webview_manager"] = {} end,
			function(world)
				local fresh = world.document()
				world.on_current = function(owner) return owner == fresh end
				world.ready(fresh)
				world.on_current = nil
			end,
		}
		for _, change in ipairs(changes) do
			ready_session(function(world)
				local drawn
				world.on_current = function()
					world.on_current = nil
					change(world)
					drawn = #world.codes
					return true
				end
				helpers.assert_eq(world.bridge.update(1, 5), false)
				helpers.assert_eq(#world.codes, drawn, "nothing is drawn after the change")
			end)
		end
	end)

	helpers.it("reports refusal when the session changes while the page draws", function()
		for _, change in ipairs({ replace, function(world) world.bridge.retire(1) end }) do
			ready_session(function(world)
				world.on_eval = function() world.on_eval = nil; change(world); return true end
				helpers.assert_eq(world.bridge.update(1, 5), false)
			end)
		end
	end)
end)

helpers.describe("download window closing and focus", function()
	helpers.it("releases only the page that closed, once", function()
		World.with(function(world)
			helpers.assert_eq(world.bridge.on_window_closed(41), false)
			world.open()
			world.ready()
			helpers.assert_eq(world.bridge.on_window_closed(nil), false)
			helpers.assert_eq(world.bridge.on_window_closed(40), false)
			helpers.assert_eq(world.bridge.on_window_closed(41), true)
			local drawn = #world.codes
			helpers.assert_true(world.bridge.update(1, 5), "the download keeps its frames")
			helpers.assert_eq(#world.codes, drawn)
			helpers.assert_eq(world.bridge.on_window_closed(41), false)
		end)
	end)

	helpers.it("a page without an epoch is never released by a nil close", function()
		World.with(function(world)
			world.host.current_epoch = nil
			world.open()
			helpers.assert_eq(world.bridge.on_window_closed(nil), false)
		end)
	end)

	helpers.it("raises a visible window and follows its page epoch", function()
		ready_session(function(world)
			world.visible, world.epoch = true, 55
			helpers.assert_eq(world.bridge.focus(1), true)
			helpers.assert_eq(world.called("front download_window"), 1)
			helpers.assert_eq(world.called("show download_window"), 1)
			helpers.assert_eq(world.called("visible download_window"), 1)
			local drawn = #world.codes
			helpers.assert_true(world.bridge.update(1, 5))
			helpers.assert_eq(#world.codes, drawn + 1, "the visible page stays ready")
			helpers.assert_eq(world.bridge.on_window_closed(55), true)
		end)
	end)

	helpers.it("shows a closed window again and waits for its page", function()
		for _, visibility in ipairs({ "hidden", "unknown" }) do
			ready_session(function(world)
				if visibility == "unknown" then world.host.is_visible = nil end
				world.epoch = 56
				helpers.assert_eq(world.bridge.focus(1), true)
				helpers.assert_eq(world.called("show download_window"), 2)
				local drawn = #world.codes
				helpers.assert_true(world.bridge.update(1, 5))
				helpers.assert_eq(#world.codes, drawn)
				helpers.assert_eq(world.bridge.on_window_closed(56), true)
			end)
		end
	end)

	helpers.it("reports a window the host did not raise or show", function()
		ready_session(function(world)
			world.visible = true
			for _, refusal in ipairs({ false, "yes" }) do
				world.on_front = function() return refusal end
				helpers.assert_eq(world.bridge.focus(1), false)
			end
			world.host.bring_to_front = nil
			helpers.assert_eq(world.bridge.focus(1), false)
			world.visible = false
			for _, refusal in ipairs({ false, "yes" }) do
				world.on_show = function() return refusal end
				helpers.assert_eq(world.bridge.focus(1), false)
			end
		end)
	end)
end)

helpers.describe("download window closing and focus, part 2", function()
	helpers.it("focuses nothing for another session, host or a host without show", function()
		ready_session(function(world)
			helpers.assert_eq(world.bridge.focus(2), false)
			world.host.show = nil
			helpers.assert_eq(world.bridge.focus(1), false)
			package.loaded["core.ui.ui.webview_manager"] = { show = function() error("foreign") end }
			helpers.assert_eq(world.bridge.focus(1), false)
			package.loaded["core.ui.ui.webview_manager"] = "none"
			helpers.assert_eq(world.bridge.focus(1), false)
			helpers.assert_eq(#world.calls, 2, "only the opening reached the host")
		end)
	end)

	helpers.it("fails when the session or host changes during a host call", function()
		local changes = { replace, function(world) world.bridge.retire(1) end,
			function() package.loaded["core.ui.ui.webview_manager"] = {} end }
		for index, change in ipairs(changes) do
			for _, hook in ipairs({ "on_visible", "on_hidden", "on_front", "epoch_visible", "on_show", "epoch_shown" }) do
				ready_session(function(world)
					local real_epoch = world.host.current_epoch
					world.visible = hook == "on_front" or hook == "epoch_visible"
					local answer = hook ~= "on_hidden"
					local function reenter()
						world.on_visible, world.on_front, world.on_show = nil, nil, nil
						world.host.current_epoch = real_epoch
						change(world)
						world.shows = world.called("show download_window")
						return answer
					end
					if hook:sub(1, 5) == "epoch" then
						world.host.current_epoch = function() reenter(); return 90 end
					else
						world[hook == "on_hidden" and "on_visible" or hook] = reenter
					end
					helpers.assert_eq(world.bridge.focus(1), false)
					if hook == "on_visible" or hook == "on_hidden" then
						helpers.assert_eq(world.called("show download_window"), world.shows)
						-- The first two changes end the session: its window is not raised either.
						if index < 3 then helpers.assert_eq(world.called("front download_window"), 0) end
					end
				end)
			end
		end
	end)
end)
