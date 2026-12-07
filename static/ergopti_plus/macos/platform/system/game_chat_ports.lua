--- platform/system/game_chat_ports.lua

--- ==============================================================================
--- MODULE: Game Chat Ports (Hammerspoon)
--- DESCRIPTION:
--- The native calls of game chat mode (hotstrings/engine/expander/game_chat_mode.lua): the
--- configuration, the application in front and its activations, the physical
--- key of an event, right Option, the enabled input sources and their
--- selection, and the chat badge (an hs.alert banner at the top of the
--- screen, which never becomes the key window, so the keys keep reaching the
--- game). The selection and the badge run on the next runloop turn: a chat key
--- changes them from inside the keymap event tap, which must never stall.
--- The owner keeps the rules; this file only calls hs.* and the driver's own
--- adapters.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "platform.system.game_chat_ports"

-- The badge on screen (its handle, nil on a build that returns none).
local _badge = nil
local _badge_shown = false
-- Small, translucent, at the top edge: seen, never in the way.
local BADGE_STYLE = {
	textSize = 13,
	radius = 6,
	padding = 6,
	strokeWidth = 0,
	fillColor = { white = 0, alpha = 0.55 },
	textColor = { white = 1, alpha = 0.95 },
	atScreenEdge = 1,
	fadeInDuration = 0.05,
	fadeOutDuration = 0.1,
}

--- Closes the badge, if one is up.
local function hide_badge()
	if not _badge_shown then return end
	local id = _badge
	_badge, _badge_shown = nil, false
	if id ~= nil then pcall(hs.alert.closeSpecific, id, 0) else pcall(hs.alert.closeAll, 0) end
end

--- Shows the badge in place of a previous one.
local function show_badge(text)
	hide_badge()
	local ok, id = pcall(hs.alert.show, text, BADGE_STYLE, math.huge)
	if not ok then
		Logger.error(LOG, "The chat badge could not be drawn: %s", tostring(id))
		return
	end
	_badge, _badge_shown = id, true
end

--- Runs fn on the next runloop turn.
--- @param what string What it does, for the log.
--- @param fn function
--- @return boolean committed
local function deferred(what, fn)
	local _, committed = require("core.events.timer_scheduler").after(0, fn)
	if committed ~= true then Logger.error(LOG, "The %s could not be scheduled.", what) end
	return committed == true
end

--- The collaborators of game_chat_mode.init.
--- @param options table { read_config = function() -> parsed config.toml }
--- @return table deps
function M.ports(options)
	assert(type(options) == "table" and type(options.read_config) == "function", "game chat ports need read_config")
	local LayoutEmulation = require("modules.keymap.layout_emulation")
	return {
		read_config = options.read_config,
		default_for = require("menu.engine.manifest_reader").default_for,
		report_outdated = function(segments, detail)
			require("settings.engine.migration.outdated").report(segments, detail, Logger)
		end,
		watch_front = function(on_front)
			return require("hotstrings.adapters.front_application").watch(function(bundle_id) on_front(bundle_id) end)
		end,
		frontmost_app = function()
			local front = require("platform.focus.window_info").frontmost_application()
			return front and front.bundle_id or nil
		end,
		code_of = LayoutEmulation.code_of,
		keycode_of = LayoutEmulation.keycode_of,
		-- The device-dependent flag of right Option (NX_DEVICERALTKEYMASK).
		right_option = function(e)
			local right = math.tointeger(hs.eventtap.event.rawFlagMasks.deviceRightAlternate)
			local raw = math.tointeger(e:rawFlags())
			return right ~= nil and raw ~= nil and (raw & right) ~= 0
		end,
		current_source = function() return require("adapters.keyboard_source_probe").current_source_id() end,
		enabled_sources = function()
			local layouts, err = require("adapters.keyboard_source_probe").enabled_layouts()
			if layouts == nil then Logger.error(LOG, "The enabled input sources could not be read: %s", tostring(err)) end
			return layouts
		end,
		select_source = function(name, id)
			return deferred("input source", function()
				local accepted = require("modules.keymap.input_sources").set_input_source_async(name, id, function(ok, _, reason)
					if ok ~= true then Logger.warn(LOG, "Input source %s not selected: %s.", tostring(id), tostring(reason)) end
				end)
				if accepted ~= true then Logger.warn(LOG, "Input source %s refused: another switch is running.", tostring(id)) end
			end)
		end,
		show_indicator = function(text) deferred("chat badge", function() show_badge(text) end) end,
		hide_indicator = function() deferred("chat badge", hide_badge) end,
		t = function(key) return require("core.i18n.engine.i18n").get(key) end,
	}
end

return M
