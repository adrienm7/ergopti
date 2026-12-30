--- tests/unit/ai/engine/backends/test_local_server_notice_identity.lua

--- ==============================================================================
--- MODULE: Local Server Notification Identity
--- DESCRIPTION:
--- Drives real panel, remote-entry and persistence admission through the existing
--- owned backend fixture. Native notification delivery and dialogs are controlled;
--- no request reaches a real server and no native notification or dialog is shown.
--- ==============================================================================

local helpers = require("tests.helpers")
local FIXTURE = "tests.support.ai.engine.backends.local_openai_backends_fixture"

-- The backend also imports its optional keystats parent at require time. Own
-- that real consumer tree, shared policies and direct injections with the panel;
-- load_with_stubs separately tracks every cache write made by the loader.
local OWNED_MODULES = {
	"core.crypto.crypto",
	"core.events.clock",
	"diagnostics.adapters.event_provenance",
	"core.fs.adapters.file_system",
	"core.network.adapters.http_client",
	"layouts.adapters.input_source_broker",
	"core.fs.adapters.json_codec",
	"platform.input.keyboard_hook",
	"core.fs.adapters.ledger_append",
	"core.logger.adapters.log_transport",
	"core.process.adapters.lifecycle",
	"platform.focus.running_application",
	"platform.focus.secure_field_detector",
	"core.process.adapters.shell_runner",
	"core.fs.adapters.storage",
	"platform.input.synthetic_input",
	"core.process.adapters.task_environment",
	"core.process.adapters.task_lifecycle",
	"core.events.timer_scheduler",
	"app_dirs",
	"core.lifecycle.engine.compat.utf8",
	"config_defaults",
	"diagnostics.engine.operation_reporter",
	"diagnostics.engine.reports.redact",
	"diagnostics.engine.runtime_log",
	"error_description",
	"hotstrings.engine.catalogue.personal_files",
	"settings.engine.paths",
	"core.timing.engine.deferred_work",
	"core.ui.engine.dialog_util",
	"core.fs.engine.dir",
	"core.lifecycle.engine.launcher_environment",
	"core.logger.engine.log_folders",
	"core.logger.engine.logger",
	"menu.engine.manifest_menu",
	"menu.engine.manifest_reader",
	"core.ui.engine.notifications",
	"core.lifecycle.engine.shutdown.teardown_transaction",
	"core.text.engine.utils",
	"core.timing.engine.timings",
	"core.text.engine.toml.reader",
	"json",
	"metrics.engine.aggregator.helpers",
	"metrics.engine.media.identity",
	"metrics.engine.media.store",
	"metrics.engine.metrics",
	"metrics.engine.capture.physical_lifecycle_observation",
	"metrics.engine.capture.physical_release",
	"metrics.engine.view.private_window",
	"metrics.engine.privacy.text_crypto",
	"metrics.engine.privacy.text_migration_core",
	"metrics.engine.utils",
	"ai.engine.api.entry_identity",
	"ai.engine.api.entry_names",
	"ai.engine.local_servers.auth",
	"ai.engine.local_servers.discovery",
	"ai.engine.local_servers.menu",
	"ai.engine.api.parser_core",
	"ai.engine.settings.profile_selector",
	"ai.engine.prediction.prompt_builder_core",
	"ai.engine.policy.provider_config_policy",
	"ai.engine.api.remote_formats",
	"logger",
	"core.logger.engine.shim",
	"menu.engine.renderer",
	"metrics.engine",
	"metrics.engine.aggregator.aggregator",
	"metrics.engine.aggregator.core",
	"metrics.engine.aggregator.events",
	"metrics.engine.aggregator.physical",
	"metrics.engine.aggregator.sql",
	"metrics.engine.aggregator.state",
	"metrics.engine.context_tracker",
	"metrics.engine.reader.export",
	"metrics.engine.journal.ingest_trace",
	"metrics.adapters.kc_bridge",
	"metrics.engine.journal.log_manager",
	"metrics.engine.capture.physical_accounting_mode",
	"metrics.engine.capture.physical_wire",
	"metrics.engine.privacy.context",
	"metrics.engine.journal.rotation",
	"metrics.engine.journal.sqlite_writer",
	"metrics.engine.privacy.text_cipher",
	"metrics.engine.journal.timestamp",
	"metrics.engine.system.watchers",
	"ai.engine",
	"ai.engine.api.common",
	"ai.engine.api.remote",
	"ai.engine.api.token_crypto",
	"ai.engine.local_servers.local_servers",
	"ai.engine.api.parser",
	"ai.engine.settings.profiles",
	"ai.engine.prediction.progressive_reveal",
	"ai.engine.api.provider_uses",
	"modules.llm.remote_response_classifier",
	"native_path",
	"number_policy",
	"keyboard.adapters.karabiner.lease_helper",
	"core.fs.engine.sqlite.literal",
	FIXTURE,
	"text_utils",
	"core.text.engine.toml_codec.basic_string",
	"core.text.engine.toml_codec.bom",
	"core.text.engine.toml_codec.damaged_line",
	"core.text.engine.toml_codec.key_path",
	"core.text.engine.toml_codec.reader",
	"core.text.engine.toml_codec.record_scanner",
	"core.text.engine.toml_codec.source_open",
	"ai.ui.menu.panels.api_panel",
	"ai.ui.menu.panels.local_server_panel",
	"window_titles",
}

--- Installs one original entry and the normal public menu failure handler.
--- @param scenario function Receives fixture, panel, API, server owner, ports and context.
local function with_notice(scenario)
	helpers.with_stub_scope(OWNED_MODULES, function()
		local fixture = require(FIXTURE)
		fixture.with_panel(function(panel, api, servers, world, ctx)
			api.set_entries({ { id = "original", provider = "omlx", base_url = "", token = "", model = "missing" } })
			api.set_active_entry_id("original")
			panel.rows(ctx)
			fixture.answer_sweep(world, { omlx = fixture.models_answer({ "replacement" }) })
			scenario(fixture, panel, api, servers, world, ctx)
		end)
	end)
end

--- Replaces a normal menu build's context without changing the native entry.
--- @param panel table Real menu panel.
--- @param ctx table Original menu context.
local function replace_context(panel, ctx)
	local successor = {}
	for key, value in pairs(ctx) do successor[key] = value end
	panel.rows(successor)
end

helpers.describe("local server notifications retain their originating view (local-notice-identity)", function()
	for _, status in ipairs({ 401, 404, 0 }) do
		for _, transition in ipairs({ "entries", "context" }) do
			helpers.it("refuses retained HTTP " .. status .. " click after " .. transition .. " replacement", function()
				with_notice(function(_, panel, api, servers, world, ctx)
					servers.report_failure("omlx", status, "owned fixture failure", "missing")
					local notice = world.notices[#world.notices]
					helpers.assert_type(notice and notice.on_click, "function")
					if transition == "entries" then
						api.set_entries({ { id = "successor", provider = "omlx", base_url = "",
							token = "successor-token", model = "successor-model" } })
						api.set_active_entry_id("successor")
					else
						replace_context(panel, ctx)
					end
					local probes = #world.probes
					world.dialog_answer = { "OK", "obsolete-choice" }
					notice.on_click()
					helpers.assert_eq(world.last_default, nil, "a stale notice must acquire no prompt")
					helpers.assert_eq(#world.probes, probes, "a stale notice must acquire no rescan")
					helpers.assert_eq(world.persists, 0, "a stale notice must publish no entry mutation")
					local entry = api.get_active_entry()
					helpers.assert_eq(entry.model, transition == "entries" and "successor-model" or "missing")
					helpers.assert_eq(entry.token, transition == "entries" and "successor-token" or "")
				end)
			end)
		end
	end

	helpers.it("a current key notice still stores the explicitly entered key", function()
		with_notice(function(_, _, api, servers, world)
			servers.report_failure("omlx", 401, "owned fixture refusal", "missing")
			world.dialog_answer = { "OK", "fixture-key" }
			world.notices[#world.notices].on_click()
			helpers.assert_eq(world.last_default, "")
			helpers.assert_eq(world.persists, 1)
			helpers.assert_eq(api.get_active_entry().token, "fixture-key")
		end)
	end)

	helpers.it("a current missing-model notice still replaces the original model", function()
		with_notice(function(fixture, panel, api, servers, world)
			local state, writes = { llm_agent_system1 = "omlx|missing", llm_agent_system2 = "omlx|missing" }, {}
			panel.set_agent_context({ state = state, settings_mgr = {
				apply_setting_transaction = function(request)
					writes[#writes + 1] = { key = request.key, value = request.value }
					state[request.key] = request.value
					return true
				end,
			} })
			servers.report_failure("omlx", 404, "owned fixture missing model", "missing")
			world.dialog_answer = { "OK", "replacement" }
			world.notices[#world.notices].on_click()
			fixture.answer_sweep(world, { omlx = fixture.models_answer({ "replacement" }) })
			helpers.assert_eq(world.last_default, "replacement")
			helpers.assert_eq(world.persists, 1)
			helpers.assert_eq(api.get_active_entry().model, "replacement")
			helpers.assert_eq(writes, {
				{ key = "llm_agent_system1", value = "omlx|replacement" },
				{ key = "llm_agent_system2", value = "omlx|replacement" },
			})
		end)
	end)

	helpers.it("an unrelated agent replacement does not expire a current key notice", function()
		with_notice(function(_, panel, api, servers, world)
			panel.set_agent_context({ state = {} })
			servers.report_failure("omlx", 401, "owned fixture refusal", "missing")
			local notice = world.notices[#world.notices]
			panel.set_agent_context({ state = {} })
			world.dialog_answer = { "OK", "fixture-key" }
			notice.on_click()
			helpers.assert_eq(world.last_default, "")
			helpers.assert_eq(world.persists, 1)
			helpers.assert_eq(api.get_active_entry().token, "fixture-key")
		end)
	end)

	helpers.it("a current stopped-server notice still starts its repair rescan", function()
		with_notice(function(_, _, _, servers, world)
			servers.report_failure("omlx", 0, "owned fixture absent server", "missing")
			local probes = #world.probes
			world.notices[#world.notices].on_click()
			helpers.assert_eq(#world.probes, probes + 4)
		end)
	end)

	helpers.it("a missing-model rescan cannot acquire a prompt for a replaced menu", function()
		with_notice(function(fixture, panel, _, servers, world, ctx)
			servers.report_failure("omlx", 404, "owned fixture missing model", "missing")
			world.notices[#world.notices].on_click()
			replace_context(panel, ctx)
			fixture.answer_sweep(world, { omlx = fixture.models_answer({ "replacement" }) })
			helpers.assert_eq(world.last_default, nil)
			helpers.assert_eq(world.persists, 0)
		end)
	end)

	helpers.it("a model prompt cannot publish after its native entry is replaced", function()
		with_notice(function(fixture, _, api, servers, world)
			servers.report_failure("omlx", 404, "owned fixture missing model", "missing")
			local port = package.loaded["core.ui.engine.dialog_util"]
			port.text_prompt = function(_, _, _, ok_label)
				api.set_entries({ { id = "successor", provider = "omlx", base_url = "",
					token = "", model = "missing" } })
				api.set_active_entry_id("successor")
				return ok_label, "replacement"
			end
			world.notices[#world.notices].on_click()
			fixture.answer_sweep(world, { omlx = fixture.models_answer({ "replacement" }) })
			helpers.assert_eq(world.persists, 0)
			helpers.assert_eq(api.get_active_entry().id, "successor")
			helpers.assert_eq(api.get_active_entry().model, "missing")
		end)
	end)

	helpers.it("a missing-model notice cannot borrow a replacement agent context", function()
		with_notice(function(_, panel, _, servers, world)
			panel.set_agent_context({ state = { llm_agent_system1 = "omlx|missing" } })
			servers.report_failure("omlx", 404, "owned fixture missing model", "missing")
			local notice = world.notices[#world.notices]
			local writes = 0
			panel.set_agent_context({
				state = { llm_agent_system1 = "omlx|missing" },
				settings_mgr = { apply_setting_transaction = function() writes = writes + 1 end },
			})
			local probes = #world.probes
			notice.on_click()
			helpers.assert_eq(#world.probes, probes, "an obsolete notice acquires no replacement agent repair")
			helpers.assert_eq(world.last_default, nil)
			helpers.assert_eq(world.persists, 0)
			helpers.assert_eq(writes, 0)
		end)
	end)

	for _, stage in ipairs({ "rescan", "prompt" }) do
		helpers.it("the model repair refuses agent replacement during " .. stage, function()
			with_notice(function(fixture, panel, api, servers, world)
				panel.set_agent_context({ state = { llm_agent_system1 = "omlx|missing" } })
				servers.report_failure("omlx", 404, "owned fixture missing model", "missing")
				world.dialog_answer = { "OK", "replacement" }
				local writes = 0
				local function replace_agent()
					panel.set_agent_context({
						state = { llm_agent_system1 = "omlx|missing" },
						settings_mgr = { apply_setting_transaction = function() writes = writes + 1 end },
					})
				end
				if stage == "prompt" then
					package.loaded["core.ui.engine.dialog_util"].text_prompt = function(_, _, _, ok_label)
						replace_agent()
						return ok_label, "replacement"
					end
				end
				world.notices[#world.notices].on_click()
				if stage == "rescan" then replace_agent() end
				fixture.answer_sweep(world, { omlx = fixture.models_answer({ "replacement" }) })
				helpers.assert_eq(world.persists, 0)
				helpers.assert_eq(api.get_active_entry().model, "missing")
				helpers.assert_eq(writes, 0)
			end)
		end)
	end

	helpers.it("an invalid address from an old row cannot emit a retry for another engine owner", function()
		with_notice(function(_, panel, _, _, world, ctx)
			replace_context(panel, ctx)
			local notices = #world.notices
			world.dialog_answer = { "OK", "not a URL" }
			helpers.assert_eq(panel.prompt_address(ctx, "omlx"), false)
			helpers.assert_eq(#world.notices, notices, "the old prompt must not transfer retry authority")
			helpers.assert_eq(world.persists, 0)
		end)
	end)

	for _, transition in ipairs({ "entries", "context" }) do
		helpers.it("the invalid-address retry refuses " .. transition .. " replacement", function()
			with_notice(function(_, panel, api, _, world, ctx)
				local port = package.loaded["core.ui.engine.dialog_util"]
				local original, prompts = port.text_prompt, 0
				port.text_prompt = function(...)
					prompts = prompts + 1
					return original(...)
				end
				world.dialog_answer = { "OK", "not a URL" }
				helpers.assert_eq(panel.prompt_address(ctx, "omlx"), false)
				helpers.assert_eq(prompts, 1)
				local notice = world.notices[#world.notices]
				helpers.assert_type(notice and notice.on_click, "function")
				if transition == "entries" then
					api.set_entries({ { id = "successor", provider = "omlx", base_url = "",
						token = "successor-token", model = "successor-model" } })
					api.set_active_entry_id("successor")
				else
					replace_context(panel, ctx)
				end
				local probes = #world.probes
				notice.on_click()
				helpers.assert_eq(prompts, 1, "the stale retry must not prompt for the new owner")
				helpers.assert_eq(#world.probes, probes)
				helpers.assert_eq(world.persists, 0)
			end)
		end)
	end
end)
