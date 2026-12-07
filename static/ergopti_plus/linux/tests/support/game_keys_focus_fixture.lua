--- tests/support/game_keys_focus_fixture.lua

--- ==============================================================================
--- MODULE: Game Keys Focus Fixture
--- DESCRIPTION:
--- A fresh modules/keymap/game_keys_focus with recorded collaborators: a
--- switcher listing session layouts and recording each selection, the tap-hold
--- owner, the chat-mode indicator, the chat looks and a small physical-key
--- registry. Shared by test_game_keys_focus, test_game_chat_mode and
--- test_game_chat_look.
--- ==============================================================================

local M = {}

-- The evdev codes the tests press.
M.KEY = { T = 20, W = 17, ENTER = 28, ESCAPE = 1, BACKQUOTE = 41, RIGHT_ALT = 100, LEFT_CTRL = 29, DIGIT1 = 2 }

local REGISTRY = { keys = {
	KeyT = { kind = "key", evdev = 20 }, KeyW = { kind = "key", evdev = 17 }, Enter = { kind = "key", evdev = 28 },
	Escape = { kind = "key", evdev = 1 }, Backquote = { kind = "key", evdev = 41 }, AltRight = { kind = "key", evdev = 100 },
	ControlLeft = { kind = "key", evdev = 29 }, Digit1 = { kind = "key", evdev = 2 },
} }

--- Builds the module.
--- @param apps table layout.game_keys_apps.
--- @param opts table|nil { choice, choices, select_ok, emulating, ergopti, chat_keys (game -> codes),
---   default_keys, resync_key, held (modifiers table) }
--- @return table M The module.
--- @return table record { selected, refreshed, games, shown, hidden, looks (each look call:
---   "update:<app>:<state>", "key_changed", "settings_changed", "stop") }
function M.build(apps, opts)
	opts = opts or {}
	package.loaded["modules.keymap.game_keys_focus"] = nil
	local Focus = require("modules.keymap.game_keys_focus")
	local record = { selected = {}, refreshed = 0, select_ok = opts.select_ok ~= false, games = {}, shown = 0, hidden = 0,
		held = opts.held or {}, looks = {}, refused = {} }
	local choices = opts.choices or { { id = "fr", label = "French", active = true },
		{ id = "fr(ergopti)", label = "French (Ergopti)", active = false } }
	record.choices = choices
	local switcher = {
		choices = function() return choices end,
		refresh = function(done) record.refreshed = record.refreshed + 1; done(false) end,
		select = function(id, done)
			record.selected[#record.selected + 1] = id
			if record.select_ok then
				for _, choice in ipairs(choices) do choice.active = choice.id == id end
			end
			done(record.select_ok, "refused")
		end,
	}
	Focus.init({
		settings = function() return { choice = opts.choice or "physical", apps = apps } end,
		chat_settings = function()
			return { default_keys = opts.default_keys or { "Enter" }, apps = opts.chat_keys or {},
				resync_key = opts.resync_key or "Backquote" }
		end,
		emulation = function() return { active = opts.emulating ~= false, ergopti = opts.ergopti ~= false } end,
		switcher = function() return switcher end,
		set_game = function(game) record.games[#record.games + 1] = game end,
		registry = function() return REGISTRY end,
		held_modifiers = function() return record.held end,
		indicator = {
			show = function() record.shown = record.shown + 1 end,
			hide = function() record.hidden = record.hidden + 1 end,
		},
		look = {
			update = function(app, state) record.looks[#record.looks + 1] = "update:" .. tostring(app) .. ":" .. state end,
			key_changed = function() record.looks[#record.looks + 1] = "key_changed" end,
			settings_changed = function() record.looks[#record.looks + 1] = "settings_changed" end,
			stop = function() record.looks[#record.looks + 1] = "stop" end,
			refused = function(app) return record.refused[app] end,
		},
	})
	return Focus, record
end

--- Presses then releases a key through the physical-key callback.
--- @param Focus table
--- @param code integer
function M.tap(Focus, code)
	Focus.on_physical(code, 1)
	Focus.on_physical(code, 0)
end

return M
