; tests/support/module_tests.ahk
; AUTO-GENERATED from the tests/windows/unit folders of the modules. DO NOT EDIT BY HAND.
; Refresh with: node tools/codegen/codegen-module-tests.cjs
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Tests the Modules Keep (Windows)
; DESCRIPTION:
; Loads the tests kept beside their module, and names them for --files lists.
; ==============================================================================

; Whether a module keeps the file a --files entry names.
IsModuleTest(Name) {
	static Names := Map()
	if Names.Count == 0 {
		Names["unit/ai/nav_event_owner/native_port.ahk"] := true
		Names["unit/ai/nav_event_owner/owner_admission_fixtures.ahk"] := true
		Names["unit/ai/nav_event_owner/presentation_fixtures.ahk"] := true
		Names["unit/ai/nav_event_owner/terminal/terminal_registration_fixtures.ahk"] := true
		Names["unit/ai/ui_mutation/actions/actions_fixture.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/api2_fixture.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/api_entries_support.ahk"] := true
		Names["unit/ai/ui_mutation/browser.ahk"] := true
		Names["unit/ai/ui_mutation/browser/browser_support.ahk"] := true
		Names["unit/ai/ui_mutation/browser/panel_fixture.ahk"] := true
		Names["unit/ai/ui_mutation/menu.ahk"] := true
		Names["unit/ai/ui_mutation/menu/menu_support.ahk"] := true
		Names["unit/ai/ui_mutation/profile_kill.ahk"] := true
		Names["unit/ai/ui_mutation/profiles.ahk"] := true
		Names["unit/ai/ui_mutation/profiles/editor_world.ahk"] := true
		Names["unit/ai/ui_mutation/settings.ahk"] := true
		Names["unit/ai/ui_mutation/settings/hotkeys_support.ahk"] := true
		Names["unit/ai/ui_mutation/settings/settings_support.ahk"] := true
		Names["unit/ai/ui_mutation/transactions.ahk"] := true
		Names["unit/ai/ui_mutation/transactions/lifecycle_fixture.ahk"] := true
		Names["unit/ai/ui_mutation/transactions/transactions_support.ahk"] := true
		Names["unit/gestures/engine/gesture_child.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/key_combination_fixtures.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/shared_tap_hold_fixtures.ahk"] := true
		Names["unit/keyboard/engine/keys/key_file_support.ahk"] := true
		Names["unit/layouts/engine/keylayout/catalogue_behaviour_support.ahk"] := true
		Names["unit/layouts/engine/keylayout/custody_behaviour_support.ahk"] := true
		Names["unit/shortcuts/engine/a4_selection_support.ahk"] := true
		Names["unit/shortcuts/engine/keep_awake_library_harness.ahk"] := true
		Names["unit/shortcuts/ui/action_picker_support.ahk"] := true
		Names["unit/ai/actions/test_action_first_numbers.ahk"] := true
		Names["unit/ai/actions/test_agent.ahk"] := true
		Names["unit/ai/actions/test_agent_action_validation.ahk"] := true
		Names["unit/ai/actions/test_agent_ai_off.ahk"] := true
		Names["unit/ai/actions/test_agent_automatic_admission.ahk"] := true
		Names["unit/ai/actions/test_agent_civil_dates.ahk"] := true
		Names["unit/ai/actions/test_agent_config_contract.ahk"] := true
		Names["unit/ai/actions/test_agent_connector_records.ahk"] := true
		Names["unit/ai/actions/test_agent_connector_refusals.ahk"] := true
		Names["unit/ai/actions/test_agent_connectors.ahk"] := true
		Names["unit/ai/actions/test_agent_flow_custody.ahk"] := true
		Names["unit/ai/actions/test_agent_flow_outcomes.ahk"] := true
		Names["unit/ai/actions/test_agent_learning_store.ahk"] := true
		Names["unit/ai/actions/test_agent_payload_bytes.ahk"] := true
		Names["unit/ai/actions/test_agent_plan_corpus.ahk"] := true
		Names["unit/ai/actions/test_agent_prompt_and_triage_edges.ahk"] := true
		Names["unit/ai/actions/test_agent_prompt_context.ahk"] := true
		Names["unit/ai/actions/test_agent_requester.ahk"] := true
		Names["unit/ai/actions/test_agent_settings_and_backends.ahk"] := true
		Names["unit/ai/actions/test_agent_system_menu.ahk"] := true
		Names["unit/ai/actions/test_agent_tools_folder_list.ahk"] := true
		Names["unit/ai/actions/test_agent_tools_native64_ttl.ahk"] := true
		Names["unit/ai/actions/test_agent_transports.ahk"] := true
		Names["unit/ai/actions/test_agent_triage_and_withdrawal.ahk"] := true
		Names["unit/ai/actions/test_prompt_action.ahk"] := true
		Names["unit/ai/actions/test_prompt_parameter_refusals.ahk"] := true
		Names["unit/ai/actions/test_rewrite.ahk"] := true
		Names["unit/ai/actions/test_rewrite_sentence_boundaries.ahk"] := true
		Names["unit/ai/actions/test_tone.ahk"] := true
		Names["unit/ai/actions/test_translate.ahk"] := true
		Names["unit/ai/actions/test_translate_language_boundaries.ahk"] := true
		Names["unit/ai/actions/test_translate_request_outcomes.ahk"] := true
		Names["unit/ai/actions/test_translate_shared_files.ahk"] := true
		Names["unit/ai/actions/test_trigger_shortcut_retired.ahk"] := true
		Names["unit/ai/actions/test_vision.ahk"] := true
		Names["unit/ai/actions/test_vision_answer_flow.ahk"] := true
		Names["unit/ai/actions/test_vision_capture_custody.ahk"] := true
		Names["unit/ai/actions/test_vision_request_routing.ahk"] := true
		Names["unit/ai/actions/test_vision_requester_currency.ahk"] := true
		Names["unit/ai/actions/test_vision_trigger_admission.ahk"] := true
		Names["unit/ai/actions/tone/test_tone_answer_outcomes.ahk"] := true
		Names["unit/ai/actions/tone/test_tone_nested_quotes_and_late_typing.ahk"] := true
		Names["unit/ai/actions/tone/test_tone_step_edges.ahk"] := true
		Names["unit/ai/actions/tone/test_tone_step_outcomes.ahk"] := true
		Names["unit/ai/actions/tone/test_tone_steps_and_answers.ahk"] := true
		Names["unit/ai/actions/tone/test_tone_wrapping_quotes.ahk"] := true
		Names["unit/ai/agent/test_agent_edges.ahk"] := true
		Names["unit/ai/agent/test_agent_journal.ahk"] := true
		Names["unit/ai/agent/test_agent_pause_and_default_end.ahk"] := true
		Names["unit/ai/agent/test_agent_rule_type.ahk"] := true
		Names["unit/ai/api/ollama/test_ollama_ownership_edges.ahk"] := true
		Names["unit/ai/api/ollama/test_ollama_request_edges.ahk"] := true
		Names["unit/ai/api/remote/test_remote_catalogue_edges.ahk"] := true
		Names["unit/ai/api/remote/test_remote_default_transport.ahk"] := true
		Names["unit/ai/api/remote/test_remote_dispatch_edges.ahk"] := true
		Names["unit/ai/api/remote/test_remote_readiness_edges.ahk"] := true
		Names["unit/ai/api/remote/test_remote_request_edges.ahk"] := true
		Names["unit/ai/api/test_add_account_address.ahk"] := true
		Names["unit/ai/api/test_add_production.ahk"] := true
		Names["unit/ai/api/test_api_quiet_answers.ahk"] := true
		Names["unit/ai/api/test_aux_cleanup_debts.ahk"] := true
		Names["unit/ai/api/test_aux_owner_slots.ahk"] := true
		Names["unit/ai/api/test_aux_request_ownership.ahk"] := true
		Names["unit/ai/api/test_aux_timer_retirement.ahk"] := true
		Names["unit/ai/api/test_backboard_cancel_exchange.ahk"] := true
		Names["unit/ai/api/test_backboard_exchange_after.ahk"] := true
		Names["unit/ai/api/test_backboard_exchange_answers.ahk"] := true
		Names["unit/ai/api/test_backboard_exchange_ownership.ahk"] := true
		Names["unit/ai/api/test_backboard_owner_release.ahk"] := true
		Names["unit/ai/api/test_backend_lifecycle_dispatch.ahk"] := true
		Names["unit/ai/api/test_common.ahk"] := true
		Names["unit/ai/api/test_curl_cleanup_debts.ahk"] := true
		Names["unit/ai/api/test_curl_process_custody.ahk"] := true
		Names["unit/ai/api/test_curl_process_exit_ack.ahk"] := true
		Names["unit/ai/api/test_curl_process_release.ahk"] := true
		Names["unit/ai/api/test_curl_terminal_receipts.ahk"] := true
		Names["unit/ai/api/test_curl_tree_custody.ahk"] := true
		Names["unit/ai/api/test_deadline_wrap.ahk"] := true
		Names["unit/ai/api/test_defaults.ahk"] := true
		Names["unit/ai/api/test_enable_admission.ahk"] := true
		Names["unit/ai/api/test_enable_admission_boundaries.ahk"] := true
		Names["unit/ai/api/test_entry_names.ahk"] := true
		Names["unit/ai/api/test_fixture_setup.ahk"] := true
		Names["unit/ai/api/test_keep_alive_from_shared_defaults.ahk"] := true
		Names["unit/ai/api/test_local_model_policy_boundaries.ahk"] := true
		Names["unit/ai/api/test_model_capabilities.ahk"] := true
		Names["unit/ai/api/test_model_capabilities_boundaries.ahk"] := true
		Names["unit/ai/api/test_ollama.ahk"] := true
		Names["unit/ai/api/test_ollama_async_admission.ahk"] := true
		Names["unit/ai/api/test_ollama_async_dispatch.ahk"] := true
		Names["unit/ai/api/test_ollama_async_poll.ahk"] := true
		Names["unit/ai/api/test_ollama_async_queue.ahk"] := true
		Names["unit/ai/api/test_ollama_async_spawn.ahk"] := true
		Names["unit/ai/api/test_ollama_aux_requests.ahk"] := true
		Names["unit/ai/api/test_ollama_boot_defaults.ahk"] := true
		Names["unit/ai/api/test_ollama_chat_body.ahk"] := true
		Names["unit/ai/api/test_ollama_chat_ownership.ahk"] := true
		Names["unit/ai/api/test_ollama_curl_personal_config.ahk"] := true
		Names["unit/ai/api/test_ollama_delete_requests.ahk"] := true
		Names["unit/ai/api/test_ollama_dispatch_admission.ahk"] := true
		Names["unit/ai/api/test_ollama_final_flush.ahk"] := true
		Names["unit/ai/api/test_ollama_http_recovery.ahk"] := true
		Names["unit/ai/api/test_ollama_local_presence.ahk"] := true
		Names["unit/ai/api/test_ollama_native_enable_retirement.ahk"] := true
		Names["unit/ai/api/test_ollama_ping_delivery.ahk"] := true
		Names["unit/ai/api/test_ollama_private_folder.ahk"] := true
		Names["unit/ai/api/test_ollama_reply_verdicts.ahk"] := true
		Names["unit/ai/api/test_ollama_request_addresses.ahk"] := true
		Names["unit/ai/api/test_ollama_response_utf8.ahk"] := true
		Names["unit/ai/api/test_ollama_retirement.ahk"] := true
		Names["unit/ai/api/test_ollama_stream_launch.ahk"] := true
		Names["unit/ai/api/test_ollama_stream_nul.ahk"] := true
		Names["unit/ai/api/test_ollama_stream_poll.ahk"] := true
		Names["unit/ai/api/test_ollama_stream_records.ahk"] := true
		Names["unit/ai/api/test_ollama_stream_utf8.ahk"] := true
		Names["unit/ai/api/test_ollama_streaming.ahk"] := true
		Names["unit/ai/api/test_ollama_warmup.ahk"] := true
		Names["unit/ai/api/test_ollama_warmup_pause.ahk"] := true
		Names["unit/ai/api/test_ollama_warmup_request.ahk"] := true
		Names["unit/ai/api/test_ollama_warmup_retries.ahk"] := true
		Names["unit/ai/api/test_option_record_boundaries.ahk"] := true
		Names["unit/ai/api/test_option_validation_boundaries.ahk"] := true
		Names["unit/ai/api/test_post_save_owner.ahk"] := true
		Names["unit/ai/api/test_provider_error_prefix.ahk"] := true
		Names["unit/ai/api/test_remote.ahk"] := true
		Names["unit/ai/api/test_remote_abort_retirement.ahk"] := true
		Names["unit/ai/api/test_remote_access_deadline.ahk"] := true
		Names["unit/ai/api/test_remote_access_wait.ahk"] := true
		Names["unit/ai/api/test_remote_answer_reading.ahk"] := true
		Names["unit/ai/api/test_remote_async_registry.ahk"] := true
		Names["unit/ai/api/test_remote_backboard_steps.ahk"] := true
		Names["unit/ai/api/test_remote_cancel_evict.ahk"] := true
		Names["unit/ai/api/test_remote_capability_listings.ahk"] := true
		Names["unit/ai/api/test_remote_catalog_refusals.ahk"] := true
		Names["unit/ai/api/test_remote_catalogue_admission.ahk"] := true
		Names["unit/ai/api/test_remote_catalogue_values.ahk"] := true
		Names["unit/ai/api/test_remote_completion_reads.ahk"] := true
		Names["unit/ai/api/test_remote_curl_launch.ahk"] := true
		Names["unit/ai/api/test_remote_fixtures.ahk"] := true
		Names["unit/ai/api/test_remote_formats.ahk"] := true
		Names["unit/ai/api/test_remote_formats_malformed_answers.ahk"] := true
		Names["unit/ai/api/test_remote_long_answers.ahk"] := true
		Names["unit/ai/api/test_remote_managed_dispatch.ahk"] := true
		Names["unit/ai/api/test_remote_model_listing.ahk"] := true
		Names["unit/ai/api/test_remote_poll_outcomes.ahk"] := true
		Names["unit/ai/api/test_remote_readiness_answer.ahk"] := true
		Names["unit/ai/api/test_remote_readiness_dispatch.ahk"] := true
		Names["unit/ai/api/test_remote_readiness_probe.ahk"] := true
		Names["unit/ai/api/test_remote_request_launch.ahk"] := true
		Names["unit/ai/api/test_remote_request_shapes.ahk"] := true
		Names["unit/ai/api/test_remote_requests.ahk"] := true
		Names["unit/ai/api/test_remote_reservations.ahk"] := true
		Names["unit/ai/api/test_remote_retirement.ahk"] := true
		Names["unit/ai/api/test_remote_thinking_state.ahk"] := true
		Names["unit/ai/api/test_remote_transport_cleanup.ahk"] := true
		Names["unit/ai/api/test_remove_confirmation.ahk"] := true
		Names["unit/ai/api/test_request_edge_cases.ahk"] := true
		Names["unit/ai/api/test_rs256_signer.ahk"] := true
		Names["unit/ai/api/test_rs256_signer_consistency.ahk"] := true
		Names["unit/ai/api/test_rs256_signer_key_reading.ahk"] := true
		Names["unit/ai/api/test_runtime_activation.ahk"] := true
		Names["unit/ai/api/test_semantic_config_budget.ahk"] := true
		Names["unit/ai/api/test_semantic_config_identity.ahk"] := true
		Names["unit/ai/api/test_sent_secrets_kept_out.ahk"] := true
		Names["unit/ai/api/test_shared_vectors.ahk"] := true
		Names["unit/ai/api/test_sync_target.ahk"] := true
		Names["unit/ai/api/test_temperature_boundary.ahk"] := true
		Names["unit/ai/api/test_test_entry.ahk"] := true
		Names["unit/ai/api/test_thinking_off.ahk"] := true
		Names["unit/ai/api/test_thinking_off_boundaries.ahk"] := true
		Names["unit/ai/api/test_token_crypto_calls.ahk"] := true
		Names["unit/ai/api/test_token_crypto_envelopes.ahk"] := true
		Names["unit/ai/api/test_token_crypto_receiving.ahk"] := true
		Names["unit/ai/api/test_token_exchange.ahk"] := true
		Names["unit/ai/api/test_token_exchange_edges.ahk"] := true
		Names["unit/ai/api/test_token_exchange_limits.ahk"] := true
		Names["unit/ai/api/test_token_exchange_slots.ahk"] := true
		Names["unit/ai/api/test_url_template.ahk"] := true
		Names["unit/ai/api/test_url_template_refusals.ahk"] := true
		Names["unit/ai/menu/test_ai_graph_off.ahk"] := true
		Names["unit/ai/menu/test_ai_graph_start.ahk"] := true
		Names["unit/ai/menu/test_api_entries_transactions.ahk"] := true
		Names["unit/ai/menu/test_backend_model_labels.ahk"] := true
		Names["unit/ai/menu/test_blank_numeric_resets.ahk"] := true
		Names["unit/ai/menu/test_build_coordinator.ahk"] := true
		Names["unit/ai/menu/test_build_submenu.ahk"] := true
		Names["unit/ai/menu/test_display.ahk"] := true
		Names["unit/ai/menu/test_display_policy_admission.ahk"] := true
		Names["unit/ai/menu/test_fixture_isolation.ahk"] := true
		Names["unit/ai/menu/test_generation.ahk"] := true
		Names["unit/ai/menu/test_indentation.ahk"] := true
		Names["unit/ai/menu/test_indentation_source_owner.ahk"] := true
		Names["unit/ai/menu/test_locale_bridge.ahk"] := true
		Names["unit/ai/menu/test_model_hardware.ahk"] := true
		Names["unit/ai/menu/test_numeric_option_ranges.ahk"] := true
		Names["unit/ai/menu/test_off_variant_edges.ahk"] := true
		Names["unit/ai/menu/test_off_variant_menus.ahk"] := true
		Names["unit/ai/menu/test_off_variant_native_states.ahk"] := true
		Names["unit/ai/menu/test_off_variant_selection.ahk"] := true
		Names["unit/ai/menu/test_off_variant_snapshot_key.ahk"] := true
		Names["unit/ai/menu/test_prediction_count.ahk"] := true
		Names["unit/ai/menu/test_privacy.ahk"] := true
		Names["unit/ai/menu/test_profiles.ahk"] := true
		Names["unit/ai/menu/test_test_prediction.ahk"] := true
		Names["unit/ai/menu/test_transactions.ahk"] := true
		Names["unit/ai/menu/test_trigger_policy_admission.ahk"] := true
		Names["unit/ai/nav_event_owner/terminal/test_terminal_capture_steps.ahk"] := true
		Names["unit/ai/nav_event_owner/terminal/test_terminal_cases.ahk"] := true
		Names["unit/ai/nav_event_owner/terminal/test_terminal_digit_source.ahk"] := true
		Names["unit/ai/nav_event_owner/terminal/test_terminal_live_changes.ahk"] := true
		Names["unit/ai/nav_event_owner/terminal/test_terminal_registration_scope.ahk"] := true
		Names["unit/ai/nav_event_owner/terminal/test_terminal_registration_witnesses.ahk"] := true
		Names["unit/ai/nav_event_owner/terminal/test_terminal_route_build.ahk"] := true
		Names["unit/ai/nav_event_owner/terminal/test_terminal_route_descriptors.ahk"] := true
		Names["unit/ai/nav_event_owner/terminal/test_terminal_route_receipts.ahk"] := true
		Names["unit/ai/nav_event_owner/test_current_owner_claims.ahk"] := true
		Names["unit/ai/nav_event_owner/test_failure_reports.ahk"] := true
		Names["unit/ai/nav_event_owner/test_health_recovery.ahk"] := true
		Names["unit/ai/nav_event_owner/test_lifecycle_replay.ahk"] := true
		Names["unit/ai/nav_event_owner/test_native_abi.ahk"] := true
		Names["unit/ai/nav_event_owner/test_native_call_receipts.ahk"] := true
		Names["unit/ai/nav_event_owner/test_native_library_lifetime.ahk"] := true
		Names["unit/ai/nav_event_owner/test_native_owner_lifecycle.ahk"] := true
		Names["unit/ai/nav_event_owner/test_native_plan_marshalling.ahk"] := true
		Names["unit/ai/nav_event_owner/test_owner_lifecycle_steps.ahk"] := true
		Names["unit/ai/nav_event_owner/test_plan_commit_receipts.ahk"] := true
		Names["unit/ai/nav_event_owner/test_profile_order_admission.ahk"] := true
		Names["unit/ai/nav_event_owner/test_profile_receipts.ahk"] := true
		Names["unit/ai/nav_event_owner/test_profile_swap_receipts.ahk"] := true
		Names["unit/ai/nav_event_owner/test_quarantine_lifecycle.ahk"] := true
		Names["unit/ai/nav_event_owner/test_receipt_drain.ahk"] := true
		Names["unit/ai/nav_event_owner/test_receipt_repaint.ahk"] := true
		Names["unit/ai/nav_event_owner/test_recovery_admission.ahk"] := true
		Names["unit/ai/nav_event_owner/test_route_binding.ahk"] := true
		Names["unit/ai/nav_event_owner/test_shutdown_preflight.ahk"] := true
		Names["unit/ai/nav_event_owner/test_start_admission.ahk"] := true
		Names["unit/ai/nav_event_owner/test_start_publication.ahk"] := true
		Names["unit/ai/nav_event_owner/test_stop_diagnostics.ahk"] := true
		Names["unit/ai/nav_event_owner/test_stop_receipts.ahk"] := true
		Names["unit/ai/nav_event_owner/test_surface_ownership.ahk"] := true
		Names["unit/ai/nav_event_owner/test_surface_token_ownership.ahk"] := true
		Names["unit/ai/nav_event_owner/test_suspend_fences.ahk"] := true
		Names["unit/ai/nav_event_owner/test_terminal_capture_admission.ahk"] := true
		Names["unit/ai/nav_event_owner/test_transition_edges.ahk"] := true
		Names["unit/ai/nav_event_owner/test_val_chord_insert.ahk"] := true
		Names["unit/ai/navigation/test_accept_claim_dispatch.ahk"] := true
		Names["unit/ai/navigation/test_accept_completion.ahk"] := true
		Names["unit/ai/navigation/test_accept_injects_exact_text.ahk"] := true
		Names["unit/ai/navigation/test_accept_refusal_gates.ahk"] := true
		Names["unit/ai/navigation/test_automation_request.ahk"] := true
		Names["unit/ai/navigation/test_hotkey_contextual_routes.ahk"] := true
		Names["unit/ai/navigation/test_hotkey_cross_owner_collision.ahk"] := true
		Names["unit/ai/navigation/test_hotkey_identity.ahk"] := true
		Names["unit/ai/navigation/test_hotkeys_deferred_by_pause.ahk"] := true
		Names["unit/ai/navigation/test_nav_cycle_windows.ahk"] := true
		Names["unit/ai/navigation/test_nav_event_owner.ahk"] := true
		Names["unit/ai/navigation/test_nav_hotkey_native_transaction.ahk"] := true
		Names["unit/ai/navigation/test_nav_hotkey_transaction.ahk"] := true
		Names["unit/ai/navigation/test_offer_withdrawal.ahk"] := true
		Names["unit/ai/navigation/test_pointer_watch_ownership.ahk"] := true
		Names["unit/ai/navigation/test_pointer_watch_transaction.ahk"] := true
		Names["unit/ai/navigation/test_profile_hotkey_transaction.ahk"] := true
		Names["unit/ai/navigation/test_tab_accept_policy.ahk"] := true
		Names["unit/ai/navigation/test_tab_accepts_visible_prediction.ahk"] := true
		Names["unit/ai/prediction/bridge/test_bridge_agent_feed.ahk"] := true
		Names["unit/ai/prediction/bridge/test_bridge_buffer_edits.ahk"] := true
		Names["unit/ai/prediction/bridge/test_bridge_edges.ahk"] := true
		Names["unit/ai/prediction/bridge/test_bridge_fallback_rollback.ahk"] := true
		Names["unit/ai/prediction/bridge/test_bridge_hotstring_chain.ahk"] := true
		Names["unit/ai/prediction/bridge/test_bridge_initial_state.ahk"] := true
		Names["unit/ai/prediction/bridge/test_bridge_injection_commit.ahk"] := true
		Names["unit/ai/prediction/bridge/test_bridge_lifecycle.ahk"] := true
		Names["unit/ai/prediction/bridge/test_bridge_notice_after_stop.ahk"] := true
		Names["unit/ai/prediction/bridge/test_bridge_prediction_feed.ahk"] := true
		Names["unit/ai/prediction/bridge/test_bridge_prefix_feed.ahk"] := true
		Names["unit/ai/prediction/bridge/test_bridge_prefix_observer.ahk"] := true
		Names["unit/ai/prediction/bridge/test_bridge_typing_privacy.ahk"] := true
		Names["unit/ai/prediction/bridge/test_bridge_typing_source.ahk"] := true
		Names["unit/ai/prediction/flow/test_prediction_answer_sequence.ahk"] := true
		Names["unit/ai/prediction/flow/test_prediction_cache_and_floor.ahk"] := true
		Names["unit/ai/prediction/flow/test_prediction_concurrent_rows.ahk"] := true
		Names["unit/ai/prediction/flow/test_prediction_display_surface.ahk"] := true
		Names["unit/ai/prediction/flow/test_prediction_final_answer.ahk"] := true
		Names["unit/ai/prediction/flow/test_prediction_fire_flow.ahk"] := true
		Names["unit/ai/prediction/flow/test_prediction_model_input.ahk"] := true
		Names["unit/ai/prediction/flow/test_prediction_ollama_request.ahk"] := true
		Names["unit/ai/prediction/flow/test_prediction_paint_owner.ahk"] := true
		Names["unit/ai/prediction/flow/test_prediction_request_admission.ahk"] := true
		Names["unit/ai/prediction/flow/test_prediction_request_journal.ahk"] := true
		Names["unit/ai/prediction/flow/test_prediction_stream_and_batch.ahk"] := true
		Names["unit/ai/prediction/flow/test_prediction_summary_counts.ahk"] := true
		Names["unit/ai/prediction/flow/test_prediction_text_origin.ahk"] := true
		Names["unit/ai/prediction/parser/test_parser_alignment.ahk"] := true
		Names["unit/ai/prediction/parser/test_parser_bare_answers.ahk"] := true
		Names["unit/ai/prediction/parser/test_parser_caret_and_empty_labels.ahk"] := true
		Names["unit/ai/prediction/parser/test_parser_correction_records.ahk"] := true
		Names["unit/ai/prediction/parser/test_parser_journal.ahk"] := true
		Names["unit/ai/prediction/parser/test_parser_plain_completions.ahk"] := true
		Names["unit/ai/prediction/parser/test_parser_repeated_words.ahk"] := true
		Names["unit/ai/prediction/parser/test_parser_shown_words.ahk"] := true
		Names["unit/ai/prediction/parser/test_parser_text_and_tokens.ahk"] := true
		Names["unit/ai/prediction/parser/test_parser_ties_and_sizes.ahk"] := true
		Names["unit/ai/prediction/parser/test_parser_typed_words_kept.ahk"] := true
		Names["unit/ai/prediction/test_bridge_apply_expansion.ahk"] := true
		Names["unit/ai/prediction/test_bridge_buffer_cap.ahk"] := true
		Names["unit/ai/prediction/test_cache_hit_logs_suggested.ahk"] := true
		Names["unit/ai/prediction/test_concurrent_candidates.ahk"] := true
		Names["unit/ai/prediction/test_engine.ahk"] := true
		Names["unit/ai/prediction/test_engine_chain_and_cancellation.ahk"] := true
		Names["unit/ai/prediction/test_engine_keystroke_timing.ahk"] := true
		Names["unit/ai/prediction/test_engine_pointer_dismiss.ahk"] := true
		Names["unit/ai/prediction/test_engine_port_contracts.ahk"] := true
		Names["unit/ai/prediction/test_engine_read_guarded_in_timer.ahk"] := true
		Names["unit/ai/prediction/test_engine_settings_ownership.ahk"] := true
		Names["unit/ai/prediction/test_engine_start_defaults.ahk"] := true
		Names["unit/ai/prediction/test_engine_state.ahk"] := true
		Names["unit/ai/prediction/test_engine_timer_limits.ahk"] := true
		Names["unit/ai/prediction/test_engine_transcripts.ahk"] := true
		Names["unit/ai/prediction/test_failed_prediction_owner.ahk"] := true
		Names["unit/ai/prediction/test_generate_prediction_feedback.ahk"] := true
		Names["unit/ai/prediction/test_hotstring_tooltip_hold.ahk"] := true
		Names["unit/ai/prediction/test_live_mode.ahk"] := true
		Names["unit/ai/prediction/test_live_mode_rules.ahk"] := true
		Names["unit/ai/prediction/test_output_wpm_privacy.ahk"] := true
		Names["unit/ai/prediction/test_parser.ahk"] := true
		Names["unit/ai/prediction/test_parser_correction_start.ahk"] := true
		Names["unit/ai/prediction/test_parser_dedup_stats.ahk"] := true
		Names["unit/ai/prediction/test_parser_refuses_uninjectable_deletes.ahk"] := true
		Names["unit/ai/prediction/test_pointer_watch_pause.ahk"] := true
		Names["unit/ai/prediction/test_prediction_request_edges.ahk"] := true
		Names["unit/ai/prediction/test_prompt_prediction.ahk"] := true
		Names["unit/ai/prediction/test_request_latency.ahk"] := true
		Names["unit/ai/prediction/test_request_plan.ahk"] := true
		Names["unit/ai/prediction/test_request_plan_boundaries.ahk"] := true
		Names["unit/ai/profiles/test_opening_image.ahk"] := true
		Names["unit/ai/profiles/test_profiles.ahk"] := true
		Names["unit/ai/profiles/test_profiles_bare_record.ahk"] := true
		Names["unit/ai/profiles/test_prompt_editor_context_epoch.ahk"] := true
		Names["unit/ai/profiles/test_prompt_editor_save_vectors.ahk"] := true
		Names["unit/ai/profiles/test_prompt_startup_repoint.ahk"] := true
		Names["unit/ai/profiles/test_registry_admission.ahk"] := true
		Names["unit/ai/servers/local_models/test_local_server_fingerprint_order.ahk"] := true
		Names["unit/ai/servers/local_models/test_models_owner_edges.ahk"] := true
		Names["unit/ai/servers/local_models/test_port_scan_edges.ahk"] := true
		Names["unit/ai/servers/local_models/test_servers_owner_edges.ahk"] := true
		Names["unit/ai/servers/managed/test_managed_end_edges.ahk"] := true
		Names["unit/ai/servers/managed/test_managed_failure_told.ahk"] := true
		Names["unit/ai/servers/managed/test_managed_flow_edges.ahk"] := true
		Names["unit/ai/servers/managed/test_managed_owner_edges.ahk"] := true
		Names["unit/ai/servers/managed/test_managed_pull_edges.ahk"] := true
		Names["unit/ai/servers/managed/test_managed_quiet_answers.ahk"] := true
		Names["unit/ai/servers/managed/test_managed_race_edges.ahk"] := true
		Names["unit/ai/servers/managed/test_managed_window_owner.ahk"] := true
		Names["unit/ai/servers/managed/test_runtime_owner_edges.ahk"] := true
		Names["unit/ai/servers/test_crash_orphan_cleanup.ahk"] := true
		Names["unit/ai/servers/test_curl_literal_paths.ahk"] := true
		Names["unit/ai/servers/test_curl_terminal_classification.ahk"] := true
		Names["unit/ai/servers/test_delete_confirmation_owner.ahk"] := true
		Names["unit/ai/servers/test_local_runtime_edges.ahk"] := true
		Names["unit/ai/servers/test_local_server_addresses.ahk"] := true
		Names["unit/ai/servers/test_local_server_auth.ahk"] := true
		Names["unit/ai/servers/test_local_server_auth_boundaries.ahk"] := true
		Names["unit/ai/servers/test_local_server_cancellation.ahk"] := true
		Names["unit/ai/servers/test_local_server_discovery_boundaries.ahk"] := true
		Names["unit/ai/servers/test_local_server_discovery_policy.ahk"] := true
		Names["unit/ai/servers/test_local_server_discovery_publication.ahk"] := true
		Names["unit/ai/servers/test_local_server_discovery_uninterrupted.ahk"] := true
		Names["unit/ai/servers/test_local_server_fingerprint.ahk"] := true
		Names["unit/ai/servers/test_local_server_fingerprint_boundaries.ahk"] := true
		Names["unit/ai/servers/test_local_server_fingerprint_repeat.ahk"] := true
		Names["unit/ai/servers/test_local_server_join.ahk"] := true
		Names["unit/ai/servers/test_local_server_menu.ahk"] := true
		Names["unit/ai/servers/test_local_server_menu_boundaries.ahk"] := true
		Names["unit/ai/servers/test_local_server_models.ahk"] := true
		Names["unit/ai/servers/test_local_server_models_admission.ahk"] := true
		Names["unit/ai/servers/test_local_server_models_answers.ahk"] := true
		Names["unit/ai/servers/test_local_server_models_contract.ahk"] := true
		Names["unit/ai/servers/test_local_server_models_slot.ahk"] := true
		Names["unit/ai/servers/test_local_server_models_timer.ahk"] := true
		Names["unit/ai/servers/test_local_server_panel.ahk"] := true
		Names["unit/ai/servers/test_local_server_panel_discovery.ahk"] := true
		Names["unit/ai/servers/test_local_server_panel_view_preparation.ahk"] := true
		Names["unit/ai/servers/test_local_server_ports.ahk"] := true
		Names["unit/ai/servers/test_local_server_ports_boundaries.ahk"] := true
		Names["unit/ai/servers/test_local_server_ports_ipv6.ahk"] := true
		Names["unit/ai/servers/test_local_server_ports_resolution.ahk"] := true
		Names["unit/ai/servers/test_local_server_private_publication.ahk"] := true
		Names["unit/ai/servers/test_local_server_probe_slots.ahk"] := true
		Names["unit/ai/servers/test_local_server_publication_rollback.ahk"] := true
		Names["unit/ai/servers/test_local_server_queue_timer.ahk"] := true
		Names["unit/ai/servers/test_local_server_receipt_entry.ahk"] := true
		Names["unit/ai/servers/test_local_server_record_lifetime.ahk"] := true
		Names["unit/ai/servers/test_local_server_results.ahk"] := true
		Names["unit/ai/servers/test_local_server_scan_contract.ahk"] := true
		Names["unit/ai/servers/test_local_server_scope_cohort.ahk"] := true
		Names["unit/ai/servers/test_local_server_search_uninterrupted.ahk"] := true
		Names["unit/ai/servers/test_local_server_source_operations.ahk"] := true
		Names["unit/ai/servers/test_local_server_sweep_admission.ahk"] := true
		Names["unit/ai/servers/test_local_server_sweep_contract.ahk"] := true
		Names["unit/ai/servers/test_local_server_sweep_setup.ahk"] := true
		Names["unit/ai/servers/test_local_server_view_contract.ahk"] := true
		Names["unit/ai/servers/test_local_server_write_admission.ahk"] := true
		Names["unit/ai/servers/test_local_server_write_contract.ahk"] := true
		Names["unit/ai/servers/test_local_servers.ahk"] := true
		Names["unit/ai/servers/test_ollama_curl_temp_pii_plaintext.ahk"] := true
		Names["unit/ai/servers/test_ollama_dependency_state.ahk"] := true
		Names["unit/ai/servers/test_ollama_failure_epoch_publication.ahk"] := true
		Names["unit/ai/servers/test_ollama_http_terminal_classification.ahk"] := true
		Names["unit/ai/servers/test_ollama_install_error_data.ahk"] := true
		Names["unit/ai/servers/test_ollama_install_errors.ahk"] := true
		Names["unit/ai/servers/test_ollama_install_files_admission.ahk"] := true
		Names["unit/ai/servers/test_ollama_install_files_arguments.ahk"] := true
		Names["unit/ai/servers/test_ollama_install_files_port.ahk"] := true
		Names["unit/ai/servers/test_ollama_install_files_settlement.ahk"] := true
		Names["unit/ai/servers/test_ollama_managed_bootstrap.ahk"] := true
		Names["unit/ai/servers/test_ollama_managed_consent.ahk"] := true
		Names["unit/ai/servers/test_ollama_managed_custody.ahk"] := true
		Names["unit/ai/servers/test_ollama_managed_handoff.ahk"] := true
		Names["unit/ai/servers/test_ollama_managed_install_receipts.ahk"] := true
		Names["unit/ai/servers/test_ollama_managed_install_steps.ahk"] := true
		Names["unit/ai/servers/test_ollama_managed_listener.ahk"] := true
		Names["unit/ai/servers/test_ollama_managed_model_offer.ahk"] := true
		Names["unit/ai/servers/test_ollama_managed_model_pulls.ahk"] := true
		Names["unit/ai/servers/test_ollama_managed_native_pull.ahk"] := true
		Names["unit/ai/servers/test_ollama_managed_origin.ahk"] := true
		Names["unit/ai/servers/test_ollama_managed_origin_capture.ahk"] := true
		Names["unit/ai/servers/test_ollama_managed_plan.ahk"] := true
		Names["unit/ai/servers/test_ollama_managed_progress.ahk"] := true
		Names["unit/ai/servers/test_ollama_managed_session.ahk"] := true
		Names["unit/ai/servers/test_ollama_managed_window.ahk"] := true
		Names["unit/ai/servers/test_ollama_model_offer_ports.ahk"] := true
		Names["unit/ai/servers/test_ollama_native_identity.ahk"] := true
		Names["unit/ai/servers/test_ollama_owned_only.ahk"] := true
		Names["unit/ai/servers/test_ollama_port_boundary.ahk"] := true
		Names["unit/ai/servers/test_ollama_runtime_admission.ahk"] := true
		Names["unit/ai/servers/test_ollama_runtime_captures.ahk"] := true
		Names["unit/ai/servers/test_ollama_runtime_launch_order.ahk"] := true
		Names["unit/ai/servers/test_ollama_runtime_owner.ahk"] := true
		Names["unit/ai/servers/test_ollama_runtime_ready_cancellation.ahk"] := true
		Names["unit/ai/servers/test_ollama_runtime_receipts.ahk"] := true
		Names["unit/ai/servers/test_ollama_runtime_retirement.ahk"] := true
		Names["unit/ai/servers/test_ollama_runtime_terminal_delivery.ahk"] := true
		Names["unit/ai/servers/test_ollama_runtime_uninstall.ahk"] := true
		Names["unit/ai/servers/test_ollama_terminal_utf8_decoder.ahk"] := true
		Names["unit/ai/servers/test_ollama_uninstall_ports.ahk"] := true
		Names["unit/ai/servers/test_ollama_window_session.ahk"] := true
		Names["unit/ai/servers/test_orphan_cleanup_pid.ahk"] := true
		Names["unit/ai/servers/test_remote_curl_terminal_classification.ahk"] := true
		Names["unit/ai/servers/test_remote_parse_first_content_match.ahk"] := true
		Names["unit/ai/servers/test_runtime_and_server_refusals.ahk"] := true
		Names["unit/ai/servers/test_temp_artifact_terminal_ownership.ahk"] := true
		Names["unit/ai/settings/test_inference_constants.ahk"] := true
		Names["unit/ai/settings/test_installed_models.ahk"] := true
		Names["unit/ai/settings/test_model_catalogue.ahk"] := true
		Names["unit/ai/settings/test_model_names_and_backends.ahk"] := true
		Names["unit/ai/settings/test_profile_registry.ahk"] := true
		Names["unit/ai/settings/test_request_policies.ahk"] := true
		Names["unit/ai/settings/test_scope_reset_rows.ahk"] := true
		Names["unit/ai/settings/test_service_data_edges.ahk"] := true
		Names["unit/ai/settings/test_shared_defaults_file.ahk"] := true
		Names["unit/ai/tooltip/test_grace.ahk"] := true
		Names["unit/ai/tooltip/test_layout.ahk"] := true
		Names["unit/ai/tooltip/test_line_style.ahk"] := true
		Names["unit/ai/tooltip/test_nav_consumed.ahk"] := true
		Names["unit/ai/tooltip/test_render.ahk"] := true
		Names["unit/ai/ui_mutation/actions/test_actions_bootstrap.ahk"] := true
		Names["unit/ai/ui_mutation/actions/test_actions_lifecycle.ahk"] := true
		Names["unit/ai/ui_mutation/actions/test_actions_probes.ahk"] := true
		Names["unit/ai/ui_mutation/actions/test_actions_save.ahk"] := true
		Names["unit/ai/ui_mutation/actions/test_actions_setters.ahk"] := true
		Names["unit/ai/ui_mutation/actions/test_actions_sourced.ahk"] := true
		Names["unit/ai/ui_mutation/actions/test_actions_toggle.ahk"] := true
		Names["unit/ai/ui_mutation/actions/test_g6kill_inputs.ahk"] := true
		Names["unit/ai/ui_mutation/actions/test_g6kill_isolated.ahk"] := true
		Names["unit/ai/ui_mutation/actions/test_tabaccept_binding.ahk"] := true
		Names["unit/ai/ui_mutation/actions/test_tabaccept_chords.ahk"] := true
		Names["unit/ai/ui_mutation/actions/test_tabaccept_commit.ahk"] := true
		Names["unit/ai/ui_mutation/actions/test_tabaccept_plan.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_api2_dispatch.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_api2_load.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_api2_verdict.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_api2_write.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_api3_apply.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_api3_candidate.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_api3_entries.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_api3_failure.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_api3_owner.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_api3_page.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_api3_source.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_api_entries_model.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_api_entries_progress.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_api_entries_prompt.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_api_probe_promises.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_apikill_edges.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_apisurv_ids.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_apisurv_page.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_entry_id_case.ahk"] := true
		Names["unit/ai/ui_mutation/api_entries/test_owner_fences.ahk"] := true
		Names["unit/ai/ui_mutation/browser/test_browser_flush_and_retire.ahk"] := true
		Names["unit/ai/ui_mutation/browser/test_browser_message_without_action.ahk"] := true
		Names["unit/ai/ui_mutation/browser/test_browser_page_actions.ahk"] := true
		Names["unit/ai/ui_mutation/browser/test_browser_page_payload.ahk"] := true
		Names["unit/ai/ui_mutation/browser/test_browser_page_session.ahk"] := true
		Names["unit/ai/ui_mutation/browser/test_browser_page_window.ahk"] := true
		Names["unit/ai/ui_mutation/browser/test_g8kill_browser.ahk"] := true
		Names["unit/ai/ui_mutation/browser/test_g8kill_ledger.ahk"] := true
		Names["unit/ai/ui_mutation/browser/test_g8kill_panel.ahk"] := true
		Names["unit/ai/ui_mutation/browser/test_panel_actions.ahk"] := true
		Names["unit/ai/ui_mutation/browser/test_panel_construction.ahk"] := true
		Names["unit/ai/ui_mutation/browser/test_panel_models.ahk"] := true
		Names["unit/ai/ui_mutation/browser/test_panel_repair.ahk"] := true
		Names["unit/ai/ui_mutation/browser/test_panel_rows.ahk"] := true
		Names["unit/ai/ui_mutation/menu/test_agentinit_agent_menu.ahk"] := true
		Names["unit/ai/ui_mutation/menu/test_agentinit_blank_values.ahk"] := true
		Names["unit/ai/ui_mutation/menu/test_agentinit_init_boot.ahk"] := true
		Names["unit/ai/ui_mutation/menu/test_agentinit_init_restore.ahk"] := true
		Names["unit/ai/ui_mutation/menu/test_agentinit_init_runtime.ahk"] := true
		Names["unit/ai/ui_mutation/menu/test_g2kill_init.ahk"] := true
		Names["unit/ai/ui_mutation/menu/test_g2kill_labels.ahk"] := true
		Names["unit/ai/ui_mutation/menu/test_g2kill_models.ahk"] := true
		Names["unit/ai/ui_mutation/menu/test_g5kill_graph.ahk"] := true
		Names["unit/ai/ui_mutation/menu/test_g5kill_logs.ahk"] := true
		Names["unit/ai/ui_mutation/menu/test_g5kill_refusals.ahk"] := true
		Names["unit/ai/ui_mutation/menu/test_idxkill_state.ahk"] := true
		Names["unit/ai/ui_mutation/menu/test_menu_main_build.ahk"] := true
		Names["unit/ai/ui_mutation/menu/test_menu_main_scope.ahk"] := true
		Names["unit/ai/ui_mutation/menu/test_menu_main_state.ahk"] := true
		Names["unit/ai/ui_mutation/menu/test_state_at_load.ahk"] := true
		Names["unit/ai/ui_mutation/profile_kill/test_profile_refusals.ahk"] := true
		Names["unit/ai/ui_mutation/profile_kill/test_profkill_hotkeys.ahk"] := true
		Names["unit/ai/ui_mutation/profile_kill/test_profkill_menu.ahk"] := true
		Names["unit/ai/ui_mutation/profile_kill/test_profkill_panel.ahk"] := true
		Names["unit/ai/ui_mutation/profile_kill/test_profkill_source.ahk"] := true
		Names["unit/ai/ui_mutation/profiles/test_editor_context.ahk"] := true
		Names["unit/ai/ui_mutation/profiles/test_editor_host.ahk"] := true
		Names["unit/ai/ui_mutation/profiles/test_editor_opening.ahk"] := true
		Names["unit/ai/ui_mutation/profiles/test_editor_persist.ahk"] := true
		Names["unit/ai/ui_mutation/profiles/test_g7kill_editor.ahk"] := true
		Names["unit/ai/ui_mutation/profiles/test_g7kill_fresh.ahk"] := true
		Names["unit/ai/ui_mutation/profiles/test_g7kill_hotkeys.ahk"] := true
		Names["unit/ai/ui_mutation/profiles/test_g7kill_menu.ahk"] := true
		Names["unit/ai/ui_mutation/profiles/test_profiles_actions.ahk"] := true
		Names["unit/ai/ui_mutation/profiles/test_profiles_codec.ahk"] := true
		Names["unit/ai/ui_mutation/profiles/test_profiles_empty_app.ahk"] := true
		Names["unit/ai/ui_mutation/profiles/test_profiles_hotkeys.ahk"] := true
		Names["unit/ai/ui_mutation/profiles/test_profiles_labels.ahk"] := true
		Names["unit/ai/ui_mutation/profiles/test_profiles_source.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_defaults_min_interval.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_display_menu_owners.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_g2kill_identity.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_g2kill_persist.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_g4kill_menus.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_g4kill_predict.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_g4kill_prompts.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_g4kill_snapshots.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_hotkeys_chords.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_hotkeys_identity.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_hotkeys_plan.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_persist_codec.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_persist_saved.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_persist_sync.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_persist_updates.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_settings_predict.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_settings_prompts.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_settings_rows.ahk"] := true
		Names["unit/ai/ui_mutation/settings/test_settings_snapshots.ahk"] := true
		Names["unit/ai/ui_mutation/transactions/test_lifecycle_aux_ownership.ahk"] := true
		Names["unit/ai/ui_mutation/transactions/test_lifecycle_backend_lifecycle.ahk"] := true
		Names["unit/ai/ui_mutation/transactions/test_lifecycle_build_coordinator.ahk"] := true
		Names["unit/ai/ui_mutation/transactions/test_lifecycle_coordinator_contract.ahk"] := true
		Names["unit/ai/ui_mutation/transactions/test_lifecycle_enable_admission.ahk"] := true
		Names["unit/ai/ui_mutation/transactions/test_transactions_api.ahk"] := true
		Names["unit/ai/ui_mutation/transactions/test_transactions_commit.ahk"] := true
		Names["unit/ai/ui_mutation/transactions/test_transactions_helpers.ahk"] := true
		Names["unit/ai/ui_mutation/transactions/test_transactions_retained.ahk"] := true
		Names["unit/ai/vision/test_binding_and_configuration.ahk"] := true
		Names["unit/ai/vision/test_request_bodies.ahk"] := true
		Names["unit/apps/test_app_picker_descriptions.ahk"] := true
		Names["unit/apps/test_app_picker_gaps.ahk"] := true
		Names["unit/apps/test_app_picker_order.ahk"] := true
		Names["unit/apps/test_app_picker_receipts.ahk"] := true
		Names["unit/apps/test_app_picker_refusals.ahk"] := true
		Names["unit/apps/test_app_picker_rows.ahk"] := true
		Names["unit/apps/test_app_picker_window.ahk"] := true
		Names["unit/apps/test_apps_menu_gaps.ahk"] := true
		Names["unit/apps/test_apps_native_gaps.ahk"] := true
		Names["unit/apps/test_apps_reports_gaps.ahk"] := true
		Names["unit/apps/test_apps_system_requests.ahk"] := true
		Names["unit/apps/test_bundled_app_process.ahk"] := true
		Names["unit/apps/test_bundled_apps.ahk"] := true
		Names["unit/apps/test_bundled_apps_answers.ahk"] := true
		Names["unit/apps/test_bundled_apps_launch.ahk"] := true
		Names["unit/apps/test_bundled_apps_ports.ahk"] := true
		Names["unit/apps/test_bundled_apps_start.ahk"] := true
		Names["unit/apps/test_bundled_apps_windows.ahk"] := true
		Names["unit/apps/test_cloner_core_answers.ahk"] := true
		Names["unit/apps/test_cloner_core_gaps.ahk"] := true
		Names["unit/apps/test_cloner_flow_gaps.ahk"] := true
		Names["unit/apps/test_encryptor_empty_file.ahk"] := true
		Names["unit/apps/test_encryptor_gaps.ahk"] := true
		Names["unit/apps/test_encryptor_known_file.ahk"] := true
		Names["unit/apps/test_encryptor_secrets.ahk"] := true
		Names["unit/apps/test_encryptor_short_write.ahk"] := true
		Names["unit/apps/test_encryptor_stage.ahk"] := true
		Names["unit/apps/test_launcher_native_targets.ahk"] := true
		Names["unit/dictionary/test_dictionary.ahk"] := true
		Names["unit/dictionary/test_dictionary_answer_gaps.ahk"] := true
		Names["unit/dictionary/test_dictionary_decision_gaps.ahk"] := true
		Names["unit/dictionary/test_dictionary_edges.ahk"] := true
		Names["unit/dictionary/test_dictionary_file_words.ahk"] := true
		Names["unit/dictionary/test_dictionary_gate_gaps.ahk"] := true
		Names["unit/dictionary/test_dictionary_layer.ahk"] := true
		Names["unit/dictionary/test_dictionary_layer_accept.ahk"] := true
		Names["unit/dictionary/test_dictionary_layer_edges.ahk"] := true
		Names["unit/dictionary/test_dictionary_layer_gaps.ahk"] := true
		Names["unit/dictionary/test_dictionary_layer_log.ahk"] := true
		Names["unit/dictionary/test_dictionary_layer_sync.ahk"] := true
		Names["unit/dictionary/test_dictionary_menu_rows.ahk"] := true
		Names["unit/dictionary/test_dictionary_menu_rows_gaps.ahk"] := true
		Names["unit/dictionary/test_dictionary_store_gaps.ahk"] := true
		Names["unit/dictionary/test_dictionary_whole_answers.ahk"] := true
		Names["unit/dictionary/test_learned.ahk"] := true
		Names["unit/dictionary/test_learned_host.ahk"] := true
		Names["unit/gestures/adapters/test_raw_touchpad_owner.ahk"] := true
		Names["unit/gestures/adapters/test_raw_touchpad_owner_edges.ahk"] := true
		Names["unit/gestures/adapters/test_raw_touchpad_reader.ahk"] := true
		Names["unit/gestures/adapters/test_raw_touchpad_settings.ahk"] := true
		Names["unit/gestures/adapters/test_screenshots_admission.ahk"] := true
		Names["unit/gestures/adapters/test_screenshots_contract.ahk"] := true
		Names["unit/gestures/adapters/test_screenshots_delivery.ahk"] := true
		Names["unit/gestures/adapters/test_screenshots_direct.ahk"] := true
		Names["unit/gestures/adapters/test_screenshots_failures.ahk"] := true
		Names["unit/gestures/adapters/test_screenshots_files.ahk"] := true
		Names["unit/gestures/adapters/test_screenshots_interrupts.ahk"] := true
		Names["unit/gestures/adapters/test_screenshots_polls.ahk"] := true
		Names["unit/gestures/adapters/test_screenshots_region.ahk"] := true
		Names["unit/gestures/adapters/test_screenshots_region_save.ahk"] := true
		Names["unit/gestures/adapters/test_screenshots_release.ahk"] := true
		Names["unit/gestures/adapters/test_screenshots_retries.ahk"] := true
		Names["unit/gestures/adapters/test_screenshots_workers.ahk"] := true
		Names["unit/gestures/adapters/test_sticky_kana_native.ahk"] := true
		Names["unit/gestures/adapters/test_touchpad_exact_travel.ahk"] := true
		Names["unit/gestures/adapters/test_touchpad_hid.ahk"] := true
		Names["unit/gestures/adapters/test_touchpad_hid_edges.ahk"] := true
		Names["unit/gestures/adapters/test_touchpad_registry.ahk"] := true
		Names["unit/gestures/adapters/test_touchpad_registry_ports.ahk"] := true
		Names["unit/gestures/adapters/test_touchpad_registry_reading.ahk"] := true
		Names["unit/gestures/adapters/test_touchpad_restore_completion.ahk"] := true
		Names["unit/gestures/adapters/test_virtual_desktops.ahk"] := true
		Names["unit/gestures/engine/actions/test_emit_actions.ahk"] := true
		Names["unit/gestures/engine/actions/test_paste_admission.ahk"] := true
		Names["unit/gestures/engine/actions/test_power_actions.ahk"] := true
		Names["unit/gestures/engine/actions/test_radio_actions.ahk"] := true
		Names["unit/gestures/engine/actions/test_speech_actions.ahk"] := true
		Names["unit/gestures/engine/actions/test_terminal_chords.ahk"] := true
		Names["unit/gestures/engine/actions/test_window_placement.ahk"] := true
		Names["unit/gestures/engine/test_assignment_batch.ahk"] := true
		Names["unit/gestures/engine/test_assignment_lock.ahk"] := true
		Names["unit/gestures/engine/test_assignment_persistence.ahk"] := true
		Names["unit/gestures/engine/test_binding_identity.ahk"] := true
		Names["unit/gestures/engine/test_clear_boot_marker.ahk"] := true
		Names["unit/gestures/engine/test_config_boot_state.ahk"] := true
		Names["unit/gestures/engine/test_config_reports.ahk"] := true
		Names["unit/gestures/engine/test_confirm_guards.ahk"] := true
		Names["unit/gestures/engine/test_confirmed_action_reports.ahk"] := true
		Names["unit/gestures/engine/test_cycle_candidates.ahk"] := true
		Names["unit/gestures/engine/test_cycle_pause_owner.ahk"] := true
		Names["unit/gestures/engine/test_display_mirror_query_pause.ahk"] := true
		Names["unit/gestures/engine/test_display_mirror_toggle.ahk"] := true
		Names["unit/gestures/engine/test_foreground_order_pause.ahk"] := true
		Names["unit/gestures/engine/test_gesture_boot.ahk"] := true
		Names["unit/gestures/engine/test_gesture_chord_sending.ahk"] := true
		Names["unit/gestures/engine/test_gesture_click_hold.ahk"] := true
		Names["unit/gestures/engine/test_gesture_direction_bounds.ahk"] := true
		Names["unit/gestures/engine/test_gesture_hold_reentry.ahk"] := true
		Names["unit/gestures/engine/test_gesture_incremental_tracker.ahk"] := true
		Names["unit/gestures/engine/test_gesture_menu_doors.ahk"] := true
		Names["unit/gestures/engine/test_gesture_menu_rows.ahk"] := true
		Names["unit/gestures/engine/test_gesture_setup.ahk"] := true
		Names["unit/gestures/engine/test_gesture_slot_dispatch.ahk"] := true
		Names["unit/gestures/engine/test_gesture_system_watch.ahk"] := true
		Names["unit/gestures/engine/test_gesture_watch_after_exit.ahk"] := true
		Names["unit/gestures/engine/test_gestures.ahk"] := true
		Names["unit/gestures/engine/test_incremental_direction_matrix.ahk"] := true
		Names["unit/gestures/engine/test_incremental_rule.ahk"] := true
		Names["unit/gestures/engine/test_keywatcher_owner.ahk"] := true
		Names["unit/gestures/engine/test_menu_command_action.ahk"] := true
		Names["unit/gestures/engine/test_menu_status.ahk"] := true
		Names["unit/gestures/engine/test_microphone_endpoint_owner.ahk"] := true
		Names["unit/gestures/engine/test_modifier_release_ownership.ahk"] := true
		Names["unit/gestures/engine/test_parameter_pickers.ahk"] := true
		Names["unit/gestures/engine/test_parameter_prompt_loop.ahk"] := true
		Names["unit/gestures/engine/test_parameter_refusals.ahk"] := true
		Names["unit/gestures/engine/test_pause_admission.ahk"] := true
		Names["unit/gestures/engine/test_picker_waits.ahk"] := true
		Names["unit/gestures/engine/test_picker_windows.ahk"] := true
		Names["unit/gestures/engine/test_plain_clipboard_owner.ahk"] := true
		Names["unit/gestures/engine/test_plain_paste_foreign_text_owner.ahk"] := true
		Names["unit/gestures/engine/test_powershell_path_encoding.ahk"] := true
		Names["unit/gestures/engine/test_recommended_actions.ahk"] := true
		Names["unit/gestures/engine/test_restart_result_zero_is_success.ahk"] := true
		Names["unit/gestures/engine/test_restart_worker_device_tree.ahk"] := true
		Names["unit/gestures/engine/test_restart_worker_script.ahk"] := true
		Names["unit/gestures/engine/test_setup_tutorial_window.ahk"] := true
		Names["unit/gestures/engine/test_sticky_and_navigation_actions.ahk"] := true
		Names["unit/gestures/engine/test_swipe_slot_menu.ahk"] := true
		Names["unit/gestures/engine/test_system_action_inflight_lifecycle.ahk"] := true
		Names["unit/gestures/engine/test_system_action_lifecycle_timer.ahk"] := true
		Names["unit/gestures/engine/test_system_actions.ahk"] := true
		Names["unit/gestures/engine/test_system_actions_confirmed_targets.ahk"] := true
		Names["unit/gestures/engine/test_system_actions_process_lease.ahk"] := true
		Names["unit/gestures/engine/test_system_actions_query_pause.ahk"] := true
		Names["unit/gestures/engine/test_system_actions_receiving.ahk"] := true
		Names["unit/gestures/engine/test_take_note_native64_deadline.ahk"] := true
		Names["unit/gestures/engine/test_touchpad_restart_launch.ahk"] := true
		Names["unit/gestures/engine/test_touchpad_restart_poll.ahk"] := true
		Names["unit/gestures/engine/test_unblock_selected_file_reparse.ahk"] := true
		Names["unit/gestures/engine/test_unblock_selected_root_reparse.ahk"] := true
		Names["unit/gestures/engine/test_unhook_ownership.ahk"] := true
		Names["unit/gestures/engine/test_user_actions.ahk"] := true
		Names["unit/gestures/engine/test_user_command_lifecycle_owner.ahk"] := true
		Names["unit/gestures/engine/test_virtual_desktop_reads.ahk"] := true
		Names["unit/gestures/engine/test_window_cycle_actions.ahk"] := true
		Names["unit/gestures/engine/test_window_cycle_world.ahk"] := true
		Names["unit/gestures/engine/test_worker_result_poll_pause.ahk"] := true
		Names["unit/hotstrings/adapters/test_clipboard_history_objects.ahk"] := true
		Names["unit/hotstrings/adapters/test_native_requests.ahk"] := true
		Names["unit/hotstrings/adapters/test_registry_notify.ahk"] := true
		Names["unit/hotstrings/adapters/test_template_desktop.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/cache/test_cache_loading.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/cache/test_cached_rows.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/cache/test_language_index.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/families/test_distances_rolls.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/families/test_equals_triggers.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/families/test_glyph_before_defaults.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/families/test_masks_and_glyphs.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/families/test_register_everything.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/families/test_registration_order.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/families/test_typed_languages.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/files/test_moved_choices.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/files/test_override_guards.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/files/test_override_reading.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/files/test_override_receipts.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/files/test_override_replaced_settings.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/files/test_override_save_thread.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/files/test_override_saves.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/files/test_override_writing.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/files/test_shared_defaults.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/packs/test_broken_extension_beside.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/packs/test_broken_extension_start.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/packs/test_extension_owners.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/packs/test_extension_packs.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/packs/test_extension_switches.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/packs/test_personal_file_guards.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/packs/test_personal_file_settings.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/packs/test_personal_files.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/packs/test_refused_metadata_headings.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/scope/test_common_override_migration.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/scope/test_common_override_readings.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/scope/test_scope_choices.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/scope/test_scope_decisions.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/scope/test_scope_edges.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/scope/test_scope_files.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/scope/test_scope_live.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/sections/test_names_near_meta.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/sections/test_personal_and_dead_keys.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/sections/test_registration_calls.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/settings/test_base_delay.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/settings/test_changed_overrides.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/settings/test_clear_override_write.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/settings/test_older_delays.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/settings/test_override_lookups.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/settings/test_reloaded_overrides.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/settings/test_resolved_levels.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/terminators/test_terminator_builtin_writes.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/terminators/test_terminator_record_edits.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/terminators/test_terminator_record_publication.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/terminators/test_terminator_record_rules.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/terminators/test_terminator_write_outcomes.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_activate_hotstrings_commits_synchronously.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_autocorrection_deferred.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_bulk_checkboxes.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_cache.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_caret_word.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_category_toggle_checkbox.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_config.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_config_delimiters.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_count_policy.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_count_units.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_delimiter_global_transaction.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_end_to_end.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_ergopti_extension_hotstrings.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_extension_live.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_full.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_global_key_utf8.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_grand_total_publication.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_handler.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_language_conflicts.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_language_conflicts_manifest.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_language_packs.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_live_rebuild_serialization.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_override_global_transaction.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_terminator_admission.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_terminator_builtin_state.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_terminator_historical_scalars.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_terminator_records.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_terminators.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_typed_word.ahk"] := true
		Names["unit/hotstrings/engine/catalogue/test_word_expander_commands.ahk"] := true
		Names["unit/hotstrings/engine/dynamic/test_typography.ahk"] := true
		Names["unit/hotstrings/engine/dynamic/test_typography_layer.ahk"] := true
		Names["unit/hotstrings/engine/dynamic/test_typography_settings.ahk"] := true
		Names["unit/hotstrings/engine/dynamic/test_user_code_owner.ahk"] := true
		Names["unit/hotstrings/engine/dynamic/test_user_code_run.ahk"] := true
		Names["unit/hotstrings/engine/dynamic/test_user_code_source.ahk"] := true
		Names["unit/hotstrings/engine/dynamic/test_user_code_worker.ahk"] := true
		Names["unit/hotstrings/engine/dynamic/typography/test_corrected_text.ahk"] := true
		Names["unit/hotstrings/engine/dynamic/typography/test_layer_steps.ahk"] := true
		Names["unit/hotstrings/engine/dynamic/typography/test_same_as_lua.ahk"] := true
		Names["unit/hotstrings/engine/dynamic/typography/test_settled_signs.ahk"] := true
		Names["unit/hotstrings/engine/dynamic/typography/test_spaced_quotes.ahk"] := true
		Names["unit/hotstrings/engine/dynamic/typography/test_typography_pause.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_action_and_layout_rules.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_action_entry.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_app_scope.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_backspace_undo.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_backspace_word_start.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_buffer_boundaries.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_build_inserts_covers_emitted_types.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_cascade.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_chaining.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_collision_priority.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_collision_report.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_desktop_probes.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_dispatch_rules.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_domain_expander.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_domain_registry.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_end_character_vectors.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_engine.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_engine_expansion.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_engine_input_generations.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_engine_main.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_engine_match.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_escape_braces.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_event_word_reset.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_expired_winner_vectors.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_final_result.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_fire_log_callable_replacement.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_fire_log_privacy.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_fire_log_suspend_boundary.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_hse_conform_double_fire.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_hse_dispatch_behaviour.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_hse_send_failure_transaction.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_idle_click_reset.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_injection_plan.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_inline_completion_erase.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_insertion_policy.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_live_toggle.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_marker_substituted_in_replacement.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_notepad_output_owner.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_notepad_place_taken.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_output_host_receipts.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_output_host_resolver_independent_of_metrics.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_output_is_final.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_output_tokens.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_registered_variants.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_registry_rules.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_reminder.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_repeat_activation_window.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_repeat_key_honours_rebuild_fence.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_scalar_continuation.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_scalar_framing.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_secure_field_withholds.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_selection_admitted_clipboard_sequence.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_selection_reading.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_send_failure_containment.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_send_primitives.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_sendinstant_clipboard_owner.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_stale_cache_survives_reset_and_pause.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_synthetic_buffer_effects.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_synthetic_sends_declare_buffer_effect.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_terminal_hotstring_pacing.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_terminal_hotstring_transaction_owner.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_terminal_output_owner.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_text_through_clipboard.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_time_activation_fails_open_on_missing_prev_char.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_title_timeout_does_not_eat_expansion.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_typed_capitals.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_typed_text_rules.ahk"] := true
		Names["unit/hotstrings/engine/engine/test_undo_and_bursts.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_ergopti_keylayout_tables.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_foreground_keyboard_layout.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_french_marks.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_game_chat.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_game_chat_mode.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_game_chat_vision.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_game_chat_vision_loop.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_insertion_play.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_insertion_steps.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_kbd_register.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_longer_match_edits.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_longer_match_keys.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_magic_key_space.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_magic_key_space_edges.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_opportunity_rules.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_pause_switch_policy.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_probe_worker_half_emoji.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_probe_worker_messages.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_probe_worker_requests.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_probe_worker_rest.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_probe_worker_retirement.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_probe_worker_start.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_reminder_rules.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_transient_specs.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_typed_sum.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_typed_sum_edges.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_typed_word_rules.ahk"] := true
		Names["unit/hotstrings/engine/expander/test_word_rules.ahk"] := true
		Names["unit/hotstrings/engine/magic_key/test_extended_key.ahk"] := true
		Names["unit/hotstrings/engine/magic_key/test_rules.ahk"] := true
		Names["unit/hotstrings/engine/magic_key/test_source_hotkeys.ahk"] := true
		Names["unit/hotstrings/engine/magic_key/test_star_slot.ahk"] := true
		Names["unit/hotstrings/engine/matching/test_answers_of_their_own.ahk"] := true
		Names["unit/hotstrings/engine/matching/test_backspace_families.ahk"] := true
		Names["unit/hotstrings/engine/matching/test_built_entries.ahk"] := true
		Names["unit/hotstrings/engine/matching/test_cascade_links.ahk"] := true
		Names["unit/hotstrings/engine/matching/test_collision_rules.ahk"] := true
		Names["unit/hotstrings/engine/matching/test_dispatch_edges.ahk"] := true
		Names["unit/hotstrings/engine/matching/test_dispatch_outputs.ahk"] := true
		Names["unit/hotstrings/engine/matching/test_engine_edges.ahk"] := true
		Names["unit/hotstrings/engine/matching/test_engine_interruptions.ahk"] := true
		Names["unit/hotstrings/engine/matching/test_engine_rules.ahk"] := true
		Names["unit/hotstrings/engine/matching/test_engine_uninterruptible.ahk"] := true
		Names["unit/hotstrings/engine/matching/test_match_at_end.ahk"] := true
		Names["unit/hotstrings/engine/matching/test_plan_requests.ahk"] := true
		Names["unit/hotstrings/engine/matching/test_ranking.ahk"] := true
		Names["unit/hotstrings/engine/matching/test_start_state.ahk"] := true
		Names["unit/hotstrings/engine/matching/test_synthetic_effects.ahk"] := true
		Names["unit/hotstrings/engine/matching/test_typed_events.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_bare_file_names.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_broken_lines.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_comments_of_rows.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_file_as_read.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_identity_file.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_information_save_edges.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_information_window.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_interruptions.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_live_after_save.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_long_texts.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_quoted_lookalikes.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_reading_edges.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_receipts.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_refusal_of_native_write.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_refused_saves.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_rows_left_alone.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_save_queue.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_save_queue_edges.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_saved_text.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_section_settings.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_window_consent.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_write_consent_edges.ahk"] := true
		Names["unit/hotstrings/engine/personal/saving/test_write_steps.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_count_regex_vs_entry_pattern_divergence.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_damaged_lines_told.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_delay_edit_non_integer_personal_truncation.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_editor_requests.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_entry_text_forms.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_file_controls.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_info_combo_resolver.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_info_editor_consent.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_info_editor_source.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_info_mask_damaged_rules.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_info_mask_every_word.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_info_mask_vectors.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_info_persistence_transaction.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_info_preview_stored_values.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_info_reader_publication.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_info_source_witness.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_info_tags_single_source.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_info_unreadable_never_persisted.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_new_section_enabled.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_per_entry_priority_divergence_cache_vs_toml.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_priority_missing_defaults_to_common.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_read_clears_unreadable_latch.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_reload_bakes_resolved_delay.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_shortcut_neutral_seed.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_shortcut_saved_switch.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_tag_case.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_toml_atomic.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_toml_count_publication.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_toml_editor.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_toml_enabled_entry.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_toml_io.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_toml_live_transactions.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_toml_metadata_transactions.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_toml_preservation.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_toml_raw_decode.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_toml_reader_publication.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_toml_roundtrip.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_toml_template_entry.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_user_hotstring_loader_lifetime.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_user_hotstrings.ahk"] := true
		Names["unit/hotstrings/engine/personal/test_user_hotstrings_pid_publication.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_backspace_cached_privacy_gap.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_backspace_native_gap.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_backspace_native_gap_controls.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_backspace_native_owned.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_bridge_idle_fragment.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_bridge_shortcut_fragment.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_cached_privacy_gap.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_char_admission.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_deferred_pause.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_expired_winner_keys.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_finalizer_generation.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_fresh_native_privacy.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_index_cache_equiv.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_llm_native_admission_order.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_llm_native_entry_lifecycle.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_llm_observer_lifetime.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_llm_typing_privacy.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_near_misses.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_scalar_framing.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_visible_suggestion_epoch.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_watcher_character.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_watcher_context.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_watcher_edges.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_watcher_fire_journal.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_watcher_index.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_watcher_keys.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_watcher_lifecycle.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_watcher_modifiers.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_watcher_render.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_watcher_suggestion_metric.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_watcher_visible_decisions.ahk"] := true
		Names["unit/hotstrings/engine/prefix/test_watcher_word_edits.ahk"] := true
		Names["unit/hotstrings/engine/preview/test_category_glyph.ahk"] := true
		Names["unit/hotstrings/engine/preview/test_defers_to_engine.ahk"] := true
		Names["unit/hotstrings/engine/preview/test_end_scalar.ahk"] := true
		Names["unit/hotstrings/engine/preview/test_index_covers_every_registration.ahk"] := true
		Names["unit/hotstrings/engine/preview/test_index_rules.ahk"] := true
		Names["unit/hotstrings/engine/preview/test_index_sources.ahk"] := true
		Names["unit/hotstrings/engine/preview/test_no_repeat_preview.ahk"] := true
		Names["unit/hotstrings/engine/preview/test_picks_engine_winner.ahk"] := true
		Names["unit/hotstrings/engine/preview/test_provider_at_triggers.ahk"] := true
		Names["unit/hotstrings/engine/preview/test_shows.ahk"] := true
		Names["unit/hotstrings/engine/preview/test_switches.ahk"] := true
		Names["unit/hotstrings/engine/preview/test_uses_by_trigger_index.ahk"] := true
		Names["unit/hotstrings/engine/sending/test_inline_rules.ahk"] := true
		Names["unit/hotstrings/engine/sending/test_output_window.ahk"] := true
		Names["unit/hotstrings/engine/sending/test_selection_edges.ahk"] := true
		Names["unit/hotstrings/engine/sending/test_send_outcomes.ahk"] := true
		Names["unit/hotstrings/engine/sending/test_start_values.ahk"] := true
		Names["unit/hotstrings/engine/template/dates/test_calendar.ahk"] := true
		Names["unit/hotstrings/engine/template/dates/test_formats.ahk"] := true
		Names["unit/hotstrings/engine/template/functions/test_encodings.ahk"] := true
		Names["unit/hotstrings/engine/template/functions/test_every_family.ahk"] := true
		Names["unit/hotstrings/engine/template/functions/test_french_typography.ahk"] := true
		Names["unit/hotstrings/engine/template/functions/test_html_text.ahk"] := true
		Names["unit/hotstrings/engine/template/functions/test_letter_case.ahk"] := true
		Names["unit/hotstrings/engine/template/functions/test_line_functions.ahk"] := true
		Names["unit/hotstrings/engine/template/functions/test_number_formats.ahk"] := true
		Names["unit/hotstrings/engine/template/functions/test_numbers_in_words.ahk"] := true
		Names["unit/hotstrings/engine/template/regex/test_patterns.ahk"] := true
		Names["unit/hotstrings/engine/template/regex/test_search.ahk"] := true
		Names["unit/hotstrings/engine/template/render/test_functions_typed.ahk"] := true
		Names["unit/hotstrings/engine/template/render/test_preview_and_needs.ahk"] := true
		Names["unit/hotstrings/engine/template/render/test_values_typed.ahk"] := true
		Names["unit/hotstrings/engine/template/run/test_choice_steps.ahk"] := true
		Names["unit/hotstrings/engine/template/run/test_counter_refusals.ahk"] := true
		Names["unit/hotstrings/engine/template/run/test_entry_admission.ahk"] := true
		Names["unit/hotstrings/engine/template/run/test_operations_in_order.ahk"] := true
		Names["unit/hotstrings/engine/template/run/test_ports_in_detail.ahk"] := true
		Names["unit/hotstrings/engine/template/run/test_result_lists.ahk"] := true
		Names["unit/hotstrings/engine/template/run/test_run_steps.ahk"] := true
		Names["unit/hotstrings/engine/template/tags/test_plain_tags.ahk"] := true
		Names["unit/hotstrings/engine/template/tags/test_registry_checks.ahk"] := true
		Names["unit/hotstrings/engine/template/tags/test_tag_arguments.ahk"] := true
		Names["unit/hotstrings/engine/template/tags/test_tag_functions.ahk"] := true
		Names["unit/hotstrings/engine/template/test_calculator.ahk"] := true
		Names["unit/hotstrings/engine/template/test_choices.ahk"] := true
		Names["unit/hotstrings/engine/template/test_chord_keys.ahk"] := true
		Names["unit/hotstrings/engine/template/test_counter_store.ahk"] := true
		Names["unit/hotstrings/engine/template/test_driver_ports.ahk"] := true
		Names["unit/hotstrings/engine/template/test_driver_sources.ahk"] := true
		Names["unit/hotstrings/engine/template/test_expansion_flow.ahk"] := true
		Names["unit/hotstrings/engine/template/test_filter_limits.ahk"] := true
		Names["unit/hotstrings/engine/template/test_operation_run.ahk"] := true
		Names["unit/hotstrings/engine/template/test_several_results.ahk"] := true
		Names["unit/hotstrings/engine/template/test_value_sources.ahk"] := true
		Names["unit/hotstrings/engine/template/test_vectors.ahk"] := true
		Names["unit/hotstrings/engine/template/values/test_calculator_parts.ahk"] := true
		Names["unit/hotstrings/engine/template/values/test_function_edges.ahk"] := true
		Names["unit/hotstrings/engine/template/values/test_power_table.ahk"] := true
		Names["unit/hotstrings/engine/template/values/test_reading_values.ahk"] := true
		Names["unit/hotstrings/engine/template/values/test_text_pieces.ahk"] := true
		Names["unit/hotstrings/engine/test_dynamic_hotstrings_module.ahk"] := true
		Names["unit/hotstrings/test_import_detection.ahk"] := true
		Names["unit/hotstrings/test_magic_key_rules.ahk"] := true
		Names["unit/hotstrings/test_user_hotstrings_native.ahk"] := true
		Names["unit/hotstrings/ui/test_config_window_called_off.ahk"] := true
		Names["unit/hotstrings/ui/test_config_window_lists.ahk"] := true
		Names["unit/hotstrings/ui/test_config_window_moments.ahk"] := true
		Names["unit/hotstrings/ui/test_config_window_page.ahk"] := true
		Names["unit/hotstrings/ui/test_config_window_values.ahk"] := true
		Names["unit/hotstrings/ui/test_editor_damaged_file.ahk"] := true
		Names["unit/hotstrings/ui/test_editor_drafts.ahk"] := true
		Names["unit/hotstrings/ui/test_editor_drafts_kept.ahk"] := true
		Names["unit/hotstrings/ui/test_editor_interruptions.ahk"] := true
		Names["unit/hotstrings/ui/test_editor_last_moments.ahk"] := true
		Names["unit/hotstrings/ui/test_editor_messages.ahk"] := true
		Names["unit/hotstrings/ui/test_editor_openings.ahk"] := true
		Names["unit/hotstrings/ui/test_editor_shortcut_desktop.ahk"] := true
		Names["unit/hotstrings/ui/test_editor_shortcut_last_wait.ahk"] := true
		Names["unit/hotstrings/ui/test_hotstring_editor_shortcut.ahk"] := true
		Names["unit/hotstrings/ui/test_hotstring_palette.ahk"] := true
		Names["unit/hotstrings/ui/test_menu_delays.ahk"] := true
		Names["unit/hotstrings/ui/test_menu_extensions.ahk"] := true
		Names["unit/hotstrings/ui/test_menu_failed_delimiter.ahk"] := true
		Names["unit/hotstrings/ui/test_menu_families.ahk"] := true
		Names["unit/hotstrings/ui/test_menu_folder_names.ahk"] := true
		Names["unit/hotstrings/ui/test_menu_personal.ahk"] := true
		Names["unit/hotstrings/ui/test_menu_refused_rows.ahk"] := true
		Names["unit/hotstrings/ui/test_menu_rows.ahk"] := true
		Names["unit/hotstrings/ui/test_palette_state.ahk"] := true
		Names["unit/hotstrings/ui/test_palette_window.ahk"] := true
		Names["unit/hotstrings/ui/test_personal_editor_page.ahk"] := true
		Names["unit/hotstrings/ui/test_personal_info_browser_release.ahk"] := true
		Names["unit/hotstrings/ui/test_personal_info_openings.ahk"] := true
		Names["unit/hotstrings/ui/test_personal_info_page.ahk"] := true
		Names["unit/hotstrings/ui/test_personal_info_refused_thread.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_azerty_fake_lctrl.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_chord_debounce.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_combos_stand_down.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_detection.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_family_follows_layout.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_family_foreground_hook.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_family_switch_steps.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_hold_leaves_no_lctrl.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_input_hook_character.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_input_hook_custom_modifier.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_input_hook_owner.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_kana_altgr_ctrl_chords.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_kana_altgr_lift_respects_owner.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_kana_altgr_readers.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_layer_shift_from_hold.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_lctrl_not_typed.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_owner_matrix.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_probe_real_layouts.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_script_chord_dispatch.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_star_slot_effective_text.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_star_slot_evidence.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_star_slot_handover.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_star_slot_owner.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_star_slot_press.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_star_slot_start.ahk"] := true
		Names["unit/keyboard/engine/altgr/test_takes_its_lctrl.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_altgr_role_edges.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_chord_changes_while_waiting.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_chord_configuration.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_chord_engine.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_chord_engine_interruptions.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_chord_engine_steps.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_chord_policy.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_chord_writers.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_combination_effects.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_combination_menu.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_combination_press.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_combination_scope.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_combination_slots.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_combination_writers.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_copy_check_steps.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_ctrl_alt_numpad_gate.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_hold_handback.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_key_combinations.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_multi_tap_counter.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_multi_tap_runs.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_native_press_ledger_consumers.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_owned_hold.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_pair_hotkeys_sync.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_pair_owner_corpus.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_pause_between_guards.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_press_tracker.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_script_chords_follow_their_slot.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_semantic_scope.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_shared_tap_hold_timings.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_slot_neutral_roles.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_slot_role_refusals.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_slot_win_space.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_synthetic_ledger.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_synthetic_lifts.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_tap_decision.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_tap_dispatch.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_tap_emission.ahk"] := true
		Names["unit/keyboard/engine/key_combinations/test_tap_hold_teardown.ahk"] := true
		Names["unit/keyboard/engine/keys/test_ai_action_gate.ahk"] := true
		Names["unit/keyboard/engine/keys/test_capsword_taphold_unlatch.ahk"] := true
		Names["unit/keyboard/engine/keys/test_key_copilot.ahk"] := true
		Names["unit/keyboard/engine/keys/test_key_home_row.ahk"] := true
		Names["unit/keyboard/engine/keys/test_key_pairs.ahk"] := true
		Names["unit/keyboard/engine/keys/test_key_simple.ahk"] := true
		Names["unit/keyboard/engine/keys/test_key_space.ahk"] := true
		Names["unit/keyboard/engine/keys/test_key_tab.ahk"] := true
		Names["unit/keyboard/engine/keys/test_key_tap_dance.ahk"] := true
		Names["unit/keyboard/engine/keys/test_key_win.ahk"] := true
		Names["unit/keyboard/engine/keys/test_static_hotkeys_behaviour.ahk"] := true
		Names["unit/keyboard/engine/keys/test_tap_keys.ahk"] := true
		Names["unit/keyboard/engine/keys/test_tap_keys_edges.ahk"] := true
		Names["unit/keyboard/engine/keys/test_tap_keys_kana_native.ahk"] := true
		Names["unit/keyboard/engine/keys/test_timings_config.ahk"] := true
		Names["unit/keyboard/engine/keys/test_user_lctrl_held.ahk"] := true
		Names["unit/keyboard/engine/layers/test_capsword_auto_off_answers.ahk"] := true
		Names["unit/keyboard/engine/layers/test_capsword_auto_off_lifecycle.ahk"] := true
		Names["unit/keyboard/engine/layers/test_capsword_entry_and_touch.ahk"] := true
		Names["unit/keyboard/engine/layers/test_capsword_state_ports.ahk"] := true
		Names["unit/keyboard/engine/layers/test_chord_notation_answers.ahk"] := true
		Names["unit/keyboard/engine/layers/test_layer_loader_bindings.ahk"] := true
		Names["unit/keyboard/engine/layers/test_layer_loader_context.ahk"] := true
		Names["unit/keyboard/engine/layers/test_layer_loader_long_text.ahk"] := true
		Names["unit/keyboard/engine/layers/test_layer_loader_toml.ahk"] := true
		Names["unit/keyboard/engine/layers/test_layer_two_holders.ahk"] := true
		Names["unit/keyboard/engine/layers/test_nav_layer_entry.ahk"] := true
		Names["unit/keyboard/engine/layers/test_nav_layer_helpers.ahk"] := true
		Names["unit/keyboard/engine/layers/test_nav_layer_hold.ahk"] := true
		Names["unit/keyboard/engine/layers/test_nav_layer_rows.ahk"] := true
		Names["unit/keyboard/engine/layers/test_nav_layer_save.ahk"] := true
		Names["unit/keyboard/engine/layers/test_nav_layer_save_refusals.ahk"] := true
		Names["unit/keyboard/engine/layers/test_nav_layer_table.ahk"] := true
		Names["unit/keyboard/engine/layers/test_one_shot_shift.ahk"] := true
		Names["unit/keyboard/engine/layers/test_state_interrupted.ahk"] := true
		Names["unit/keyboard/engine/layers/test_sticky_modifier_press.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_activity_cancel.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_buffered_data_snapshot_leaves.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_buffered_data_snapshot_ports.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_copilot_chord.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_duration_transaction.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_global_transaction.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_hand_sections.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_hold_picker_options.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_home_row.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_home_row_input_events.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_home_row_input_lost_release.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_home_row_input_modifiers.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_home_row_input_taking.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_home_row_machine_corpus.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_home_row_machine_play.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_home_row_settings_inline.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_home_row_settings_read.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_home_row_window.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_home_row_window_open.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_home_row_window_session.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_home_row_window_table.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_key_altgr.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_key_capslock.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_key_history.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_key_lalt.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_key_left_ctrl.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_key_left_shift.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_key_rctrl.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_key_rshift.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_loader.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_loader_answers.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_loader_merge.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_loader_refusals.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_loader_tables.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_lone_tap.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_menu_taphold_commands.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_menu_taphold_prompts.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_menu_taphold_reset.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_menu_taphold_rows.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_migration.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_migration_boot.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_migration_registry.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_one_shot_second_tap.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_one_shot_timeout.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_overlay_and_modifiers.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_owned_press.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_prior_key.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_roll.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_roll_holds.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_roll_keys_hotkeys.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_roll_press.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_roll_shared_list.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_roll_waiting_keys.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_shared_file.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_tap_copy_check.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_tap_dance.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_tap_dance_altgr.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_tap_dance_config.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_tap_dance_events.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_tap_dance_first_press.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_tap_dance_late_press.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_tap_dance_machine.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_tap_dance_sends.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_tap_hold_defaults_behaviour.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_tap_keeps_held_modifiers.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_taphold_inherit_defaults_roundtrip.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_taphold_synthetic_refcount_combo.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_taphold_synthetic_user_held.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_taphold_unreadable_blocks_rewrite.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_writer_catalog.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_writer_commands.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_writer_commit.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_writer_delay.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_writer_import.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_writer_layer.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_writer_model.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_writer_picker.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_writer_scope.ahk"] := true
		Names["unit/keyboard/engine/tap_hold/test_writer_stage.ahk"] := true
		Names["unit/keyboard/engine/test_emoji_picker.ahk"] := true
		Names["unit/keyboard/engine/test_keyboard_map.ahk"] := true
		Names["unit/keyboard/engine/test_keyboard_map_live.ahk"] := true
		Names["unit/keyboard/engine/test_keyboard_map_rows.ahk"] := true
		Names["unit/keyboard/engine/test_keyboard_map_window.ahk"] := true
		Names["unit/keyboard/test_caps_word_auto_off_submenu.ahk"] := true
		Names["unit/layouts/engine/composer/test_keylayout_altgr_characterization.ahk"] := true
		Names["unit/layouts/engine/composer/test_keylayout_canonical_form.ahk"] := true
		Names["unit/layouts/engine/composer/test_keylayout_canonical_source.ahk"] := true
		Names["unit/layouts/engine/composer/test_keylayout_emulation.ahk"] := true
		Names["unit/layouts/engine/composer/test_keylayout_owner_withdrawal.ahk"] := true
		Names["unit/layouts/engine/composer/test_keylayout_reset_observer_refusals.ahk"] := true
		Names["unit/layouts/engine/emulation/test_number_row_native_hkl.ahk"] := true
		Names["unit/layouts/engine/emulation/test_number_row_send_behaviour.ahk"] := true
		Names["unit/layouts/engine/emulation/test_number_row_symbols.ahk"] := true
		Names["unit/layouts/engine/emulation/test_pause_layout_switch.ahk"] := true
		Names["unit/layouts/engine/emulation/test_pause_layout_switch_behaviour.ahk"] := true
		Names["unit/layouts/engine/emulation/test_pause_layout_switch_edges.ahk"] := true
		Names["unit/layouts/engine/emulation/test_quick_picker.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_altgr_binding_source.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_catalogue_edges_behaviour.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_catalogue_index_behaviour.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_catalogue_install_behaviour.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_catalogue_refresh_edges.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_custody_acquisition_behaviour.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_custody_claim_behaviour.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_custody_retry_behaviour.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_emulation_interrupted_behaviour.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_game_defaults_behaviour.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_keylayout_criteria_behaviour.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_keylayout_model_behaviour.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_keylayout_output_behaviour.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_keylayout_replay_graph_behaviour.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_keylayout_source_driver_behaviour.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_keylayout_typing_behaviour.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_layout_extension_behaviour.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_registry_request_behaviour.ahk"] := true
		Names["unit/layouts/engine/keylayout/test_registry_transfer_behaviour.ahk"] := true
		Names["unit/layouts/engine/registry/test_altgr_layer_behaviour.ahk"] := true
		Names["unit/layouts/engine/registry/test_catalogue.ahk"] := true
		Names["unit/layouts/engine/registry/test_catalogue_refresh_owner.ahk"] := true
		Names["unit/layouts/engine/registry/test_composer_check.ahk"] := true
		Names["unit/layouts/engine/registry/test_composer_host.ahk"] := true
		Names["unit/layouts/engine/registry/test_composer_source.ahk"] := true
		Names["unit/layouts/engine/registry/test_composer_stage_ownership.ahk"] := true
		Names["unit/layouts/engine/registry/test_digit_row_probe.ahk"] := true
		Names["unit/layouts/engine/registry/test_download_custody.ahk"] := true
		Names["unit/layouts/engine/registry/test_emulation_hotkeys.ahk"] := true
		Names["unit/layouts/engine/registry/test_emulation_hotkeys_behaviour.ahk"] := true
		Names["unit/layouts/engine/registry/test_ergopti_tables_refusals_behaviour.ahk"] := true
		Names["unit/layouts/engine/registry/test_extension_menu.ahk"] := true
		Names["unit/layouts/engine/registry/test_extension_refresh.ahk"] := true
		Names["unit/layouts/engine/registry/test_extension_runtime.ahk"] := true
		Names["unit/layouts/engine/registry/test_inline_callback.ahk"] := true
		Names["unit/layouts/engine/registry/test_installed_record_corpora.ahk"] := true
		Names["unit/layouts/engine/registry/test_late_poll.ahk"] := true
		Names["unit/layouts/engine/registry/test_layout_editor_long_and_broken_entries.ahk"] := true
		Names["unit/layouts/engine/registry/test_layout_editor_reads_behaviour.ahk"] := true
		Names["unit/layouts/engine/registry/test_layout_editor_window_behaviour.ahk"] := true
		Names["unit/layouts/engine/registry/test_layout_small_reports_behaviour.ahk"] := true
		Names["unit/layouts/engine/registry/test_manager_early_show.ahk"] := true
		Names["unit/layouts/engine/registry/test_manager_host.ahk"] := true
		Names["unit/layouts/engine/registry/test_manager_system_install.ahk"] := true
		Names["unit/layouts/engine/registry/test_number_row_refusals_behaviour.ahk"] := true
		Names["unit/layouts/engine/registry/test_poll_behaviour.ahk"] := true
		Names["unit/layouts/engine/registry/test_poll_pause_owner.ahk"] := true
		Names["unit/layouts/engine/registry/test_refresh_completion.ahk"] := true
		Names["unit/layouts/engine/registry/test_registry_publish_record_behaviour.ahk"] := true
		Names["unit/layouts/engine/registry/test_rows_policy.ahk"] := true
		Names["unit/layouts/engine/registry/test_source_emulation.ahk"] := true
		Names["unit/layouts/engine/registry/test_source_emulation_behaviour.ahk"] := true
		Names["unit/layouts/engine/registry/test_source_store.ahk"] := true
		Names["unit/layouts/engine/registry/test_supersession.ahk"] := true
		Names["unit/layouts/engine/registry/test_tables.ahk"] := true
		Names["unit/layouts/engine/registry/test_watch.ahk"] := true
		Names["unit/layouts/engine/registry/test_watch_behaviour.ahk"] := true
		Names["unit/layouts/engine/test_accented_shortcuts_criterion.ahk"] := true
		Names["unit/layouts/engine/test_accented_shortcuts_emit_behaviour.ahk"] := true
		Names["unit/layouts/engine/test_digit_row_bindings.ahk"] := true
		Names["unit/layouts/engine/test_game_and_shortcut_ports.ahk"] := true
		Names["unit/layouts/engine/test_game_chat_behaviour.ahk"] := true
		Names["unit/layouts/engine/test_game_chat_keys_behaviour.ahk"] := true
		Names["unit/layouts/engine/test_game_chat_vision_behaviour.ahk"] := true
		Names["unit/layouts/engine/test_game_keys.ahk"] := true
		Names["unit/layouts/engine/test_game_keys_behaviour.ahk"] := true
		Names["unit/layouts/engine/test_layout_behaviour.ahk"] := true
		Names["unit/layouts/engine/test_layout_edges_behaviour.ahk"] := true
		Names["unit/layouts/engine/test_layout_engine_refusals_behaviour.ahk"] := true
		Names["unit/layouts/engine/test_shortcut_layout.ahk"] := true
		Names["unit/layouts/engine/test_shortcut_layout_boot_behaviour.ahk"] := true
		Names["unit/layouts/engine/test_system_layout_install.ahk"] := true
		Names["unit/layouts/layout_manager/test_composer_actions_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_composer_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_composer_check_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_composer_check_command_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_composer_check_records_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_composer_check_window_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_composer_reads_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_composer_reports_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_composer_source_checks_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_composer_source_reports_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_composer_unnamed_table_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_exact_names_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_export_input_and_packs_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_kbd_register_arguments_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_kbd_register_core_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_kbd_register_entry_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_kbd_register_outcome_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_layout_manager_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_layout_manager_pages_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_letter_case_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_source_store_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_source_store_listing_behaviour.ahk"] := true
		Names["unit/layouts/layout_manager/test_source_store_operations_behaviour.ahk"] := true
		Names["unit/layouts/test_active_layout_rows.ahk"] := true
		Names["unit/layouts/test_keyboard_layout_default_calls_behaviour.ahk"] := true
		Names["unit/layouts/test_keyboard_layout_load_behaviour.ahk"] := true
		Names["unit/layouts/test_keyboard_layout_switch.ahk"] := true
		Names["unit/layouts/test_keyboard_layout_switch_reports_behaviour.ahk"] := true
		Names["unit/layouts/test_layout_adapters_behaviour.ahk"] := true
		Names["unit/layouts/test_layout_install_elevated_behaviour.ahk"] := true
		Names["unit/layouts/test_layout_install_native_behaviour.ahk"] := true
		Names["unit/layouts/test_layout_install_ports_behaviour.ahk"] := true
		Names["unit/layouts/test_layout_install_refusals_behaviour.ahk"] := true
		Names["unit/layouts/test_layout_install_views_behaviour.ahk"] := true
		Names["unit/layouts/test_layout_manager_closing_behaviour.ahk"] := true
		Names["unit/layouts/test_layout_manager_opening_behaviour.ahk"] := true
		Names["unit/layouts/test_layout_manager_refusals_behaviour.ahk"] := true
		Names["unit/layouts/test_layout_manager_requests_behaviour.ahk"] := true
		Names["unit/layouts/test_layout_menu_behaviour.ahk"] := true
		Names["unit/layouts/test_layout_menu_choices_behaviour.ahk"] := true
		Names["unit/layouts/test_layout_menu_defaults_behaviour.ahk"] := true
		Names["unit/layouts/test_layout_registry_default_transport_behaviour.ahk"] := true
		Names["unit/layouts/test_typing_trainer_window.ahk"] := true
		Names["unit/metrics/adapters/test_apps_dom_native.ahk"] := true
		Names["unit/metrics/adapters/test_live_restart_native.ahk"] := true
		Names["unit/metrics/engine/apps/test_categories.ahk"] := true
		Names["unit/metrics/engine/apps/test_category_deferred_pause.ahk"] := true
		Names["unit/metrics/engine/apps/test_category_deleted_source.ahk"] := true
		Names["unit/metrics/engine/apps/test_category_edges.ahk"] := true
		Names["unit/metrics/engine/apps/test_category_edit_contract.ahk"] := true
		Names["unit/metrics/engine/apps/test_category_life.ahk"] := true
		Names["unit/metrics/engine/apps/test_category_projection.ahk"] := true
		Names["unit/metrics/engine/apps/test_category_records.ahk"] := true
		Names["unit/metrics/engine/apps/test_category_reload_read_admission.ahk"] := true
		Names["unit/metrics/engine/apps/test_category_set_durability.ahk"] := true
		Names["unit/metrics/engine/apps/test_category_set_owner.ahk"] := true
		Names["unit/metrics/engine/apps/test_category_shared_store.ahk"] := true
		Names["unit/metrics/engine/apps/test_category_stage_retry.ahk"] := true
		Names["unit/metrics/engine/apps/test_category_steps.ahk"] := true
		Names["unit/metrics/engine/apps/test_category_vocabulary.ahk"] := true
		Names["unit/metrics/engine/capture/test_capture_barriers.ahk"] := true
		Names["unit/metrics/engine/capture/test_capture_hook.ahk"] := true
		Names["unit/metrics/engine/capture/test_capture_steps.ahk"] := true
		Names["unit/metrics/engine/capture/test_clipboard_paste_burst_owner.ahk"] := true
		Names["unit/metrics/engine/capture/test_clipboard_provenance.ahk"] := true
		Names["unit/metrics/engine/capture/test_clipboard_provenance_owner.ahk"] := true
		Names["unit/metrics/engine/capture/test_clipboard_source_title_owner.ahk"] := true
		Names["unit/metrics/engine/capture/test_collection.ahk"] := true
		Names["unit/metrics/engine/capture/test_device_uuid.ahk"] := true
		Names["unit/metrics/engine/capture/test_hook_tick_pause.ahk"] := true
		Names["unit/metrics/engine/capture/test_mouse_buttons.ahk"] := true
		Names["unit/metrics/engine/capture/test_mouse_coordinates.ahk"] := true
		Names["unit/metrics/engine/capture/test_mouse_privacy_transaction.ahk"] := true
		Names["unit/metrics/engine/capture/test_password_fail_closed.ahk"] := true
		Names["unit/metrics/engine/capture/test_private_fields.ahk"] := true
		Names["unit/metrics/engine/capture/test_state_sources.ahk"] := true
		Names["unit/metrics/engine/capture/test_tab_invalidation.ahk"] := true
		Names["unit/metrics/engine/context/test_capture_receipts.ahk"] := true
		Names["unit/metrics/engine/context/test_context_steps.ahk"] := true
		Names["unit/metrics/engine/context/test_system_committed_retirement.ahk"] := true
		Names["unit/metrics/engine/context/test_system_delivery_owner.ahk"] := true
		Names["unit/metrics/engine/context/test_system_duration_accounting.ahk"] := true
		Names["unit/metrics/engine/context/test_system_event_owner.ahk"] := true
		Names["unit/metrics/engine/context/test_system_intervals.ahk"] := true
		Names["unit/metrics/engine/context/test_system_missing_durations.ahk"] := true
		Names["unit/metrics/engine/context/test_system_owner_edges.ahk"] := true
		Names["unit/metrics/engine/context/test_system_watcher_intervals.ahk"] := true
		Names["unit/metrics/engine/ergonomics/test_near_miss_row_privacy.ahk"] := true
		Names["unit/metrics/engine/ergonomics/test_roi_halflife_native64_owner.ahk"] := true
		Names["unit/metrics/engine/ergonomics/test_roi_prune_bounded.ahk"] := true
		Names["unit/metrics/engine/ergonomics/test_strain_limits.ahk"] := true
		Names["unit/metrics/engine/ergonomics/test_synthetic_typing_row_privacy.ahk"] := true
		Names["unit/metrics/engine/ergonomics/test_typing_strain.ahk"] := true
		Names["unit/metrics/engine/ergonomics/test_walker_ctx_missing_key.ahk"] := true
		Names["unit/metrics/engine/ergonomics/test_walker_histogram_partitions.ahk"] := true
		Names["unit/metrics/engine/ergonomics/test_walker_json_flush_merge.ahk"] := true
		Names["unit/metrics/engine/ergonomics/test_walker_title_cap_enforced.ahk"] := true
		Names["unit/metrics/engine/journal/test_buffer_snapshot_publication_owner.ahk"] := true
		Names["unit/metrics/engine/journal/test_encoding.ahk"] := true
		Names["unit/metrics/engine/journal/test_event_id.ahk"] := true
		Names["unit/metrics/engine/journal/test_event_rows.ahk"] := true
		Names["unit/metrics/engine/journal/test_export_and_purge.ahk"] := true
		Names["unit/metrics/engine/journal/test_flush_retry.ahk"] := true
		Names["unit/metrics/engine/journal/test_identity_scan.ahk"] := true
		Names["unit/metrics/engine/journal/test_ingest_encryption_retry.ahk"] := true
		Names["unit/metrics/engine/journal/test_ingest_network_quiet.ahk"] := true
		Names["unit/metrics/engine/journal/test_ingest_outcomes.ahk"] := true
		Names["unit/metrics/engine/journal/test_journal_lines.ahk"] := true
		Names["unit/metrics/engine/journal/test_journal_owner.ahk"] := true
		Names["unit/metrics/engine/journal/test_ledger_row_format.ahk"] := true
		Names["unit/metrics/engine/journal/test_ledger_version.ahk"] := true
		Names["unit/metrics/engine/journal/test_native_write.ahk"] := true
		Names["unit/metrics/engine/journal/test_owner.ahk"] := true
		Names["unit/metrics/engine/journal/test_owner_validation.ahk"] := true
		Names["unit/metrics/engine/journal/test_prefetch_apps_list_deduped.ahk"] := true
		Names["unit/metrics/engine/journal/test_prefetch_blob.ahk"] := true
		Names["unit/metrics/engine/journal/test_prefetch_cleanup.ahk"] := true
		Names["unit/metrics/engine/journal/test_prefetch_dbg_write_level_gated.ahk"] := true
		Names["unit/metrics/engine/journal/test_prefetch_foreground.ahk"] := true
		Names["unit/metrics/engine/journal/test_prefetch_jobs.ahk"] := true
		Names["unit/metrics/engine/journal/test_prefetch_private_reads.ahk"] := true
		Names["unit/metrics/engine/journal/test_prefetch_progress.ahk"] := true
		Names["unit/metrics/engine/journal/test_prefetch_worker_entry.ahk"] := true
		Names["unit/metrics/engine/journal/test_prefetch_worker_failure.ahk"] := true
		Names["unit/metrics/engine/journal/test_read_progress.ahk"] := true
		Names["unit/metrics/engine/journal/test_repair_debt.ahk"] := true
		Names["unit/metrics/engine/journal/test_rollover_recovery.ahk"] := true
		Names["unit/metrics/engine/journal/test_row_cuts.ahk"] := true
		Names["unit/metrics/engine/journal/test_scope.ahk"] := true
		Names["unit/metrics/engine/journal/test_sealing.ahk"] := true
		Names["unit/metrics/engine/journal/test_set_aside_rows.ahk"] := true
		Names["unit/metrics/engine/journal/test_short_write.ahk"] := true
		Names["unit/metrics/engine/journal/test_sql.ahk"] := true
		Names["unit/metrics/engine/journal/test_sql_literal_controls.ahk"] := true
		Names["unit/metrics/engine/journal/test_sql_native_write.ahk"] := true
		Names["unit/metrics/engine/journal/test_sql_write_compensation.ahk"] := true
		Names["unit/metrics/engine/journal/test_tail.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_append_edges.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_clean_held.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_copy_edges.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_day_change_edges.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_day_change_walk.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_document_edges.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_fire_edges.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_foreign_purge.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_foreign_stages.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_history_receipts.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_home_lists.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_ingest_leftovers.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_ingest_limits.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_job_answers.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_job_state.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_left_copies.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_limits.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_owner_edges.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_purge_answers.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_purge_damaged.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_purge_edges.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_purge_files.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_purge_foreign_damaged.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_purge_rows.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_purge_rule.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_purge_steps.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_purge_torn.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_purge_words.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_receipt_ends.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_recovery_refusals.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_refusal_edges.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_request_edges.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_scheduler_refusals.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_stage_edges.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_state_edges.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_stop_refusals.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_timestamp_edges.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_today_log_edges.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_unit_edges.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_window_doubt.ahk"] := true
		Names["unit/metrics/engine/journal_edges/test_worker_edges.ahk"] := true
		Names["unit/metrics/engine/metrics/test_and_locale_honesty.ahk"] := true
		Names["unit/metrics/engine/metrics/test_apps_editor.ahk"] := true
		Names["unit/metrics/engine/metrics/test_apps_owned_gui.ahk"] := true
		Names["unit/metrics/engine/metrics/test_apps_refresh_retry.ahk"] := true
		Names["unit/metrics/engine/metrics/test_cached_ready.ahk"] := true
		Names["unit/metrics/engine/metrics/test_cancel_retry.ahk"] := true
		Names["unit/metrics/engine/metrics/test_clear_cache_owner.ahk"] := true
		Names["unit/metrics/engine/metrics/test_delivery_midnight.ahk"] := true
		Names["unit/metrics/engine/metrics/test_delivery_owner.ahk"] := true
		Names["unit/metrics/engine/metrics/test_delivery_sequence.ahk"] := true
		Names["unit/metrics/engine/metrics/test_delta_lifecycle.ahk"] := true
		Names["unit/metrics/engine/metrics/test_edge_sidecar.ahk"] := true
		Names["unit/metrics/engine/metrics/test_file_urls.ahk"] := true
		Names["unit/metrics/engine/metrics/test_full_retry_cadence.ahk"] := true
		Names["unit/metrics/engine/metrics/test_historical_json.ahk"] := true
		Names["unit/metrics/engine/metrics/test_history_seed.ahk"] := true
		Names["unit/metrics/engine/metrics/test_manifest_json.ahk"] := true
		Names["unit/metrics/engine/metrics/test_master_live.ahk"] := true
		Names["unit/metrics/engine/metrics/test_message_owner.ahk"] := true
		Names["unit/metrics/engine/metrics/test_native_sender_identity.ahk"] := true
		Names["unit/metrics/engine/metrics/test_native_start_cancel.ahk"] := true
		Names["unit/metrics/engine/metrics/test_native_worker_exit.ahk"] := true
		Names["unit/metrics/engine/metrics/test_navigation_visibility_owner.ahk"] := true
		Names["unit/metrics/engine/metrics/test_next_driver_ingest.ahk"] := true
		Names["unit/metrics/engine/metrics/test_preferences_global_barrier.ahk"] := true
		Names["unit/metrics/engine/metrics/test_prefetch_history_presence.ahk"] := true
		Names["unit/metrics/engine/metrics/test_prefetch_orphans.ahk"] := true
		Names["unit/metrics/engine/metrics/test_range_date_types.ahk"] := true
		Names["unit/metrics/engine/metrics/test_range_json_equivalence.ahk"] := true
		Names["unit/metrics/engine/metrics/test_range_json_failure.ahk"] := true
		Names["unit/metrics/engine/metrics/test_reader_image_reset.ahk"] := true
		Names["unit/metrics/engine/metrics/test_rebuild_snapshots.ahk"] := true
		Names["unit/metrics/engine/metrics/test_retry_outcomes.ahk"] := true
		Names["unit/metrics/engine/metrics/test_seed_header.ahk"] := true
		Names["unit/metrics/engine/metrics/test_shortcut_named_key.ahk"] := true
		Names["unit/metrics/engine/metrics/test_sqlite_fixture_cleanup.ahk"] := true
		Names["unit/metrics/engine/metrics/test_store_edge.ahk"] := true
		Names["unit/metrics/engine/metrics/test_store_isolation.ahk"] := true
		Names["unit/metrics/engine/metrics/test_store_projection.ahk"] := true
		Names["unit/metrics/engine/metrics/test_store_publication.ahk"] := true
		Names["unit/metrics/engine/metrics/test_system_manifest.ahk"] := true
		Names["unit/metrics/engine/metrics/test_terminal_exception_cleanup.ahk"] := true
		Names["unit/metrics/engine/metrics/test_warm_admission.ahk"] := true
		Names["unit/metrics/engine/metrics/test_warm_after_exhaustion.ahk"] := true
		Names["unit/metrics/engine/metrics/test_warm_ingest_recovery.ahk"] := true
		Names["unit/metrics/engine/metrics/test_warm_reload_recovery.ahk"] := true
		Names["unit/metrics/engine/metrics/test_warm_sidecar.ahk"] := true
		Names["unit/metrics/engine/metrics/test_warm_store_recovery.ahk"] := true
		Names["unit/metrics/engine/metrics/test_warm_terminal_budget.ahk"] := true
		Names["unit/metrics/engine/metrics/test_warm_terminal_claim_reentry.ahk"] := true
		Names["unit/metrics/engine/metrics/test_widget_menu_parity.ahk"] := true
		Names["unit/metrics/engine/perf/test_latency_records.ahk"] := true
		Names["unit/metrics/engine/perf/test_phase_summary.ahk"] := true
		Names["unit/metrics/engine/perf/test_segment_nesting.ahk"] := true
		Names["unit/metrics/engine/perf/test_short_segments.ahk"] := true
		Names["unit/metrics/engine/privacy/test_backup_refresh.ahk"] := true
		Names["unit/metrics/engine/privacy/test_backup_rules.ahk"] := true
		Names["unit/metrics/engine/privacy/test_cipher_refusals.ahk"] := true
		Names["unit/metrics/engine/privacy/test_cipher_words.ahk"] := true
		Names["unit/metrics/engine/privacy/test_filtered_windows.ahk"] := true
		Names["unit/metrics/engine/privacy/test_held_transfer_file.ahk"] := true
		Names["unit/metrics/engine/privacy/test_ledger_answers.ahk"] := true
		Names["unit/metrics/engine/privacy/test_ledger_check.ahk"] := true
		Names["unit/metrics/engine/privacy/test_ledger_conversion.ahk"] := true
		Names["unit/metrics/engine/privacy/test_ledger_lifecycle.ahk"] := true
		Names["unit/metrics/engine/privacy/test_ledger_pass.ahk"] := true
		Names["unit/metrics/engine/privacy/test_ledger_resume.ahk"] := true
		Names["unit/metrics/engine/privacy/test_ledger_statements.ahk"] := true
		Names["unit/metrics/engine/privacy/test_ledger_steps.ahk"] := true
		Names["unit/metrics/engine/privacy/test_released_files_update.ahk"] := true
		Names["unit/metrics/engine/privacy/test_roi_transactions.ahk"] := true
		Names["unit/metrics/engine/privacy/test_text_cipher.ahk"] := true
		Names["unit/metrics/engine/privacy/test_text_migration.ahk"] := true
		Names["unit/metrics/engine/privacy/test_text_migration_check.ahk"] := true
		Names["unit/metrics/engine/privacy/test_token_encoding.ahk"] := true
		Names["unit/metrics/engine/privacy/test_transfer.ahk"] := true
		Names["unit/metrics/engine/privacy/test_transfer_bytes.ahk"] := true
		Names["unit/metrics/engine/privacy/test_transfer_folder_name.ahk"] := true
		Names["unit/metrics/engine/privacy/test_transfer_refusals.ahk"] := true
		Names["unit/metrics/engine/privacy/test_transfer_steps.ahk"] := true
		Names["unit/metrics/engine/privacy/test_trigger_roi.ahk"] := true
		Names["unit/metrics/engine/privacy/test_trigger_steps.ahk"] := true
		Names["unit/metrics/engine/privacy/test_vault.ahk"] := true
		Names["unit/metrics/engine/privacy/test_vault_codec.ahk"] := true
		Names["unit/metrics/engine/privacy/test_vault_files.ahk"] := true
		Names["unit/metrics/engine/privacy/test_vault_keeper.ahk"] := true
		Names["unit/metrics/engine/privacy/test_vault_losses.ahk"] := true
		Names["unit/metrics/engine/privacy/test_vault_recovery.ahk"] := true
		Names["unit/metrics/engine/privacy/test_vault_states.ahk"] := true
		Names["unit/metrics/engine/privacy/test_vault_steps.ahk"] := true
		Names["unit/metrics/engine/privacy_edges/test_collection_choice.ahk"] := true
		Names["unit/metrics/engine/privacy_edges/test_collection_default.ahk"] := true
		Names["unit/metrics/engine/privacy_edges/test_filter_edges.ahk"] := true
		Names["unit/metrics/engine/privacy_edges/test_journal_edges.ahk"] := true
		Names["unit/metrics/engine/privacy_edges/test_journal_steps.ahk"] := true
		Names["unit/metrics/engine/privacy_edges/test_ledger_check_edges.ahk"] := true
		Names["unit/metrics/engine/privacy_edges/test_ledger_pauses.ahk"] := true
		Names["unit/metrics/engine/privacy_edges/test_odd_bytes.ahk"] := true
		Names["unit/metrics/engine/privacy_edges/test_stale_answers.ahk"] := true
		Names["unit/metrics/engine/privacy_edges/test_transfer_edges.ahk"] := true
		Names["unit/metrics/engine/privacy_edges/test_vault_edges.ahk"] := true
		Names["unit/metrics/engine/reader/test_cache_attach.ahk"] := true
		Names["unit/metrics/engine/reader/test_cache_files.ahk"] := true
		Names["unit/metrics/engine/reader/test_cache_save.ahk"] := true
		Names["unit/metrics/engine/reader/test_encrypted_rebuild.ahk"] := true
		Names["unit/metrics/engine/reader/test_event_replay.ahk"] := true
		Names["unit/metrics/engine/reader/test_event_rollups.ahk"] := true
		Names["unit/metrics/engine/reader/test_foreground_snapshot.ahk"] := true
		Names["unit/metrics/engine/reader/test_hotstring_usage.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_append_compensation.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_cache_admission.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_cache_copy_failure.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_cache_date_scope.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_cache_encryption.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_cache_failed_refresh.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_cache_fixture.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_cache_offsets.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_cache_open_failure.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_cache_publication_order.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_cache_rejection_identity.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_cache_save_cadence.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_cache_sql_read_failure.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_cache_stages.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_cache_timings.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_candidate_live_retry.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_category_order.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_clear_failure.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_closed_comment_refresh.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_cold_projection_failure.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_consumed_ledger_identity.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_durable_cache.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_executed_rounds.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_ledger_chunk_boundary.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_ledger_listing_failure.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_ledger_read_refusal.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_live_drain_failure.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_manifest_switches_to.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_multi_ledger_retry.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_newest_first_rebuild.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_overlay_refresh.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_projection_cursor_int64.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_projection_late_page_failure.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_projection_page_work.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_projection_paging.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_projection_sql_failure.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_rebuild_publication.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_replay_scope.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_resident_refresh.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_sql_operational_retry.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_stream_writer_interleaving.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_trusted_frames.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_utc_offset_migration.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_utc_offset_rows.ahk"] := true
		Names["unit/metrics/engine/reader/test_klr_worker_memory_bound.ahk"] := true
		Names["unit/metrics/engine/reader/test_ledger_catalog.ahk"] := true
		Names["unit/metrics/engine/reader/test_ledger_frames.ahk"] := true
		Names["unit/metrics/engine/reader/test_ledger_reading.ahk"] := true
		Names["unit/metrics/engine/reader/test_manifest_cells.ahk"] := true
		Names["unit/metrics/engine/reader/test_manifest_contract.ahk"] := true
		Names["unit/metrics/engine/reader/test_manifest_encoding.ahk"] := true
		Names["unit/metrics/engine/reader/test_manifest_sources.ahk"] := true
		Names["unit/metrics/engine/reader/test_ngram_projection.ahk"] := true
		Names["unit/metrics/engine/reader/test_ngram_sources.ahk"] := true
		Names["unit/metrics/engine/reader/test_partial_read.ahk"] := true
		Names["unit/metrics/engine/reader/test_purge_damaged_rows.ahk"] := true
		Names["unit/metrics/engine/reader/test_query_catalogue.ahk"] := true
		Names["unit/metrics/engine/reader/test_reader.ahk"] := true
		Names["unit/metrics/engine/reader/test_reader_build.ahk"] := true
		Names["unit/metrics/engine/reader/test_reader_ownership.ahk"] := true
		Names["unit/metrics/engine/reader/test_rebuild_checkpoint.ahk"] := true
		Names["unit/metrics/engine/reader/test_rebuild_rounds.ahk"] := true
		Names["unit/metrics/engine/reader/test_rebuild_steps.ahk"] := true
		Names["unit/metrics/engine/reader/test_refresh_plan.ahk"] := true
		Names["unit/metrics/engine/reader/test_replay_scope.ahk"] := true
		Names["unit/metrics/engine/reader/test_sql_fail_loud.ahk"] := true
		Names["unit/metrics/engine/reader/test_store_schema.ahk"] := true
		Names["unit/metrics/engine/reader/test_studio_ngrams.ahk"] := true
		Names["unit/metrics/engine/reader/test_typing_counts.ahk"] := true
		Names["unit/metrics/engine/reader/test_usage_counter.ahk"] := true
		Names["unit/metrics/engine/reader/test_zone_offsets.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_build_edges.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_cache_answers.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_cache_edges.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_cold_build.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_file_edges.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_first_steps.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_frame_reads.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_image_upgrade.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_ledger_refusals.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_ledger_rewritten_in_place.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_ledger_stream.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_ledger_tails.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_listing_answers.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_manifest_answers.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_manifest_edges.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_manifest_no_store.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_ngram_answers.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_ngram_edges.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_rebuild_answers.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_rebuild_ends.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_replaced_ledger.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_replay_answers.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_typing_pages.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_upgrade_failure.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_usage_edges.ahk"] := true
		Names["unit/metrics/engine/reader_edges/test_warm_build.ahk"] := true
		Names["unit/metrics/engine/system/test_network_transitions.ahk"] := true
		Names["unit/metrics/engine/system/test_observed_states.ahk"] := true
		Names["unit/metrics/engine/system/test_session_spans.ahk"] := true
		Names["unit/metrics/engine/system/test_shutdown_lease.ahk"] := true
		Names["unit/metrics/engine/system/test_shutdown_timers.ahk"] := true
		Names["unit/metrics/engine/system/test_system_answers.ahk"] := true
		Names["unit/metrics/engine/system/test_system_owner_boundaries.ahk"] := true
		Names["unit/metrics/engine/system/test_topology_changes.ahk"] := true
		Names["unit/metrics/engine/system/test_virtual_desktop.ahk"] := true
		Names["unit/metrics/engine/system/test_watcher_limits.ahk"] := true
		Names["unit/metrics/engine/system/test_window_topology.ahk"] := true
		Names["unit/metrics/engine/test_accuracy_projection_contract.ahk"] := true
		Names["unit/metrics/engine/test_app_pair_projection_contract.ahk"] := true
		Names["unit/metrics/engine/test_arrival_fifo.ahk"] := true
		Names["unit/metrics/engine/test_case_projection_contract.ahk"] := true
		Names["unit/metrics/engine/test_context_nonempty_prepare_owner.ahk"] := true
		Names["unit/metrics/engine/test_context_roi_stale_owner.ahk"] := true
		Names["unit/metrics/engine/test_corpus_app_category_store.ahk"] := true
		Names["unit/metrics/engine/test_fire_publication_owner.ahk"] := true
		Names["unit/metrics/engine/test_full_id_recovery.ahk"] := true
		Names["unit/metrics/engine/test_idle_activity_publication_owner.ahk"] := true
		Names["unit/metrics/engine/test_json_roundtrip.ahk"] := true
		Names["unit/metrics/engine/test_llm_accepted_metrics.ahk"] := true
		Names["unit/metrics/engine/test_migration_literal_values.ahk"] := true
		Names["unit/metrics/engine/test_native64_clock.ahk"] := true
		Names["unit/metrics/engine/test_session_close_retry.ahk"] := true
		Names["unit/metrics/engine/test_session_privacy_transaction.ahk"] := true
		Names["unit/metrics/engine/test_shortcut_projection.ahk"] := true
		Names["unit/metrics/engine/test_switch_destination_privacy_owner.ahk"] := true
		Names["unit/metrics/engine/test_today_fh_flush.ahk"] := true
		Names["unit/metrics/engine/test_torn_ledger_tail.ahk"] := true
		Names["unit/metrics/engine/test_unicode_projection_contract.ahk"] := true
		Names["unit/metrics/engine/test_walker.ahk"] := true
		Names["unit/metrics/engine/test_word_projection_contract.ahk"] := true
		Names["unit/metrics/engine/test_wts_registration.ahk"] := true
		Names["unit/metrics/engine/view/test_background_warmup.ahk"] := true
		Names["unit/metrics/engine/view/test_dashboard_opening.ahk"] := true
		Names["unit/metrics/engine/view/test_first_paint.ahk"] := true
		Names["unit/metrics/engine/view/test_host_lifecycle.ahk"] := true
		Names["unit/metrics/engine/view/test_ingest_notices.ahk"] := true
		Names["unit/metrics/engine/view/test_page_delivery.ahk"] := true
		Names["unit/metrics/engine/view/test_page_messages.ahk"] := true
		Names["unit/metrics/engine/view/test_page_ranges.ahk"] := true
		Names["unit/metrics/engine/view/test_rebuild_display.ahk"] := true
		Names["unit/metrics/engine/view_edges/test_page_budgets.ahk"] := true
		Names["unit/metrics/engine/view_edges/test_page_interruptions.ahk"] := true
		Names["unit/metrics/engine/view_edges/test_page_limits.ahk"] := true
		Names["unit/metrics/engine/view_edges/test_page_receivers.ahk"] := true
		Names["unit/metrics/engine/view_edges/test_page_steps.ahk"] := true
		Names["unit/metrics/engine/view_edges/test_page_successors.ahk"] := true
		Names["unit/metrics/engine/view_edges/test_reset_retry.ahk"] := true
		Names["unit/metrics/engine/view_edges/test_untold_pages.ahk"] := true
		Names["unit/metrics/engine/view_edges/test_window_lookup.ahk"] := true
		Names["unit/metrics/engine/walker/test_character_counts.ahk"] := true
		Names["unit/metrics/engine/walker/test_history_limit.ahk"] := true
		Names["unit/metrics/engine/walker/test_row_shape.ahk"] := true
		Names["unit/metrics/engine/walker/test_typing_chain.ahk"] := true
		Names["unit/metrics/engine/walker/test_typing_counters.ahk"] := true
		Names["unit/metrics/engine/walker/test_walker_batch.ahk"] := true
		Names["unit/metrics/engine/walker/test_walker_edges.ahk"] := true
		Names["unit/metrics/engine/walker/test_walker_events.ahk"] := true
		Names["unit/metrics/engine/walker/test_walker_sql.ahk"] := true
		Names["unit/metrics/ui/test_menu_steps.ahk"] := true
		Names["unit/metrics/ui/test_metrics_commands.ahk"] := true
		Names["unit/metrics/ui/test_metrics_menu.ahk"] := true
		Names["unit/metrics/ui/test_metrics_row_turns.ahk"] := true
		Names["unit/metrics/ui/test_vault_dialogs.ahk"] := true
		Names["unit/metrics/ui/test_vault_rows.ahk"] := true
		Names["unit/metrics/ui/test_vault_rows_transfer.ahk"] := true
		Names["unit/metrics/ui/test_widget_burst_rules.ahk"] := true
		Names["unit/metrics/ui/test_widget_canon.ahk"] := true
		Names["unit/metrics/ui/test_widget_canon_load.ahk"] := true
		Names["unit/metrics/ui/test_widget_config_store.ahk"] := true
		Names["unit/metrics/ui/test_widget_display.ahk"] := true
		Names["unit/metrics/ui/test_widget_drawing.ahk"] := true
		Names["unit/metrics/ui/test_widget_gdip.ahk"] := true
		Names["unit/metrics/ui/test_widget_hidden_tick.ahk"] := true
		Names["unit/metrics/ui/test_widget_kept_choices.ahk"] := true
		Names["unit/metrics/ui/test_widget_moments.ahk"] := true
		Names["unit/metrics/ui/test_widget_put_back.ahk"] := true
		Names["unit/metrics/ui/test_widget_samples.ahk"] := true
		Names["unit/metrics/ui/test_widget_steps.ahk"] := true
		Names["unit/metrics/ui/test_widget_surfaces.ahk"] := true
		Names["unit/metrics/ui/test_wpm_calc_sample_future_owner.ahk"] := true
		Names["unit/metrics/ui/test_wpm_canon.ahk"] := true
		Names["unit/metrics/ui/test_wpm_color_resolution.ahk"] := true
		Names["unit/metrics/ui/test_wpm_config_types.ahk"] := true
		Names["unit/metrics/ui/test_wpm_drag_admission.ahk"] := true
		Names["unit/metrics/ui/test_wpm_edit_placement.ahk"] := true
		Names["unit/metrics/ui/test_wpm_empty_source_hold_owner.ahk"] := true
		Names["unit/metrics/ui/test_wpm_gdiplus_ownership.ahk"] := true
		Names["unit/metrics/ui/test_wpm_graph_native_reentry.ahk"] := true
		Names["unit/metrics/ui/test_wpm_position_receiving.ahk"] := true
		Names["unit/metrics/ui/test_wpm_produced_text.ahk"] := true
		Names["unit/metrics/ui/test_wpm_region_target.ahk"] := true
		Names["unit/metrics/ui/test_wpm_tick_rollover_owner.ahk"] := true
		Names["unit/shortcuts/adapters/test_screen_brightness.ahk"] := true
		Names["unit/shortcuts/adapters/test_screen_brightness_completion_deadline.ahk"] := true
		Names["unit/shortcuts/adapters/test_uia_selection_native64_owner.ahk"] := true
		Names["unit/shortcuts/adapters/test_uia_selection_worker_deadline.ahk"] := true
		Names["unit/shortcuts/engine/capsword/test_caps_word_auto_off_policy.ahk"] := true
		Names["unit/shortcuts/engine/capsword/test_capsword_auto_off.ahk"] := true
		Names["unit/shortcuts/engine/capsword/test_capsword_auto_off_ownership.ahk"] := true
		Names["unit/shortcuts/engine/capsword/test_capsword_state.ahk"] := true
		Names["unit/shortcuts/engine/capsword/test_capsword_touch.ahk"] := true
		Names["unit/shortcuts/engine/desktop/test_backlight_owner.ahk"] := true
		Names["unit/shortcuts/engine/desktop/test_backlight_policy.ahk"] := true
		Names["unit/shortcuts/engine/desktop/test_pointer_bounds.ahk"] := true
		Names["unit/shortcuts/engine/desktop/test_pointer_refused_calls.ahk"] := true
		Names["unit/shortcuts/engine/desktop/test_workflow_cost_and_escape.ahk"] := true
		Names["unit/shortcuts/engine/desktop/test_workflow_failed_start.ahk"] := true
		Names["unit/shortcuts/engine/desktop/test_workflow_method_answers.ahk"] := true
		Names["unit/shortcuts/engine/desktop/test_workflow_model_false_images.ahk"] := true
		Names["unit/shortcuts/engine/desktop/test_workflow_model_refusals.ahk"] := true
		Names["unit/shortcuts/engine/desktop/test_workflow_owner_reports.ahk"] := true
		Names["unit/shortcuts/engine/desktop/test_workflow_run_state.ahk"] := true
		Names["unit/shortcuts/engine/desktop/test_workflow_runner_cancel.ahk"] := true
		Names["unit/shortcuts/engine/desktop/test_workflow_screen_replies.ahk"] := true
		Names["unit/shortcuts/engine/desktop/test_workflow_store_refusals.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_release_chord.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_capture_release.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_corpus.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_engine_edges.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_grammar_refusals.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_listing.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_listing_rows.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_modifier_watch.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_pointer_once.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_runtime_capture.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_runtime_decisions.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_runtime_edges.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_runtime_lifecycle.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_runtime_options.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_runtime_resets.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_runtime_timers.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_scope_all_except.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_scoped_prefix.ahk"] := true
		Names["unit/shortcuts/engine/sequences/test_sequences_watch_pause.ahk"] := true
		Names["unit/shortcuts/engine/system_native/test_sysa3_apps.ahk"] := true
		Names["unit/shortcuts/engine/system_native/test_sysa3_edges.ahk"] := true
		Names["unit/shortcuts/engine/system_native/test_sysa3_files.ahk"] := true
		Names["unit/shortcuts/engine/system_native/test_sysa3_folder.ahk"] := true
		Names["unit/shortcuts/engine/system_native/test_sysa3_inputs.ahk"] := true
		Names["unit/shortcuts/engine/system_native/test_sysa3_power.ahk"] := true
		Names["unit/shortcuts/engine/system_native/test_sysa3_quit.ahk"] := true
		Names["unit/shortcuts/engine/system_native/test_sysa3_radio.ahk"] := true
		Names["unit/shortcuts/engine/system_native/test_sysa3_state.ahk"] := true
		Names["unit/shortcuts/engine/system_native/test_sysa3_windows.ahk"] := true
		Names["unit/shortcuts/engine/take_note/test_async_job.ahk"] := true
		Names["unit/shortcuts/engine/take_note/test_counted_nul.ahk"] := true
		Names["unit/shortcuts/engine/take_note/test_pause_during_lookup.ahk"] := true
		Names["unit/shortcuts/engine/take_note/test_takenote_delivery_custody.ahk"] := true
		Names["unit/shortcuts/engine/take_note/test_takenote_final_guards.ahk"] := true
		Names["unit/shortcuts/engine/take_note/test_takenote_job_ownership.ahk"] := true
		Names["unit/shortcuts/engine/take_note/test_takenote_native_adapter.ahk"] := true
		Names["unit/shortcuts/engine/take_note/test_takenote_native_document_owner.ahk"] := true
		Names["unit/shortcuts/engine/take_note/test_takenote_native_probe_decisions.ahk"] := true
		Names["unit/shortcuts/engine/take_note/test_takenote_native_refusals.ahk"] := true
		Names["unit/shortcuts/engine/take_note/test_takenote_pause_lifecycle_owner.ahk"] := true
		Names["unit/shortcuts/engine/take_note/test_takenote_request_admission.ahk"] := true
		Names["unit/shortcuts/engine/take_note/test_takenote_trailing_nul.ahk"] := true
		Names["unit/shortcuts/engine/take_note/test_takenote_window_closed.ahk"] := true
		Names["unit/shortcuts/engine/test_accented_shortcuts.ahk"] := true
		Names["unit/shortcuts/engine/test_auto_click_bounds_units.ahk"] := true
		Names["unit/shortcuts/engine/test_auto_click_coarse_units.ahk"] := true
		Names["unit/shortcuts/engine/test_auto_click_correlation_units.ahk"] := true
		Names["unit/shortcuts/engine/test_auto_click_images_units.ahk"] := true
		Names["unit/shortcuts/engine/test_auto_click_matcher.ahk"] := true
		Names["unit/shortcuts/engine/test_auto_click_owner_library.ahk"] := true
		Names["unit/shortcuts/engine/test_auto_click_owner_reports.ahk"] := true
		Names["unit/shortcuts/engine/test_auto_click_owner_session.ahk"] := true
		Names["unit/shortcuts/engine/test_auto_click_policy_units.ahk"] := true
		Names["unit/shortcuts/engine/test_auto_click_ports.ahk"] := true
		Names["unit/shortcuts/engine/test_auto_click_search_units.ahk"] := true
		Names["unit/shortcuts/engine/test_auto_click_session.ahk"] := true
		Names["unit/shortcuts/engine/test_auto_click_session_units.ahk"] := true
		Names["unit/shortcuts/engine/test_auto_click_unnamed_app.ahk"] := true
		Names["unit/shortcuts/engine/test_clipboard_history_paste.ahk"] := true
		Names["unit/shortcuts/engine/test_extension_results.ahk"] := true
		Names["unit/shortcuts/engine/test_gesture_action_behaviors_outcomes.ahk"] := true
		Names["unit/shortcuts/engine/test_gesture_action_routes_outcomes.ahk"] := true
		Names["unit/shortcuts/engine/test_gesture_chords_outcomes.ahk"] := true
		Names["unit/shortcuts/engine/test_gesture_ui_catalog_outcomes.ahk"] := true
		Names["unit/shortcuts/engine/test_keep_awake_library_refusals.ahk"] := true
		Names["unit/shortcuts/engine/test_keep_awake_library_window.ahk"] := true
		Names["unit/shortcuts/engine/test_keep_awake_library_window_answers.ahk"] := true
		Names["unit/shortcuts/engine/test_keep_awake_library_window_files.ahk"] := true
		Names["unit/shortcuts/engine/test_keep_awake_library_window_images.ahk"] := true
		Names["unit/shortcuts/engine/test_keep_awake_library_window_protocol.ahk"] := true
		Names["unit/shortcuts/engine/test_keep_awake_presets.ahk"] := true
		Names["unit/shortcuts/engine/test_keep_awake_presets_absent_index.ahk"] := true
		Names["unit/shortcuts/engine/test_keep_awake_presets_edits.ahk"] := true
		Names["unit/shortcuts/engine/test_keep_awake_presets_number_types.ahk"] := true
		Names["unit/shortcuts/engine/test_keep_awake_presets_targets.ahk"] := true
		Names["unit/shortcuts/engine/test_keep_awake_presets_validation.ahk"] := true
		Names["unit/shortcuts/engine/test_keepawake_end_notice.ahk"] := true
		Names["unit/shortcuts/engine/test_keepawake_pause_gate.ahk"] := true
		Names["unit/shortcuts/engine/test_keepawake_restored_on_resume.ahk"] := true
		Names["unit/shortcuts/engine/test_keepawake_session_parity.ahk"] := true
		Names["unit/shortcuts/engine/test_keepawake_timer_owner.ahk"] := true
		Names["unit/shortcuts/engine/test_keepawake_visible_cancellation.ahk"] := true
		Names["unit/shortcuts/engine/test_keyboard_slot_group_scope.ahk"] := true
		Names["unit/shortcuts/engine/test_menu_blocks.ahk"] := true
		Names["unit/shortcuts/engine/test_menu_groups_unique.ahk"] := true
		Names["unit/shortcuts/engine/test_ocr_capture.ahk"] := true
		Names["unit/shortcuts/engine/test_ocr_capture_outcomes.ahk"] := true
		Names["unit/shortcuts/engine/test_open_target_addresses.ahk"] := true
		Names["unit/shortcuts/engine/test_open_target_rules.ahk"] := true
		Names["unit/shortcuts/engine/test_open_target_vectors.ahk"] := true
		Names["unit/shortcuts/engine/test_paste_plain_wrap_outcomes.ahk"] := true
		Names["unit/shortcuts/engine/test_physical_binding_rules.ahk"] := true
		Names["unit/shortcuts/engine/test_physical_conflict_rules.ahk"] := true
		Names["unit/shortcuts/engine/test_physical_owner_rules.ahk"] := true
		Names["unit/shortcuts/engine/test_physical_press_altgr.ahk"] := true
		Names["unit/shortcuts/engine/test_physical_shortcut_delivery.ahk"] := true
		Names["unit/shortcuts/engine/test_physical_slots_model.ahk"] := true
		Names["unit/shortcuts/engine/test_program_admission.ahk"] := true
		Names["unit/shortcuts/engine/test_program_boundaries.ahk"] := true
		Names["unit/shortcuts/engine/test_program_guards.ahk"] := true
		Names["unit/shortcuts/engine/test_program_lifecycle.ahk"] := true
		Names["unit/shortcuts/engine/test_program_provider_edges.ahk"] := true
		Names["unit/shortcuts/engine/test_program_provider_metadata.ahk"] := true
		Names["unit/shortcuts/engine/test_program_provider_policy.ahk"] := true
		Names["unit/shortcuts/engine/test_program_provider_receipts.ahk"] := true
		Names["unit/shortcuts/engine/test_program_provider_refusals.ahk"] := true
		Names["unit/shortcuts/engine/test_program_provider_session.ahk"] := true
		Names["unit/shortcuts/engine/test_program_providers.ahk"] := true
		Names["unit/shortcuts/engine/test_program_retirement.ahk"] := true
		Names["unit/shortcuts/engine/test_restore_row.ahk"] := true
		Names["unit/shortcuts/engine/test_run_program_actions.ahk"] := true
		Names["unit/shortcuts/engine/test_run_program_actions_custody.ahk"] := true
		Names["unit/shortcuts/engine/test_selection_refused_inputs_outcomes.ahk"] := true
		Names["unit/shortcuts/engine/test_send_input_actions.ahk"] := true
		Names["unit/shortcuts/engine/test_shortcut_utils.ahk"] := true
		Names["unit/shortcuts/engine/test_shortcuts.ahk"] := true
		Names["unit/shortcuts/engine/test_speech_selection_outcomes.ahk"] := true
		Names["unit/shortcuts/engine/test_star_slot_policy_rules.ahk"] := true
		Names["unit/shortcuts/engine/test_text_case_vectors.ahk"] := true
		Names["unit/shortcuts/engine/test_text_target.ahk"] := true
		Names["unit/shortcuts/engine/test_text_target_mutated_word.ahk"] := true
		Names["unit/shortcuts/engine/test_text_target_rules.ahk"] := true
		Names["unit/shortcuts/engine/test_timed_pause_rules.ahk"] := true
		Names["unit/shortcuts/engine/test_user_action_early_refusals_outcomes.ahk"] := true
		Names["unit/shortcuts/engine/test_user_action_values_outcomes.ahk"] := true
		Names["unit/shortcuts/engine/test_user_command_codepage_outcomes.ahk"] := true
		Names["unit/shortcuts/engine/test_user_command_report_outcomes.ahk"] := true
		Names["unit/shortcuts/engine/test_user_command_start_outcomes.ahk"] := true
		Names["unit/shortcuts/engine/test_user_command_stop_outcomes.ahk"] := true
		Names["unit/shortcuts/engine/test_win_keepawake_fresh.ahk"] := true
		Names["unit/shortcuts/engine/test_win_keepawake_session.ahk"] := true
		Names["unit/shortcuts/engine/test_win_keepawake_session_keys.ahk"] := true
		Names["unit/shortcuts/engine/test_win_path_tools.ahk"] := true
		Names["unit/shortcuts/engine/test_win_search_action.ahk"] := true
		Names["unit/shortcuts/engine/test_wrap_pair_letter_case.ahk"] := true
		Names["unit/shortcuts/engine/test_wrap_pair_values.ahk"] := true
		Names["unit/shortcuts/engine/test_wrap_selection_action.ahk"] := true
		Names["unit/shortcuts/engine/test_wrap_symbol_add_dialog.ahk"] := true
		Names["unit/shortcuts/engine/test_wrap_symbols_before_init.ahk"] := true
		Names["unit/shortcuts/engine/test_wrap_symbols_catalogue.ahk"] := true
		Names["unit/shortcuts/engine/test_wrap_symbols_changes.ahk"] := true
		Names["unit/shortcuts/engine/test_wrap_symbols_default_off.ahk"] := true
		Names["unit/shortcuts/engine/test_wrap_symbols_global_transaction.ahk"] := true
		Names["unit/shortcuts/engine/test_wrap_symbols_leftovers.ahk"] := true
		Names["unit/shortcuts/engine/test_wrap_symbols_publication.ahk"] := true
		Names["unit/shortcuts/engine/test_wrap_symbols_save.ahk"] := true
		Names["unit/shortcuts/engine/test_wrap_symbols_single_symbol.ahk"] := true
		Names["unit/shortcuts/engine/test_wrap_symbols_source.ahk"] := true
		Names["unit/shortcuts/engine/test_wrap_symbols_unreadable_blocks_save.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_editor_host.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_editor_host_answers.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_editor_host_closed_binding.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_editor_host_find.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_editor_host_messages.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_editor_host_unread_import.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_editor_host_window.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_effects_clipboard_busy.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_effects_delays.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_effects_empty_app.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_effects_exact.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_effects_owner.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_effects_performer.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_effects_ports.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_effects_shell.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_effects_vision.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_interpreter.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_model.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_runner.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_runner_fired_deadline.ahk"] := true
		Names["unit/shortcuts/engine/workflows/test_screen.ahk"] := true
		Names["unit/shortcuts/ui/test_action_picker_admission.ahk"] := true
		Names["unit/shortcuts/ui/test_action_picker_arguments.ahk"] := true
		Names["unit/shortcuts/ui/test_action_picker_confirm.ahk"] := true
		Names["unit/shortcuts/ui/test_action_picker_custody.ahk"] := true
		Names["unit/shortcuts/ui/test_action_picker_custody_guards.ahk"] := true
		Names["unit/shortcuts/ui/test_action_picker_messages.ahk"] := true
		Names["unit/shortcuts/ui/test_action_picker_open.ahk"] := true
		Names["unit/shortcuts/ui/test_action_picker_page.ahk"] := true
		Names["unit/shortcuts/ui/test_action_picker_payload.ahk"] := true
		Names["unit/shortcuts/ui/test_action_picker_payload_choices.ahk"] := true
		Names["unit/shortcuts/ui/test_action_picker_picks.ahk"] := true
		Names["unit/shortcuts/ui/test_action_picker_reentry.ahk"] := true
		Names["unit/shortcuts/ui/test_action_picker_reopen.ahk"] := true
		Names["unit/shortcuts/ui/test_action_picker_reset.ahk"] := true
		Names["unit/shortcuts/ui/test_action_picker_slot.ahk"] := true
		Names["unit/shortcuts/ui/test_action_picker_slot_typeface.ahk"] := true
		Names["unit/shortcuts/ui/test_action_picker_teardown.ahk"] := true
		Names["unit/shortcuts/ui/test_menu_shortcuts_dialog.ahk"] := true
		Names["unit/shortcuts/ui/test_menu_shortcuts_extensions.ahk"] := true
		Names["unit/shortcuts/ui/test_menu_shortcuts_groups.ahk"] := true
		Names["unit/shortcuts/ui/test_menu_shortcuts_prompt.ahk"] := true
		Names["unit/shortcuts/ui/test_menu_shortcuts_rows.ahk"] := true
		Names["unit/shortcuts/ui/test_menu_shortcuts_scope.ahk"] := true
		Names["unit/shortcuts/ui/test_menu_shortcuts_wrap.ahk"] := true
		Names["unit/shortcuts/ui/test_sequences_editor.ahk"] := true
		Names["unit/shortcuts/ui/test_sequences_editor_boundaries.ahk"] := true
		Names["unit/shortcuts/ui/test_sequences_editor_messages.ahk"] := true
		Names["unit/shortcuts/ui/test_sequences_editor_picker.ahk"] := true
		Names["unit/shortcuts/ui/test_sequences_editor_state.ahk"] := true
		Names["unit/shortcuts/ui/test_sequences_editor_window.ahk"] := true
		Names["unit/updater/engine/test_about_menu_channel_rows.ahk"] := true
		Names["unit/updater/engine/test_about_menu_version_row.ahk"] := true
		Names["unit/updater/engine/test_action_admission.ahk"] := true
		Names["unit/updater/engine/test_artifact_winhttp.ahk"] := true
		Names["unit/updater/engine/test_asset_signature.ahk"] := true
		Names["unit/updater/engine/test_asset_signature_refusals.ahk"] := true
		Names["unit/updater/engine/test_asset_signature_transport.ahk"] := true
		Names["unit/updater/engine/test_async_request_ends.ahk"] := true
		Names["unit/updater/engine/test_async_request_owner.ahk"] := true
		Names["unit/updater/engine/test_async_request_polls.ahk"] := true
		Names["unit/updater/engine/test_async_request_transport.ahk"] := true
		Names["unit/updater/engine/test_background_cadence.ahk"] := true
		Names["unit/updater/engine/test_background_check.ahk"] := true
		Names["unit/updater/engine/test_balloon_click_ownership.ahk"] := true
		Names["unit/updater/engine/test_boot_suspension.ahk"] := true
		Names["unit/updater/engine/test_build_labels.ahk"] := true
		Names["unit/updater/engine/test_capture_files.ahk"] := true
		Names["unit/updater/engine/test_capture_files_end.ahk"] := true
		Names["unit/updater/engine/test_changelog_managed_json_utf8.ahk"] := true
		Names["unit/updater/engine/test_changelog_network_resilience.ahk"] := true
		Names["unit/updater/engine/test_changelog_request_epoch.ahk"] := true
		Names["unit/updater/engine/test_changelog_subscribe_channel.ahk"] := true
		Names["unit/updater/engine/test_channel_bundle.ahk"] := true
		Names["unit/updater/engine/test_channel_change.ahk"] := true
		Names["unit/updater/engine/test_channel_recovery.ahk"] := true
		Names["unit/updater/engine/test_channel_registry.ahk"] := true
		Names["unit/updater/engine/test_channel_registry_refusals.ahk"] := true
		Names["unit/updater/engine/test_channel_reload.ahk"] := true
		Names["unit/updater/engine/test_channel_selection.ahk"] := true
		Names["unit/updater/engine/test_check_interval_change.ahk"] := true
		Names["unit/updater/engine/test_check_interval_snap.ahk"] := true
		Names["unit/updater/engine/test_check_only_fallback.ahk"] := true
		Names["unit/updater/engine/test_check_schedule.ahk"] := true
		Names["unit/updater/engine/test_check_session_vectors.ahk"] := true
		Names["unit/updater/engine/test_config_backup_files.ahk"] := true
		Names["unit/updater/engine/test_config_backup_rules.ahk"] := true
		Names["unit/updater/engine/test_config_restore_custody.ahk"] := true
		Names["unit/updater/engine/test_constants_single_source.ahk"] := true
		Names["unit/updater/engine/test_curl_artifact.ahk"] := true
		Names["unit/updater/engine/test_curl_capture.ahk"] := true
		Names["unit/updater/engine/test_curl_capture_move_graph.ahk"] := true
		Names["unit/updater/engine/test_curl_capture_namespace.ahk"] := true
		Names["unit/updater/engine/test_download_completion.ahk"] := true
		Names["unit/updater/engine/test_download_ends.ahk"] := true
		Names["unit/updater/engine/test_download_failure.ahk"] := true
		Names["unit/updater/engine/test_download_watch.ahk"] := true
		Names["unit/updater/engine/test_install_admission.ahk"] := true
		Names["unit/updater/engine/test_install_deadlines.ahk"] := true
		Names["unit/updater/engine/test_install_interruptions.ahk"] := true
		Names["unit/updater/engine/test_install_launch.ahk"] := true
		Names["unit/updater/engine/test_install_phase_owner.ahk"] := true
		Names["unit/updater/engine/test_install_phases.ahk"] := true
		Names["unit/updater/engine/test_last_check_vectors.ahk"] := true
		Names["unit/updater/engine/test_latest_async_json_utf8.ahk"] := true
		Names["unit/updater/engine/test_latest_json_utf8.ahk"] := true
		Names["unit/updater/engine/test_list_async_json_utf8.ahk"] := true
		Names["unit/updater/engine/test_list_cache_stage_custody.ahk"] := true
		Names["unit/updater/engine/test_managed_failure.ahk"] := true
		Names["unit/updater/engine/test_managed_json_utf8.ahk"] := true
		Names["unit/updater/engine/test_managed_transport.ahk"] := true
		Names["unit/updater/engine/test_managed_transport_diagnostics.ahk"] := true
		Names["unit/updater/engine/test_manual_check.ahk"] := true
		Names["unit/updater/engine/test_manual_check_across_pause.ahk"] := true
		Names["unit/updater/engine/test_menu_redraw_between_tests.ahk"] := true
		Names["unit/updater/engine/test_minimum_system.ahk"] := true
		Names["unit/updater/engine/test_network_document_url.ahk"] := true
		Names["unit/updater/engine/test_offered_install.ahk"] := true
		Names["unit/updater/engine/test_offline_update_check.ahk"] := true
		Names["unit/updater/engine/test_pause_notices.ahk"] := true
		Names["unit/updater/engine/test_pause_stops_checks.ahk"] := true
		Names["unit/updater/engine/test_recovery_exit.ahk"] := true
		Names["unit/updater/engine/test_recovery_handoff.ahk"] := true
		Names["unit/updater/engine/test_recovery_inputs.ahk"] := true
		Names["unit/updater/engine/test_release_addresses.ahk"] := true
		Names["unit/updater/engine/test_release_answers.ahk"] := true
		Names["unit/updater/engine/test_release_feed_reading.ahk"] := true
		Names["unit/updater/engine/test_release_fetch.ahk"] := true
		Names["unit/updater/engine/test_release_fetch_session.ahk"] := true
		Names["unit/updater/engine/test_release_install.ahk"] := true
		Names["unit/updater/engine/test_release_install_actions.ahk"] := true
		Names["unit/updater/engine/test_release_install_refusals.ahk"] := true
		Names["unit/updater/engine/test_release_list_budget.ahk"] := true
		Names["unit/updater/engine/test_release_list_copy.ahk"] := true
		Names["unit/updater/engine/test_release_list_reading.ahk"] := true
		Names["unit/updater/engine/test_release_notes.ahk"] := true
		Names["unit/updater/engine/test_release_offer.ahk"] := true
		Names["unit/updater/engine/test_request_identity.ahk"] := true
		Names["unit/updater/engine/test_request_pause.ahk"] := true
		Names["unit/updater/engine/test_requests_across_pause.ahk"] := true
		Names["unit/updater/engine/test_result_dialog_states.ahk"] := true
		Names["unit/updater/engine/test_schedule_publication.ahk"] := true
		Names["unit/updater/engine/test_schedule_refusals.ahk"] := true
		Names["unit/updater/engine/test_schedule_vectors.ahk"] := true
		Names["unit/updater/engine/test_self_update_handles.ahk"] := true
		Names["unit/updater/engine/test_self_update_install.ahk"] := true
		Names["unit/updater/engine/test_self_update_recovery.ahk"] := true
		Names["unit/updater/engine/test_self_update_reports.ahk"] := true
		Names["unit/updater/engine/test_self_update_schedule.ahk"] := true
		Names["unit/updater/engine/test_staged_files.ahk"] := true
		Names["unit/updater/engine/test_staged_files_debt.ahk"] := true
		Names["unit/updater/engine/test_staging_transport.ahk"] := true
		Names["unit/updater/engine/test_swap_cancellation.ahk"] := true
		Names["unit/updater/engine/test_swap_cleanup.ahk"] := true
		Names["unit/updater/engine/test_swap_exit.ahk"] := true
		Names["unit/updater/engine/test_swap_handles.ahk"] := true
		Names["unit/updater/engine/test_swap_held_files.ahk"] := true
		Names["unit/updater/engine/test_swap_interruptions.ahk"] := true
		Names["unit/updater/engine/test_swap_receiving.ahk"] := true
		Names["unit/updater/engine/test_swap_recovery.ahk"] := true
		Names["unit/updater/engine/test_swap_shutdown.ahk"] := true
		Names["unit/updater/engine/test_swap_transaction.ahk"] := true
		Names["unit/updater/engine/test_swap_worker_owner.ahk"] := true
		Names["unit/updater/engine/test_transport_ownership.ahk"] := true
		Names["unit/updater/engine/test_tray_root.ahk"] := true
		Names["unit/updater/engine/test_update_across_pause.ahk"] := true
		Names["unit/updater/engine/test_update_at_start.ahk"] := true
		Names["unit/updater/engine/test_update_check_geometry_startup.ahk"] := true
		Names["unit/updater/engine/test_update_prompt.ahk"] := true
		Names["unit/updater/engine/test_update_prompt_layout.ahk"] := true
		Names["unit/updater/engine/test_updater_core_ends.ahk"] := true
		Names["unit/updater/engine/test_version_display_strips_build_metadata.ahk"] := true
		Names["unit/updater/engine/test_version_label_vectors.ahk"] := true
		Names["unit/updater/engine/test_version_order.ahk"] := true
		Names["unit/updater/test_global_config_admission.ahk"] := true
	}
	return Names.Has(Name)
}

#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/native_port.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/owner_admission_fixtures.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/presentation_fixtures.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/terminal/terminal_registration_fixtures.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/actions/actions_fixture.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/api2_fixture.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/api_entries_support.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/browser.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/browser/browser_support.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/browser/panel_fixture.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu/menu_support.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profile_kill.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profiles.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profiles/editor_world.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/hotkeys_support.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/settings_support.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/transactions.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/transactions/lifecycle_fixture.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/transactions/transactions_support.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/gesture_child.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/key_combination_fixtures.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/shared_tap_hold_fixtures.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/keys/key_file_support.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/catalogue_behaviour_support.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/custody_behaviour_support.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/a4_selection_support.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/keep_awake_library_harness.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/action_picker_support.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_action_first_numbers.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_action_validation.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_ai_off.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_automatic_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_civil_dates.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_config_contract.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_connector_records.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_connector_refusals.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_connectors.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_flow_custody.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_flow_outcomes.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_learning_store.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_payload_bytes.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_plan_corpus.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_prompt_and_triage_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_prompt_context.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_requester.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_settings_and_backends.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_system_menu.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_tools_folder_list.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_tools_native64_ttl.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_transports.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_agent_triage_and_withdrawal.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_prompt_action.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_prompt_parameter_refusals.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_rewrite.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_rewrite_sentence_boundaries.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_tone.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_translate.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_translate_language_boundaries.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_translate_request_outcomes.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_translate_shared_files.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_trigger_shortcut_retired.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_vision.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_vision_answer_flow.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_vision_capture_custody.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_vision_request_routing.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_vision_requester_currency.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/test_vision_trigger_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/tone/test_tone_answer_outcomes.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/tone/test_tone_nested_quotes_and_late_typing.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/tone/test_tone_step_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/tone/test_tone_step_outcomes.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/tone/test_tone_steps_and_answers.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/actions/tone/test_tone_wrapping_quotes.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/agent/test_agent_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/agent/test_agent_journal.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/agent/test_agent_pause_and_default_end.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/agent/test_agent_rule_type.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/ollama/test_ollama_ownership_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/ollama/test_ollama_request_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/remote/test_remote_catalogue_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/remote/test_remote_default_transport.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/remote/test_remote_dispatch_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/remote/test_remote_readiness_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/remote/test_remote_request_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_add_account_address.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_add_production.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_api_quiet_answers.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_aux_cleanup_debts.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_aux_owner_slots.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_aux_request_ownership.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_aux_timer_retirement.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_backboard_cancel_exchange.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_backboard_exchange_after.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_backboard_exchange_answers.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_backboard_exchange_ownership.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_backboard_owner_release.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_backend_lifecycle_dispatch.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_common.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_curl_cleanup_debts.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_curl_process_custody.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_curl_process_exit_ack.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_curl_process_release.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_curl_terminal_receipts.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_curl_tree_custody.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_deadline_wrap.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_defaults.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_enable_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_enable_admission_boundaries.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_entry_names.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_fixture_setup.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_keep_alive_from_shared_defaults.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_local_model_policy_boundaries.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_model_capabilities.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_model_capabilities_boundaries.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_async_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_async_dispatch.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_async_poll.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_async_queue.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_async_spawn.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_aux_requests.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_boot_defaults.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_chat_body.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_chat_ownership.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_curl_personal_config.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_delete_requests.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_dispatch_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_final_flush.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_http_recovery.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_local_presence.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_native_enable_retirement.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_ping_delivery.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_private_folder.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_reply_verdicts.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_request_addresses.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_response_utf8.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_retirement.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_stream_launch.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_stream_nul.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_stream_poll.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_stream_records.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_stream_utf8.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_streaming.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_warmup.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_warmup_pause.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_warmup_request.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_ollama_warmup_retries.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_option_record_boundaries.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_option_validation_boundaries.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_post_save_owner.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_provider_error_prefix.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_abort_retirement.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_access_deadline.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_access_wait.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_answer_reading.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_async_registry.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_backboard_steps.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_cancel_evict.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_capability_listings.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_catalog_refusals.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_catalogue_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_catalogue_values.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_completion_reads.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_curl_launch.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_fixtures.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_formats.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_formats_malformed_answers.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_long_answers.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_managed_dispatch.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_model_listing.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_poll_outcomes.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_readiness_answer.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_readiness_dispatch.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_readiness_probe.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_request_launch.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_request_shapes.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_requests.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_reservations.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_retirement.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_thinking_state.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remote_transport_cleanup.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_remove_confirmation.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_request_edge_cases.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_rs256_signer.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_rs256_signer_consistency.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_rs256_signer_key_reading.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_runtime_activation.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_semantic_config_budget.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_semantic_config_identity.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_sent_secrets_kept_out.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_shared_vectors.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_sync_target.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_temperature_boundary.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_test_entry.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_thinking_off.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_thinking_off_boundaries.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_token_crypto_calls.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_token_crypto_envelopes.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_token_crypto_receiving.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_token_exchange.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_token_exchange_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_token_exchange_limits.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_token_exchange_slots.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_url_template.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/api/test_url_template_refusals.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_ai_graph_off.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_ai_graph_start.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_api_entries_transactions.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_backend_model_labels.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_blank_numeric_resets.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_build_coordinator.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_build_submenu.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_display.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_display_policy_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_fixture_isolation.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_generation.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_indentation.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_indentation_source_owner.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_locale_bridge.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_model_hardware.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_numeric_option_ranges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_off_variant_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_off_variant_menus.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_off_variant_native_states.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_off_variant_selection.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_off_variant_snapshot_key.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_prediction_count.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_privacy.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_profiles.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_test_prediction.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_transactions.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/menu/test_trigger_policy_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/terminal/test_terminal_capture_steps.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/terminal/test_terminal_cases.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/terminal/test_terminal_digit_source.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/terminal/test_terminal_live_changes.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/terminal/test_terminal_registration_scope.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/terminal/test_terminal_registration_witnesses.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/terminal/test_terminal_route_build.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/terminal/test_terminal_route_descriptors.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/terminal/test_terminal_route_receipts.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_current_owner_claims.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_failure_reports.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_health_recovery.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_lifecycle_replay.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_native_abi.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_native_call_receipts.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_native_library_lifetime.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_native_owner_lifecycle.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_native_plan_marshalling.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_owner_lifecycle_steps.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_plan_commit_receipts.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_profile_order_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_profile_receipts.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_profile_swap_receipts.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_quarantine_lifecycle.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_receipt_drain.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_receipt_repaint.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_recovery_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_route_binding.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_shutdown_preflight.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_start_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_start_publication.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_stop_diagnostics.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_stop_receipts.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_surface_ownership.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_surface_token_ownership.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_suspend_fences.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_terminal_capture_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_transition_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/nav_event_owner/test_val_chord_insert.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_accept_claim_dispatch.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_accept_completion.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_accept_injects_exact_text.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_accept_refusal_gates.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_automation_request.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_hotkey_contextual_routes.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_hotkey_cross_owner_collision.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_hotkey_identity.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_hotkeys_deferred_by_pause.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_nav_cycle_windows.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_nav_event_owner.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_nav_hotkey_native_transaction.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_nav_hotkey_transaction.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_offer_withdrawal.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_pointer_watch_ownership.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_pointer_watch_transaction.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_profile_hotkey_transaction.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_tab_accept_policy.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/navigation/test_tab_accepts_visible_prediction.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/bridge/test_bridge_agent_feed.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/bridge/test_bridge_buffer_edits.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/bridge/test_bridge_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/bridge/test_bridge_fallback_rollback.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/bridge/test_bridge_hotstring_chain.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/bridge/test_bridge_initial_state.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/bridge/test_bridge_injection_commit.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/bridge/test_bridge_lifecycle.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/bridge/test_bridge_notice_after_stop.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/bridge/test_bridge_prediction_feed.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/bridge/test_bridge_prefix_feed.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/bridge/test_bridge_prefix_observer.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/bridge/test_bridge_typing_privacy.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/bridge/test_bridge_typing_source.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/flow/test_prediction_answer_sequence.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/flow/test_prediction_cache_and_floor.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/flow/test_prediction_concurrent_rows.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/flow/test_prediction_display_surface.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/flow/test_prediction_final_answer.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/flow/test_prediction_fire_flow.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/flow/test_prediction_model_input.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/flow/test_prediction_ollama_request.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/flow/test_prediction_paint_owner.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/flow/test_prediction_request_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/flow/test_prediction_request_journal.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/flow/test_prediction_stream_and_batch.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/flow/test_prediction_summary_counts.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/flow/test_prediction_text_origin.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/parser/test_parser_alignment.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/parser/test_parser_bare_answers.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/parser/test_parser_caret_and_empty_labels.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/parser/test_parser_correction_records.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/parser/test_parser_journal.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/parser/test_parser_plain_completions.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/parser/test_parser_repeated_words.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/parser/test_parser_shown_words.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/parser/test_parser_text_and_tokens.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/parser/test_parser_ties_and_sizes.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/parser/test_parser_typed_words_kept.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_bridge_apply_expansion.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_bridge_buffer_cap.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_cache_hit_logs_suggested.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_concurrent_candidates.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_engine.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_engine_chain_and_cancellation.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_engine_keystroke_timing.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_engine_pointer_dismiss.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_engine_port_contracts.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_engine_read_guarded_in_timer.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_engine_settings_ownership.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_engine_start_defaults.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_engine_state.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_engine_timer_limits.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_engine_transcripts.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_failed_prediction_owner.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_generate_prediction_feedback.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_hotstring_tooltip_hold.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_live_mode.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_live_mode_rules.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_output_wpm_privacy.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_parser.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_parser_correction_start.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_parser_dedup_stats.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_parser_refuses_uninjectable_deletes.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_pointer_watch_pause.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_prediction_request_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_prompt_prediction.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_request_latency.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_request_plan.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/prediction/test_request_plan_boundaries.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/profiles/test_opening_image.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/profiles/test_profiles.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/profiles/test_profiles_bare_record.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/profiles/test_prompt_editor_context_epoch.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/profiles/test_prompt_editor_save_vectors.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/profiles/test_prompt_startup_repoint.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/profiles/test_registry_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/local_models/test_local_server_fingerprint_order.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/local_models/test_models_owner_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/local_models/test_port_scan_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/local_models/test_servers_owner_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/managed/test_managed_end_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/managed/test_managed_failure_told.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/managed/test_managed_flow_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/managed/test_managed_owner_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/managed/test_managed_pull_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/managed/test_managed_quiet_answers.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/managed/test_managed_race_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/managed/test_managed_window_owner.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/managed/test_runtime_owner_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_crash_orphan_cleanup.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_curl_literal_paths.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_curl_terminal_classification.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_delete_confirmation_owner.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_runtime_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_addresses.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_auth.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_auth_boundaries.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_cancellation.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_discovery_boundaries.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_discovery_policy.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_discovery_publication.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_discovery_uninterrupted.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_fingerprint.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_fingerprint_boundaries.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_fingerprint_repeat.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_join.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_menu.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_menu_boundaries.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_models.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_models_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_models_answers.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_models_contract.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_models_slot.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_models_timer.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_panel.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_panel_discovery.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_panel_view_preparation.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_ports.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_ports_boundaries.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_ports_ipv6.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_ports_resolution.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_private_publication.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_probe_slots.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_publication_rollback.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_queue_timer.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_receipt_entry.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_record_lifetime.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_results.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_scan_contract.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_scope_cohort.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_search_uninterrupted.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_source_operations.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_sweep_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_sweep_contract.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_sweep_setup.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_view_contract.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_write_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_server_write_contract.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_local_servers.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_curl_temp_pii_plaintext.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_dependency_state.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_failure_epoch_publication.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_http_terminal_classification.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_install_error_data.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_install_errors.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_install_files_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_install_files_arguments.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_install_files_port.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_install_files_settlement.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_managed_bootstrap.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_managed_consent.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_managed_custody.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_managed_handoff.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_managed_install_receipts.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_managed_install_steps.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_managed_listener.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_managed_model_offer.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_managed_model_pulls.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_managed_native_pull.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_managed_origin.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_managed_origin_capture.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_managed_plan.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_managed_progress.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_managed_session.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_managed_window.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_model_offer_ports.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_native_identity.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_owned_only.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_port_boundary.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_runtime_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_runtime_captures.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_runtime_launch_order.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_runtime_owner.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_runtime_ready_cancellation.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_runtime_receipts.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_runtime_retirement.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_runtime_terminal_delivery.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_runtime_uninstall.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_terminal_utf8_decoder.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_uninstall_ports.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_ollama_window_session.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_orphan_cleanup_pid.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_remote_curl_terminal_classification.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_remote_parse_first_content_match.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_runtime_and_server_refusals.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/servers/test_temp_artifact_terminal_ownership.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/settings/test_inference_constants.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/settings/test_installed_models.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/settings/test_model_catalogue.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/settings/test_model_names_and_backends.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/settings/test_profile_registry.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/settings/test_request_policies.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/settings/test_scope_reset_rows.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/settings/test_service_data_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/settings/test_shared_defaults_file.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/tooltip/test_grace.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/tooltip/test_layout.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/tooltip/test_line_style.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/tooltip/test_nav_consumed.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/tooltip/test_render.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/actions/test_actions_bootstrap.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/actions/test_actions_lifecycle.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/actions/test_actions_probes.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/actions/test_actions_save.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/actions/test_actions_setters.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/actions/test_actions_sourced.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/actions/test_actions_toggle.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/actions/test_g6kill_inputs.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/actions/test_g6kill_isolated.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/actions/test_tabaccept_binding.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/actions/test_tabaccept_chords.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/actions/test_tabaccept_commit.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/actions/test_tabaccept_plan.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_api2_dispatch.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_api2_load.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_api2_verdict.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_api2_write.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_api3_apply.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_api3_candidate.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_api3_entries.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_api3_failure.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_api3_owner.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_api3_page.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_api3_source.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_api_entries_model.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_api_entries_progress.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_api_entries_prompt.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_api_probe_promises.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_apikill_edges.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_apisurv_ids.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_apisurv_page.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_entry_id_case.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/api_entries/test_owner_fences.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/browser/test_browser_flush_and_retire.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/browser/test_browser_message_without_action.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/browser/test_browser_page_actions.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/browser/test_browser_page_payload.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/browser/test_browser_page_session.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/browser/test_browser_page_window.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/browser/test_g8kill_browser.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/browser/test_g8kill_ledger.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/browser/test_g8kill_panel.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/browser/test_panel_actions.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/browser/test_panel_construction.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/browser/test_panel_models.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/browser/test_panel_repair.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/browser/test_panel_rows.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu/test_agentinit_agent_menu.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu/test_agentinit_blank_values.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu/test_agentinit_init_boot.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu/test_agentinit_init_restore.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu/test_agentinit_init_runtime.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu/test_g2kill_init.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu/test_g2kill_labels.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu/test_g2kill_models.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu/test_g5kill_graph.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu/test_g5kill_logs.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu/test_g5kill_refusals.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu/test_idxkill_state.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu/test_menu_main_build.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu/test_menu_main_scope.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu/test_menu_main_state.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/menu/test_state_at_load.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profile_kill/test_profile_refusals.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profile_kill/test_profkill_hotkeys.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profile_kill/test_profkill_menu.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profile_kill/test_profkill_panel.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profile_kill/test_profkill_source.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profiles/test_editor_context.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profiles/test_editor_host.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profiles/test_editor_opening.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profiles/test_editor_persist.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profiles/test_g7kill_editor.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profiles/test_g7kill_fresh.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profiles/test_g7kill_hotkeys.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profiles/test_g7kill_menu.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profiles/test_profiles_actions.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profiles/test_profiles_codec.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profiles/test_profiles_empty_app.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profiles/test_profiles_hotkeys.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profiles/test_profiles_labels.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/profiles/test_profiles_source.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_defaults_min_interval.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_display_menu_owners.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_g2kill_identity.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_g2kill_persist.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_g4kill_menus.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_g4kill_predict.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_g4kill_prompts.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_g4kill_snapshots.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_hotkeys_chords.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_hotkeys_identity.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_hotkeys_plan.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_persist_codec.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_persist_saved.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_persist_sync.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_persist_updates.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_settings_predict.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_settings_prompts.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_settings_rows.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/settings/test_settings_snapshots.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/transactions/test_lifecycle_aux_ownership.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/transactions/test_lifecycle_backend_lifecycle.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/transactions/test_lifecycle_build_coordinator.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/transactions/test_lifecycle_coordinator_contract.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/transactions/test_lifecycle_enable_admission.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/transactions/test_transactions_api.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/transactions/test_transactions_commit.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/transactions/test_transactions_helpers.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/ui_mutation/transactions/test_transactions_retained.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/vision/test_binding_and_configuration.ahk
#Include ../../../../../../packages/services/ai/tests/windows/unit/vision/test_request_bodies.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_app_picker_descriptions.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_app_picker_gaps.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_app_picker_order.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_app_picker_receipts.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_app_picker_refusals.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_app_picker_rows.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_app_picker_window.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_apps_menu_gaps.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_apps_native_gaps.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_apps_reports_gaps.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_apps_system_requests.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_bundled_app_process.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_bundled_apps.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_bundled_apps_answers.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_bundled_apps_launch.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_bundled_apps_ports.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_bundled_apps_start.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_bundled_apps_windows.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_cloner_core_answers.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_cloner_core_gaps.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_cloner_flow_gaps.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_encryptor_empty_file.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_encryptor_gaps.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_encryptor_known_file.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_encryptor_secrets.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_encryptor_short_write.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_encryptor_stage.ahk
#Include ../../../../../../packages/features/apps/tests/windows/unit/test_launcher_native_targets.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_dictionary.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_dictionary_answer_gaps.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_dictionary_decision_gaps.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_dictionary_edges.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_dictionary_file_words.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_dictionary_gate_gaps.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_dictionary_layer.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_dictionary_layer_accept.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_dictionary_layer_edges.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_dictionary_layer_gaps.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_dictionary_layer_log.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_dictionary_layer_sync.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_dictionary_menu_rows.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_dictionary_menu_rows_gaps.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_dictionary_store_gaps.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_dictionary_whole_answers.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_learned.ahk
#Include ../../../../../../packages/features/dictionary/tests/windows/unit/test_learned_host.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_raw_touchpad_owner.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_raw_touchpad_owner_edges.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_raw_touchpad_reader.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_raw_touchpad_settings.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_screenshots_admission.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_screenshots_contract.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_screenshots_delivery.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_screenshots_direct.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_screenshots_failures.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_screenshots_files.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_screenshots_interrupts.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_screenshots_polls.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_screenshots_region.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_screenshots_region_save.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_screenshots_release.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_screenshots_retries.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_screenshots_workers.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_sticky_kana_native.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_touchpad_exact_travel.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_touchpad_hid.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_touchpad_hid_edges.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_touchpad_registry.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_touchpad_registry_ports.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_touchpad_registry_reading.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_touchpad_restore_completion.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/adapters/test_virtual_desktops.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/actions/test_emit_actions.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/actions/test_paste_admission.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/actions/test_power_actions.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/actions/test_radio_actions.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/actions/test_speech_actions.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/actions/test_terminal_chords.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/actions/test_window_placement.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_assignment_batch.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_assignment_lock.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_assignment_persistence.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_binding_identity.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_clear_boot_marker.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_config_boot_state.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_config_reports.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_confirm_guards.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_confirmed_action_reports.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_cycle_candidates.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_cycle_pause_owner.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_display_mirror_query_pause.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_display_mirror_toggle.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_foreground_order_pause.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_gesture_boot.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_gesture_chord_sending.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_gesture_click_hold.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_gesture_direction_bounds.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_gesture_hold_reentry.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_gesture_incremental_tracker.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_gesture_menu_doors.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_gesture_menu_rows.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_gesture_setup.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_gesture_slot_dispatch.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_gesture_system_watch.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_gesture_watch_after_exit.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_gestures.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_incremental_direction_matrix.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_incremental_rule.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_keywatcher_owner.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_menu_command_action.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_menu_status.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_microphone_endpoint_owner.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_modifier_release_ownership.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_parameter_pickers.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_parameter_prompt_loop.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_parameter_refusals.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_pause_admission.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_picker_waits.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_picker_windows.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_plain_clipboard_owner.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_plain_paste_foreign_text_owner.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_powershell_path_encoding.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_recommended_actions.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_restart_result_zero_is_success.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_restart_worker_device_tree.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_restart_worker_script.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_setup_tutorial_window.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_sticky_and_navigation_actions.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_swipe_slot_menu.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_system_action_inflight_lifecycle.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_system_action_lifecycle_timer.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_system_actions.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_system_actions_confirmed_targets.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_system_actions_process_lease.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_system_actions_query_pause.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_system_actions_receiving.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_take_note_native64_deadline.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_touchpad_restart_launch.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_touchpad_restart_poll.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_unblock_selected_file_reparse.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_unblock_selected_root_reparse.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_unhook_ownership.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_user_actions.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_user_command_lifecycle_owner.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_virtual_desktop_reads.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_window_cycle_actions.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_window_cycle_world.ahk
#Include ../../../../../../packages/features/gestures/tests/windows/unit/engine/test_worker_result_poll_pause.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/adapters/test_clipboard_history_objects.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/adapters/test_native_requests.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/adapters/test_registry_notify.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/adapters/test_template_desktop.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/cache/test_cache_loading.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/cache/test_cached_rows.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/cache/test_language_index.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/families/test_distances_rolls.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/families/test_equals_triggers.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/families/test_glyph_before_defaults.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/families/test_masks_and_glyphs.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/families/test_register_everything.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/families/test_registration_order.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/families/test_typed_languages.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/files/test_moved_choices.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/files/test_override_guards.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/files/test_override_reading.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/files/test_override_receipts.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/files/test_override_replaced_settings.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/files/test_override_save_thread.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/files/test_override_saves.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/files/test_override_writing.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/files/test_shared_defaults.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/packs/test_broken_extension_beside.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/packs/test_broken_extension_start.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/packs/test_extension_owners.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/packs/test_extension_packs.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/packs/test_extension_switches.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/packs/test_personal_file_guards.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/packs/test_personal_file_settings.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/packs/test_personal_files.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/packs/test_refused_metadata_headings.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/scope/test_common_override_migration.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/scope/test_common_override_readings.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/scope/test_scope_choices.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/scope/test_scope_decisions.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/scope/test_scope_edges.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/scope/test_scope_files.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/scope/test_scope_live.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/sections/test_names_near_meta.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/sections/test_personal_and_dead_keys.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/sections/test_registration_calls.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/settings/test_base_delay.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/settings/test_changed_overrides.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/settings/test_clear_override_write.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/settings/test_older_delays.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/settings/test_override_lookups.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/settings/test_reloaded_overrides.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/settings/test_resolved_levels.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/terminators/test_terminator_builtin_writes.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/terminators/test_terminator_record_edits.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/terminators/test_terminator_record_publication.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/terminators/test_terminator_record_rules.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/terminators/test_terminator_write_outcomes.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_activate_hotstrings_commits_synchronously.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_autocorrection_deferred.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_bulk_checkboxes.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_cache.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_caret_word.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_category_toggle_checkbox.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_config.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_config_delimiters.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_count_policy.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_count_units.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_delimiter_global_transaction.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_end_to_end.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_ergopti_extension_hotstrings.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_extension_live.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_full.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_global_key_utf8.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_grand_total_publication.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_handler.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_language_conflicts.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_language_conflicts_manifest.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_language_packs.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_live_rebuild_serialization.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_override_global_transaction.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_terminator_admission.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_terminator_builtin_state.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_terminator_historical_scalars.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_terminator_records.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_terminators.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_typed_word.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/catalogue/test_word_expander_commands.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/dynamic/test_typography.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/dynamic/test_typography_layer.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/dynamic/test_typography_settings.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/dynamic/test_user_code_owner.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/dynamic/test_user_code_run.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/dynamic/test_user_code_source.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/dynamic/test_user_code_worker.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/dynamic/typography/test_corrected_text.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/dynamic/typography/test_layer_steps.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/dynamic/typography/test_same_as_lua.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/dynamic/typography/test_settled_signs.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/dynamic/typography/test_spaced_quotes.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/dynamic/typography/test_typography_pause.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_action_and_layout_rules.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_action_entry.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_app_scope.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_backspace_undo.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_backspace_word_start.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_buffer_boundaries.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_build_inserts_covers_emitted_types.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_cascade.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_chaining.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_collision_priority.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_collision_report.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_desktop_probes.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_dispatch_rules.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_domain_expander.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_domain_registry.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_end_character_vectors.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_engine.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_engine_expansion.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_engine_input_generations.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_engine_main.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_engine_match.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_escape_braces.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_event_word_reset.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_expired_winner_vectors.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_final_result.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_fire_log_callable_replacement.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_fire_log_privacy.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_fire_log_suspend_boundary.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_hse_conform_double_fire.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_hse_dispatch_behaviour.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_hse_send_failure_transaction.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_idle_click_reset.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_injection_plan.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_inline_completion_erase.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_insertion_policy.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_live_toggle.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_marker_substituted_in_replacement.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_notepad_output_owner.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_notepad_place_taken.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_output_host_receipts.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_output_host_resolver_independent_of_metrics.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_output_is_final.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_output_tokens.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_registered_variants.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_registry_rules.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_reminder.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_repeat_activation_window.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_repeat_key_honours_rebuild_fence.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_scalar_continuation.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_scalar_framing.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_secure_field_withholds.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_selection_admitted_clipboard_sequence.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_selection_reading.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_send_failure_containment.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_send_primitives.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_sendinstant_clipboard_owner.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_stale_cache_survives_reset_and_pause.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_synthetic_buffer_effects.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_synthetic_sends_declare_buffer_effect.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_terminal_hotstring_pacing.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_terminal_hotstring_transaction_owner.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_terminal_output_owner.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_text_through_clipboard.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_time_activation_fails_open_on_missing_prev_char.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_title_timeout_does_not_eat_expansion.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_typed_capitals.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_typed_text_rules.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/engine/test_undo_and_bursts.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_ergopti_keylayout_tables.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_foreground_keyboard_layout.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_french_marks.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_game_chat.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_game_chat_mode.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_game_chat_vision.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_game_chat_vision_loop.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_insertion_play.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_insertion_steps.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_kbd_register.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_longer_match_edits.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_longer_match_keys.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_magic_key_space.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_magic_key_space_edges.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_opportunity_rules.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_pause_switch_policy.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_probe_worker_half_emoji.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_probe_worker_messages.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_probe_worker_requests.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_probe_worker_rest.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_probe_worker_retirement.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_probe_worker_start.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_reminder_rules.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_transient_specs.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_typed_sum.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_typed_sum_edges.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_typed_word_rules.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/expander/test_word_rules.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/magic_key/test_extended_key.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/magic_key/test_rules.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/magic_key/test_source_hotkeys.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/magic_key/test_star_slot.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/matching/test_answers_of_their_own.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/matching/test_backspace_families.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/matching/test_built_entries.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/matching/test_cascade_links.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/matching/test_collision_rules.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/matching/test_dispatch_edges.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/matching/test_dispatch_outputs.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/matching/test_engine_edges.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/matching/test_engine_interruptions.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/matching/test_engine_rules.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/matching/test_engine_uninterruptible.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/matching/test_match_at_end.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/matching/test_plan_requests.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/matching/test_ranking.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/matching/test_start_state.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/matching/test_synthetic_effects.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/matching/test_typed_events.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_bare_file_names.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_broken_lines.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_comments_of_rows.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_file_as_read.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_identity_file.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_information_save_edges.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_information_window.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_interruptions.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_live_after_save.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_long_texts.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_quoted_lookalikes.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_reading_edges.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_receipts.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_refusal_of_native_write.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_refused_saves.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_rows_left_alone.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_save_queue.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_save_queue_edges.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_saved_text.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_section_settings.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_window_consent.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_write_consent_edges.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/saving/test_write_steps.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_count_regex_vs_entry_pattern_divergence.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_damaged_lines_told.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_delay_edit_non_integer_personal_truncation.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_editor_requests.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_entry_text_forms.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_file_controls.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_info_combo_resolver.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_info_editor_consent.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_info_editor_source.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_info_mask_damaged_rules.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_info_mask_every_word.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_info_mask_vectors.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_info_persistence_transaction.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_info_preview_stored_values.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_info_reader_publication.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_info_source_witness.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_info_tags_single_source.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_info_unreadable_never_persisted.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_new_section_enabled.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_per_entry_priority_divergence_cache_vs_toml.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_priority_missing_defaults_to_common.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_read_clears_unreadable_latch.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_reload_bakes_resolved_delay.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_shortcut_neutral_seed.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_shortcut_saved_switch.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_tag_case.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_toml_atomic.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_toml_count_publication.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_toml_editor.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_toml_enabled_entry.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_toml_io.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_toml_live_transactions.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_toml_metadata_transactions.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_toml_preservation.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_toml_raw_decode.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_toml_reader_publication.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_toml_roundtrip.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_toml_template_entry.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_user_hotstring_loader_lifetime.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_user_hotstrings.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/personal/test_user_hotstrings_pid_publication.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_backspace_cached_privacy_gap.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_backspace_native_gap.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_backspace_native_gap_controls.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_backspace_native_owned.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_bridge_idle_fragment.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_bridge_shortcut_fragment.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_cached_privacy_gap.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_char_admission.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_deferred_pause.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_expired_winner_keys.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_finalizer_generation.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_fresh_native_privacy.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_index_cache_equiv.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_llm_native_admission_order.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_llm_native_entry_lifecycle.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_llm_observer_lifetime.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_llm_typing_privacy.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_near_misses.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_scalar_framing.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_visible_suggestion_epoch.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_watcher_character.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_watcher_context.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_watcher_edges.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_watcher_fire_journal.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_watcher_index.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_watcher_keys.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_watcher_lifecycle.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_watcher_modifiers.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_watcher_render.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_watcher_suggestion_metric.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_watcher_visible_decisions.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/prefix/test_watcher_word_edits.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/preview/test_category_glyph.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/preview/test_defers_to_engine.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/preview/test_end_scalar.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/preview/test_index_covers_every_registration.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/preview/test_index_rules.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/preview/test_index_sources.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/preview/test_no_repeat_preview.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/preview/test_picks_engine_winner.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/preview/test_provider_at_triggers.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/preview/test_shows.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/preview/test_switches.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/preview/test_uses_by_trigger_index.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/sending/test_inline_rules.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/sending/test_output_window.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/sending/test_selection_edges.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/sending/test_send_outcomes.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/sending/test_start_values.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/dates/test_calendar.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/dates/test_formats.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/functions/test_encodings.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/functions/test_every_family.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/functions/test_french_typography.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/functions/test_html_text.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/functions/test_letter_case.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/functions/test_line_functions.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/functions/test_number_formats.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/functions/test_numbers_in_words.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/regex/test_patterns.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/regex/test_search.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/render/test_functions_typed.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/render/test_preview_and_needs.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/render/test_values_typed.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/run/test_choice_steps.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/run/test_counter_refusals.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/run/test_entry_admission.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/run/test_operations_in_order.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/run/test_ports_in_detail.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/run/test_result_lists.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/run/test_run_steps.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/tags/test_plain_tags.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/tags/test_registry_checks.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/tags/test_tag_arguments.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/tags/test_tag_functions.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/test_calculator.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/test_choices.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/test_chord_keys.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/test_counter_store.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/test_driver_ports.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/test_driver_sources.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/test_expansion_flow.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/test_filter_limits.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/test_operation_run.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/test_several_results.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/test_value_sources.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/test_vectors.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/values/test_calculator_parts.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/values/test_function_edges.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/values/test_power_table.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/values/test_reading_values.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/template/values/test_text_pieces.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/engine/test_dynamic_hotstrings_module.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/test_import_detection.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/test_magic_key_rules.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/test_user_hotstrings_native.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_config_window_called_off.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_config_window_lists.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_config_window_moments.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_config_window_page.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_config_window_values.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_editor_damaged_file.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_editor_drafts.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_editor_drafts_kept.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_editor_interruptions.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_editor_last_moments.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_editor_messages.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_editor_openings.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_editor_shortcut_desktop.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_editor_shortcut_last_wait.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_hotstring_editor_shortcut.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_hotstring_palette.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_menu_delays.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_menu_extensions.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_menu_failed_delimiter.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_menu_families.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_menu_folder_names.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_menu_personal.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_menu_refused_rows.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_menu_rows.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_palette_state.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_palette_window.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_personal_editor_page.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_personal_info_browser_release.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_personal_info_openings.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_personal_info_page.ahk
#Include ../../../../../../packages/features/hotstrings/tests/windows/unit/ui/test_personal_info_refused_thread.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_azerty_fake_lctrl.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_chord_debounce.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_combos_stand_down.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_detection.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_family_follows_layout.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_family_foreground_hook.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_family_switch_steps.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_hold_leaves_no_lctrl.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_input_hook_character.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_input_hook_custom_modifier.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_input_hook_owner.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_kana_altgr_ctrl_chords.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_kana_altgr_lift_respects_owner.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_kana_altgr_readers.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_layer_shift_from_hold.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_lctrl_not_typed.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_owner_matrix.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_probe_real_layouts.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_script_chord_dispatch.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_star_slot_effective_text.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_star_slot_evidence.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_star_slot_handover.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_star_slot_owner.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_star_slot_press.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_star_slot_start.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/altgr/test_takes_its_lctrl.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_altgr_role_edges.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_chord_changes_while_waiting.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_chord_configuration.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_chord_engine.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_chord_engine_interruptions.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_chord_engine_steps.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_chord_policy.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_chord_writers.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_combination_effects.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_combination_menu.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_combination_press.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_combination_scope.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_combination_slots.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_combination_writers.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_copy_check_steps.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_ctrl_alt_numpad_gate.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_hold_handback.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_key_combinations.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_multi_tap_counter.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_multi_tap_runs.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_native_press_ledger_consumers.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_owned_hold.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_pair_hotkeys_sync.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_pair_owner_corpus.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_pause_between_guards.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_press_tracker.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_script_chords_follow_their_slot.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_semantic_scope.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_shared_tap_hold_timings.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_slot_neutral_roles.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_slot_role_refusals.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_slot_win_space.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_synthetic_ledger.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_synthetic_lifts.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_tap_decision.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_tap_dispatch.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_tap_emission.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_tap_hold_teardown.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/keys/test_ai_action_gate.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/keys/test_capsword_taphold_unlatch.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/keys/test_key_copilot.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/keys/test_key_home_row.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/keys/test_key_pairs.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/keys/test_key_simple.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/keys/test_key_space.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/keys/test_key_tab.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/keys/test_key_tap_dance.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/keys/test_key_win.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/keys/test_static_hotkeys_behaviour.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/keys/test_tap_keys.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/keys/test_tap_keys_edges.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/keys/test_tap_keys_kana_native.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/keys/test_timings_config.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/keys/test_user_lctrl_held.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_capsword_auto_off_answers.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_capsword_auto_off_lifecycle.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_capsword_entry_and_touch.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_capsword_state_ports.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_chord_notation_answers.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_layer_loader_bindings.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_layer_loader_context.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_layer_loader_long_text.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_layer_loader_toml.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_layer_two_holders.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_nav_layer_entry.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_nav_layer_helpers.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_nav_layer_hold.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_nav_layer_rows.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_nav_layer_save.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_nav_layer_save_refusals.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_nav_layer_table.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_one_shot_shift.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_state_interrupted.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/layers/test_sticky_modifier_press.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_activity_cancel.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_buffered_data_snapshot_leaves.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_buffered_data_snapshot_ports.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_copilot_chord.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_duration_transaction.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_global_transaction.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_hand_sections.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_hold_picker_options.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_home_row.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_home_row_input_events.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_home_row_input_lost_release.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_home_row_input_modifiers.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_home_row_input_taking.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_home_row_machine_corpus.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_home_row_machine_play.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_home_row_settings_inline.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_home_row_settings_read.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_home_row_window.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_home_row_window_open.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_home_row_window_session.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_home_row_window_table.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_key_altgr.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_key_capslock.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_key_history.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_key_lalt.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_key_left_ctrl.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_key_left_shift.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_key_rctrl.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_key_rshift.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_loader.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_loader_answers.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_loader_merge.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_loader_refusals.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_loader_tables.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_lone_tap.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_menu_taphold_commands.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_menu_taphold_prompts.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_menu_taphold_reset.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_menu_taphold_rows.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_migration.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_migration_boot.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_migration_registry.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_one_shot_second_tap.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_one_shot_timeout.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_overlay_and_modifiers.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_owned_press.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_prior_key.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_roll.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_roll_holds.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_roll_keys_hotkeys.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_roll_press.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_roll_shared_list.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_roll_waiting_keys.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_shared_file.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_tap_copy_check.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_tap_dance.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_tap_dance_altgr.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_tap_dance_config.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_tap_dance_events.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_tap_dance_first_press.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_tap_dance_late_press.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_tap_dance_machine.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_tap_dance_sends.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_tap_hold_defaults_behaviour.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_tap_keeps_held_modifiers.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_taphold_inherit_defaults_roundtrip.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_taphold_synthetic_refcount_combo.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_taphold_synthetic_user_held.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_taphold_unreadable_blocks_rewrite.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_writer_catalog.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_writer_commands.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_writer_commit.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_writer_delay.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_writer_import.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_writer_layer.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_writer_model.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_writer_picker.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_writer_scope.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/tap_hold/test_writer_stage.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/test_emoji_picker.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/test_keyboard_map.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/test_keyboard_map_live.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/test_keyboard_map_rows.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/engine/test_keyboard_map_window.ahk
#Include ../../../../../../packages/features/keyboard/tests/windows/unit/test_caps_word_auto_off_submenu.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/composer/test_keylayout_altgr_characterization.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/composer/test_keylayout_canonical_form.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/composer/test_keylayout_canonical_source.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/composer/test_keylayout_emulation.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/composer/test_keylayout_owner_withdrawal.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/composer/test_keylayout_reset_observer_refusals.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/emulation/test_number_row_native_hkl.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/emulation/test_number_row_send_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/emulation/test_number_row_symbols.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/emulation/test_pause_layout_switch.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/emulation/test_pause_layout_switch_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/emulation/test_pause_layout_switch_edges.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/emulation/test_quick_picker.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_altgr_binding_source.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_catalogue_edges_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_catalogue_index_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_catalogue_install_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_catalogue_refresh_edges.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_custody_acquisition_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_custody_claim_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_custody_retry_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_emulation_interrupted_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_game_defaults_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_keylayout_criteria_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_keylayout_model_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_keylayout_output_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_keylayout_replay_graph_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_keylayout_source_driver_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_keylayout_typing_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_layout_extension_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_registry_request_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/keylayout/test_registry_transfer_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_altgr_layer_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_catalogue.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_catalogue_refresh_owner.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_composer_check.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_composer_host.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_composer_source.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_composer_stage_ownership.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_digit_row_probe.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_download_custody.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_emulation_hotkeys.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_emulation_hotkeys_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_ergopti_tables_refusals_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_extension_menu.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_extension_refresh.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_extension_runtime.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_inline_callback.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_installed_record_corpora.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_late_poll.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_layout_editor_long_and_broken_entries.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_layout_editor_reads_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_layout_editor_window_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_layout_small_reports_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_manager_early_show.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_manager_host.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_manager_system_install.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_number_row_refusals_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_poll_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_poll_pause_owner.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_refresh_completion.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_registry_publish_record_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_rows_policy.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_source_emulation.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_source_emulation_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_source_store.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_supersession.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_tables.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_watch.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/registry/test_watch_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/test_accented_shortcuts_criterion.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/test_accented_shortcuts_emit_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/test_digit_row_bindings.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/test_game_and_shortcut_ports.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/test_game_chat_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/test_game_chat_keys_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/test_game_chat_vision_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/test_game_keys.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/test_game_keys_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/test_layout_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/test_layout_edges_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/test_layout_engine_refusals_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/test_shortcut_layout.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/test_shortcut_layout_boot_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/engine/test_system_layout_install.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_composer_actions_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_composer_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_composer_check_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_composer_check_command_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_composer_check_records_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_composer_check_window_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_composer_reads_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_composer_reports_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_composer_source_checks_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_composer_source_reports_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_composer_unnamed_table_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_exact_names_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_export_input_and_packs_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_kbd_register_arguments_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_kbd_register_core_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_kbd_register_entry_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_kbd_register_outcome_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_layout_manager_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_layout_manager_pages_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_letter_case_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_source_store_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_source_store_listing_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/layout_manager/test_source_store_operations_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_active_layout_rows.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_keyboard_layout_default_calls_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_keyboard_layout_load_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_keyboard_layout_switch.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_keyboard_layout_switch_reports_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_layout_adapters_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_layout_install_elevated_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_layout_install_native_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_layout_install_ports_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_layout_install_refusals_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_layout_install_views_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_layout_manager_closing_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_layout_manager_opening_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_layout_manager_refusals_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_layout_manager_requests_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_layout_menu_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_layout_menu_choices_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_layout_menu_defaults_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_layout_registry_default_transport_behaviour.ahk
#Include ../../../../../../packages/layout/layouts/tests/windows/unit/test_typing_trainer_window.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/adapters/test_apps_dom_native.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/adapters/test_live_restart_native.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/apps/test_categories.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/apps/test_category_deferred_pause.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/apps/test_category_deleted_source.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/apps/test_category_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/apps/test_category_edit_contract.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/apps/test_category_life.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/apps/test_category_projection.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/apps/test_category_records.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/apps/test_category_reload_read_admission.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/apps/test_category_set_durability.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/apps/test_category_set_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/apps/test_category_shared_store.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/apps/test_category_stage_retry.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/apps/test_category_steps.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/apps/test_category_vocabulary.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/capture/test_capture_barriers.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/capture/test_capture_hook.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/capture/test_capture_steps.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/capture/test_clipboard_paste_burst_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/capture/test_clipboard_provenance.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/capture/test_clipboard_provenance_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/capture/test_clipboard_source_title_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/capture/test_collection.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/capture/test_device_uuid.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/capture/test_hook_tick_pause.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/capture/test_mouse_buttons.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/capture/test_mouse_coordinates.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/capture/test_mouse_privacy_transaction.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/capture/test_password_fail_closed.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/capture/test_private_fields.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/capture/test_state_sources.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/capture/test_tab_invalidation.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/context/test_capture_receipts.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/context/test_context_steps.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/context/test_system_committed_retirement.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/context/test_system_delivery_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/context/test_system_duration_accounting.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/context/test_system_event_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/context/test_system_intervals.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/context/test_system_missing_durations.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/context/test_system_owner_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/context/test_system_watcher_intervals.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/ergonomics/test_near_miss_row_privacy.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/ergonomics/test_roi_halflife_native64_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/ergonomics/test_roi_prune_bounded.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/ergonomics/test_strain_limits.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/ergonomics/test_synthetic_typing_row_privacy.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/ergonomics/test_typing_strain.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/ergonomics/test_walker_ctx_missing_key.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/ergonomics/test_walker_histogram_partitions.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/ergonomics/test_walker_json_flush_merge.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/ergonomics/test_walker_title_cap_enforced.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_buffer_snapshot_publication_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_encoding.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_event_id.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_event_rows.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_export_and_purge.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_flush_retry.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_identity_scan.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_ingest_encryption_retry.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_ingest_network_quiet.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_ingest_outcomes.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_journal_lines.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_journal_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_ledger_row_format.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_ledger_version.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_native_write.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_owner_validation.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_prefetch_apps_list_deduped.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_prefetch_blob.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_prefetch_cleanup.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_prefetch_dbg_write_level_gated.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_prefetch_foreground.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_prefetch_jobs.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_prefetch_private_reads.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_prefetch_progress.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_prefetch_worker_entry.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_prefetch_worker_failure.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_read_progress.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_repair_debt.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_rollover_recovery.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_row_cuts.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_scope.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_sealing.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_set_aside_rows.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_short_write.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_sql.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_sql_literal_controls.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_sql_native_write.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_sql_write_compensation.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal/test_tail.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_append_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_clean_held.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_copy_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_day_change_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_day_change_walk.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_document_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_fire_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_foreign_purge.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_foreign_stages.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_history_receipts.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_home_lists.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_ingest_leftovers.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_ingest_limits.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_job_answers.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_job_state.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_left_copies.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_limits.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_owner_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_purge_answers.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_purge_damaged.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_purge_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_purge_files.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_purge_foreign_damaged.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_purge_rows.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_purge_rule.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_purge_steps.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_purge_torn.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_purge_words.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_receipt_ends.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_recovery_refusals.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_refusal_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_request_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_scheduler_refusals.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_stage_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_state_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_stop_refusals.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_timestamp_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_today_log_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_unit_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_window_doubt.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/journal_edges/test_worker_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_and_locale_honesty.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_apps_editor.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_apps_owned_gui.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_apps_refresh_retry.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_cached_ready.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_cancel_retry.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_clear_cache_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_delivery_midnight.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_delivery_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_delivery_sequence.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_delta_lifecycle.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_edge_sidecar.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_file_urls.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_full_retry_cadence.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_historical_json.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_history_seed.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_manifest_json.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_master_live.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_message_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_native_sender_identity.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_native_start_cancel.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_native_worker_exit.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_navigation_visibility_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_next_driver_ingest.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_preferences_global_barrier.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_prefetch_history_presence.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_prefetch_orphans.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_range_date_types.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_range_json_equivalence.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_range_json_failure.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_reader_image_reset.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_rebuild_snapshots.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_retry_outcomes.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_seed_header.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_shortcut_named_key.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_sqlite_fixture_cleanup.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_store_edge.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_store_isolation.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_store_projection.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_store_publication.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_system_manifest.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_terminal_exception_cleanup.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_warm_admission.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_warm_after_exhaustion.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_warm_ingest_recovery.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_warm_reload_recovery.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_warm_sidecar.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_warm_store_recovery.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_warm_terminal_budget.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_warm_terminal_claim_reentry.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/metrics/test_widget_menu_parity.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/perf/test_latency_records.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/perf/test_phase_summary.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/perf/test_segment_nesting.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/perf/test_short_segments.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_backup_refresh.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_backup_rules.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_cipher_refusals.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_cipher_words.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_filtered_windows.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_held_transfer_file.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_ledger_answers.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_ledger_check.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_ledger_conversion.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_ledger_lifecycle.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_ledger_pass.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_ledger_resume.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_ledger_statements.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_ledger_steps.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_released_files_update.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_roi_transactions.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_text_cipher.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_text_migration.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_text_migration_check.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_token_encoding.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_transfer.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_transfer_bytes.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_transfer_folder_name.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_transfer_refusals.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_transfer_steps.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_trigger_roi.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_trigger_steps.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_vault.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_vault_codec.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_vault_files.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_vault_keeper.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_vault_losses.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_vault_recovery.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_vault_states.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy/test_vault_steps.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy_edges/test_collection_choice.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy_edges/test_collection_default.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy_edges/test_filter_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy_edges/test_journal_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy_edges/test_journal_steps.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy_edges/test_ledger_check_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy_edges/test_ledger_pauses.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy_edges/test_odd_bytes.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy_edges/test_stale_answers.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy_edges/test_transfer_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/privacy_edges/test_vault_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_cache_attach.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_cache_files.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_cache_save.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_encrypted_rebuild.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_event_replay.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_event_rollups.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_foreground_snapshot.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_hotstring_usage.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_append_compensation.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_cache_admission.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_cache_copy_failure.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_cache_date_scope.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_cache_encryption.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_cache_failed_refresh.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_cache_fixture.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_cache_offsets.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_cache_open_failure.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_cache_publication_order.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_cache_rejection_identity.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_cache_save_cadence.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_cache_sql_read_failure.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_cache_stages.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_cache_timings.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_candidate_live_retry.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_category_order.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_clear_failure.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_closed_comment_refresh.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_cold_projection_failure.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_consumed_ledger_identity.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_durable_cache.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_executed_rounds.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_ledger_chunk_boundary.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_ledger_listing_failure.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_ledger_read_refusal.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_live_drain_failure.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_manifest_switches_to.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_multi_ledger_retry.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_newest_first_rebuild.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_overlay_refresh.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_projection_cursor_int64.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_projection_late_page_failure.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_projection_page_work.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_projection_paging.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_projection_sql_failure.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_rebuild_publication.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_replay_scope.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_resident_refresh.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_sql_operational_retry.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_stream_writer_interleaving.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_trusted_frames.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_utc_offset_migration.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_utc_offset_rows.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_klr_worker_memory_bound.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_ledger_catalog.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_ledger_frames.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_ledger_reading.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_manifest_cells.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_manifest_contract.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_manifest_encoding.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_manifest_sources.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_ngram_projection.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_ngram_sources.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_partial_read.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_purge_damaged_rows.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_query_catalogue.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_reader.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_reader_build.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_reader_ownership.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_rebuild_checkpoint.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_rebuild_rounds.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_rebuild_steps.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_refresh_plan.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_replay_scope.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_sql_fail_loud.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_store_schema.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_studio_ngrams.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_typing_counts.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_usage_counter.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader/test_zone_offsets.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_build_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_cache_answers.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_cache_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_cold_build.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_file_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_first_steps.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_frame_reads.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_image_upgrade.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_ledger_refusals.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_ledger_rewritten_in_place.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_ledger_stream.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_ledger_tails.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_listing_answers.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_manifest_answers.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_manifest_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_manifest_no_store.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_ngram_answers.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_ngram_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_rebuild_answers.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_rebuild_ends.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_replaced_ledger.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_replay_answers.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_typing_pages.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_upgrade_failure.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_usage_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/reader_edges/test_warm_build.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/system/test_network_transitions.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/system/test_observed_states.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/system/test_session_spans.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/system/test_shutdown_lease.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/system/test_shutdown_timers.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/system/test_system_answers.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/system/test_system_owner_boundaries.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/system/test_topology_changes.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/system/test_virtual_desktop.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/system/test_watcher_limits.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/system/test_window_topology.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_accuracy_projection_contract.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_app_pair_projection_contract.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_arrival_fifo.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_case_projection_contract.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_context_nonempty_prepare_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_context_roi_stale_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_corpus_app_category_store.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_fire_publication_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_full_id_recovery.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_idle_activity_publication_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_json_roundtrip.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_llm_accepted_metrics.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_migration_literal_values.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_native64_clock.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_session_close_retry.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_session_privacy_transaction.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_shortcut_projection.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_switch_destination_privacy_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_today_fh_flush.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_torn_ledger_tail.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_unicode_projection_contract.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_walker.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_word_projection_contract.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/test_wts_registration.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view/test_background_warmup.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view/test_dashboard_opening.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view/test_first_paint.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view/test_host_lifecycle.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view/test_ingest_notices.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view/test_page_delivery.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view/test_page_messages.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view/test_page_ranges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view/test_rebuild_display.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view_edges/test_page_budgets.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view_edges/test_page_interruptions.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view_edges/test_page_limits.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view_edges/test_page_receivers.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view_edges/test_page_steps.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view_edges/test_page_successors.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view_edges/test_reset_retry.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view_edges/test_untold_pages.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/view_edges/test_window_lookup.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/walker/test_character_counts.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/walker/test_history_limit.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/walker/test_row_shape.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/walker/test_typing_chain.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/walker/test_typing_counters.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/walker/test_walker_batch.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/walker/test_walker_edges.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/walker/test_walker_events.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/engine/walker/test_walker_sql.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_menu_steps.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_metrics_commands.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_metrics_menu.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_metrics_row_turns.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_vault_dialogs.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_vault_rows.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_vault_rows_transfer.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_widget_burst_rules.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_widget_canon.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_widget_canon_load.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_widget_config_store.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_widget_display.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_widget_drawing.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_widget_gdip.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_widget_hidden_tick.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_widget_kept_choices.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_widget_moments.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_widget_put_back.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_widget_samples.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_widget_steps.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_widget_surfaces.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_wpm_calc_sample_future_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_wpm_canon.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_wpm_color_resolution.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_wpm_config_types.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_wpm_drag_admission.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_wpm_edit_placement.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_wpm_empty_source_hold_owner.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_wpm_gdiplus_ownership.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_wpm_graph_native_reentry.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_wpm_position_receiving.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_wpm_produced_text.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_wpm_region_target.ahk
#Include ../../../../../../packages/services/metrics/tests/windows/unit/ui/test_wpm_tick_rollover_owner.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/adapters/test_screen_brightness.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/adapters/test_screen_brightness_completion_deadline.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/adapters/test_uia_selection_native64_owner.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/adapters/test_uia_selection_worker_deadline.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/capsword/test_caps_word_auto_off_policy.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/capsword/test_capsword_auto_off.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/capsword/test_capsword_auto_off_ownership.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/capsword/test_capsword_state.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/capsword/test_capsword_touch.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/desktop/test_backlight_owner.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/desktop/test_backlight_policy.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/desktop/test_pointer_bounds.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/desktop/test_pointer_refused_calls.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/desktop/test_workflow_cost_and_escape.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/desktop/test_workflow_failed_start.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/desktop/test_workflow_method_answers.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/desktop/test_workflow_model_false_images.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/desktop/test_workflow_model_refusals.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/desktop/test_workflow_owner_reports.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/desktop/test_workflow_run_state.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/desktop/test_workflow_runner_cancel.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/desktop/test_workflow_screen_replies.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/desktop/test_workflow_store_refusals.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_release_chord.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_capture_release.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_corpus.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_engine_edges.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_grammar_refusals.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_listing.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_listing_rows.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_modifier_watch.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_pointer_once.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_runtime_capture.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_runtime_decisions.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_runtime_edges.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_runtime_lifecycle.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_runtime_options.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_runtime_resets.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_runtime_timers.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_scope_all_except.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_scoped_prefix.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/sequences/test_sequences_watch_pause.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/system_native/test_sysa3_apps.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/system_native/test_sysa3_edges.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/system_native/test_sysa3_files.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/system_native/test_sysa3_folder.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/system_native/test_sysa3_inputs.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/system_native/test_sysa3_power.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/system_native/test_sysa3_quit.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/system_native/test_sysa3_radio.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/system_native/test_sysa3_state.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/system_native/test_sysa3_windows.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/take_note/test_async_job.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/take_note/test_counted_nul.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/take_note/test_pause_during_lookup.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/take_note/test_takenote_delivery_custody.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/take_note/test_takenote_final_guards.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/take_note/test_takenote_job_ownership.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/take_note/test_takenote_native_adapter.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/take_note/test_takenote_native_document_owner.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/take_note/test_takenote_native_probe_decisions.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/take_note/test_takenote_native_refusals.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/take_note/test_takenote_pause_lifecycle_owner.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/take_note/test_takenote_request_admission.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/take_note/test_takenote_trailing_nul.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/take_note/test_takenote_window_closed.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_accented_shortcuts.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_auto_click_bounds_units.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_auto_click_coarse_units.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_auto_click_correlation_units.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_auto_click_images_units.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_auto_click_matcher.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_auto_click_owner_library.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_auto_click_owner_reports.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_auto_click_owner_session.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_auto_click_policy_units.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_auto_click_ports.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_auto_click_search_units.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_auto_click_session.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_auto_click_session_units.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_auto_click_unnamed_app.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_clipboard_history_paste.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_extension_results.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_gesture_action_behaviors_outcomes.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_gesture_action_routes_outcomes.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_gesture_chords_outcomes.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_gesture_ui_catalog_outcomes.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keep_awake_library_refusals.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keep_awake_library_window.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keep_awake_library_window_answers.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keep_awake_library_window_files.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keep_awake_library_window_images.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keep_awake_library_window_protocol.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keep_awake_presets.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keep_awake_presets_absent_index.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keep_awake_presets_edits.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keep_awake_presets_number_types.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keep_awake_presets_targets.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keep_awake_presets_validation.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keepawake_end_notice.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keepawake_pause_gate.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keepawake_restored_on_resume.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keepawake_session_parity.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keepawake_timer_owner.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keepawake_visible_cancellation.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_keyboard_slot_group_scope.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_menu_blocks.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_menu_groups_unique.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_ocr_capture.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_ocr_capture_outcomes.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_open_target_addresses.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_open_target_rules.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_open_target_vectors.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_paste_plain_wrap_outcomes.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_physical_binding_rules.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_physical_conflict_rules.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_physical_owner_rules.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_physical_press_altgr.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_physical_shortcut_delivery.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_physical_slots_model.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_program_admission.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_program_boundaries.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_program_guards.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_program_lifecycle.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_program_provider_edges.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_program_provider_metadata.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_program_provider_policy.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_program_provider_receipts.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_program_provider_refusals.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_program_provider_session.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_program_providers.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_program_retirement.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_restore_row.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_run_program_actions.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_run_program_actions_custody.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_selection_refused_inputs_outcomes.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_send_input_actions.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_shortcut_utils.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_shortcuts.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_speech_selection_outcomes.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_star_slot_policy_rules.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_text_case_vectors.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_text_target.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_text_target_mutated_word.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_text_target_rules.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_timed_pause_rules.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_user_action_early_refusals_outcomes.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_user_action_values_outcomes.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_user_command_codepage_outcomes.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_user_command_report_outcomes.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_user_command_start_outcomes.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_user_command_stop_outcomes.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_win_keepawake_fresh.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_win_keepawake_session.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_win_keepawake_session_keys.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_win_path_tools.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_win_search_action.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_wrap_pair_letter_case.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_wrap_pair_values.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_wrap_selection_action.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbol_add_dialog.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbols_before_init.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbols_catalogue.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbols_changes.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbols_default_off.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbols_global_transaction.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbols_leftovers.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbols_publication.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbols_save.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbols_single_symbol.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbols_source.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbols_unreadable_blocks_save.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_editor_host.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_editor_host_answers.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_editor_host_closed_binding.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_editor_host_find.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_editor_host_messages.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_editor_host_unread_import.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_editor_host_window.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_effects_clipboard_busy.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_effects_delays.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_effects_empty_app.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_effects_exact.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_effects_owner.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_effects_performer.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_effects_ports.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_effects_shell.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_effects_vision.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_interpreter.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_model.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_runner.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_runner_fired_deadline.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/engine/workflows/test_screen.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_action_picker_admission.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_action_picker_arguments.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_action_picker_confirm.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_action_picker_custody.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_action_picker_custody_guards.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_action_picker_messages.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_action_picker_open.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_action_picker_page.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_action_picker_payload.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_action_picker_payload_choices.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_action_picker_picks.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_action_picker_reentry.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_action_picker_reopen.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_action_picker_reset.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_action_picker_slot.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_action_picker_slot_typeface.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_action_picker_teardown.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_menu_shortcuts_dialog.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_menu_shortcuts_extensions.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_menu_shortcuts_groups.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_menu_shortcuts_prompt.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_menu_shortcuts_rows.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_menu_shortcuts_scope.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_menu_shortcuts_wrap.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_sequences_editor.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_sequences_editor_boundaries.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_sequences_editor_messages.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_sequences_editor_picker.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_sequences_editor_state.ahk
#Include ../../../../../../packages/features/shortcuts/tests/windows/unit/ui/test_sequences_editor_window.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_about_menu_channel_rows.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_about_menu_version_row.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_action_admission.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_artifact_winhttp.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_asset_signature.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_asset_signature_refusals.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_asset_signature_transport.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_async_request_ends.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_async_request_owner.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_async_request_polls.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_async_request_transport.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_background_cadence.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_background_check.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_balloon_click_ownership.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_boot_suspension.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_build_labels.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_capture_files.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_capture_files_end.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_changelog_managed_json_utf8.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_changelog_network_resilience.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_changelog_request_epoch.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_changelog_subscribe_channel.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_channel_bundle.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_channel_change.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_channel_recovery.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_channel_registry.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_channel_registry_refusals.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_channel_reload.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_channel_selection.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_check_interval_change.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_check_interval_snap.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_check_only_fallback.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_check_schedule.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_check_session_vectors.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_config_backup_files.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_config_backup_rules.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_config_restore_custody.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_constants_single_source.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_curl_artifact.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_curl_capture.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_curl_capture_move_graph.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_curl_capture_namespace.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_download_completion.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_download_ends.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_download_failure.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_download_watch.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_install_admission.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_install_deadlines.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_install_interruptions.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_install_launch.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_install_phase_owner.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_install_phases.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_last_check_vectors.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_latest_async_json_utf8.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_latest_json_utf8.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_list_async_json_utf8.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_list_cache_stage_custody.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_managed_failure.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_managed_json_utf8.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_managed_transport.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_managed_transport_diagnostics.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_manual_check.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_manual_check_across_pause.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_menu_redraw_between_tests.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_minimum_system.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_network_document_url.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_offered_install.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_offline_update_check.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_pause_notices.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_pause_stops_checks.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_recovery_exit.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_recovery_handoff.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_recovery_inputs.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_release_addresses.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_release_answers.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_release_feed_reading.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_release_fetch.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_release_fetch_session.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_release_install.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_release_install_actions.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_release_install_refusals.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_release_list_budget.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_release_list_copy.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_release_list_reading.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_release_notes.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_release_offer.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_request_identity.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_request_pause.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_requests_across_pause.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_result_dialog_states.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_schedule_publication.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_schedule_refusals.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_schedule_vectors.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_self_update_handles.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_self_update_install.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_self_update_recovery.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_self_update_reports.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_self_update_schedule.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_staged_files.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_staged_files_debt.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_staging_transport.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_swap_cancellation.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_swap_cleanup.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_swap_exit.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_swap_handles.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_swap_held_files.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_swap_interruptions.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_swap_receiving.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_swap_recovery.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_swap_shutdown.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_swap_transaction.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_swap_worker_owner.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_transport_ownership.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_tray_root.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_update_across_pause.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_update_at_start.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_update_check_geometry_startup.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_update_prompt.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_update_prompt_layout.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_updater_core_ends.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_version_display_strips_build_metadata.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_version_label_vectors.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/engine/test_version_order.ahk
#Include ../../../../../../packages/services/updater/tests/windows/unit/test_global_config_admission.ahk
