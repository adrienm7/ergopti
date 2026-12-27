--- tests/unit/keyboard/engine/watchers_input/desk_world.lua

--- ==============================================================================
--- MODULE: F17 Hotkey World
--- DESCRIPTION:
--- The four F17 hotkeys over a desk a case lays out: its windows, its running
--- applications, the screen under the cursor and the activation notifications.
--- A press answers what the hotkey answered.
--- ==============================================================================

local Doubles = require("tests.unit.keyboard.engine.watchers_input.doubles")

local M = {}

M.ACTIVATED, M.LAUNCHED = 5, 1

--- One window that records its focus requests in the world.
--- @param w table World.
--- @param id integer|nil
--- @param traits table|nil { panel, minimized, screen, answer, raises }
function M.window(w, id, traits)
	traits = traits or {}
	local window = {}
	function window.id() return id end
	function window.isStandard() return not traits.panel end
	function window.isMinimized() return traits.minimized == true end
	function window.screen()
		return traits.screen and { id = function() return traits.screen end } or nil
	end
	function window:focus()
		w.focused_ids[#w.focused_ids + 1] = id
		if traits.raises then error(traits.raises, 0) end
		if traits.answer ~= nil then return traits.answer end
		return not traits.mute and self or nil
	end
	return window
end

--- One application as macOS hands it to a watcher.
function M.app(name, bundle_id)
	return { name = function() return name end, bundleID = function() return bundle_id end }
end

--- The application namespace of `hs`.
local function applications(w)
	return {
		watcher = {
			activated = M.ACTIVATED,
			new = function(callback)
				local watcher = Doubles.stoppable({ callback = callback, live = false })
				function watcher:start() self.live = true return self end
				w.watchers_made[#w.watchers_made + 1] = watcher
				if w.on_watcher then return w.on_watcher(watcher) end
				return watcher
			end,
		},
		frontmostApplication = function() return w.front end,
		launchOrFocusByBundleID = function(bundle_id)
			w.calls[#w.calls + 1] = "bundle " .. bundle_id
			return w.on_bundle(bundle_id)
		end,
		launchOrFocus = function(name)
			w.calls[#w.calls + 1] = "name " .. name
			return w.on_name(name)
		end,
	}
end

--- Runs one case.
--- @param body function body(w)
function M.run(body)
	Doubles.run(function(w)
		w.focused_ids, w.calls, w.watchers_made, w.bindings = {}, {}, {}, {}
		w.on_bundle = function() return false end
		w.on_name = function() return false end
		package.loaded["platform.input.hotkey_registrar"] = {
			bind = function(chord, callback, options)
				if w.refuse_binding then return nil end
				w.bindings[chord] = { callback = callback, options = options }
				return "handle of " .. chord
			end,
		}
		package.loaded["shortcuts.adapters.mouse_control"] = {
			screen_id_under_cursor = function() return w.cursor_screen end,
		}
		package.loaded["platform.focus.running_application"] = {
			by_bundle_id = function(bundle_id)
				w.calls[#w.calls + 1] = "running " .. bundle_id
				return w.running_app
			end,
		}
		--- Presses one chord; answers what its action answered.
		function w.press(chord) return w.bindings[chord].callback() end
		--- macOS says an application came to the front.
		function w.activate(name, bundle_id, index)
			w.watchers_made[index or #w.watchers_made].callback(name, M.ACTIVATED, M.app(name, bundle_id))
		end
		return {
			application = applications(w),
			window = {
				orderedWindows = function() return w.ordered end,
				focusedWindow = function() return w.focused end,
			},
		}
	end, body)
end

return M
