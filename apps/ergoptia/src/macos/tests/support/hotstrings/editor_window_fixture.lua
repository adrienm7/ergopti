--- tests/support/hotstrings/editor_window_fixture.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Window Test Fixture
--- DESCRIPTION:
--- The editor over a factory that records what it is asked, and a page bridge
--- whose release a test can observe or reenter.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_editor = require("tests.support.hotstrings.editor_fixture").with_editor

--- Makes the fixture's window factory observable: the centered frame, what is
--- focused, and a factory the test can hook (`on_show`) or refuse (`show_nil`).
--- @param world table
local function observe_factory(world)
	world.focused = {}
	local builder = package.loaded["core.ui.ui.builder"]
	builder.get_centered_frame = function(w, h) return { w = w, h = h } end
	builder.force_focus = function(view, raise, options)
		world.raised = raise
		world.focused[#world.focused + 1] = view
		world.focus_current = options.is_current
	end
	local show = builder.show_webview
	builder.show_webview = function(options)
		if world.on_show then world.on_show(options) end
		if world.show_nil then return nil end
		return show(options)
	end
end

--- Runs the real editor over the recorded factory, keeping every page script.
local function with_factory(run)
	with_editor(function(editor, state)
		local world = { editor = editor, state = state, scripts = {} }
		package.loaded["core.logger.engine.logger"].warn = function() end
		observe_factory(world)
		local builder = package.loaded["core.ui.ui.builder"]
		local show = builder.show_webview
		builder.show_webview = function(options)
			local view = show(options)
			if view == nil then return nil end
			view.evaluateJavaScript = function(self, script, done)
				world.scripts[#world.scripts + 1] = script
				if world.script_error then done(nil, { code = 4 }) end
				return self
			end
			return view
		end
		function world.ready(index)
			state.callbacks[index or #state.callbacks]({ body = { action = "ready" } })
			return state.encoded
		end
		run(world)
	end)
end

--- A bridge whose release is observable, shared with the other page windows.
--- @param world table Receives `releases` and `bridge`; `on_release` runs on each.
local function watched_bridge(world)
	world.releases = 0
	_G.hs.webview.usercontent.new = function()
		local bridge = {}
		function bridge.setCallback(_, callback)
			if callback then
				world.state.callbacks[#world.state.callbacks + 1] = callback
			else
				world.releases = world.releases + 1
				if world.on_release then world.on_release() end
			end
		end
		world.bridge = bridge
		return bridge
	end
end

return { with_factory = with_factory, observe_factory = observe_factory, watched_bridge = watched_bridge }
