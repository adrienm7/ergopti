--- _shared/tests/lua/diagnostics/healthcheck_share/fixture.lua

--- ==============================================================================
--- MODULE: Diagnostic Sharing Fixture
--- DESCRIPTION:
--- The small schema, its projection and its error fact rules, whose English
--- labels are the keys themselves.
--- ==============================================================================

local FACTS = { recent_error_facts = {
	owner_prefix = "Own ", failure_marker = " failed: ",
	rules = {
		{ code = "exit", prefix = "exit (", suffix = ")", field = "exit_code", minimum = -5, maximum = 10 },
		{ code = "pong", prefix = "pong ", suffix = "", field = "sequence", minimum = 1, maximum = 9 },
		{ code = "ready", literal = "no ready" },
		{ code = "import", message_prefix = "Import broke ", number_marker = "(exit=", prefix = "(exit=", suffix = ",",
			field = "exit_code", minimum = 0, maximum = 99 },
		{ message_prefix = "[diag] code=", codes = { "lgi", "webkit" } },
	},
} }

local PROJECTION = { kind = "object", fields = {
	schema_version = { kind = "integer" },
	driver = { kind = "enum", values = { "windows", "macos", "linux" } },
	generated_at = { kind = "utc" }, detailed = { kind = "boolean" }, extensive = { kind = "boolean" },
	day_log_attachment = { kind = "object", fields = { included = { kind = "boolean" }, bytes = { kind = "integer" },
		lines = { kind = "integer" } } },
	retired_probes = { kind = "array", item = { kind = "object", fields = {} } },
	probes = { kind = "object", fields = {
		beta = { kind = "object", fields = { state = { kind = "enum", values = { "ok", "error" } },
			detail = { kind = "enum", values = { "why" } }, cleanup = { kind = "enum", values = { "settled", "pending" } },
			native_status = { kind = "integer" }, ms = { kind = "number" } } },
		configuration = { kind = "object", fields = { state = { kind = "enum", values = { "ok", "pending" } } } },
		alpha = { kind = "object", fields = { state = { kind = "enum", values = { "ok" } },
			cleanup = { kind = "enum", values = { "settled" } } } },
	} },
	page_check_observations = { kind = "object", fields = { results = { kind = "object", fields = {
		p2 = { kind = "object", fields = { state = { kind = "enum", values = { "ok" } }, ms = { kind = "number" } } },
		p1 = { kind = "object", fields = { state = { kind = "enum", values = { "not_run" } },
			reason = { kind = "enum", values = { "opt_in_required" } } } },
	} } } },
	sections = { kind = "object", fields = {
		versions = { kind = "object", fields = { ergopti_version = { kind = "version" }, commit = { kind = "commit" } } },
		system = { kind = "object", fields = { os = { kind = "platform_name", families = { "Arch Linux" } },
			desktop = { kind = "enum", values = { "kde" } }, display_server = { kind = "enum", values = { "wayland", "x11", "unknown" } },
			free = { kind = "number" }, cpu = { kind = "number" }, up = { kind = "number" }, lag = { kind = "number" },
			admin = { kind = "boolean" }, flag = { kind = "number" }, plain = { kind = "number" }, win = { kind = "number" } } },
		hardware = { kind = "object", fields = { arch = { kind = "enum", values = { "x86_64", "unknown" } } } },
		issues = { kind = "object", fields = { warn_count = { kind = "number" },
			recent_error_facts = { kind = "object", fields = {} } } },
		developer = { kind = "object", fields = { detailed_log = { kind = "boolean" } } },
		permissions = { kind = "object", fields = { items = { kind = "array", item = { kind = "object", fields = {
			id = { kind = "enum", values = { "uinput" } }, state = { kind = "enum", values = { "granted" } } } } } } },
		configuration_files = { kind = "object", fields = { items = { kind = "array", item = { kind = "object", fields = {
			id = { kind = "enum", values = { "config" } }, state = { kind = "enum", values = { "ok" } } } } } } },
		configuration = { kind = "object", fields = { items = { kind = "array", item = { kind = "setting_row" } } } },
	} },
} }

local function make_schema()
	return {
		share_policy = { version = 1, projection = PROJECTION, notice_key = "N", truncated_note_key = "T",
			full_report_cut_note_key = "C",
			report_order = { "issues", "checks", "permissions", "configuration_files", "system", "report", "configuration" } },
		report = { name_prefix = "rep-", name_suffix = ".md" },
		recent_error_facts = FACTS.recent_error_facts,
		export_strings = setmetatable({}, { __index = function(_, key) return "<" .. key .. ">" end }),
		sections = {
			{ id = "issues", fields = { { id = "warn_count", type = "count" } } },
			{ id = "system", fields = {
				{ id = "os" }, { id = "free", type = "bytes" }, { id = "cpu", type = "percent" }, { id = "up", type = "seconds" },
				{ id = "lag", type = "ms" }, { id = "admin" }, { id = "flag", type = "bool" }, { id = "plain", type = "count" },
				{ id = "win", platforms = { "windows" } },
			} },
		},
	}
end

return { FACTS = FACTS, PROJECTION = PROJECTION, make_schema = make_schema }
