--- common/tests/lua/diagnostics/healthcheck_share/document_behaviour_contract.lua

--- ==============================================================================
--- TEST: Closed diagnostic sharing, the document
--- DESCRIPTION:
--- The snapshot identity, the exact readable report and the form fields.
--- ==============================================================================

local Share = require("diagnostics.engine.healthcheck.share")
local Json = require("core.text.engine.json")

-- Set by the entry point below, before any case is registered.
local helpers, make_schema

--- The readable report of a snapshot, without its title and notice.
local function report(snapshot, with_day_log)
	local document = Share.document(snapshot, make_schema(), "ignored", with_day_log)
	local app = require("core.text._generated.identifiers").app.display_name
	local head = "# " .. app .. " diagnostics\n\n<N>\n\n"
	helpers.assert_eq(document.fields.diagnostics:sub(1, #head), head)
	return document.fields.diagnostics:sub(#head + 1), document
end

--- Registers the "diagnostic sharing: snapshot identity and day log" cases.
local function describe_identity()
	helpers.describe("diagnostic sharing: snapshot identity and day log", function()
		helpers.it("refuses an unknown policy version or driver", function()
			for _, version in ipairs({ 2, 0 }) do
				local schema = make_schema()
				schema.share_policy.version = version
				helpers.assert_throws(function() Share.snapshot({ driver = "linux" }, schema) end)
			end
			helpers.assert_throws(function() Share.snapshot({ driver = "linux" }, {}) end)
			helpers.assert_throws(function() Share.snapshot({ driver = "bsd" }, make_schema()) end)
			helpers.assert_throws(function() Share.snapshot(nil, make_schema()) end)
			for _, driver in ipairs({ "windows", "macos", "linux" }) do
				helpers.assert_eq(Share.snapshot({ driver = driver }, make_schema()).driver, driver)
			end
		end)

		helpers.it("shares the day log record only when asked, and requires it then", function()
			local snapshot = { driver = "linux", day_log_attachment = { included = true, bytes = 5, lines = 2, path = "/p" } }
			helpers.assert_eq(Share.snapshot(snapshot, make_schema()).day_log_attachment, nil)
			helpers.assert_eq(Share.snapshot(snapshot, make_schema(), true).day_log_attachment,
				{ included = true, bytes = 5, lines = 2 })
			local err = helpers.assert_throws(function() Share.snapshot({ driver = "linux" }, make_schema(), true) end)
			helpers.assert_contains(tostring(err), "holds no record")
			helpers.assert_contains(report(snapshot, true),
				"<healthcheck.export.day_log>: <healthcheck.value.yes> (bytes=5, lines=2)")
		end)

		helpers.it("adds the error facts of the issues section and drops raw text", function()
			local safe = Share.snapshot({ driver = "linux", sections = { issues = {
				recent = { "Own w failed: no ready", "PRIVATE" }, recent_source = "ring", last_error = "PRIVATE" } } }, make_schema())
			helpers.assert_eq(safe.sections.issues.recent_error_facts.events[1], { entry_index = 1, code = "ready" })
			helpers.assert_eq(safe.sections.issues.last_error, nil)
			helpers.assert_eq(Share.snapshot({ driver = "linux", sections = {} }, make_schema()).sections.issues, nil)
		end)
	end)
end

--- Registers cases of "diagnostic sharing: readable report".
local function rendered_report_cases()
	helpers.it("renders every group in report order with units and facts", function()
		local body = report({ driver = "linux", schema_version = 2, generated_at = "2026-01-02T03:04:05Z",
			detailed = false, extensive = true, retired_probes = { {}, {} },
			probes = { beta = { state = "error", detail = "why", cleanup = "pending", native_status = 3, ms = 1.5 },
				alpha = { state = "ok", cleanup = "settled" }, configuration = { state = "ok" } },
			page_check_observations = { results = { p2 = { state = "ok", ms = 2 },
				p1 = { state = "not_run", reason = "opt_in_required" } } },
			sections = {
				system = { os = "Arch Linux", free = 1572864, cpu = 12.5, up = 30, lag = 1.256, admin = true, flag = 0,
					plain = 3.10, win = 4 },
				issues = { warn_count = 2, recent = { "Own w failed: exit (3)", "PRIVATE" }, recent_source = "errors_file" },
				developer = { detailed_log = false },
				permissions = { items = { { id = "uinput", state = "granted" } } },
				configuration_files = { items = { { id = "config", state = "ok" } } },
				configuration = { items = { { setting = "a", type = "text", value = "4" },
					{ setting = "b", type = "list", value = "2" }, { setting = "c", type = "number", value = "7" } } },
			},
		})
		helpers.assert_eq(body, table.concat({
			"## <healthcheck.section.issues>",
			"<healthcheck.field.warn_count>: 2",
			"<healthcheck.export.recent_errors_read>: 2 (<healthcheck.recent_source.errors_file>)",
			"<healthcheck.export.recognised_error>: exit (exit_code=3)",
			"<healthcheck.export.recent_errors_unrecognised>: 1",
			"<healthcheck.export.detailed_log_off>",
			"",
			"## <healthcheck.export.checks>",
			"```",
			"alpha: ok",
			"beta: error (detail=why, cleanup=pending, native_status=3, ms=1.5)",
			"configuration: ok",
			"page.p1: not_run (reason=opt_in_required)",
			"page.p2: ok (ms=2)",
			"retired_runs: 2",
			"```",
			"",
			"## <healthcheck.section.permissions>",
			"<healthcheck.permission.uinput>: granted",
			"",
			"## <healthcheck.section.configuration_files>",
			"<healthcheck.config_file.config>: <healthcheck.config_state.ok>",
			"",
			"## <healthcheck.section.system>",
			"<healthcheck.field.os>: Arch Linux",
			"<healthcheck.field.free>: 2 MB",
			"<healthcheck.field.cpu>: 12.5 %",
			"<healthcheck.field.up>: 30 s",
			"<healthcheck.field.lag>: 1.26 ms",
			"<healthcheck.field.admin>: <healthcheck.value.yes>",
			"<healthcheck.field.flag>: <healthcheck.value.no>",
			"<healthcheck.field.plain>: 3.1",
			"",
			"## <healthcheck.export.report>",
			"<healthcheck.export.driver>: Linux",
			"<healthcheck.export.generated>: 2026-01-02T03:04:05Z",
			"<healthcheck.export.schema>: 2",
			"<healthcheck.export.details>: <healthcheck.value.no>",
			"<healthcheck.export.extensive>: <healthcheck.value.yes>",
			"",
			"## <healthcheck.export.changed_settings>",
			"```",
			"a = 4 <healthcheck.export.characters>",
			"b = 2 <healthcheck.export.items>",
			"c = 7",
			"```",
			"",
		}, "\n"))
	end)
end

--- Registers cases of "diagnostic sharing: readable report".
local function report_state_cases()
	helpers.it("says unknown or none for settings, and unknown for an unread error source", function()
		local minimal = "## <healthcheck.export.report>\n<healthcheck.export.driver>: Linux\n\n"
		helpers.assert_eq(report({ driver = "linux" }),
			minimal .. "## <healthcheck.export.changed_settings>\n<healthcheck.value.none>\n")
		local pending = report({ driver = "linux", probes = { configuration = { state = "pending" } },
			sections = { configuration = { items = { { setting = "a", type = "text", value = "4" } } } } })
		helpers.assert_contains(pending, "## <healthcheck.export.changed_settings>\n<healthcheck.value.unknown>\n")
		helpers.assert_true(not pending:find("a = 4", 1, true))
		local unread = report({ driver = "linux", sections = { issues = {}, developer = { detailed_log = true } } })
		helpers.assert_contains(unread, "<healthcheck.export.recent_errors_read>: <healthcheck.value.unknown>")
		helpers.assert_true(not unread:find("detailed_log_off", 1, true))
		helpers.assert_true(not unread:find("unrecognised", 1, true))
		helpers.assert_true(not unread:find("retired_runs", 1, true))
		local clean = report({ driver = "linux", sections = { issues = { recent = {}, recent_source = "ring" } } })
		helpers.assert_contains(clean, ": 0 (<healthcheck.recent_source.ring>)")
		helpers.assert_true(not clean:find("unrecognised", 1, true))
	end)

	helpers.it("shows a Windows-only field on Windows", function()
		helpers.assert_contains(report({ driver = "windows", sections = { system = { win = 4 } } }),
			"<healthcheck.field.win>: 4")
	end)

	helpers.it("refuses a report order naming an unknown section, and a missing English string", function()
		local schema = make_schema()
		schema.share_policy.report_order = { "nowhere" }
		local err = helpers.assert_throws(function() Share.document({ driver = "linux" }, schema) end)
		helpers.assert_contains(tostring(err), "unknown section: nowhere")
		for _, case in ipairs({ { "N", "notice" }, { "T", "truncation note" }, { "C", "full report note" },
			{ "healthcheck.export.driver", "label unavailable: healthcheck.export.driver" } }) do
			schema = make_schema()
			schema.export_strings = setmetatable({ [case[1]] = "" }, getmetatable(schema.export_strings))
			err = helpers.assert_throws(function() Share.document({ driver = "linux" }, schema) end, case[1])
			helpers.assert_contains(tostring(err), case[2])
		end
	end)
end

--- Registers the "diagnostic sharing: readable report" cases.
local function describe_readable_report()
	helpers.describe("diagnostic sharing: readable report", function()
		rendered_report_cases()
		report_state_cases()
	end)
end

--- Registers the "diagnostic sharing: document fields" cases.
local function describe_document_fields()
	helpers.describe("diagnostic sharing: document fields", function()
		local function document(sections, driver, stamp)
			return Share.document({ driver = driver or "linux", sections = sections, generated_at = stamp }, make_schema())
		end

		helpers.it("names the file after the driver and time, and returns the notes", function()
			local got = document(nil, "linux", "2026-01-02T03:04:05.5Z")
			helpers.assert_eq(got.name, "rep-linux-2026-01-02T03_04_05.5Z.md")
			helpers.assert_eq(document(nil, "macos").name, "rep-macos-unknown.md")
			helpers.assert_eq(got.notes, { diagnostics = "<T>", full_report = "<C>" })
			helpers.assert_eq(got.fields.driver, "Linux")
			helpers.assert_eq(got.text, got.fields.diagnostics .. "\n```json\n" .. Json.encode(got.snapshot) .. "\n```\n")
		end)

		helpers.it("summarises the driver, version and commit", function()
			local got = document({ versions = { ergopti_version = "1.2.3", commit = "abcdef012 (build)" } })
			helpers.assert_eq(got.summary, "A diagnostic attachment was saved locally. Attach that file here after reviewing it;"
				.. " no attachment is uploaded automatically.\nDriver: linux\nVersion: 1.2.3\nCommit: abcdef012\nDriver suites: NOT_RUN")
			helpers.assert_contains(document(nil).summary, "\nVersion: unknown\nCommit: unknown\n")
		end)

		helpers.it("names a source run by its commit, else unknown", function()
			local function version(versions) return document(versions and { versions = versions }).fields.version end
			helpers.assert_eq(version({ ergopti_version = "1.2.3", commit = "abcdef012 (git)" }), "1.2.3")
			helpers.assert_eq(version({ ergopti_version = "local", commit = "abcdef012 (build)" }), "dev source abcdef012")
			helpers.assert_eq(version({ commit = "abcdef012 (git)" }), "dev source abcdef012")
			helpers.assert_eq(version({ ergopti_version = "local" }), "dev source")
			helpers.assert_eq(version({ commit = "abcdef012 (build)" }), "unknown")
			helpers.assert_eq(version(nil), "unknown")
		end)

		helpers.it("describes the system with its known details", function()
			local function os_of(sections, driver) return document(sections, driver).fields.os end
			helpers.assert_eq(os_of({ system = { os = "Arch Linux", desktop = "kde", display_server = "wayland" },
				hardware = { arch = "x86_64" } }), "Arch Linux (kde, Wayland, x86_64)")
			helpers.assert_eq(os_of({ system = { os = "Arch Linux", display_server = "x11" } }), "Arch Linux (X11)")
			helpers.assert_eq(os_of({ system = { os = "Arch Linux", display_server = "unknown" },
				hardware = { arch = "unknown" } }), "Arch Linux")
			helpers.assert_eq(os_of(nil, "windows"), "Windows (version unknown)")
		end)
	end)
end

return function(contract_helpers, fixture)
	helpers = contract_helpers
	make_schema = fixture.make_schema
	describe_identity()
	describe_readable_report()
	describe_document_fields()
end
