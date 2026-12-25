--- tests/unit/ai/engine/core/test_core_profile_warmup_timer.lua

--- ==============================================================================
--- MODULE: LLM core, the deferred warmup of a profile switch
--- DESCRIPTION:
--- Switching profile primes the new prompt one run-loop turn later. That one
--- timer has a single owner: it runs once, for the identity it was armed for,
--- never across a pause, and a switch whose timer is refused is rolled back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine_core_ports_fixture")
local entry, with_core = Fixture.entry, Fixture.with_core

--- A running core on Ollama with the "basic" profile and no pending timer.
--- Both local backends share one model name, so a backend switch alone is visible.
local function with_live_core(options, body)
	with_core(options, function(core, world)
		helpers.assert_true(core.set_backend("ollama"))
		helpers.assert_true(core.set_llm_model_ollama("fixture-model"))
		helpers.assert_true(core.set_llm_model_mlx("fixture-model"))
		helpers.assert_true(core.set_active_profile("basic"))
		helpers.assert_true(core.set_runtime_llm_enabled(true))
		for index = #world.timers, 1, -1 do world.timers[index] = nil end
		body(core, world)
	end)
end

helpers.describe("the deferred warmup of a profile switch", function()
	helpers.it("primes the new profile once, on the next turn", function()
		with_live_core({}, function(core, world)
			helpers.assert_eq(core.set_active_profile("advanced"), true)
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_eq(world.timers[1].delay, 0)
			helpers.assert_eq(#world.warmups, 0)
			helpers.assert_true(world.timers[1].fire())
			helpers.assert_eq(#world.warmups, 1)
			helpers.assert_eq(world.warmups[1].args[1], "fixture-model")
			helpers.assert_eq(world.warmups[1].args[2].id, "advanced")
			world.timers[1].fn()
			helpers.assert_eq(#world.warmups, 1, "a repeated delivery primes nothing")
			helpers.assert_eq(core.set_active_profile("basic"), true, "the finished timer is no obstacle")
			helpers.assert_eq(#world.cancels, 0)
		end)
	end)

	helpers.it("waits for a stop the system refused, then primes once", function()
		with_live_core({}, function(core, world)
			helpers.assert_true(core.set_active_profile("advanced"))
			world.timers[1].fire(true)
			helpers.assert_eq(#world.warmups, 0, "the native timer is still live")
			world.timers[1].fn()
			helpers.assert_eq(#world.warmups, 0)
			world.timers[1].settle()
			helpers.assert_eq(#world.warmups, 1)
			helpers.assert_eq(core.set_active_profile("basic"), true)
			helpers.assert_eq(#world.cancels, 0, "the settled timer was released")
		end)
	end)

	helpers.it("primes after the arming when the timer was delivered during it", function()
		with_live_core({}, function(core, world)
			local during
			world.during_after = function(call)
				call.handle.timer = nil
				call.fn()
				during = #world.warmups
			end
			helpers.assert_eq(core.set_active_profile("advanced"), true)
			helpers.assert_eq(during, 0, "nothing runs inside the arming")
			helpers.assert_eq(#world.warmups, 1)
		end)
	end)

	helpers.it("primes nothing when an arming that already delivered its timer is refused", function()
		with_live_core({}, function(core, world)
			world.after_mode = "settled"
			world.during_after = function(call) call.fn() end
			helpers.assert_eq(core.set_active_profile("advanced"), false)
			helpers.assert_eq(#world.warmups, 0)
			helpers.assert_eq(core.get_active_profile().id, "basic")
		end)
	end)

	helpers.it("primes nothing when the scheduler stops the timer before its delivery", function()
		with_live_core({}, function(core, world)
			helpers.assert_true(core.set_active_profile("advanced"))
			world.timers[1].settle()
			helpers.assert_eq(#world.warmups, 0, "a shutdown is not a delivery")
			helpers.assert_eq(core.set_active_profile("basic"), true)
		end)
	end)
end)

helpers.describe("a profile switch that primes nothing", function()
	helpers.it("arms nothing while the AI is off, or without a model", function()
		with_live_core({}, function(core, world)
			helpers.assert_true(core.set_backend("api"))
			helpers.assert_eq(core.set_active_profile("advanced"), true, "no active API entry, no model")
			helpers.assert_eq(core.get_active_profile().id, "advanced")
			helpers.assert_true(core.set_backend("ollama"))
			helpers.assert_true(core.set_runtime_llm_enabled(false))
			helpers.assert_eq(core.set_active_profile("basic"), true)
			helpers.assert_eq(core.get_active_profile().id, "basic")
			helpers.assert_eq(world.logged("debug", "runtime LLM disabled — skipping warmup for 'basic'"), 2)
			helpers.assert_eq(#world.timers, 0)
		end)
	end)

	helpers.it("refuses a profile id that is not text", function()
		with_live_core({}, function(core, world)
			helpers.assert_eq(core.set_active_profile(5), false)
			helpers.assert_eq(core.get_active_profile().id, "basic")
			helpers.assert_eq(#world.timers, 0)
		end)
	end)

	helpers.it("refuses a switch from inside the warmup it is running", function()
		with_live_core({}, function(core, world)
			local nested
			world.ollama.warmup = function() nested = core.set_active_profile("basic"); return true end
			helpers.assert_true(core.set_active_profile("advanced"))
			helpers.assert_true(world.timers[1].fire())
			helpers.assert_eq(nested, false)
			helpers.assert_eq(core.get_active_profile().id, "advanced")
			helpers.assert_eq(world.logged("error", "prior deferred warmup remains owned; sibling refused"), 1)
			world.ollama.warmup = function() return true end
			helpers.assert_eq(core.set_active_profile("basic"), true)
		end)
	end)

	helpers.it("records a warmup that raises and releases its timer", function()
		with_live_core({}, function(core, world)
			core.warmup_model = function() error("priming exploded") end
			helpers.assert_true(core.set_active_profile("advanced"))
			helpers.assert_true(world.timers[1].fire())
			helpers.assert_eq(world.logged("error", "Deferred profile warmup callback raised: "), 1)
			helpers.assert_eq(world.logged("error", "priming exploded"), 1)
			helpers.assert_eq(core.pause_deferred_profile_warmup(), true)
			helpers.assert_eq(core.set_active_profile("basic"), true)
		end)
	end)
end)

helpers.describe("the identity a deferred warmup was armed for", function()
	-- The pause owner is asked just before the priming: a change made from there
	-- lands after the timer's own fence and must still be noticed.
	for _, case in ipairs({
		{ name = "the backend changed", change = function(core) core.set_backend("mlx") end },
		{ name = "the model changed", change = function(core) core.set_llm_model_ollama("other-model") end },
		{ name = "the AI was turned off", change = function(core) core.set_runtime_llm_enabled(false) end,
			line = "runtime LLM disabled before deferred warmup — discarding dispatch for 'fixture-model'" },
		{ name = "the profile changed again", change = function(core) core.set_active_profile("basic") end },
	}) do
		helpers.it("is no longer primed once " .. case.name, function()
			with_live_core({}, function(core, world)
				local change = nil
				world.pause_owner({ is_paused = function()
					local pending = change
					change = nil
					if pending then pending(core) end
					return false
				end })
				helpers.assert_true(core.set_active_profile("advanced"))
				change = case.change
				helpers.assert_true(world.timers[1].fire())
				helpers.assert_eq(#world.warmups, 0)
				helpers.assert_eq(world.logged("debug", case.line
					or "identity changed before deferred warmup fired — discarding stale dispatch for 'fixture-model'"), 1)
			end)
		end)
	end

	helpers.it("is no longer primed once another API entry serves the same model", function()
		with_live_core({}, function(core, world)
			world.set_remote({ entry("a", "keychain:a", "same"), entry("b", "keychain:b", "same") }, "a")
			helpers.assert_true(core.set_backend("api"))
			helpers.assert_true(core.set_active_profile("advanced"))
			world.remote.set_active_entry_id("b")
			helpers.assert_true(world.timers[1].fire())
			helpers.assert_eq(#world.warmups, 0)

			helpers.assert_true(core.set_active_profile("basic"))
			helpers.assert_true(world.timers[2].fire())
			helpers.assert_eq(#world.warmups, 1, "an unchanged entry is primed")
			helpers.assert_eq(world.warmups[1].backend, "api")
		end)
	end)

	helpers.it("ignores a change of the API entries under a local backend", function()
		with_live_core({}, function(core, world)
			helpers.assert_true(core.set_active_profile("advanced"))
			world.set_remote({ entry("a", "keychain:a") }, "a")
			helpers.assert_true(world.timers[1].fire())
			helpers.assert_eq(#world.warmups, 1)
		end)
	end)
end)

helpers.describe("an identity that changes while a profile switch is prepared", function()
	helpers.it("rolls the switch back when the API entry changes while it is prepared", function()
		with_live_core({}, function(core, world)
			world.set_remote({ entry("a", "keychain:a", "same"), entry("b", "keychain:b", "same") }, "a")
			helpers.assert_true(core.set_backend("api"))
			world.pause_owner({ is_paused = function() world.remote.set_active_entry_id("b"); return false end })
			helpers.assert_eq(core.set_active_profile("advanced"), false)
			helpers.assert_eq(core.get_active_profile().id, "basic")
			helpers.assert_eq(#world.timers, 0)
		end)
	end)

	helpers.it("keeps the profile a nested switch chose even when the outer one wanted the same", function()
		with_live_core({}, function(core, world)
			local nested
			world.pause_owner({ is_paused = function()
				if nested == nil then
					nested = false
					nested = core.set_active_profile("advanced")
				end
				return false
			end })
			helpers.assert_eq(core.set_active_profile("advanced"), false)
			helpers.assert_eq(nested, true)
			helpers.assert_eq(core.get_active_profile().id, "advanced")
			helpers.assert_eq(#world.timers, 1)
		end)
	end)

	helpers.it("keeps the profile a nested switch chose while the outer one is prepared", function()
		with_live_core({}, function(core, world)
			local nested
			world.pause_owner({ is_paused = function()
				if nested == nil then
					nested = false
					nested = core.set_active_profile("advanced")
				end
				return false
			end })
			helpers.assert_true(core.set_user_profiles({ { id = "outer", label = "Outer", system_single = "X" } }))
			helpers.assert_eq(core.set_active_profile("outer"), false)
			helpers.assert_eq(nested, true)
			helpers.assert_eq(core.get_active_profile().id, "advanced")
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_true(world.timers[1].fire())
			helpers.assert_eq(world.warmups[1].args[2].id, "advanced")
		end)
	end)
end)

helpers.describe("a deferred warmup across a pause", function()
	for _, case in ipairs({
		{ name = "a paused script", control = { is_paused = function() return true end } },
		{ name = "an unreadable pause state", control = { is_paused = function() error("unreadable") end } },
		{ name = "a pause in progress", control = { is_pause_transition_pending = function() return true end } },
		{ name = "an unreadable pause transition",
			control = { is_pause_transition_pending = function() error("unreadable") end } },
	}) do
		helpers.it("is not armed under " .. case.name .. ", and the profile stays", function()
			with_live_core({}, function(core, world)
				world.pause_owner(case.control)
				helpers.assert_eq(core.set_active_profile("advanced"), false)
				helpers.assert_eq(core.get_active_profile().id, "basic")
				helpers.assert_eq(#world.timers, 0)
				helpers.assert_eq(world.logged("debug",
					"stale or paused runtime refused deferred warmup for 'fixture-model'"), 1)
			end)
		end)

		helpers.it("is dropped when it fires under " .. case.name, function()
			with_live_core({}, function(core, world)
				helpers.assert_true(core.set_active_profile("advanced"))
				world.pause_owner(case.control)
				helpers.assert_true(world.timers[1].fire())
				helpers.assert_eq(#world.warmups, 0)
				world.pause_owner(nil)
				world.timers[1].fn()
				helpers.assert_eq(#world.warmups, 0, "resuming never replays it")
				helpers.assert_eq(core.set_active_profile("basic"), true)
			end)
		end)
	end

	helpers.it("is not armed when a pause joined it while the switch was prepared", function()
		with_live_core({}, function(core, world)
			world.pause_owner({ is_paused = function()
				helpers.assert_true(core.pause_deferred_profile_warmup())
				return false
			end })
			helpers.assert_eq(core.set_active_profile("advanced"), false)
			helpers.assert_eq(core.get_active_profile().id, "basic")
			helpers.assert_eq(#world.timers, 0)
		end)
	end)

	helpers.it("runs under a pause owner that is neither paused nor pausing", function()
		with_live_core({}, function(core, world)
			world.pause_owner({
				get_pause_epoch = function() return 4 end,
				is_paused = function() return false end,
				is_pause_transition_pending = function() return false end,
			})
			helpers.assert_true(core.set_active_profile("advanced"))
			helpers.assert_true(world.timers[1].fire())
			helpers.assert_eq(#world.warmups, 1)
		end)
	end)
end)

helpers.describe("a deferred warmup whose pause epoch moved", function()
	-- The epoch read when arming and the one read when firing. An owner that is
	-- not loaded yet counts as epoch zero; one that cannot answer matches no epoch.
	local function broken() error("unreadable epoch") end
	for _, case in ipairs({
		{ name = "a pause and a resume went by", armed = function() return 4 end,
			fired = function() return 5 end, primed = 0 },
		{ name = "the owner was loaded meanwhile and never paused", fired = function() return 0 end, primed = 1 },
		{ name = "the owner was loaded meanwhile and paused once", fired = function() return 1 end, primed = 0 },
		{ name = "the epoch became unreadable", armed = function() return 0 end, fired = broken, primed = 0 },
		{ name = "the epoch became unreadable after one pause", armed = function() return 1 end,
			fired = broken, primed = 0 },
		{ name = "the epoch is no longer a number", armed = function() return 0 end,
			fired = function() return "later" end, primed = 0 },
	}) do
		helpers.it((case.primed == 1 and "runs" or "is dropped") .. " when " .. case.name, function()
			with_live_core({}, function(core, world)
				if case.armed then world.pause_owner({ get_pause_epoch = case.armed }) end
				helpers.assert_true(core.set_active_profile("advanced"))
				world.pause_owner({ get_pause_epoch = case.fired })
				helpers.assert_true(world.timers[1].fire())
				helpers.assert_eq(#world.warmups, case.primed)
			end)
		end)
	end
end)

helpers.describe("stopping a deferred warmup", function()
	helpers.it("is stopped at the pause itself, which reports a refused stop", function()
		with_live_core({}, function(core, world)
			helpers.assert_eq(core.pause_deferred_profile_warmup(), true, "nothing to stop")
			helpers.assert_true(core.set_active_profile("advanced"))
			world.cancel_refusals = 1
			helpers.assert_eq(core.pause_deferred_profile_warmup(), false)
			helpers.assert_eq(world.logged("error",
				"cancellation for prediction pause remains unsettled: false."), 1)
			world.timers[1].fn()
			helpers.assert_eq(core.pause_deferred_profile_warmup(), true)
			helpers.assert_eq(#world.warmups, 0)
			helpers.assert_nil(world.timers[1].handle.timer)
		end)
	end)

	helpers.it("does not claim a stop that a nested change of the AI switch took over", function()
		with_live_core({}, function(core, world)
			helpers.assert_true(core.set_active_profile("advanced"))
			world.during_cancel = function(handle)
				handle.timer = nil
				helpers.assert_true(core.set_runtime_llm_enabled(false))
			end
			helpers.assert_eq(core.set_llm_model_ollama("other-model"), false)
			helpers.assert_eq(core.get_current_model(), "fixture-model")
		end)
	end)

	helpers.it("blocks a new profile and a new registry while it cannot be stopped, even with the AI off", function()
		for _, case in ipairs({
			{ reason = "profile replacement", line = "set_active_profile: prior deferred warmup remains owned",
				change = function(core) return core.set_active_profile("basic") end },
			{ reason = "profile registry replacement",
				line = "set_user_profiles: deferred profile warmup cleanup remains owned.",
				change = function(core) return core.set_user_profiles({ { id = "advanced", label = "Changed" } }) end },
		}) do
			with_live_core({}, function(core, world)
				helpers.assert_true(core.set_active_profile("advanced"))
				local label = core.get_active_profile().label
				world.cancel_refusals = 2
				helpers.assert_eq(core.set_runtime_llm_enabled(false), false)
				helpers.assert_eq(case.change(core), false)
				helpers.assert_eq(core.get_active_profile().id, "advanced")
				helpers.assert_eq(core.get_active_profile().label, label)
				helpers.assert_eq(world.logged("error", "cancellation for " .. case.reason .. " remains unsettled"), 1)
				helpers.assert_eq(world.logged("error", case.line), 1)
				helpers.assert_eq(case.change(core), true, "the settled timer frees the change")
			end)
		end
	end)

	helpers.it("yields to a switch made while the old timer was being stopped", function()
		with_live_core({}, function(core, world)
			helpers.assert_true(core.set_active_profile("advanced"))
			world.during_cancel = function(handle)
				handle.timer = nil
				core.set_active_profile("basic")
			end
			helpers.assert_eq(core.pause_deferred_profile_warmup(), false)
			helpers.assert_eq(#world.timers, 2)
			helpers.assert_true(world.timers[2].fire())
			helpers.assert_eq(#world.warmups, 1)
			helpers.assert_eq(world.warmups[1].args[2].id, "basic")
		end)
	end)
end)

helpers.describe("a profile switch whose timer is refused", function()
	for _, case in ipairs({
		{ name = "raises", mode = "raise", detail = "native arming exploded" },
		{ name = "returns nothing", mode = "nothing", detail = "could not be armed: false." },
		{ name = "is refused with nothing left", mode = "settled", detail = "timer could not be armed: false." },
		{ name = "is refused with a live timer", mode = "debt", detail = "timer could not be armed: false.", cancels = 1 },
	}) do
		helpers.it("is rolled back when the arming " .. case.name, function()
			with_live_core({}, function(core, world)
				world.after_mode = case.mode
				helpers.assert_eq(core.set_active_profile("advanced"), false)
				helpers.assert_eq(core.get_active_profile().id, "basic")
				helpers.assert_eq(world.logged("error", case.detail), 1)
				helpers.assert_eq(#world.cancels, case.cancels or 0)
				for _, call in ipairs(world.timers) do call.fn() end
				helpers.assert_eq(#world.warmups, 0)
				local armed = #world.timers
				helpers.assert_eq(core.set_active_profile("advanced"), true, "the switch can be tried again")
				helpers.assert_true(world.timers[armed + 1].fire())
				helpers.assert_eq(#world.warmups, 1)
			end)
		end)
	end

	for _, mode in ipairs({ "false", "raise" }) do
		helpers.it("is rolled back when its settlement cannot be observed: " .. mode, function()
			with_live_core({}, function(core, world)
				world.observe_mode = mode
				helpers.assert_eq(core.set_active_profile("advanced"), false)
				helpers.assert_eq(core.get_active_profile().id, "basic")
				helpers.assert_eq(world.logged("error", "settlement observation failed: "
					.. (mode == "false" and "false." or "")), 1)
				helpers.assert_eq(#world.cancels, 1, "the armed timer is stopped")
				world.timers[1].fn()
				helpers.assert_eq(#world.warmups, 0)
				helpers.assert_eq(core.set_active_profile("advanced"), true)
				helpers.assert_eq(#world.cancels, 1, "a stopped timer is not stopped again")
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "an unobservable timer", observe = "false" },
		{ name = "a refused arming", after = "debt" },
	}) do
		helpers.it("keeps " .. case.name .. " it could not stop as a debt that any setter retries", function()
			with_live_core({}, function(core, world)
				world.observe_mode, world.after_mode, world.cancel_refusals = case.observe, case.after, 1
				helpers.assert_eq(core.set_active_profile("advanced"), false)
				helpers.assert_eq(#world.cancels, 1)
				helpers.assert_eq(core.set_llm_model_ollama("fixture-model"), true)
				helpers.assert_eq(#world.cancels, 2, "even an unchanged value settles the debt")
				helpers.assert_true(world.cancels[1] == world.cancels[2])
				helpers.assert_eq(core.set_active_profile("advanced"), true)
				helpers.assert_eq(#world.cancels, 2)
			end)
		end)
	end

	for _, refusals in ipairs({ 0, 1 }) do
		helpers.it("is rolled back when the AI is turned off during the arming (refused stops: " .. refusals .. ")",
			function()
				with_live_core({}, function(core, world)
					local gate
					world.during_after = function() gate = core.set_runtime_llm_enabled(false) end
					world.cancel_refusals = refusals
					helpers.assert_eq(core.set_active_profile("advanced"), false)
					helpers.assert_eq(gate, false, "a timer still being armed cannot be settled")
					helpers.assert_eq(world.logged("error",
						"set_runtime_llm_enabled: deferred profile warmup cleanup remains owned."), 1)
					helpers.assert_eq(core.get_active_profile().id, "basic")
					helpers.assert_eq(#world.cancels, 1)
					helpers.assert_eq(core.set_runtime_llm_enabled(false), true)
					helpers.assert_eq(#world.cancels, 1 + refusals, "only a refused stop is retried")
					helpers.assert_eq(#world.warmups, 0)
				end)
			end)
	end
end)
