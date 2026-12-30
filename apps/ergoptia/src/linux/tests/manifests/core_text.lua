--- tests/manifests/core_text.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, core text
--- DESCRIPTION:
--- Test modules added for the shared text core.
--- ==============================================================================

return {
	"tests.unit.core.text.test_toml_save_safety",
	"tests.unit.core.text.test_text_module_contracts",
	"tests.unit.core.text.test_text_utils_contracts",
	"tests.unit.core.text.toml.test_toml_array_owned_contracts",
	"tests.unit.core.text.toml.test_toml_batch_contracts",
	"tests.unit.core.text.toml.test_toml_cleanup_roots_contracts",
	"tests.unit.core.text.toml.test_toml_broken_lines_contracts",
	"tests.unit.core.text.toml.test_toml_codec_contracts",
	"tests.unit.core.text.toml.test_toml_integer_range",
	"tests.unit.core.text.toml.test_toml_leaf_rows_contracts",
	"tests.unit.core.text.toml.test_toml_reader_contracts",
	"tests.unit.core.text.toml.test_toml_record_list_contracts",
	"tests.unit.core.text.toml.test_toml_record_scanner_contracts",
	"tests.unit.core.text.toml.test_toml_source_contracts",
	"tests.unit.core.text.toml.test_toml_writer_contracts",
}
