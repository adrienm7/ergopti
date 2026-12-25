--- tests/unit/ai/engine/streaming/test_streaming_handler_failures.lua

--- ==============================================================================
--- MODULE: Streaming Handler Failures, Ownership and Lifecycle
--- DESCRIPTION:
--- Pins the failure callback (dismissal or fallback repaint, the repeated-failure
--- warning), the fail-closed answer to a refused surface, and the single
--- initialisation of the handler's dependencies.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.api.streaming_handler_fixture")

local eq = helpers.assert_eq
local texts, prediction = Fixture.texts, Fixture.prediction

local REPEATED = "Repeated LLM failures (4 consecutive) on backend "

local function fail_times(f, count)
	for _ = 1, count do f.fail() end
end

helpers.describe("streaming handler: a failure with nothing on screen", function()
	helpers.it("dismisses the loading surface of its own session", function()
		Fixture.with_handler(nil, function(f)
			f.fail()
			eq(#f.hides, 1)
			eq(f.hides[1].session_id, 7)
			eq(f.hides[1].guard(), true)
			eq(#f.shows, 0)
			eq(f.resets, 0)
			eq(f.terminals, 1)
			eq(f.logged("warn", "LLM request failed — loading indicator dismissed."), 1)
			eq(f.logs[1].tag, "llm.streaming_handler")
		end)
	end)

	helpers.it("needs no terminal hook", function()
		Fixture.with_handler({ without = { "on_request_terminal" } }, function(f)
			f.fail()
			eq(f.logged("warn", "loading indicator dismissed"), 1)
		end)
	end)

	for _, outcome in ipairs({ "refused", "raised", "superseded" }) do
		helpers.it("does not end the request when the hide is " .. outcome, function()
			Fixture.with_handler(nil, function(f)
				f.hooks.hide = function()
					if outcome == "raised" then error("hide broke") end
					if outcome == "superseded" then f.supersede(); return true end
					return "hidden"
				end
				f.fail()
				eq(f.terminals, 0)
				eq(f.logged("warn", "dismissed"), 0)
				eq(#f.ui_failures, outcome == "superseded" and 0 or 1)
				eq(f.logged("error", "failure handler raised"), 0)
				if outcome ~= "superseded" then eq(f.ui_failures[1].stage, "failure hide") end
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "a newer request", arrange = function(f) f.supersede() end },
		{ name = "a closed runtime", arrange = function(f) f.runtime = false end },
	}) do
		helpers.it("does nothing for " .. case.name, function()
			Fixture.with_handler(nil, function(f)
				case.arrange(f)
				f.fail()
				eq(#f.hides, 0)
				eq(#f.logs, 0)
				fail_times(f, 2)
				f.live_id, f.runtime = 7, true
				f.fail()
				eq(f.logged("warn", REPEATED), 0, "failures nobody waits for must not be counted")
				f.partial("one")
				eq(#f.shows, 0, "the live failure closes the partial stream")
			end)
		end)
	end

	helpers.it("closes the partial stream", function()
		Fixture.with_handler(nil, function(f)
			f.partial("one")
			f.fail()
			local paints = #f.shows
			f.partial("one more")
			eq(#f.shows, paints)
			eq(texts(f.pending.value), " one")
		end)
	end)
end)

helpers.describe("streaming handler: a failure with rows on screen", function()
	for _, case in ipairs({ { index = false, shown = 1 }, { index = 0, shown = 1 }, { index = 2, shown = 2 } }) do
		helpers.it("repaints them settled from index " .. tostring(case.index), function()
			Fixture.with_handler(nil, function(f)
				f.index = case.index or nil
				f.visible.value = true
				f.pending.value = { prediction(" one"), prediction(" two") }
				f.fail()
				eq(#f.hides, 0)
				eq(#f.shows, 1)
				local view = f.last_show()
				eq(view.predictions, f.pending.value)
				eq(view.current_index, case.shown)
				eq(view.enabled, "preview")
				eq(view.info_bar, nil)
				eq(view.shortcut_modifier, "cmd+shift")
				eq(view.indent, 4)
				eq(view.navigation_modifiers, f.context.navigation_mods)
				eq(view.background_color, "tint:ai_prediction")
				eq(view.loading_text, nil)
				eq(view.reserved_count, 2)
				eq(view.session_id, 7)
				eq(view.commit_guard(), true)
				eq(f.resets, 1)
				eq(f.marks, 1)
				eq(f.terminals, 1)
				eq(f.logged("warn", "LLM request failed — n-gram placeholder retained, loading text cleared."), 1)
			end)
		end)
	end

	for _, hook in ipairs({ "show", "reset", "mark" }) do
		helpers.it("does not end the request when " .. hook .. " is refused", function()
			Fixture.with_handler({ without = hook == "mark" and { "on_request_terminal" } or nil }, function(f)
				f.visible.value = true
				f.pending.value = { prediction(" one") }
				f.hooks[hook] = function() return false end
				f.fail()
				eq(f.terminals, 0)
				eq(f.logged("warn", "placeholder retained"), 0)
				eq(#f.ui_failures, 1)
				eq(f.ui_failures[1].stage, ({
					show = "failure fallback render", reset = "dismiss timer reset", mark = "timing update",
				})[hook])
				f.hooks[hook] = nil
				f.fail()
				eq(f.logged("warn", "placeholder retained"), 1)
			end)
		end)
	end
end)

helpers.describe("streaming handler: repeated failures", function()
	helpers.it("warns on every fourth failure in a row", function()
		Fixture.with_handler(nil, function(f)
			fail_times(f, 3)
			eq(f.logged("warn", REPEATED), 0)
			f.fail()
			eq(f.logged("warn", REPEATED .. "'ollama' — server may be down or misconfigured."), 1)
			fail_times(f, 3)
			eq(f.logged("warn", REPEATED), 1)
			f.fail()
			eq(f.logged("warn", REPEATED), 2)
			eq(#f.notifications, 0, "only the MLX server has a notification")
			eq(#f.hides, 8, "the warning does not replace the dismissal")
		end)
	end)

	helpers.it("notifies about the MLX server", function()
		Fixture.with_handler(nil, function(f)
			f.backend = "mlx"
			fail_times(f, 4)
			eq(#f.notifications, 1)
			eq(f.notifications[1].callback, nil)
			eq(helpers.deep_equal(f.notifications[1].attributes, {
				title = "notify.llm_mlx_failures_title", informativeText = "notify.llm_mlx_failures_body",
				alwaysPresent = false, autoWithdraw = true,
			}), true)
		end)
	end)

	helpers.it("dismisses even when the notification raises", function()
		Fixture.with_handler(nil, function(f)
			f.backend = "mlx"
			f.hooks.notify = function() error("notification centre refused") end
			fail_times(f, 4)
			eq(#f.hides, 4)
			eq(f.terminals, 4)
		end)
	end)

	helpers.it("does not dismiss a successor the notification started", function()
		Fixture.with_handler(nil, function(f)
			f.backend = "mlx"
			f.hooks.notify = f.supersede
			fail_times(f, 4)
			eq(#f.hides, 3)
		end)
	end)

	helpers.it("does not warn once naming the backend handed over", function()
		Fixture.with_handler(nil, function(f)
			f.hooks.backend = function() f.supersede(); return "mlx" end
			fail_times(f, 4)
			eq(f.logged("warn", REPEATED), 0)
			eq(#f.notifications, 0)
			eq(#f.hides, 3)
		end)
	end)

	for _, case in ipairs({
		{ name = "a live answer", reset = function(f) f.success({ prediction(" one") }, 1, true) end, warned = 0 },
		{ name = "an explicit reset", reset = function(f) f.handler.reset_failure_count() end, warned = 0 },
		{ name = "no stale answer", reset = function(f)
			f.supersede()
			f.success({ prediction(" one") }, 1, true)
			f.live_id = 7
		end, warned = 1 },
	}) do
		helpers.it("restarts the count after " .. case.name, function()
			Fixture.with_handler(nil, function(f)
				fail_times(f, 3)
				case.reset(f)
				fail_times(f, 3)
				eq(f.logged("warn", REPEATED), case.warned)
				f.fail()
				eq(f.logged("warn", REPEATED), 1)
			end)
		end)
	end
end)

helpers.describe("streaming handler: a refused surface", function()
	helpers.it("is only logged without a cleanup owner", function()
		Fixture.with_handler({ without = { "on_ui_unavailable" } }, function(f)
			f.hooks.show = function() return false end
			f.success({ prediction(" one") }, 1, true)
			eq(f.logged("error", "Tooltip final render did not commit (result: false)."), 1)
			eq(f.logged("error", "Tooltip failure handler is unavailable — request state remains closed locally."), 1)
		end)
	end)

	helpers.it("contains a raising cleanup owner", function()
		Fixture.with_handler(nil, function(f)
			f.hooks.show = function() return false end
			f.hooks.ui_failure = function() error("cleanup broke") end
			f.success({ prediction(" one") }, 1, true)
			eq(f.logged("error", "Tooltip failure handler raised for 'final render': "), 1)
			eq(f.logged("error", "cleanup broke"), 1)
		end)
	end)

	helpers.it("does not clean up on behalf of a newer request", function()
		Fixture.with_handler(nil, function(f)
			f.hooks.show = function() f.supersede(); return false end
			f.success({ prediction(" one") }, 1, true)
			eq(#f.ui_failures, 0)
			eq(f.logged("error", "did not commit"), 1)
		end)
	end)
end)

helpers.describe("streaming handler: who owns the request", function()
	for _, case in ipairs({
		{ name = "without a runtime guard", without = { "runtime_available" }, open = true },
		{ name = "with a raising runtime guard", context = { runtime_available = function() error("closed") end }, open = false },
		{ name = "with a runtime guard answering anything but true", context = { runtime_available = function() return "yes" end }, open = false },
		{ name = "with a raising identity provider", context = { get_fetch_id = function() error("gone") end }, open = false },
	}) do
		helpers.it("is " .. (case.open and "open " or "closed ") .. case.name, function()
			Fixture.with_handler({ without = case.without, context = case.context }, function(f)
				f.fail()
				eq(#f.hides, case.open and 1 or 0)
			end)
		end)
	end
end)

helpers.describe("streaming handler: initialisation", function()
	helpers.it("offers no callback before it", function()
		Fixture.with_handler({ uninitialised = true }, function(f)
			local count = select("#", f.handler.build_callbacks(f.context))
			local partial, success, fail = f.build()
			eq(count, 3)
			eq(partial, nil)
			eq(success, nil)
			eq(fail, nil)
			eq(f.logged("error", "'build_callbacks' called before M.init() — dependencies not initialized."), 2)
		end)
	end)

	helpers.it("commits once and announces it", function()
		Fixture.with_handler({ uninitialised = true }, function(f)
			eq(f.init(), true)
			eq(f.logged("start", "Initializing…"), 1)
			eq(f.logged("success", "Initialized."), 1)
			eq(f.init(), true, "the same dependencies are already committed")
			eq(f.logged("warn", "M.init() called more than once with the active dependencies"), 1)
			eq(f.logged("success", "Initialized."), 1)
			eq(type(select(2, f.build())), "function")
		end)
	end)

	for _, name in ipairs({ "core_llm", "tooltip", "keystats" }) do
		helpers.it("refuses a missing or a second " .. name, function()
			Fixture.with_handler({ uninitialised = true }, function(f)
				local function deps(replacement)
					local result = { core_llm = f.core, tooltip = f.tooltip, keystats = f.keystats }
					result[name] = replacement
					return result
				end
				eq(f.handler.init(deps("foreign")), false)
				eq(f.logged("error", "M.init(): deps." .. name .. " must be a table — module non-functional."), 1)
				eq(select(2, f.build()), nil)
				eq(f.init(), true)
				eq(f.handler.init(deps({})), false)
				eq(f.logged("error", "different dependencies are already active — replacement refused."), 1)
				eq(f.logged("success", "Initialized."), 1)
				f.build()
				f.success({ prediction(" one") }, 1, true)
				eq(#f.shows, 1, "the first dependencies must stay in use")
			end)
		end)
	end

	helpers.it("refuses foreign dependencies", function()
		Fixture.with_handler({ uninitialised = true }, function(f)
			eq(f.handler.init("deps"), false)
			eq(f.logged("error", "M.init(): deps must be a table — module non-functional."), 1)
			eq(f.init(), true)
			eq(f.handler.init(nil), false)
		end)
	end)
end)
