--- tests/manifests/gestures.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, gestures
--- DESCRIPTION:
--- Test modules added for the gestures.
--- ==============================================================================

return {
	"tests.unit.gestures.engine.engine.test_combo_custody_emitting",
	"tests.unit.gestures.engine.engine.test_combo_keymap_emitting",
	"tests.unit.gestures.adapters.actions.test_workspace_switcher_answers",
	"tests.unit.gestures.adapters.actions.test_workspace_switcher_reader",
	"tests.unit.gestures.engine.engine.test_running_capture",
	"tests.unit.gestures.engine.engine.test_running_owners",
	"tests.unit.gestures.engine.engine.test_reading_start",
	"tests.unit.gestures.engine.engine.test_reading_dispatch",
	"tests.unit.gestures.engine.engine.test_running_system",
	"tests.unit.gestures.engine.engine.test_running_commands",
	"tests.unit.gestures.engine.engine.test_running_surfaces",
}
