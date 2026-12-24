--- tests/manifests/layouts.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, layouts
--- DESCRIPTION:
--- Test modules added for keyboard layouts.
--- ==============================================================================

return {
	"tests.unit.layouts.adapters.test_input_source_group_worker",
	"tests.unit.layouts.adapters.test_input_source_group_worker_display",
	"tests.unit.layouts.adapters.test_x11_keymap_watch_worker",
	"tests.unit.layouts.adapters.xkb_source_probe.test_aliases",
	"tests.unit.layouts.adapters.xkb_source_probe.test_binding",
	"tests.unit.layouts.adapters.xkb_source_probe.test_construction",
	"tests.unit.layouts.adapters.xkb_source_probe.test_namespace",
	"tests.unit.layouts.adapters.xkb_source_probe.test_number_row",
	"tests.unit.layouts.adapters.xkb_source_probe.test_property_events",
	"tests.unit.layouts.adapters.xkb_source_probe.test_queue",
	"tests.unit.layouts.adapters.xkb_source_probe.test_receipts",
	"tests.unit.layouts.adapters.xkb_source_probe.test_receiving_capture",
	"tests.unit.layouts.adapters.xkb_source_probe.test_receiving_drive",
	"tests.unit.layouts.adapters.xkb_source_probe.test_receiving_map",
	"tests.unit.layouts.adapters.xkb_source_probe.test_receiving_wire",
	"tests.unit.layouts.engine.composer.test_keylayout_row_build",
	"tests.unit.layouts.engine.composer.test_keylayout_row_cells",
	"tests.unit.layouts.engine.composer.test_studio_store_settings",
	"tests.unit.layouts.engine.test_layout_utils",
}
