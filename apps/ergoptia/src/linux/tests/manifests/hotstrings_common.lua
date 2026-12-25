--- tests/manifests/hotstrings_common.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, shared hotstring engine
--- DESCRIPTION:
--- Test modules of the hotstring engine both Lua drivers share.
--- ==============================================================================

return {
	"tests.unit.hotstrings.engine.dynamic.typography.test_typography_text",
	"tests.unit.hotstrings.engine.dynamic.typography.test_typography_code",
	"tests.unit.hotstrings.engine.dynamic.typography.test_typography_rules",
	"tests.unit.hotstrings.engine.dynamic.typography.test_typography_engine",
	"tests.unit.hotstrings.engine.dynamic.typography.test_typography_layer",
	"tests.unit.hotstrings.engine.dynamic.personal_info.test_personal_tag_names",
	"tests.unit.hotstrings.engine.dynamic.personal_info.test_personal_mask",
	"tests.unit.hotstrings.engine.dynamic.user_code.test_menu_publication",
	"tests.unit.hotstrings.engine.dynamic.user_code.test_user_scope",
	"tests.unit.hotstrings.engine.dynamic.user_code.test_user_source",
	"tests.unit.hotstrings.engine.dynamic.user_code.test_user_rule_validation",
	"tests.unit.hotstrings.engine.dynamic.user_code.test_user_rule_execution",
	"tests.unit.hotstrings.engine.dynamic.user_code.test_user_rule_retention",
	"tests.unit.hotstrings.engine.dynamic.user_code.test_user_rule_snapshot",
	"tests.unit.hotstrings.engine.dynamic.user_code.test_user_driver_lifecycle",
	"tests.unit.hotstrings.engine.dynamic.user_code.test_user_driver_scope",
	"tests.unit.hotstrings.engine.dynamic.user_code.test_user_driver_interleaving",
	"tests.unit.hotstrings.engine.dynamic.rules_engine.test_rules_engine_prefixes",
	"tests.unit.hotstrings.engine.dynamic.rules_engine.test_rules_engine_matching",
	"tests.unit.hotstrings.engine.dynamic.rules_engine.test_rules_engine_dates",
	"tests.unit.hotstrings.engine.matcher.test_app_gate_scope",
	"tests.unit.hotstrings.engine.matcher.test_collision_and_sentence",
	"tests.unit.hotstrings.engine.matcher.test_delay_and_plan_rules",
	"tests.unit.hotstrings.engine.matcher.test_longer_match",
	"tests.unit.hotstrings.engine.matcher.test_offered_rows",
	"tests.unit.hotstrings.engine.matcher.test_suffix_index",
	"tests.unit.hotstrings.engine.template.test_admission",
	"tests.unit.hotstrings.engine.template.test_argument_bounds",
	"tests.unit.hotstrings.engine.template.test_calculation_and_numbers",
	"tests.unit.hotstrings.engine.template.test_calendar",
	"tests.unit.hotstrings.engine.template.test_date_formats",
	"tests.unit.hotstrings.engine.template.test_documents_and_lines",
	"tests.unit.hotstrings.engine.template.test_french_typography",
	"tests.unit.hotstrings.engine.template.test_letters_and_words",
	"tests.unit.hotstrings.engine.template.test_parse_structure",
	"tests.unit.hotstrings.engine.template.test_regex_subset",
	"tests.unit.hotstrings.engine.template.test_render_bounds",
	"tests.unit.hotstrings.engine.template.test_text_primitives",
	"tests.unit.hotstrings.engine.reminder.test_reminder_layer",
}
