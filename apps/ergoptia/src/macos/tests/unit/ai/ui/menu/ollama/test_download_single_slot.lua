--- tests/unit/ai/ui/menu/ollama/test_download_single_slot.lua

--- =============================================================================
--- MODULE: Ollama Download Exact-Owner Regression
--- DESCRIPTION:
--- Proves that the single pull slot retains its exact native task until the
--- completion callback settles cancellation, and that every rejected or failed
--- request receives one terminal callback without publishing stale model state.
--- =============================================================================

local helpers = require("tests.helpers")

local with_fixture = require("tests.support.ai.ollama.ollama_pull_fixture").with_fixture

local function start_pull(fixture, target)
	local terminal = { success = 0, cancel = 0, reasons = {} }
	local accepted = fixture.manager.pull_model(target or "model-A", target or "model-A",
		function() terminal.success = terminal.success + 1; return true end,
		function(reason)
			terminal.cancel = terminal.cancel + 1
			terminal.reasons[#terminal.reasons + 1] = reason
			return true
		end,
		{ is_current = function() return true end })
	return accepted, terminal
end

local function assert_cancel_refusal(mode)
	with_fixture({ terminate_mode = mode }, function(f)
		local accepted, terminal = start_pull(f)
		helpers.assert_eq(accepted, true)
		local owner = f.active_tasks.ollama_pull
		helpers.assert_eq(f.progress.on_cancel(), false)
		helpers.assert_true(f.active_tasks.ollama_pull == owner)
		helpers.assert_eq(terminal.cancel, 1)
		helpers.assert_eq(terminal.success, 0)

		f.set_terminate_mode("self")
		helpers.assert_eq(f.progress.on_cancel(), true)
		helpers.assert_true(f.active_tasks.ollama_pull == owner)
		owner.on_done(0)
		helpers.assert_nil(f.active_tasks.ollama_pull)
		helpers.assert_eq(terminal.cancel, 1)
		helpers.assert_eq(f.effects.runtime, 0)
		helpers.assert_eq(f.effects.saves, 0)
	end)
end

helpers.describe("HS-010 Ollama download shared slot", function()
	for _, options in ipairs({ { show_result = false }, { show_replaced = true } }) do
		helpers.it("(ollama-ui-session-owner) does not adopt a "
			.. (options.show_replaced and "superseded" or "refused") .. " show", function()
			with_fixture(options, function(f)
				helpers.assert_true(start_pull(f, "model-A"))
				helpers.assert_nil(f.progress.updates)
				f.pulls[1].on_done(2)
				helpers.assert_eq(f.progress.completes, 0)
				helpers.assert_nil(f.active_tasks.ollama_pull)
			end)
		end)
	end

	helpers.it("(ollama-ui-session-owner) fences cancelled completion through the real shared window", function()
		with_fixture({ real_window = true }, function(f)
			local accepted, terminal = start_pull(f, "model-A")
			helpers.assert_true(accepted)
			local native = f.native_window()
			native.opts.on_navigation("didFinishNavigation")
			local owner = f.pulls[1]
			-- The native-close callback cancels A but does not destroy its task owner.
			native.opts.on_close()
			helpers.assert_eq(owner.terminate_calls, 1,
				"native close must cancel A even after the window becomes inactive")
			helpers.assert_eq(f.progress.aborts, 1)
			local successor_cancels = 0
			helpers.assert_true(f.window.show({ kind = "mlx_model", model = "model-B",
				on_cancel = function() successor_cancels = successor_cancels + 1 end,
			}))
			local successor = f.native_window()
			successor.opts.on_navigation("didFinishNavigation")
			native.opts.on_close()
			helpers.assert_eq(successor_cancels, 0, "a retired native close must not cancel B")
			helpers.assert_eq(owner.terminate_calls, 1)
			helpers.assert_eq(f.progress.aborts, 1)
			local before = #successor.codes
			owner.on_done(15)
			helpers.assert_eq(#successor.codes, before, "A must not emit done() into B")
			helpers.assert_eq(terminal.cancel, 1)
			helpers.assert_nil(f.active_tasks.ollama_pull)
		end)
	end)

	helpers.it("(ollama-ui-session-owner) refuses an old retry without reclaiming the shared window", function()
		with_fixture({}, function(f)
			helpers.assert_true(start_pull(f, "model-A"))
			local retry = f.progress.on_retry
			f.pulls[1].on_done(2)
			package.loaded["updater.ui.download_window"].show({ kind = "mlx_model", model = "model-B" })
			helpers.assert_eq(retry(), false)
			helpers.assert_eq(f.progress.shows, 2)
			helpers.assert_eq(#f.pulls, 1)
		end)
	end)

	for _, outcome in ipairs({ "cancel", "stream", "success", "failure" }) do
		helpers.it("(ollama-ui-session-owner) ignores old " .. outcome .. " after shared-window replacement", function()
			with_fixture({}, function(f)
				local accepted, terminal = start_pull(f, "model-A")
				helpers.assert_true(accepted)
				if outcome == "cancel" then helpers.assert_true(f.progress.on_cancel()) end
				package.loaded["updater.ui.download_window"].show({ kind = "mlx_model", model = "model-B" })
				local completes, updates = f.progress.completes, f.progress.updates
				if outcome == "stream" then f.pulls[1].on_stream(nil, "old progress\n", "")
				else f.pulls[1].on_done(outcome == "success" and 0 or 15) end
				helpers.assert_eq(f.progress.completes, completes, "old completion must not mutate the successor")
				helpers.assert_eq(f.progress.updates, updates, "old progress must not mutate the successor")
				if outcome == "cancel" then helpers.assert_eq(terminal.cancel, 1) end
			end)
		end)
	end

	helpers.it("(ollama-pull-byte-progress) turns the managed pull's byte lines into the window's percent", function()
		with_fixture({}, function(f)
			helpers.assert_true(start_pull(f, "model-A"))
			f.pulls[1].on_stream(nil, "OLLAMA_PULL_BYTES 1000 4000\nOLLAMA_PULL_BYTES 3000 4000\n", "")
			local last = f.progress.last_update
			helpers.assert_not_nil(last, "a byte line updates the window")
			helpers.assert_eq(last.pct, 75, "the percent comes from the last byte line")
			helpers.assert_eq(last.done, 3000)
			helpers.assert_eq(last.total, 4000)
		end)
	end)

	-- A status-only chunk passed no bytes, so the window fell back to 0 % and
	-- lost the size while Ollama verified the digest of a finished download.
	helpers.it("(ollama-pull-status-keeps-bytes) keeps the last byte figures across a status-only chunk", function()
		with_fixture({}, function(f)
			helpers.assert_true(start_pull(f, "model-A"))
			f.pulls[1].on_stream(nil, "OLLAMA_PULL_BYTES 3900 4000\n", "")
			f.pulls[1].on_stream(nil, "OLLAMA_PULL_STATUS verifying_digest\n", "")
			local last = f.progress.last_update
			helpers.assert_not_nil(last, "a status line updates the window")
			helpers.assert_eq(last.pct, 97.5, "a status line must not reset the percent")
			helpers.assert_eq(last.done, 3900, "a status line keeps the bytes received")
			helpers.assert_eq(last.total, 4000, "a status line keeps the total")
		end)
	end)

	-- The worker sums the layers seen so far: a layer that joins after the
	-- weights grows the total, which must not take back the percent shown.
	helpers.it("(macos-pull-layer-sum) never lowers the percent when a new layer joins the total", function()
		with_fixture({}, function(f)
			helpers.assert_true(start_pull(f, "model-A"))
			f.pulls[1].on_stream(nil, "OLLAMA_PULL_BYTES 900 900\n", "")
			f.pulls[1].on_stream(nil, "OLLAMA_PULL_BYTES 900 1000\n", "")
			local last = f.progress.last_update
			helpers.assert_eq(last.pct, 100, "the percent shown is kept")
			helpers.assert_eq(last.done, 900, "the bytes are the pull's own")
			helpers.assert_eq(last.total, 1000, "the total grows with the new layer")
		end)
	end)

	helpers.it("(ollama-terminal-model-argument) quotes custom repositories in the manual command", function()
		with_fixture({}, function(f)
			local repo = [[owner's/model; $(printf EXPANDED) `printf EXPANDED`]]
			helpers.assert_eq(start_pull(f, repo), true)
			helpers.assert_eq(f.progress.terminal_cmd,
				[[ollama pull 'owner'\''s/model; $(printf EXPANDED) `printf EXPANDED`']],
				"a repository must remain one literal shell argument")
		end)
	end)

	helpers.it("(HS-010-busy-terminal) rejects a successor with one terminal and preserves the first owner", function()
		with_fixture({}, function(f)
			local accepted_a = start_pull(f, "model-A")
			helpers.assert_eq(accepted_a, true)
			local owner = f.active_tasks.ollama_pull
			local accepted_b, terminal_b = start_pull(f, "model-B")
			helpers.assert_eq(accepted_b, false)
			helpers.assert_eq(terminal_b.cancel, 1)
			helpers.assert_eq(terminal_b.reasons[1], "busy")
			helpers.assert_true(f.active_tasks.ollama_pull == owner)
			helpers.assert_eq(#f.pulls, 1)
			helpers.assert_eq(f.progress.shows, 1)
			helpers.assert_type(f.progress.on_abort, "function")
			helpers.assert_type(f.progress.on_retry_start, "function")
			helpers.assert_eq(f.progress.on_abort(), true)
			helpers.assert_eq(f.progress.on_retry_start(), true)
			helpers.assert_eq(f.progress.aborts, 1)
			helpers.assert_eq(f.progress.retry_starts, 1)
		end)
	end)

	helpers.it("(HS-010-native-self) retains an accepted cancellation until exact completion", function()
		with_fixture({ terminate_mode = "self" }, function(f)
			local accepted, terminal = start_pull(f)
			helpers.assert_eq(accepted, true)
			local owner = f.active_tasks.ollama_pull
			helpers.assert_eq(f.progress.on_cancel(), true)
			helpers.assert_true(f.active_tasks.ollama_pull == owner)
			helpers.assert_eq(owner.terminate_calls, 1)
			helpers.assert_eq(terminal.cancel, 0)

			owner.on_done(0)
			owner.on_done(0)
			helpers.assert_nil(f.active_tasks.ollama_pull)
			helpers.assert_eq(terminal.success, 0)
			helpers.assert_eq(terminal.cancel, 1)
			helpers.assert_eq(f.effects.runtime, 0)
			helpers.assert_eq(f.effects.display, 0)
			helpers.assert_eq(f.effects.saves, 0)
		end)
	end)

	helpers.it("(HS-010-cancel-refusal-false) retains cleanup ownership after false", function()
		assert_cancel_refusal("false")
	end)

	helpers.it("(HS-010-cancel-refusal-nil) retains cleanup ownership after nil", function()
		assert_cancel_refusal("nil")
	end)

	helpers.it("(HS-010-cancel-refusal-throw) retains cleanup ownership after throw", function()
		assert_cancel_refusal("throw")
	end)

	helpers.it("(HS-010-sync-cancel-completion) latches cancellation before native completion", function()
		with_fixture({
			terminate_mode = function(task)
				task.on_done(0)
				return "self"
			end,
		}, function(f)
			local accepted, terminal = start_pull(f)
			helpers.assert_eq(accepted, true)
			local owner = f.active_tasks.ollama_pull
			helpers.assert_eq(f.progress.on_cancel(), true)
			helpers.assert_nil(f.active_tasks.ollama_pull)
			helpers.assert_eq(owner.terminate_calls, 1)
			helpers.assert_eq(terminal.success, 0)
			helpers.assert_eq(terminal.cancel, 1)
			helpers.assert_eq(terminal.reasons[1], "user_cancelled")
			helpers.assert_eq(f.effects.runtime, 0)
			helpers.assert_eq(f.effects.saves, 0)
		end)
	end)

	helpers.it("(HS-010-construction-refusal) reports task construction refusal exactly once", function()
		with_fixture({ construct_result = false }, function(f)
			local accepted, terminal = start_pull(f)
			helpers.assert_eq(accepted, false)
			helpers.assert_nil(f.active_tasks.ollama_pull)
			helpers.assert_eq(#f.pulls, 0)
			helpers.assert_eq(terminal.success, 0)
			helpers.assert_eq(terminal.cancel, 1)
			helpers.assert_eq(terminal.reasons[1], "task_construction_failed")
		end)
	end)

	helpers.it("(HS-010-start-refusal) reports task start refusal exactly once", function()
		with_fixture({ start_result = false }, function(f)
			local accepted, terminal = start_pull(f)
			helpers.assert_eq(accepted, false)
			helpers.assert_nil(f.active_tasks.ollama_pull)
			helpers.assert_eq(terminal.success, 0)
			helpers.assert_eq(terminal.cancel, 1)
			helpers.assert_eq(terminal.reasons[1], "task_start_refused")
		end)
	end)

	helpers.it("(HS-010-sync-completion-refused-start) never publishes a callback delivered before start refusal", function()
		with_fixture({ start_result = false, complete_during_start = 0 }, function(f)
			local accepted, terminal = start_pull(f)
			helpers.assert_eq(accepted, false)
			helpers.assert_nil(f.active_tasks.ollama_pull)
			helpers.assert_eq(terminal.success, 0)
			helpers.assert_eq(terminal.cancel, 1)
			helpers.assert_eq(terminal.reasons[1], "task_start_refused")
			helpers.assert_eq(f.effects.runtime, 0)
			helpers.assert_eq(f.effects.display, 0)
			helpers.assert_eq(f.effects.saves, 0)
			helpers.assert_nil(f.http_callback())
		end)
	end)

	helpers.it("(HS-010-sync-completion-accepted-start) settles a buffered failure exactly once", function()
		with_fixture({ complete_during_start = 2 }, function(f)
			local accepted, terminal = start_pull(f)
			helpers.assert_eq(accepted, false)
			helpers.assert_nil(f.active_tasks.ollama_pull)
			helpers.assert_eq(terminal.success, 0)
			helpers.assert_eq(terminal.cancel, 1)
			helpers.assert_eq(terminal.reasons[1], "process_failed")
			helpers.assert_eq(f.effects.runtime, 0)
			helpers.assert_eq(f.effects.saves, 0)
		end)
	end)

	helpers.it("(HS-010-process-failure) reports a native pull failure exactly once", function()
		with_fixture({}, function(f)
			local accepted, terminal = start_pull(f)
			helpers.assert_eq(accepted, true)
			local owner = f.active_tasks.ollama_pull
			owner.on_done(2)
			owner.on_done(2)
			helpers.assert_nil(f.active_tasks.ollama_pull)
			helpers.assert_eq(terminal.success, 0)
			helpers.assert_eq(terminal.cancel, 1)
			helpers.assert_eq(terminal.reasons[1], "process_failed")
		end)
	end)

	helpers.it("(ollama-upgrade-refusal) names the outdated Ollama when only the final stderr says so", function()
		with_fixture({}, function(f)
			local accepted, terminal = start_pull(f)
			helpers.assert_eq(accepted, true)
			f.active_tasks.ollama_pull.on_done(1, "", "Error: pull model manifest: 412:\nThe model you are attempting to pull requires a newer version of Ollama.")
			local titles = {}
			for _, record in ipairs(f.notification_records) do titles[#titles + 1] = record[1] end
			helpers.assert_true(table.concat(titles, ","):find("ollama.upgrade_required_title", 1, true) ~= nil,
				"a refusal read only at completion must still ask for the Ollama upgrade (issue #101)")
			-- The notice already asks for the upgrade: the caller must be able to
			-- tell it from a failure, and no ERROR may open the error window (#101)
			helpers.assert_eq(terminal.cancel, 1)
			helpers.assert_eq(terminal.reasons[1],
				require("ai.ui.menu.requirement_operation_registry").CANCEL_RUNTIME_UPGRADE_REQUIRED)
			helpers.assert_eq(#f.error_records, 0, "an outdated Ollama is not an error: "
				.. table.concat(f.error_records, " | "))
		end)
	end)

	helpers.it("(HS-010-success-control) commits one model only after loadability succeeds", function()
		with_fixture({}, function(f)
			local accepted, terminal = start_pull(f)
			helpers.assert_eq(accepted, true)
			local owner = f.active_tasks.ollama_pull
			owner.on_done(0)
			helpers.assert_eq(terminal.success, 0)
			helpers.assert_type(f.http_callback(), "function")
			f.http_callback()(200, "{}", {})
			helpers.assert_eq(terminal.success, 1)
			helpers.assert_eq(terminal.cancel, 0)
		end)
	end)
	helpers.it("wraps the original pull slot with admission before the exact CLI exec", function()
		local admissions = 0
		with_fixture({ network_env = {
			opaque_prelude = function(tag)
				helpers.assert_eq(tag, "OLLAMA-PULL")
				admissions = admissions + 1
				return "fixture_admission; "
			end,
		} }, function(f)
			helpers.assert_true(start_pull(f))
			helpers.assert_eq(admissions, 1)
			helpers.assert_eq(#f.pulls, 1)
			helpers.assert_eq(f.pulls[1].executable, "/bin/bash")
			helpers.assert_eq(f.pulls[1].args[1], "-c")
			helpers.assert_eq(f.pulls[1].args[2], "fixture_admission; exec '/fixture/ollama' pull 'model-A'")
			helpers.assert_eq(f.active_tasks.ollama_pull, f.pulls[1])
		end)
	end)

	-- {ergoptia.docs}/design/proxy-auth-relay.md: the daemon Ergopti started runs without its
	-- proxy after a refused sign-in, so the pull is refused with the relay's message.
	helpers.it("(proxy-auth-relay) a refused sign-in refuses the pull of Ergopti's daemon only", function()
		local saved = package.loaded["ai.engine.api.proxy_relay_receipt"]
		package.loaded["ai.engine.api.proxy_relay_receipt"] = {
			pull_refusal = function() return "network.relay.sign_in_rejected", "sign_in_rejected" end,
		}
		local ok, err = pcall(function()
			with_fixture({}, function(f)
				helpers.assert_eq(start_pull(f), false)
				helpers.assert_eq(#f.pulls, 0, "no pull child is started")
				helpers.assert_eq(f.notification_records[1][2], "network.relay.sign_in_rejected")
			end)
			with_fixture({ binary_source = "app", network_env = {
				prelude = function() return "local_settings; " end,
			} }, function(f)
				helpers.assert_true(start_pull(f))
				helpers.assert_eq(#f.pulls, 1, "the user's own daemon has its own network settings")
			end)
		end)
		package.loaded["ai.engine.api.proxy_relay_receipt"] = saved
		if not ok then error(err, 0) end
	end)

	-- Issue #100: a Mac with a PAC proxy setting never got its model, because the
	-- admission refused the pull before asking the user's own Ollama.app to
	-- fetch. That daemon is not Ergopti's child: it downloads with its own
	-- network settings, which the CLI's environment cannot change
	-- (ollama-foreign-daemon-pull).
	for _, source in ipairs({ "app", "user_app", "homebrew", "managed", "path" }) do
		helpers.it("(ollama-foreign-daemon-pull) asks a " .. source .. " Ollama daemon without the opaque admission", function()
			local admissions, preludes = 0, 0
			with_fixture({ binary_source = source, network_env = {
				opaque_prelude = function()
					admissions = admissions + 1
					return "refused_admission; "
				end,
				prelude = function(tag)
					helpers.assert_eq(tag, "OLLAMA-PULL")
					preludes = preludes + 1
					return "local_settings; "
				end,
			} }, function(f)
				helpers.assert_true(start_pull(f))
				helpers.assert_eq(admissions, 0, "the user's own daemon does the fetch, not this child")
				helpers.assert_eq(preludes, 1, "the CLI still gets the loopback settings")
				helpers.assert_eq(f.pulls[1].args[2], "local_settings; exec '/fixture/ollama' pull 'model-A'")
			end)
		end)
	end

end)

return true
