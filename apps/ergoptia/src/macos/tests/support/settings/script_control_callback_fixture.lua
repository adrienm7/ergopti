--- tests/support/settings/script_control_callback_fixture.lua

--- ==============================================================================
--- MODULE: Script Control Callback Fixture
--- DESCRIPTION:
--- Loads real shortcut callback owners with observable native boundaries.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Creates a logger double whose callback boundary preserves exact results and
--- records the same context/traceback evidence as infra.logger.
--- @return table logger
--- @return table failures
local function callback_logger()
	local logger = helpers.make_logger_stub()
	local failures = {}
	logger.callback = function(_, label, fn, ...)
		local results = table.pack(xpcall(fn, debug.traceback, ...))
		if not results[1] then
			failures[#failures + 1] = tostring(label) .. ": " .. tostring(results[2])
		end
		return table.unpack(results, 1, results.n)
	end
	return logger, failures
end

local M = {}

--- Runs the sentinel callback owner in its fixture.
--- @param callback function Receives the constructed subject and observations.
function M.with_sentinel(callback)
	local names = {
		"core.logger.engine.logger", "core.ui.engine.notifications", "platform.input.keycodes", "core.i18n.engine.i18n",
		"gestures.engine.engine", "gestures.engine.actions", "metrics.engine",
		"diagnostics.adapters.event_provenance", "platform.input.synthetic_input",
		"core.events.timer_scheduler", "platform.input.key_state",
		"shortcuts.engine.script_control",
	}
	return helpers.with_stub_scope(names, function()
		local logger, failures = callback_logger()
		local deferred = {}
		local tap_handler
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.ui.engine.notifications"] = {notify = function() end}
		package.loaded["core.i18n.engine.i18n"] = {get = function(key) return key end}
		package.loaded["platform.input.keycodes"] = {
			F13_KARABINER_RETURN = 0x6A,
			F14_KARABINER_BACKSPACE = 0x6B,
			F15_KARABINER_ESCAPE = 0x6C,
			F18_KARABINER_DELETE = 0x4F,
			SCRIPT_CHORD_SENTINELS = require("platform.input.keycodes.core").SCRIPT_CHORD_SENTINELS,
			BACKSPACE = 0x33,
			RETURN = 0x24,
			ESCAPE = 0x35,
			FORWARD_DELETE = 0x75,
		}
		package.loaded["gestures.engine.engine"] = {init = function() end}
		package.loaded["gestures.engine.actions"] = {
			SG_NAMES = {"none", "open_config"},
			get_label = function(name) return name end,
			execute_single = function() return false end,
		}
		package.loaded["metrics.engine"] = {log_shortcut = function() end}
		package.loaded["diagnostics.adapters.event_provenance"] = {
			STATUS_UNREADABLE = "unreadable",
			classify_with_fence = function() return nil, "hardware", nil end,
		}
		package.loaded["platform.input.synthetic_input"] = {
			defer_after_callback = function(_, callback)
				deferred[#deferred + 1] = callback
				return true
			end,
		}
		package.loaded["core.events.timer_scheduler"] = {
			every = function(_, callback) return {callback = callback}, true end,
			cancel = function() return true end,
		}
		package.loaded["platform.input.key_state"] = {
			is_right_altgr_held = function() return false end,
			describe_held_modifiers = function() return "none" end,
		}
		package.loaded["shortcuts.engine.script_control"] = nil

		local subject = helpers.load_with_stubs("shortcuts.engine.script_control", {
			application = {
				frontmostApplication = function()
					return {title = function() return "CallbackTest" end}
				end,
			},
			eventtap = {
				new = function(_, callback)
					tap_handler = callback
					local tap = {enabled = false}
					function tap:start() self.enabled = true; return self end
					function tap:isEnabled() return self.enabled end
					function tap:stop() self.enabled = false; return self end
					return tap
				end,
				checkKeyboardModifiers = function() return {_raw = 0} end,
				event = {
					types = {keyDown = 10},
					properties = {
						eventSourceUserData = 1,
						eventSourceUnixProcessID = 2,
						eventSourceStateID = 3,
					},
					rawFlagMasks = {},
				},
			},
		})
		subject.set_shortcut_action("script_altgr_enter", "open_config")
		subject.set_extras({open_config = function() error("extra exploded") end})
		return callback({
			subject = subject, failures = failures,
			deferred = deferred, get_tap_handler = function() return tap_handler end,
		})
	end)
end

--- Runs the configurable callback owner in its fixture.
--- @param callback function Receives the constructed subject and observations.
function M.with_configurable(callback)
	local names = {
		"core.logger.engine.logger", "core.fs.engine.paths", "core.fs.adapters.file_system",
		"platform.input.hotkey_registrar", "core.fs.adapters.storage", "gestures.engine.actions",
		"shortcuts.engine.keyboard_shortcuts", "keyboard.engine.chord", "settings.engine.paths", "settings.engine.preferences.preferences",
	}
	return helpers.with_stub_scope(names, function()
		local logger, failures = callback_logger()
		local bound_callback
		local Json = require("core.text.engine.json")
		local catalogue_file = assert(io.open(helpers.shared("shortcuts/data/actions/modifier_chords.json"), "rb"))
		local catalogue = Json.decode(catalogue_file:read("*a"))
		catalogue_file:close()
		catalogue.keys = {{id = "a", label = "A"}}
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.engine.paths"] = {shared = function() return "catalogue.json" end}
		package.loaded["core.fs.adapters.file_system"] = {
			read = function() return Json.encode(catalogue) end,
			read_with_status = function() return '[shortcuts.keyboard]\nprimary_a = "throwing_action"\n', "ok" end,
			write = function() error("callback dispatch must not publish preferences") end,
		}
		package.loaded["platform.input.hotkey_registrar"] = {
			bind = function(_, callback)
				bound_callback = callback
				return "callback-hotkey"
			end,
			unbind = function() return true end,
		}
		package.loaded["gestures.engine.actions"] = {
			-- The stored action must be one the catalogue offers, or the loader
			-- leaves the slot unbound and no callback exists to throw.
			is_assignable = function(action_id) return action_id == "throwing_action" end,
			execute_single = function() error("gesture exploded") end,
		}
		package.loaded["core.fs.adapters.storage"] = nil
		package.loaded["settings.engine.paths"] = { get = function() return "callback-fixture-config" end }
		package.loaded["settings.engine.preferences.preferences"] = nil
		package.loaded["shortcuts.engine.keyboard_shortcuts"] = nil

		local subject = helpers.load_with_stubs("shortcuts.engine.keyboard_shortcuts")
		return callback({
			subject = subject, failures = failures,
			get_bound_callback = function() return bound_callback end,
		})
	end)
end
M.with_configurable = require("tests.support.shortcuts.user_slots").only(M.with_configurable)

return M
