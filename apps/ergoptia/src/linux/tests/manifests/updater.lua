--- tests/manifests/updater.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, updater
--- DESCRIPTION:
--- Test modules added for the updater.
--- ==============================================================================

return {
	"tests.unit.updater.engine.vectors.test_registry_admission",
	"tests.unit.updater.engine.check.test_check_answer_edges",
	"tests.unit.updater.engine.check.test_check_session_edges",
	"tests.unit.updater.engine.check.test_release_reading",
	"tests.unit.updater.engine.check.test_schedule_edges",
	"tests.unit.updater.engine.check.test_manager_background",
	"tests.unit.updater.engine.check.test_manager_check",
	"tests.unit.updater.engine.check.test_manager_native_download",
	"tests.unit.updater.engine.check.test_manager_native_install",
	"tests.unit.updater.engine.check.test_manager_release_feed",
	"tests.unit.updater.engine.check.test_manager_release_offer",
	"tests.unit.updater.engine.check.test_manager_release_pages",
	"tests.unit.updater.engine.check.test_manager_requests",
	"tests.unit.updater.engine.check.test_manager_settings",
	"tests.unit.updater.engine.check.test_manager_appimage_flow",
	"tests.unit.updater.engine.check.test_manager_fetch_reentry",
	"tests.unit.updater.engine.check.test_manager_native_receipts",
	"tests.unit.updater.engine.check.test_manager_path_install",
	"tests.unit.updater.engine.check.test_manager_check_record",
	"tests.unit.updater.engine.check.test_manager_public",
	"tests.unit.updater.engine.check.test_manager_withheld",
	"tests.unit.updater.engine.check.test_check_wording",
	"tests.unit.updater.engine.install.test_appimage_update_edges",
	"tests.unit.updater.engine.install.test_boot_ready_token",
	"tests.unit.updater.engine.install.test_budgets",
	"tests.unit.updater.engine.install.test_ownership_metadata",
	"tests.unit.updater.engine.install.test_ownership_receipt",
	"tests.unit.updater.engine.check.test_version_identity",
	"tests.unit.updater.engine.install.test_restarter_edges",
	"tests.unit.updater.engine.install.test_release_install_steps",
	"tests.unit.updater.engine.install.test_release_install_owners",
	"tests.unit.updater.engine.install.test_release_install_actions",
	"tests.unit.updater.engine.install.test_config_backup_ports",
	"tests.unit.updater.engine.install.test_config_backup_rules",
	"tests.unit.updater.engine.install.test_config_backup_snapshot",
	"tests.unit.updater.engine.install.test_config_backup_restore",
	"tests.unit.updater.engine.installer.test_install_transaction",
	"tests.unit.updater.engine.installer.test_install_admission",
	"tests.unit.updater.engine.installer.test_install_resolve",
	"tests.unit.updater.engine.installer.test_install_listing",
	"tests.unit.updater.engine.installer.test_install_operations",
	"tests.unit.updater.engine.installer.test_install_disk",
	"tests.unit.updater.engine.install.test_signature_refusals",
	"tests.unit.updater.engine.vectors.test_release_decisions",
}
