--- tests/manifests/ai.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, ai
--- DESCRIPTION:
--- Test modules added for the Linux AI service and its windows. test_manifest.lua joins them after its own.
--- ==============================================================================

return {
	"tests.unit.ai.engine.context.test_typing_context_ports_outcomes",
	"tests.unit.ai.engine.ollama.test_backend_brands_file_outcomes",
	"tests.unit.ai.engine.ollama.test_bridge_contract_outcomes",
	"tests.unit.ai.engine.ollama.test_install_admission_outcomes",
	"tests.unit.ai.engine.ollama.test_install_error_messages_outcomes",
	"tests.unit.ai.engine.ollama.test_install_files_outcomes",
	"tests.unit.ai.engine.ollama.test_install_resolver_outcomes",
	"tests.unit.ai.engine.ollama.test_install_state_outcomes",
	"tests.unit.ai.engine.ollama.test_installed_runtime_outcomes",
	"tests.unit.ai.engine.ollama.test_listener_owner_behaviour",
	"tests.unit.ai.engine.ollama.test_local_model_offer_behaviour",
	"tests.unit.ai.engine.ollama.test_local_model_probe_behaviour",
	"tests.unit.ai.engine.ollama.test_managed_ollama_environment_behaviour",
	"tests.unit.ai.engine.ollama.test_managed_ollama_proxy_behaviour",
	"tests.unit.ai.engine.ollama.test_runtime_retention_outcomes",
	"tests.unit.ai.engine.ollama.test_runtime_seal_behaviour",
	"tests.unit.ai.engine.ollama.test_runtime_uninstall_ports_outcomes",
	"tests.unit.ai.engine.runtime.test_serversb_catalogue",
	"tests.unit.ai.engine.runtime.test_serversb_model_delete",
	"tests.unit.ai.engine.runtime.test_serversb_model_profile",
	"tests.unit.ai.engine.runtime.test_serversb_owned_timer",
	"tests.unit.ai.engine.settings.test_preferences_contract_outcomes",
	"tests.unit.ai.engine.settings.test_scope_restoration_outcomes",
	"tests.unit.ai.ui.test_agent_rows_outcomes",
	"tests.unit.ai.ui.test_ai_dialog_helpers_outcomes",
	"tests.unit.ai.ui.test_local_server_rows_outcomes",
}
