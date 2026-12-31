--- tests/manifests/area_lists.lua

--- ==============================================================================
--- MODULE: Linux Test Modules By Area
--- DESCRIPTION:
--- Joins the lists of this folder. One list per area lets several branches add
--- tests without meeting in one file.
--- ==============================================================================

local MODULES = {}
for _, area in ipairs({
	require("tests.manifests.actions_opening"),
	require("tests.manifests.ai"),
	require("tests.manifests.ai_common"),
	require("tests.manifests.clipboard"),
	require("tests.manifests.widgets"),
	require("tests.manifests.core"),
	require("tests.manifests.core_shared"),
	require("tests.manifests.core_text"),
	require("tests.manifests.diagnostics"),
	require("tests.manifests.gestures"),
	require("tests.manifests.hotstrings_common"),
	require("tests.manifests.hotstrings"),
	require("tests.manifests.keyboard"),
	require("tests.manifests.layouts"),
	require("tests.manifests.menu"),
	require("tests.manifests.metrics"),
	require("tests.manifests.platform"),
	require("tests.manifests.settings"),
	require("tests.manifests.shortcuts"),
	require("tests.manifests.shortcut_actions"),
	require("tests.manifests.updater"),
	require("tests.manifests.tap_hold"),
	require("tests.manifests.shortcuts_contracts"),
}) do
	for _, module_name in ipairs(area) do MODULES[#MODULES + 1] = module_name end
end

return MODULES
