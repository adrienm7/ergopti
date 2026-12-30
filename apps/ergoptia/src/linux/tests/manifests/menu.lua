--- tests/manifests/menu.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, menu
--- DESCRIPTION:
--- Test modules added for the menu and the tray.
--- ==============================================================================

return {
	"tests.unit.menu.renderer.test_renderer_malformed_entry",
	"tests.unit.menu.renderer.test_native_caption_parent",
	"tests.unit.platform.system.test_tray_host_untyped_owner",
	"tests.unit.menu.hotstrings.test_personal_file_missing_lifecycle",
	"tests.unit.menu.linux_menu_mut.test_menu_builder_mut",
	"tests.unit.menu.linux_menu_mut.test_menu_builder_part2_mut",
	"tests.unit.menu.linux_menu_mut.test_menu_command_mut",
	"tests.unit.menu.linux_menu_mut.test_menu_compose_row_mut",
	"tests.unit.menu.linux_menu_mut.test_menu_dialogs_mut",
	"tests.unit.menu.linux_menu_mut.test_menu_dialogs_part2_mut",
	"tests.unit.menu.linux_menu_mut.test_menu_engine_bindings_mut",
	"tests.unit.menu.linux_menu_mut.test_menu_profile_editor_request_mut",
	"tests.unit.menu.linux_menu_mut.test_menu_rebuild_owner_mut",
	"tests.unit.menu.linux_menu_mut.test_menu_rebuild_owner_part2_mut",
	"tests.unit.menu.linux_menu_mut.test_menu_status_rows_mut",
	"tests.unit.menu.linux_menu_mut.test_menu_top_rows_mut",
	"tests.unit.menu.linux_menu_mut.test_menu_uninstall_handoff_mut",
	"tests.unit.menu.renderer.test_renderer_mut_a_captions",
	"tests.unit.menu.renderer.test_renderer_mut_a_choices",
	"tests.unit.menu.renderer.test_renderer_mut_a_composition",
	"tests.unit.menu.renderer.test_renderer_mut_a_gates",
	"tests.unit.menu.renderer.test_renderer_mut_a_instance",
	"tests.unit.menu.renderer.test_renderer_mut_a_rows",
	"tests.unit.menu.renderer.test_renderer_mut_b_build",
	"tests.unit.menu.renderer.test_renderer_mut_b_parents",
	"tests.unit.menu.renderer.test_renderer_mut_b_readers",
	"tests.unit.menu.renderer.test_renderer_mut_b_templates",
	"tests.unit.menu.renderer.test_renderer_mut_b_trays",
	"tests.unit.menu.renderer.test_row_entries_mut",
	"tests.unit.menu.renderer.test_renderer_mut_row_entries",
	"tests.unit.menu.renderer.test_item_ref_mut_entries",
	"tests.unit.menu.renderer.test_renderer_surv_admission",
	"tests.unit.menu.renderer.test_renderer_surv_captions",
	"tests.unit.menu.renderer.test_renderer_surv_fold",
	"tests.unit.menu.structure.test_engine_refusals_mut",
	"tests.unit.menu.structure.test_demo_extension_menu",
	"tests.unit.platform.system.test_tray_host_check_wording_mut",
	"tests.unit.platform.system.test_tray_host_probe_calls_mut",
	"tests.unit.platform.system.test_tray_indicator_binding_calls_mut",
	"tests.unit.platform.system.test_tray_indicator_lifecycle_calls_mut",
	"tests.unit.platform.system.test_tray_indicator_rebuild_calls_mut",
	"tests.unit.platform.system.test_tray_indicator_tree_calls_mut",
	"tests.unit.platform.system.test_tray_menu_adapter_calls_mut",
}
