--- tests/manifests/platform.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, platform
--- DESCRIPTION:
--- Test modules added for platform adapters.
--- ==============================================================================

return {
	"tests.unit.platform.focus.test_application_notifier_core_behaviour_contract",
	"tests.unit.platform.input.keycodes.test_core_behaviour_contract",
	"tests.unit.platform.input.keycodes.test_evdev_abs_behaviour_contract",
	"tests.unit.platform.input.keycodes.test_evdev_behaviour_contract",
	"tests.unit.platform.input.keycodes.test_key_names_behaviour_contract",
	"tests.unit.platform.input.keycodes.test_key_names_data_behaviour_contract",
	"tests.unit.platform.input.test_modifier_custody_behaviour_contract",
	"tests.unit.platform.input.test_modifier_custody_channel_behaviour_contract",
	"tests.unit.platform.input.test_send_input_behaviour_contract",
}
