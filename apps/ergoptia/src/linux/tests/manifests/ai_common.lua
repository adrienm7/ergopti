--- tests/manifests/ai_common.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, ai common
--- DESCRIPTION:
--- Test modules added for the AI code every driver shares.
--- ==============================================================================

return {
	"tests.unit.ai.engine.ollama.test_archive_installer_retained_mutation",
	"tests.unit.ai.engine.ollama.test_archive_installer_admission_mutation",
	"tests.unit.ai.engine.ollama.test_install_phase_policy_mutation",
	"tests.unit.ai.engine.ollama.test_install_errors_refusals_mutation",
	"tests.unit.ai.engine.local_servers.test_ports_core_ipv6_authority",
	"tests.unit.ai.engine.prediction.test_parser_alignment_mutation",
	"tests.unit.ai.engine.prediction.test_parser_correction_start",
	"tests.unit.ai.engine.local_servers.test_auth_keys_mutation",
	"tests.unit.ai.engine.local_servers.test_auth_mutation",
	"tests.unit.ai.engine.local_servers.test_discovery_lifecycle_mutation",
	"tests.unit.ai.engine.local_servers.test_discovery_verdicts_mutation",
	"tests.unit.ai.engine.local_servers.test_fingerprint_mutation",
	"tests.unit.ai.engine.local_servers.test_fingerprint_repeated_rule",
	"tests.unit.ai.engine.local_servers.test_menu_mutation",
	"tests.unit.ai.engine.local_servers.test_model_capabilities_mutation",
	"tests.unit.ai.engine.local_servers.test_model_catalogue_mutation",
	"tests.unit.ai.engine.local_servers.test_model_identifier_mutation",
	"tests.unit.ai.engine.local_servers.test_ports_core_matching_mutation",
	"tests.unit.ai.engine.local_servers.test_ports_core_readings_mutation",
	"tests.unit.ai.engine.local_servers.test_ports_core_resolution_mutation",
	"tests.unit.ai.engine.local_servers.test_ports_core_scan_mutation",
	"tests.unit.ai.engine.prediction.test_parser_dependencies_mutation",
	"tests.unit.ai.engine.prediction.test_parser_diff_primitives_mutation",
	"tests.unit.ai.engine.prediction.test_parser_edges_mutation",
	"tests.unit.ai.engine.prediction.test_parser_output_cleanup_mutation",
	"tests.unit.ai.engine.prediction.test_parser_tagged_reply_mutation",
	"tests.unit.ai.engine.prediction.test_parser_untagged_reply_mutation",
	"tests.unit.ai.engine.prediction.test_parser_user_quotes",
	"tests.unit.ai.engine.prediction.test_parser_work_limits_mutation",
	"tests.unit.ai.engine.remote.test_access_tokens_owner_mutation",
	"tests.unit.ai.engine.remote.test_base_url_mutation",
	"tests.unit.ai.engine.remote.test_entry_identity_mutation",
	"tests.unit.ai.engine.remote.test_entry_names_mutation",
	"tests.unit.ai.engine.remote.test_model_listing_mutation",
	"tests.unit.ai.engine.remote.test_model_listing_error_level_mutation",
	"tests.unit.ai.engine.remote.test_remote_formats_mutation",
	"tests.unit.ai.engine.remote.test_token_exchange_parse_mutation",
	"tests.unit.ai.engine.remote.test_token_exchange_request_mutation",
	"tests.unit.ai.engine.remote.test_url_template_mutation",
	"tests.unit.ai.engine.runtime.test_bootstrap_budget_mutation",
	"tests.unit.ai.engine.runtime.test_runtime_repair_handoff_mutation",
	"tests.unit.ai.engine.runtime.test_runtime_repair_lifetime_mutation",
	"tests.unit.ai.engine.runtime.test_runtime_repair_stages_mutation",
	"tests.unit.ai.engine.runtime.test_server_lifecycle_mutation",
}
