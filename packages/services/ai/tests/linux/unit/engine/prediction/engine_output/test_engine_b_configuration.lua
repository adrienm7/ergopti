--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_configuration.lua

--- ==============================================================================
--- MODULE: Engine Runtime, Configuration Changes
--- DESCRIPTION:
--- Who owns the engine while an API entry or the configuration changes, and
--- what must be quiet first.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.runtime_world")
local Core = require("tests.support.ai.engine.output.engine_core")
local rewriting, with_engine, BACKEND = World.rewriting, World.with_engine, World.BACKEND
local CLOSINGS, settled_owner = Core.CLOSINGS, Core.settled_owner

helpers.describe("engine runtime: admitting an API entry selection", function()
	helpers.it("holds the configuration until the entry is committed", function()
		with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
			local revision = world.engine.streaming_revision()
			local receipt = world.engine.begin_api_selection()
			helpers.assert_eq(type(receipt), "table")
			helpers.assert_eq(world.path_asked, "config.toml")
			helpers.assert_nil(world.wrong_path)
			helpers.assert_eq(world.engine.streaming_revision(), revision + 2)
			helpers.assert_eq(world.engine.can_configure_local_servers(), false)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt), true)
			helpers.assert_nil(world.engine.begin_api_selection(), "one at a time")
			for _, call in ipairs({ { {}, true, true }, { "x", true, true }, { receipt, true, false }, { receipt, true, "yes" },
				{ receipt, "yes", true } }) do
				helpers.assert_eq(world.engine.finish_api_selection(call[1], call[2], call[3]), false)
			end
			helpers.assert_eq(world.engine.can_configure_local_servers(), false)
			helpers.assert_eq(world.engine.finish_api_selection(receipt, true, true), true)
			helpers.assert_eq(world.engine.can_configure_local_servers(), true)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt), true, "a published selection stays current")
			helpers.assert_eq(world.engine.finish_api_selection(receipt, true, true), false)
			world.engine.cancel()
			helpers.assert_eq(world.engine.api_selection_is_current(receipt), false)
		end)
		with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
			local receipt = world.engine.begin_api_selection()
			helpers.assert_eq(world.engine.finish_api_selection(receipt, false, true), true)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt), false, "a rolled back one is forgotten")
			helpers.assert_eq(world.engine.can_configure_local_servers(), true)
			local second = world.engine.begin_api_selection()
			helpers.assert_eq(world.engine.finish_api_selection(receipt, false, true), false)
			helpers.assert_eq(world.engine.finish_api_selection(second, false, true), true)
		end)
	end)

	helpers.it("a repair that does not stop refuses the selection before anything is revoked", function()
		with_engine({ enabled = false, prefs = { [BACKEND] = "api" } }, function(world)
			world.request.retired = false
			world.start_repair()
			local revision = world.engine.streaming_revision()
			helpers.assert_nil(world.engine.begin_api_selection())
			helpers.assert_eq(world.request.cancelled, 1)
			helpers.assert_eq(world.engine.streaming_revision(), revision)
		end)
	end)

	helpers.it("the admission it hands out is unsettled from the start", function()
		with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
			local acquire, pending = world.engine.acquire_configuration, nil
			world.engine.acquire_configuration = function(owner) pending = owner.pending(); return acquire(owner) end
			helpers.assert_not_nil(world.engine.begin_api_selection())
			helpers.assert_eq(pending, true)
		end)
	end)

	helpers.it("a release that is refused keeps the selection to be finished again", function()
		with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
			local receipt = world.engine.begin_api_selection()
			local release = world.engine.release_configuration
			local seen
			world.engine.release_configuration = function(owner) seen = owner; return false end
			helpers.assert_eq(world.engine.finish_api_selection(receipt, true, true), false)
			helpers.assert_eq(seen.pending(), true)
			world.engine.release_configuration = release
			helpers.assert_eq(release(seen), false, "an unsettled owner is not released")
			helpers.assert_eq(world.engine.finish_api_selection(receipt, true, true), true)
		end)
	end)
end)

helpers.describe("engine runtime: admitting an API entry selection, part 2", function()
	helpers.it("a selection is current only for the file, the backend and the source it saw", function()
		local changes = {
			path = function(world) world.path = "/other/config.toml" end,
			moved = function(world)
				local reads = 0
				world.on_path = function() reads = reads + 1; if reads == 2 then world.path = "/other/config.toml" end end
			end,
			unreadable = function(world) world.on_path = function() error("no home") end end,
			paused = function(world) world.paused = true end,
			unknown = function(world) world.on_pause_check = function() error("no state") end end,
			rewritten = function(world) world.preferences.set("llm.trigger.debounce_ms", 900) end,
			failing = function(world) world.preferences.get_many = function() error("no file") end end,
			empty = function(world) world.preferences.get_many = function() return nil, { status = "ok" } end end,
			sourceless = rewriting(function(values) return values end),
			status = rewriting(function(values, source) return values, { status = "absent", content = source.content } end),
			backend = rewriting(function(values, source) values[BACKEND] = "ollama"; return values, source end),
			closed = CLOSINGS[2],
			stopped = function(world) world.engine.stop_runtime() end,
			-- A change dispatched by the last reader before the verdict
			late = function(world) world.on_path = function() world.engine.stop_runtime() end end,
			shut = function(world) world.on_path = function() world.engine.shutdown_runtime() end end,
		}
		for name, change in pairs(changes) do
			with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
				local receipt = world.engine.begin_api_selection()
				helpers.assert_eq(world.engine.api_selection_is_current(receipt), true, name)
				change(world)
				helpers.assert_eq(world.engine.api_selection_is_current(receipt), false, name)
			end)
		end
		with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
			local receipt = world.engine.begin_api_selection()
			helpers.assert_eq(world.engine.api_selection_is_current("x"), false)
			helpers.assert_eq(world.engine.api_selection_is_current({}), false)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt, function() return true end), true)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt, function() return "yes" end), false)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt, function() error("gone") end), false)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt, "x"), false)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt, function()
				world.engine.finish_api_selection(receipt, false, true)
				return true
			end), false, "forgotten while its source was checked")
		end)
		with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
			local receipt = world.engine.begin_api_selection()
			world.engine.finish_api_selection(receipt, true, true)
			world.engine.acquire_configuration(settled_owner())
			helpers.assert_eq(world.engine.api_selection_is_current(receipt), false, "another owner holds the engine")
		end)
	end)
end)

helpers.describe("engine runtime: admitting an API entry selection, part 3", function()
	helpers.it("is refused while paused, unreadable, on Ollama or closed", function()
		local refusals = {
			paused = function(world) world.paused = true end,
			unknown = function(world) world.on_pause_check = function() error("no state") end end,
			path = function(world) world.on_path = function() error("no home") end end,
			failing = function(world) world.preferences.get_many = function() error("no file") end end,
			empty = function(world) world.preferences.get_many = function() return nil, { status = "ok" } end end,
			sourceless = rewriting(function(values) return values end),
			ollama = function(world) world.engine.set_backend("ollama") end,
			reconfigured = CLOSINGS[1], closed = CLOSINGS[2],
			stopped = function(world) world.on_path = function() world.on_path = nil; world.engine.stop_runtime() end end,
			revised = function(world) world.on_path = function() world.on_path = nil; world.engine.cancel() end end,
			taken = function(world) world.on_path = function() world.on_path = nil; CLOSINGS[1](world) end end,
			shut = function(world) world.on_path = function() world.on_path = nil; CLOSINGS[2](world) end end,
		}
		-- A refusal decided on what was read revokes nothing that runs.
		local unchanged = { paused = true, unknown = true, path = true, failing = true, empty = true, sourceless = true,
			ollama = true }
		for name, refuse in pairs(refusals) do
			with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
				refuse(world)
				local revision = world.engine.streaming_revision()
				helpers.assert_nil(world.engine.begin_api_selection(), name)
				if unchanged[name] then helpers.assert_eq(world.engine.streaming_revision(), revision, name) end
			end)
		end
	end)

	helpers.it("retires the probe and withdraws the work first, and stops at any change", function()
		with_engine({ enabled = false, prefs = { [BACKEND] = "api" } }, function(world)
			world.engine.enable()
			world.admission_cancel = false
			helpers.assert_nil(world.engine.begin_api_selection())
			world.admission_cancel = true
			world.admission_cancels = 0
			local receipt = world.engine.begin_api_selection()
			helpers.assert_not_nil(receipt)
			helpers.assert_eq(world.admission_cancels, 1)
			world.engine.finish_api_selection(receipt, false, true)
			world.on_admission_cancel = function() world.on_admission_cancel = nil; world.engine.stop_runtime() end
			local withdrawn = 0
			local withdraw = world.engine.withdraw
			world.engine.withdraw = function(...) withdrawn = withdrawn + 1; return withdraw(...) end
			helpers.assert_nil(world.engine.begin_api_selection())
			helpers.assert_eq(withdrawn, 0)
			world.engine.withdraw = function(...) withdrawn = withdrawn + 1; world.engine.stop_runtime(); return withdraw(...) end
			helpers.assert_nil(world.engine.begin_api_selection())
			helpers.assert_eq(withdrawn, 1)
			helpers.assert_eq(world.engine.can_configure_local_servers(), true, "nothing is held")
		end)
		with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
			local acquire = world.engine.acquire_configuration
			world.engine.acquire_configuration = function(owner)
				local acquired = acquire(owner)
				world.path = "/other/config.toml"
				return acquired
			end
			helpers.assert_nil(world.engine.begin_api_selection(), "stale before it was handed out")
			helpers.assert_eq(world.engine.can_configure_local_servers(), true, "and released")
			world.engine.acquire_configuration = function() return false end
			helpers.assert_nil(world.engine.begin_api_selection())
		end)
	end)
end)

helpers.describe("engine runtime: a configuration change owns the engine", function()
	helpers.it("one owner at a time, released only once settled", function()
		with_engine(nil, function(world)
			local pending = true
			local owner = { pending = function() return pending end }
			local revision = world.engine.streaming_revision()
			local receipt = world.engine.capture_runtime_response()
			helpers.assert_eq(world.engine.acquire_configuration("x"), false)
			helpers.assert_eq(world.engine.acquire_configuration(owner), true)
			helpers.assert_eq(world.engine.streaming_revision(), revision + 1)
			helpers.assert_eq(world.engine.acquire_configuration(settled_owner()), false)
			helpers.assert_eq(world.engine.release_configuration(settled_owner()), false)
			helpers.assert_eq(world.engine.release_configuration(owner), false, "still pending")
			pending = false
			helpers.assert_eq(world.engine.release_configuration(owner), true)
			helpers.assert_eq(world.engine.runtime_response_current(receipt, "o"), false, "requests before it are over")
			world.engine.shutdown_runtime()
			helpers.assert_eq(world.engine.acquire_configuration(owner), false)
		end)
	end)

	helpers.it("quiescing cancels every kind of work", function()
		with_engine({ enabled = true, prefs = { ["llm.trigger.debounce_ms"] = 500 } }, function(world)
			local owner = settled_owner()
			helpers.assert_eq(world.engine.quiesce_configuration(owner), false, "an owner that holds nothing")
			helpers.assert_eq(world.selection_cancels, 0, "and cancels nothing")
			world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
			world.engine.translate_selection("de")
			world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			helpers.assert_true(world.engine.acquire_configuration(owner))
			helpers.assert_nil(world.engine.configuration_snapshot(owner), "a timer is armed")
			world.cancels.ollama, world.selection_cancels = 0, 0
			local reasons = {}
			world.engine.drop_vision = function(reason) reasons[#reasons + 1] = "vision:" .. reason end
			world.engine.drop_agent_triage = function(reason) reasons[#reasons + 1] = "triage:" .. reason end
			local hides = world.hides
			helpers.assert_eq(world.engine.quiesce_configuration(owner), true)
			helpers.assert_eq(table.concat(reasons, "|"), "vision:configuration change|triage:configuration change")
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			helpers.assert_eq(world.cancels.ollama, 1)
			helpers.assert_eq(world.cancels.remote, 1)
			helpers.assert_eq(world.selection_cancels, 1)
			helpers.assert_eq(world.hides, hides + 1)
			helpers.assert_eq(world.engine.is_predicting(), false)
			helpers.assert_eq(world.engine.configuration_snapshot(owner).enabled, true)
			helpers.assert_nil(world.engine.configuration_snapshot(settled_owner()))
		end)
	end)
end)

helpers.describe("engine runtime: a configuration change owns the engine, part 2", function()
	helpers.it("quiescing a request in flight leaves its late answer nothing to show", function()
		with_engine(nil, function(world)
			local owner = settled_owner()
			world.engine.predict("Bonjour ")
			local request = world.chats[1]
			world.engine.acquire_configuration(owner)
			helpers.assert_nil(world.engine.configuration_snapshot(owner), "a request is in flight")
			helpers.assert_eq(world.engine.quiesce_configuration(owner), true)
			helpers.assert_not_nil(world.engine.configuration_snapshot(owner))
			world.engine.release_configuration(owner)
			request.on_done(" est bien faite")
			helpers.assert_eq(world.engine.has_suggestions(), false)
		end)
		with_engine({ prefs = { ["llm.profiles.num_predictions"] = 1, ["llm.trigger.min_request_interval_ms"] = 5000 } },
			function(world)
				local owner = settled_owner()
				world.engine.predict("Bonjour ")
				world.chats[1].on_done(" est bien faite")
				helpers.assert_eq(world.engine.has_suggestions(), true)
				world.engine.acquire_configuration(owner)
				helpers.assert_eq(world.engine.quiesce_configuration(owner), true)
				helpers.assert_eq(world.engine.has_suggestions(), false, "the offer is gone")
				world.engine.release_configuration(owner)
				world.engine.predict("Bonjour ")
				helpers.assert_eq(world.scheduler.activeCount(), 1, "a request waiting its interval")
				world.engine.acquire_configuration(owner)
				helpers.assert_eq(world.engine.quiesce_configuration(owner), true)
				helpers.assert_eq(world.scheduler.activeCount(), 0)
				helpers.assert_not_nil(world.engine.configuration_snapshot(owner))
			end)
	end)
end)

helpers.describe("engine runtime: a configuration change owns the engine, part 3", function()
	helpers.it("any part that does not stop leaves the change waiting", function()
		local refusals = {
			selection = function(world) world.selection_cancel = false end,
			reader = function(world) world.on_selection_cancel = function() error("gone") end end,
			runtime = function(world) world.warmup_stop = false end,
			probe = function(world) world.admission_cancel = false end,
			ollama = function(world) world.backend_cancel.ollama = false end,
			remote = function(world) world.backend_cancel.remote = false end,
			tooltip = function(world) world.hide_result = false end,
		}
		for name, refuse in pairs(refusals) do
			with_engine({ enabled = false }, function(world)
				local owner = settled_owner()
				world.engine.enable()
				world.engine.acquire_configuration(owner)
				refuse(world)
				helpers.assert_eq(world.engine.quiesce_configuration(owner), false, name)
				helpers.assert_eq(world.engine.apply_configuration(owner, { enabled = true }), false, name)
				helpers.assert_eq(world.engine.is_enabled(), false, name)
			end)
		end
		with_engine(nil, function(world)
			local owner = settled_owner()
			world.engine.acquire_configuration(owner)
			world.on_selection_cancel = function() world.engine.release_configuration(owner) end
			helpers.assert_eq(world.engine.quiesce_configuration(owner), false, "released meanwhile")
		end)
		with_engine(nil, function(world)
			local owner, name = settled_owner(), "ai.engine.api.api_remote"
			world.engine.acquire_configuration(owner)
			package.loaded[name] = nil
			package.preload[name] = function() error("missing") end
			local quiet = world.engine.quiesce_configuration(owner)
			package.preload[name] = nil
			helpers.assert_eq(quiet, false, "a backend that cannot be asked to stop")
		end)
		for _, armed in ipairs({ "debounce", "interval" }) do
			with_engine({ prefs = { ["llm.trigger.debounce_ms"] = 500, ["llm.trigger.min_request_interval_ms"] = 5000 } },
				function(world)
					local owner, refused = settled_owner(), true
					local cancel = world.scheduler.cancel
					world.scheduler.cancel = function(timer) if refused then return false end return cancel(timer) end
					if armed == "debounce" then world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
					else
						world.engine.predict("Bonjour ")
						world.engine.dismiss()
						world.engine.predict("Bonjour ")
					end
					helpers.assert_eq(world.scheduler.activeCount(), 1)
					world.engine.acquire_configuration(owner)
					helpers.assert_eq(world.engine.quiesce_configuration(owner), false, armed)
					helpers.assert_eq(world.engine.quiesce_configuration(owner), false, armed .. " again")
					helpers.assert_nil(world.engine.configuration_snapshot(owner))
					refused = false
					helpers.assert_eq(world.engine.quiesce_configuration(owner), true, armed)
					helpers.assert_eq(world.scheduler.activeCount(), 0)
				end)
		end
		with_engine({ init = { cancel_selection = false, overlay = false } }, function(world)
			local owner = settled_owner()
			world.engine.acquire_configuration(owner)
			helpers.assert_eq(world.engine.quiesce_configuration(owner), true, "no reader, no tooltip, no probe")
		end)
	end)

	helpers.it("a snapshot waits for a pending probe and the runtime's debt", function()
		with_engine({ enabled = false }, function(world)
			local owner = settled_owner()
			world.build_owner()
			world.engine.acquire_configuration(owner)
			helpers.assert_eq(world.engine.configuration_snapshot(owner).enabled, false)
			world.admission_pending = true
			helpers.assert_nil(world.engine.configuration_snapshot(owner))
			world.admission_pending = false
			world.debt = true
			helpers.assert_nil(world.engine.configuration_snapshot(owner))
		end)
	end)
end)

helpers.describe("engine runtime: a configuration change owns the engine, part 4", function()
	helpers.it("applies the wanted state once quiet, live mode ending with the AI", function()
		with_engine(nil, function(world)
			local owner = settled_owner()
			local reasons = {}
			world.engine.stop_live = function(reason, notice) reasons[#reasons + 1] = reason .. ":" .. tostring(notice) end
			helpers.assert_eq(world.engine.apply_configuration(owner, { enabled = false }), false, "not the owner")
			world.engine.acquire_configuration(owner)
			helpers.assert_eq(world.engine.apply_configuration(owner, { enabled = "no" }), false)
			helpers.assert_eq(world.engine.is_enabled(), true)
			helpers.assert_eq(world.engine.apply_configuration(owner, { enabled = false }), true)
			helpers.assert_eq(world.engine.is_enabled(), false)
			helpers.assert_eq(table.concat(reasons, "|"), "AI switched off:false")
			helpers.assert_eq(world.engine.apply_configuration(owner, { enabled = true }), true)
			helpers.assert_eq(world.engine.is_enabled(), true)
			helpers.assert_eq(#reasons, 1)
			world.engine.shutdown_runtime()
			helpers.assert_eq(world.engine.apply_configuration(owner, { enabled = false }), false)
			helpers.assert_eq(world.engine.is_enabled(), true)
		end)
	end)
end)
