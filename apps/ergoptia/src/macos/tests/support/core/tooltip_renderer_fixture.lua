--- tests/support/core/tooltip_renderer_fixture.lua

--- ==============================================================================
--- MODULE: Tooltip Renderer Fixture
--- DESCRIPTION:
--- Owns renderer construction, diagnostics and native state across each scenario.
--- ==============================================================================

local helpers = require("tests.helpers")
local M = {}
local OWNERS = {
	"core.lifecycle.engine.compat.utf8",
	"core.fs.adapters.json_codec",
	"core.logger.engine.logger", "core.i18n.engine.i18n", "core.fs.engine.paths", "core.text.engine.utils", "core.text.engine.utils_core",
	"core.text.engine.toml.reader", "core.text.engine.toml_codec.reader", "core.text.engine.toml_codec.basic_string", "core.text.engine.toml_codec.bom",
	"core.text.engine.toml_codec.damaged_line", "core.text.engine.toml_codec.key_path", "core.text.engine.toml_codec.record_scanner",
	-- The real TOML reader opens its source through this shared owner.
	"core.text.engine.toml_codec.source_open",
	-- The record scanner memoizes one text's scans through this owner.
	"core.text.engine.toml_codec.source_memo",
	-- The real logger records its phase counters into this owner.
	"metrics.engine.perf.phase_stats",
	-- Its clock, and the shared rule for a finite number that the clock applies.
	"core.text.engine.number_policy",
	-- The phase counters' bookkeeping, shared with the Linux driver.
	"metrics.engine.perf.phase_stats_core",
	-- The renderer configuration and the paths walk split paths through this pure owner.
	"core.fs.engine.native_path",
	-- The renderer asks it which applications answer Accessibility; it
	-- captures hs at require time, so each scenario loads it afresh.
	"onboarding.adapters.accessibility_permission",
	-- The renderer reads the display settings and announces through VoiceOver.
	"core.ui.adapters.system_accessibility",
	"core.network.engine.vscode_bridge", "core.ui.engine.tooltip.layout", "core.ui.engine.tooltip.llm_line", "core.ui.engine.tooltip.tint", "core.ui.ui.tooltip.config",
	-- The configuration reads its constants through this shared accessor.
	"core.ui.engine.tooltip.constant_keys", "core.ui.ui.tooltip.renderer",
	-- The configuration names the shortcut column's modifiers through the key
	-- name table, which it loads with its data and sorting helper.
	"platform.input.keycodes.key_names", "platform.input.keycodes.key_names_data", "core.text.engine.table_util",
	-- The configuration resolves tint colors through the shared CSS hex parser.
	"core.ui.engine.color_hex",
	-- The renderer validates each row's category glyph through the shared owner.
	"hotstrings.engine.category_glyph",
	-- The caret cascade, which remembers the source each application answered,
	-- its shared geometry and the web-content accessibility switch, which
	-- remembers the applications it asked.
	"core.ui.adapters.ax_caret", "core.ui.engine.tooltip.caret", "core.ui.adapters.ax_web_accessibility",
	-- What a visible tooltip follows the caret with: its owner and the observer.
	"core.ui.ui.tooltip.caret_follow", "core.ui.adapters.ax_caret_observer",
	-- The caret memory reads its lifetime from the timing registry.
	"core.timing.engine.timings", "core.timing.engine.timings_core",
	-- text_utils builds its case tables from this generated data at require time.
	"core.text.engine.unicode_case.data",
}

--- Loads a fresh production renderer with an observable file-logger surface.
--- @return table renderer Fresh renderer module.
--- @return table errors Captured ERROR messages.
function M.load()
	local errors = {}
	local logger = helpers.make_logger_stub()
	logger.error = function(_log, fmt, ...)
		local ok, message = pcall(string.format, tostring(fmt), ...)
		errors[#errors + 1] = ok and message or tostring(fmt)
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.ui.ui.tooltip.config"] = nil
	package.loaded["core.text.engine.toml_codec.reader"] = nil
	package.loaded["core.text.engine.toml.reader"] = nil
	package.loaded["onboarding.adapters.accessibility_permission"] = nil
	-- The system settings and VoiceOver are tested on their own
	-- (test_system_accessibility.lua); a renderer scenario draws as if all
	-- were off and never loads the process runner they speak through.
	package.loaded["core.ui.adapters.system_accessibility"] = {
		wants_opaque = function() return false end,
		announce = function() return false end,
		forget_announcement = function() end,
	}
	return helpers.load_with_stubs("core.ui.ui.tooltip.renderer"), errors
end

--- Registers a complete renderer scenario with exact predecessor restoration.
--- @param name string Scenario label.
--- @param callback function Scenario construction and assertions.
function M.it(name, callback)
	helpers.it(name, function()
		return helpers.with_stub_scope(OWNERS, callback)
	end)
end

return M
