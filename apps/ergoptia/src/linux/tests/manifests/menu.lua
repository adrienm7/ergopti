--- tests/manifests/menu.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, menu
--- DESCRIPTION:
--- Test modules added for the menu and the tray. test_manifest.lua joins them after its own.
--- ==============================================================================

return {
	"tests.unit.menu.renderer.test_renderer_malformed_entry",
	"tests.unit.menu.renderer.test_native_caption_parent",
	"tests.unit.platform.system.test_tray_host_untyped_owner",
}
