--- tests/manifests/core_shared.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, core shared
--- DESCRIPTION:
--- Test modules added for the core every driver shares, all but its text. test_manifest.lua joins them after its own.
--- ==============================================================================

return {
	"tests.unit.core.ui.test_cursor_window_policy",
	"tests.unit.core.ui.webview.test_document_lease_boundaries",
	"tests.unit.core.ui.webview.test_error_dialog_ports",
	"tests.unit.core.ui.webview.test_presentation_custody",
	"tests.unit.core.ui.webview.test_reading_preferences_values",
	"tests.unit.core.ui.webview.test_window_title_table",
}
