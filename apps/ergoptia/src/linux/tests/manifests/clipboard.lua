--- tests/manifests/clipboard.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, clipboard history
--- DESCRIPTION:
--- Test modules of the history of copies.
--- ==============================================================================

return {
	"tests.unit.clipboard.engine.test_clipboard_history",
	"tests.unit.clipboard.engine.test_clipboard_settings",
	"tests.unit.clipboard.engine.test_recorder",
	"tests.unit.clipboard.adapters.test_history_storage",
	"tests.unit.clipboard.adapters.test_history_storage_refusals",
	"tests.unit.clipboard.adapters.test_own_use_hooks",
	"tests.unit.clipboard.adapters.test_selection_watch",
	"tests.unit.clipboard.adapters.test_selection_watch_worker",
	"tests.unit.clipboard.engine.test_history_owner",
	"tests.unit.clipboard.ui.test_history_window",
	"tests.unit.clipboard.ui.test_history_menu",
}
