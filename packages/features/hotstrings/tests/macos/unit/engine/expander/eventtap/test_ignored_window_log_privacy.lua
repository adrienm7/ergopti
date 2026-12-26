--- tests/unit/hotstrings/engine/expander/eventtap/test_ignored_window_log_privacy.lua

--- ==============================================================================
--- MODULE: An Ignored Window's Title Is Never Logged (macOS)
--- DESCRIPTION:
--- A window title often names a document or a person, and every log line ends up
--- in the crash report's log tail and in the exported logs. The keymap says that
--- a window is ignored, never which one (maintainer: no window title in a
--- crash report).
--- ==============================================================================

local helpers = require("tests.helpers")

local TITLE = "Invoice for quimby - Editor"

helpers.describe("keymap: the log of an ignored window", function()
	for name, rules in pairs({
		["an exact title"] = { titles = { [TITLE] = true }, patterns = {} },
		["a pattern"] = { titles = {}, patterns = { "quimby" } },
	}) do
		helpers.it("carries no title when ignored by " .. name, function()
			local lines = {}
			local modules = { "hotstrings.engine.expander.utils", "core.logger.engine.logger" }
			helpers.with_stub_scope(modules, function()
				local logger = helpers.make_logger_stub()
				for _, level in ipairs({ "trace", "debug", "info", "warn", "error", "done", "start", "success" }) do
					logger[level] = function(_, format, ...) lines[#lines + 1] = string.format(format, ...) end
				end
				package.loaded[modules[2]] = logger
				package.loaded[modules[1]] = nil
				local KU = helpers.load_with_stubs(modules[1])
				local function watcher()
					return { start = function(self) return self end, stop = function(self) return self end }
				end
				hs.application.watcher.new = watcher
				local app = { pid = function() return 7 end, name = function() return "Editor" end, newWatcher = watcher }
				hs.window.focusedWindow = function()
					return { id = function() return 1 end, application = function() return app end,
						title = function() return TITLE end, newWatcher = watcher }
				end
				KU.start_ignored_win_tracking(rules.titles, rules.patterns)
				KU.prewarm_ignored_win_watchers(rules.titles, rules.patterns)
				helpers.assert_eq(KU.is_ignored_window(rules.titles, rules.patterns), true)
				KU.stop()
			end)
			local text = table.concat(lines, "\n")
			helpers.assert_contains(text, "ignored")
			helpers.assert_eq(text:find("quimby", 1, true), nil, text)
		end)
	end
end)
