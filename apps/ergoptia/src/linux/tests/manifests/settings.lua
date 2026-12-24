--- tests/manifests/settings.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, settings
--- DESCRIPTION:
--- Test modules added for settings, onboarding, the dictionary and the apps.
--- ==============================================================================

return {
	"tests.unit.apps.test_bundled_apps_write_close",
	"tests.unit.apps.test_cloner_chmod_reason",
	"tests.unit.apps.test_cloner_write_close",
	"tests.unit.core.i18n.test_catalogue_missing_layer",
	"tests.unit.core.text.test_record_list_last_table",
	"tests.unit.dictionary.test_dictionary_layer_stale_load",
	"tests.unit.onboarding.test_publication_refusal_detail",
	"tests.unit.settings.migration.test_legacy_folder_followers",
	"tests.unit.settings.migration.test_legacy_folder_rollback",
	"tests.unit.settings.migration.test_migrate_rebuild_map_comments",
	"tests.unit.settings.migration.test_migrate_variant_unrelated_records",
	"tests.unit.settings.migration.test_unused_keys_emptied_bom",
	"tests.unit.settings.migration.test_unused_keys_implied_parent",
	"tests.unit.settings.migration.test_unused_keys_root_and_array",
}
