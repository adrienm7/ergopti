--- tests/unit/core/ui/tooltip/test_fixture_scope.lua

--- ==============================================================================
--- MODULE: Tooltip Fixture Isolation
--- DESCRIPTION:
--- Proves exact native cleanup and fresh transitive owners across tooltip mounts.
--- ==============================================================================

local helpers = require("tests.helpers")
local support = require("tests.support.core.tooltip_watcher_fixture")
local TooltipContext = require("tests.support.core.tooltip_context_watchers")
local OWNERS = {
	"hs", "tests.stubs.hs", "core.ui.ui.tooltip.config", "core.ui.ui.tooltip.renderer",
	"core.ui.ui.tooltip.llm", "core.ui.ui.tooltip.hotstring", "core.ui.ui.tooltip", "core.ui.ui.tooltip.init",
	"diagnostics.adapters.event_provenance", "platform.input.key_state", "platform.input.synthetic_input",
	"core.events.timer_scheduler", "core.fs.adapters.storage", "metrics.engine.perf.hotpath_profiler", "core.logger.engine.logger",
}

local function with_observer(callback)
	helpers.with_stub_scope(OWNERS, function()
		local install = TooltipContext.install
		local preload = package.preload["core.ui.ui.tooltip.llm"]
		local outcome = table.pack(xpcall(callback, debug.traceback))
		TooltipContext.install = install
		package.preload["core.ui.ui.tooltip.llm"] = preload
		if not outcome[1] then error(outcome[2], 0) end
	end)
end

helpers.describe("Tooltip fixture isolation", function()
	for _, prior in ipairs({ "absent", "false", "instance" }) do
		for _, fail in ipairs({ false, true }) do
			helpers.it("(tooltip-fixture-canonical-owner) restores " .. prior .. " after "
				.. (fail and "failure" or "success"), function()
				with_observer(function()
					local saved
					if prior == "false" then saved = false end
					if prior == "instance" then saved = {} end
					package.loaded["core.ui.ui.tooltip"] = saved
					local mounted
					local marker = "canonical tooltip fixture failure"
					local ok, result = pcall(support.with_fixture, function()
						mounted = require("core.ui.ui.tooltip")
						helpers.assert_type(mounted.show, "function", "must load the real facade")
						helpers.assert_true(not rawequal(mounted, saved), "must replace any prior owner")
						if fail then error(marker, 0) end
						return "completed"
					end)
					helpers.assert_true(rawequal(package.loaded["core.ui.ui.tooltip"], saved),
						"canonical facade must restore its exact prior cache entry")
					helpers.assert_eq(ok, not fail)
					if fail then
						helpers.assert_true(tostring(result):find(marker, 1, true) ~= nil)
					else
						helpers.assert_eq(result, "completed")
					end
				end)
			end)
		end
	end

	for _, mode in ipairs({ "success", "callback failure", "construction failure" }) do
		helpers.it("(tooltip-fixture-scope) restores native and module owners after " .. mode, function()
			with_observer(function()
				local alias = {}
				package.loaded["hs"] = alias
				local native = rawget(_G, "hs")
				local captured
				local install = TooltipContext.install
				TooltipContext.install = function()
					captured = { target = hs, spaces = hs.spaces, uielement = hs.uielement,
						focused_window = hs.window.focusedWindow }
					return install()
				end
				local marker = "tooltip fixture injected failure"
				if mode == "construction failure" then
					package.preload["core.ui.ui.tooltip.llm"] = function() error(marker, 0) end
				end
				local ok, result = pcall(support.with_fixture, function(fixture)
					local context = fixture.load_tooltip(support.CASES[1])
					helpers.assert_type(context.tooltip.show_predictions, "function")
					if mode == "callback failure" then error(marker, 0) end
					return "completed"
				end)
				helpers.assert_type(captured, "table", "native setup must precede the tested outcome")
				helpers.assert_eq(ok, mode == "success")
				if mode == "success" then
					helpers.assert_eq(result, "completed")
				else
					helpers.assert_true(tostring(result):find(marker, 1, true) ~= nil)
				end
				helpers.assert_true(rawequal(rawget(_G, "hs"), native))
				helpers.assert_true(package.loaded["hs"] == alias)
				for _, name in ipairs(OWNERS) do
					if name ~= "hs" then helpers.assert_nil(package.loaded[name], name .. " must leave its scope") end
				end
				helpers.assert_true(captured.target.spaces == captured.spaces)
				helpers.assert_true(captured.target.uielement == captured.uielement)
				helpers.assert_true(captured.target.window.focusedWindow == captured.focused_window)
			end)
		end)
	end

	helpers.it("(tooltip-fixture-scope) remounts real transitive consumers on the new native host", function()
		with_observer(function()
			support.with_fixture(function(fixture)
				local previous_storage, previous_profiler
				for attempt = 1, 2 do
					fixture.load_tooltip(support.CASES[1])
					local storage = require("core.fs.adapters.storage")
					local profiler = require("metrics.engine.perf.hotpath_profiler")
					helpers.assert_type(storage.get, "function")
					helpers.assert_type(profiler.now, "function")
					local settings_reads, clock_reads = 0, 0
					hs.settings.get = function()
						settings_reads = settings_reads + 1
						return attempt
					end
					hs.timer.absoluteTime = function()
						clock_reads = clock_reads + 1
						return attempt * 1000
					end
					helpers.assert_eq(storage.get("fixture_probe"), attempt)
					helpers.assert_type(profiler.now(), "number")
					helpers.assert_eq(settings_reads, 1, "storage must read the current native settings")
					helpers.assert_eq(clock_reads, 1, "profiler must read the current native clock")
					if attempt == 2 then
						helpers.assert_true(storage ~= previous_storage, "storage must not retain the previous native host")
						helpers.assert_true(profiler ~= previous_profiler, "profiler must not retain the previous timer adapter")
					end
					previous_storage, previous_profiler = storage, profiler
				end
			end)
		end)
	end)
end)
