--- tests/unit/core/fs/engine/test_file_watchers_config_source.lua

--- ==============================================================================
--- MODULE: Config Source Watcher
--- DESCRIPTION:
--- config.toml is self-written, so no reload watcher reacts to it, yet the
--- physical-shortcut admission now trusts an in-memory disk proof instead of
--- reading the file on every key. These cases pin that the watcher forwards a
--- config.toml change to the preferences owner without reloading, ignores its
--- neighbours, and asks for one check at arming, when a change made between
--- the settings load and the watcher left no event.
--- ==============================================================================

local helpers = require("tests.helpers")

local SCHEDULER_OWNERS = {
	"core.fs.engine.file_watchers", "core.events.timer_scheduler", "diagnostics.engine.reports.error_description", "core.text.engine.number_policy",
}

local CONFIG = "/fake/config/hammerspoon/config.toml"

package.loaded["menu.engine.ui_restore"] = {
	defer_reload = function(fn) if type(fn) == "function" then fn() end end,
	snapshot     = function() end,
	restore      = function() end,
}

helpers.describe("file watchers forward config.toml changes (physical-key-no-io)", function()
	helpers.it("notifies the owner on its own file only, once at arming, and never reloads", function()
		helpers.with_fresh_modules(SCHEDULER_OWNERS, function()
			local FW = require("core.fs.engine.file_watchers")
			local prev_pw, prev_timer, prev_attr, prev_abs = hs.pathwatcher, hs.timer, hs.fs.attributes, hs.fs.pathToAbsolute
			local prev_reload = hs.reload
			local callbacks, reloads, timers = {}, 0, 0
			hs.pathwatcher = { new = function(path, cb)
				callbacks[path] = cb
				local watcher = {}
				function watcher:start() return watcher end
				function watcher:stop() return watcher end
				return watcher
			end }
			hs.timer = { doAfter = function() timers = timers + 1; return { stop = function() end } end,
				secondsSinceEpoch = function() return 0 end }
			hs.fs.attributes = function() return nil end
			hs.fs.pathToAbsolute = function(path) return path end
			hs.reload = function() reloads = reloads + 1; return true end
			local changes = 0
			_G.script_watchers = nil
			local ok, err = pcall(function()
				helpers.assert_eq(FW.start({
					hotstrings_dir = "/fake/config/", base_dir = "/fake/base/",
					config_source = { path = CONFIG, on_change = function() changes = changes + 1 end },
				}), true, "start commits with the config source watcher")
				helpers.assert_eq(changes, 1, "arming checks the disk once")
				local watch = callbacks["/fake/config/hammerspoon"]
				helpers.assert_true(type(watch) == "function", "the folder of config.toml is watched")
				watch({ "/fake/config/hammerspoon/tap_hold.toml" })
				helpers.assert_eq(changes, 1, "a neighbour does not revoke the proof")
				watch({ CONFIG })
				helpers.assert_eq(changes, 2, "a config.toml change reaches the owner")
				helpers.assert_eq(reloads, 0, "a config.toml change never reloads the driver")
				helpers.assert_eq(timers, 0, "nor arms the reload debounce")
				helpers.assert_eq(_G.script_watchers[1]:stop(), true)
				watch({ CONFIG })
				helpers.assert_eq(changes, 2, "a stopped watcher forwards nothing")
			end)
			hs.pathwatcher, hs.timer, hs.fs.attributes, hs.fs.pathToAbsolute = prev_pw, prev_timer, prev_attr, prev_abs
			hs.reload = prev_reload
			_G.script_watchers = nil
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("refuses a malformed config source", function()
		helpers.with_fresh_modules(SCHEDULER_OWNERS, function()
			local FW = require("core.fs.engine.file_watchers")
			local prev_pw = hs.pathwatcher
			hs.pathwatcher = { new = function()
				local watcher = {}
				function watcher:start() return watcher end
				function watcher:stop() return watcher end
				return watcher
			end }
			_G.script_watchers = nil
			local ok, result = pcall(FW.start, {
				hotstrings_dir = "/fake/config/", base_dir = "/fake/base/",
				config_source = { path = CONFIG },
			})
			hs.pathwatcher = prev_pw
			_G.script_watchers = nil
			helpers.assert_true(ok, tostring(result))
			helpers.assert_eq(result, false, "a source without its callback refuses startup")
		end)
	end)
end)

return true
