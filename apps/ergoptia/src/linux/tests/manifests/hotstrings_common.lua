--- tests/manifests/hotstrings_common.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, shared hotstring engine
--- DESCRIPTION:
--- Test modules of the hotstring engine both Lua drivers share.
--- ==============================================================================

return {
	"tests.unit.hotstrings.engine.matcher.test_app_gate_scope",
	"tests.unit.hotstrings.engine.matcher.test_delay_and_plan_rules",
	"tests.unit.hotstrings.engine.matcher.test_longer_match",
	"tests.unit.hotstrings.engine.matcher.test_offered_rows",
	"tests.unit.hotstrings.engine.matcher.test_suffix_index",
}
