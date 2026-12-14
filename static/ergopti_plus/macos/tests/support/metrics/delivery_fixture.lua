--- tests/support/metrics/delivery_fixture.lua

--- ==============================================================================
--- MODULE: Metrics Publication Native Fixture
--- DESCRIPTION:
--- Owns isolated dashboard publication observations without real disk writes.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_window = require("tests.support.dashboard_window_fixture")

--- Opens the apps dashboard over a virtual store and hands the observations over.
--- @param cached boolean Whether a disk snapshot exists.
--- @param callback function Receives dashboard, state, evaluations, errors, successes, pending.
--- @param store table|nil { missing = boolean, complete = boolean, metrics_off = boolean }:
---   no db.sqlite, an incomplete manifest read, or the real context tracker that keystats
---   never started; a present, complete store with a started tracker by default.
---   state.disk_writes counts the snapshot writes.
local function with_delivery(cached, callback, store)
	store = store or {}
	helpers.with_fresh_modules({ "core.fs.adapters.file_system", "metrics.engine.reader.sqlite_reader",
		"metrics.engine.context_tracker" }, function()
		package.loaded["core.fs.adapters.file_system"] = {
			read_with_status = function(path)
				if path:find("ergopti_metrics_apps_cache_v3.json", 1, true) then
					if cached then return "cache", "ok" end
					return nil, "absent"
				end
				return "{}", "ok"
			end,
		}
		package.loaded["metrics.engine.reader.sqlite_reader"] = {
			read_manifest = function() return {}, store.complete ~= false end,
		}
		if not store.metrics_off then
			package.loaded["metrics.engine.context_tracker"] = {
				is_initialized = function() return true end,
				get_active_app_snapshot = function() end,
			}
		end
		with_window("metrics.ui.metrics_apps", function(dashboard, state)
			local pending, evaluations, errors, successes = {}, {}, {}, {}
			state.disk_writes = 0
			local original_open = io.open
			local ok, err = xpcall(function()
				io.open = function(_, mode)
					if mode == "w" then
						state.disk_writes = state.disk_writes + 1
						return { write = function(self) return self end, close = function() return true end }
					end
					if cached then return { read = function() return "cache" end, close = function() end } end
					return nil
				end
				package.loaded["hs.fs"].attributes = function() return not store.missing end
				package.loaded["hs.json"].encode = function() return "{}" end
				package.loaded["hs.json"].decode = function(value)
					return value == "cache" and { manifest = "{}" } or {}
				end
				local manager = package.loaded["metrics.engine.journal.log_manager"]
				manager.get_sqlite_path = function() return "/virtual/db.sqlite" end
				manager.get_db_rev = function() return 1 end
				-- A refresh is cut into bounded slices, one zero-delay timer turn
				-- each (2f09c429): delivering a turn from the test also delivers
				-- the zero-delay turns it arms, so one call still stands for one
				-- refresh. Delayed retries and the fresh load stay queued.
				local delivering, slices = false, nil
				package.loaded["core.events.timer_scheduler"].after = function(delay, fn)
					local handle = { timer = {} }
					local entry = function() handle.timer = nil; fn() end
					if delivering and delay == 0 then
						slices[#slices + 1] = entry
						return handle, true
					end
					pending[#pending + 1] = function()
						if delivering then return entry() end
						delivering = true
						slices = {}
						local ok, detail = xpcall(function()
							entry()
							local index = 0
							while index < #slices do
								index = index + 1
								slices[index]()
							end
						end, debug.traceback)
						delivering, slices = false, nil
						if not ok then error(detail, 0) end
					end
					return handle, true
				end
				helpers.assert_true(dashboard.show())
				state.view.evaluateJavaScript = function(self, code, done)
					evaluations[#evaluations + 1] = { code = code, done = done }
					if state.submit then return state.submit(self, code, done) end
					return self
				end
				local logger = package.loaded["core.logger.engine.logger"]
				logger.error = function(_, message, ...) errors[#errors + 1] = string.format(message, ...) end
				logger.success = function(_, message, ...) successes[#successes + 1] = string.format(message, ...) end
				pending[#pending]()
				if not cached then pending[#pending]() end
				helpers.assert_eq(#evaluations, 1)
				callback(dashboard, state, evaluations, errors, successes, pending)
			end, debug.traceback)
			io.open = original_open
			if not ok then error(err, 0) end
		end)
	end)
end

return with_delivery
