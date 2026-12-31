--- tests/unit/metrics/adapters/kc_bridge/test_lifecycle_transaction.lua

--- ==============================================================================
--- MODULE: KC Bridge Lifecycle Transaction Tests
--- DESCRIPTION:
--- Drives the always-on physical-key ledger owner through native refusal and
--- teardown debt, and proves the parent keystats cannot load after the bridge
--- refuses its required watcher transaction.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Loads a fresh KC bridge with controlled native owners.
--- @param scheduler table TimerScheduler test double.
--- @param pathwatcher table Native pathwatcher test double.
--- @return table module Fresh bridge module.
local function load_bridge(scheduler, pathwatcher)
	package.loaded["core.events.timer_scheduler"] = scheduler
	package.loaded["settings.engine.paths"] = { get_config_dir = function() return "." end, metrics_dir = function() return "./metrics" end,
	metrics_cache_dir = function() return "./metrics_cache" end }
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	return helpers.load_with_stubs("metrics.adapters.kc_bridge", {
		pathwatcher = pathwatcher,
		keycodes = { map = { a = 0 } },
		timer = { absoluteTime = function() return 0 end },
	})
end

helpers.describe("KC bridge watcher transaction", function()
	helpers.it("refuses init when pathwatcher construction throws or returns nil", function()
		for _, case in ipairs({
			{ label = "throw", new = function() error("watcher constructor exploded") end },
			{ label = "nil", new = function() return nil end },
		}) do
			local timer_calls = 0
			local count = function() timer_calls = timer_calls + 1; return { timer = {} }, true end
			local bridge = load_bridge({
				every = count, after = count,
				cancel = function() return true end,
			}, { new = case.new })
			local ok, committed = pcall(bridge.init, {}, nil, {}, {}, function() return false end)
			helpers.assert_true(ok, case.label .. " watcher construction failure must be contained")
			helpers.assert_eq(committed, false)
			helpers.assert_eq(timer_calls, 0,
				case.label .. " watcher failure must not acquire any timer")
		end
	end)

	helpers.it("rolls back the void-stop pathwatcher when its start refuses", function()
		local watcher_stops = 0
		local watcher = {}
		watcher.start = function() return false end
		watcher.stop = function() watcher_stops = watcher_stops + 1 end
		local scheduler = {
			cancel = function(handle) handle.timer = nil; return true end,
		}
		local bridge = load_bridge(scheduler, {
			new = function() return watcher end,
		})

		helpers.assert_eq(bridge.init({}, nil, {}, {}, function() return false end), false)
		helpers.assert_eq(watcher_stops, 1,
			"pathwatcher:stop() returns nil by contract; non-throw must commit rollback")
	end)

	helpers.it("fences a partially started watcher whose rollback throws", function()
		local callback = nil
		local watcher = {}
		watcher.start = function() error("start exploded after registration") end
		watcher.stop = function() error("stop refused") end
		local scheduler = {
			every = function() error("no timer may start after watcher refusal") end,
			after = function() error("no timer may start after watcher refusal") end,
			cancel = function() return true end,
		}
		local bridge = load_bridge(scheduler, {
			new = function(_path, fn) callback = fn; return watcher end,
		})

		helpers.assert_eq(bridge.init({}, nil, {}, {}, function() return false end), false)
		local saved_open = io.open
		local open_calls = 0
		io.open = function() open_calls = open_calls + 1; return nil end
		callback()
		io.open = saved_open
		helpers.assert_eq(open_calls, 0,
			"a callback from an uncommitted retained watcher must be inert")
		helpers.assert_eq(bridge.start(), false,
			"unsettled watcher debt must block a replacement transaction")
	end)

	helpers.it("attempts both exact cleanups and blocks restart on either refusal", function()
		local watcher_stops = 0
		local continuation_cancels = 0
		local watcher_callback = nil
		local watcher = {}
		watcher.start = function() return watcher end
		watcher.stop = function() watcher_stops = watcher_stops + 1; error("busy") end
		local scheduler = {
			after = function() return { fired = false }, true end,
			cancel = function()
				continuation_cancels = continuation_cancels + 1
				return false
			end,
		}
		local bridge = load_bridge(scheduler, {
			new = function(_path, fn) watcher_callback = fn; return watcher end,
		})
		local saved_open = io.open
		-- A ledger that grows past one drain window after the start leaves a continuation pending.
		local lines, line = 0, "U:a\n"
		io.open = function(_path, mode)
			if mode == "a" then return { close = function() return true end } end
			local served = 0
			return {
				seek = function(_, from) return (from == "end" and lines or from == "cur" and served or 0) * #line end,
				read = function() return "\n" end,
				close = function() return true end,
				lines = function()
					return function()
						if served >= lines then return nil end
						served = served + 1
						return "U:a"
					end
				end,
			}
		end
		local ok, err = pcall(function()
			helpers.assert_eq(bridge.init({}, nil, {}, {}, function() return false end), true)
			lines = 300
			watcher_callback()
		end)
		io.open = saved_open
		helpers.assert_true(ok, "the capped drain scenario must complete: " .. tostring(err))

		helpers.assert_eq(bridge.stop(), false)
		helpers.assert_eq(watcher_stops, 1)
		helpers.assert_eq(continuation_cancels, 1,
			"one cleanup throw must not hide the sibling continuation cleanup attempt")
		helpers.assert_eq(bridge.start(), false)
	end)

	helpers.it("returns true only for an active exact-dependency duplicate", function()
		local watcher = {}
		watcher.start = function() return watcher end
		watcher.stop = function() end
		local scheduler = {
			every = function() return { timer = {} }, true end,
			cancel = function(handle) handle.timer = nil; return true end,
		}
		local bridge = load_bridge(scheduler, { new = function() return watcher end })
		local state = {}
		local may_persist = function() return false end

		helpers.assert_eq(bridge.init(state, nil, nil, nil, may_persist), true)
		helpers.assert_eq(bridge.init(state, nil, nil, nil, may_persist), true)
		helpers.assert_eq(bridge.init({}, nil, nil, nil, may_persist), false,
			"a different state must not be accepted as an idempotent duplicate")
	end)

	helpers.it("fails closed when restart cannot prove the disabled-period EOF", function()
		local watcher = {}
		watcher.start = function() return watcher end
		watcher.stop = function() end
		local watcher_callbacks = {}
		local scheduler = {
			cancel = function(handle) handle.timer = nil; return true end,
		}
		local bridge = load_bridge(scheduler, {
			new = function(_path, callback)
				watcher_callbacks[#watcher_callbacks + 1] = callback
				return watcher
			end,
		})
		local saved_open = io.open
		local phase = "init"
		local eof = 10
		io.open = function(path, mode)
			if mode == "a" then return { close = function() return true end } end
			if phase == "restart-failure" then return nil, "permission denied" end
			return {
				seek = function(_self, whence)
					if whence == "end" then return eof end
					return eof
				end,
				close = function() return true end,
				lines = function() return function() return nil end end,
			}
		end

		local ok, err = pcall(function()
			helpers.assert_eq(bridge.init({}, nil, nil, nil, function() return false end), true)
			helpers.assert_eq(bridge.stop(), true)
			eof = 25 -- Karabiner appended bytes while the bridge was terminally stopped.
			phase = "restart-failure"
			helpers.assert_eq(bridge.start(), false,
				"restart must not arm producers when it cannot discard the off-window backlog")
			helpers.assert_eq(#watcher_callbacks, 1,
				"failed resync must leave the old fenced producer as the only historical callback")

			phase = "recovery"
			helpers.assert_eq(bridge.start(), true)
			helpers.assert_eq(#watcher_callbacks, 2,
				"a later retry may arm producers only after EOF resync succeeds")
			helpers.assert_eq(bridge.get_stats().offset, 25,
				"the recovery must discard every byte appended while disabled")
		end)
		io.open = saved_open
		helpers.assert_true(ok, "EOF resync failure scenario must complete: " .. tostring(err))
	end)
end)

helpers.describe("keystats parent requires KC bridge commitment", function()
	helpers.it("fails module load when the always-on bridge refuses init", function()
		package.loaded["metrics.engine.init"] = nil
		package.loaded["metrics.adapters.kc_bridge"] = {
			init = function() return false end,
		}
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["core.timing.engine.timings"] = {
			ms = function() return 1 end,
			sec = function() return 1 end,
		}
		package.loaded["menu.engine.manifest_reader"] = { default_for = function(path) return path:find("_minutes", 1, true) and 0 or false end }
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
		package.loaded["core.ui.engine.dialog_util"] = {}
		package.loaded["core.lifecycle.engine.shutdown.teardown_transaction"] = {}
		package.loaded["settings.engine.paths"] = { get_config_dir = function() return "." end, metrics_dir = function() return "./metrics" end,
	metrics_cache_dir = function() return "./metrics_cache" end }
		for _, name in ipairs({
			"layouts.adapters.input_source_broker", "metrics.engine.journal.log_manager",
			"metrics.engine.context_tracker", "metrics.engine.metrics",
			"metrics.engine.system.watchers", "core.process.adapters.lifecycle",
			"platform.input.keyboard_hook", "diagnostics.adapters.event_provenance",
			"platform.input.synthetic_input",
		}) do package.loaded[name] = {} end

		local loaded, err = pcall(require, "metrics.engine.init")
		helpers.assert_eq(loaded, false,
			"the parent must not expose a keystats whose required ledger drain is absent")
		helpers.assert_true(tostring(err):find("KC bridge failed to acquire", 1, true) ~= nil,
			"the load failure must identify the exact refused dependency")
	end)
end)
