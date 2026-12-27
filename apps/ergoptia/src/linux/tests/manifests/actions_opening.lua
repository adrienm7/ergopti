--- tests/manifests/actions_opening.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, actions that open things
--- DESCRIPTION:
--- Test modules of the selection opener and of the user command actions.
--- ==============================================================================

return {
	"tests.unit.gestures.engine.actions.test_background_commands_refusals",
	"tests.unit.gestures.engine.actions.test_background_commands_receipts",
	"tests.unit.gestures.engine.actions.test_user_actions_limits",
	"tests.unit.gestures.engine.actions.test_user_actions_openers",
	"tests.unit.gestures.engine.actions.test_user_actions_settlement",
	"tests.unit.shortcuts.actions.test_open_selection_boundaries",
	"tests.unit.shortcuts.actions.test_open_target_addresses",
	"tests.unit.shortcuts.actions.test_open_target_wrapping",
	"tests.unit.shortcuts.actions.test_user_action_parameter_limits",
}
