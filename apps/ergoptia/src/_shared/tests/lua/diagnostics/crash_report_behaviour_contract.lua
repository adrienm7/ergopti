--- _shared/tests/lua/diagnostics/crash_report_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Crash Report Behaviour
--- DESCRIPTION:
--- Adds to the shared crash report vectors what they cannot hold: the default
--- of every field, the calls made to the redactor, the exact refusals and the
--- limits of the file names and of the retention cap.
--- ==============================================================================

local STEM = "2026-10-25T21-04-11Z"

--- The defaults, redaction and encoding of a record.
local function record_cases(helpers, CrashReport, refuses)
	helpers.describe("crash report behaviour: the record", function()
		helpers.it("gives every field its default when nothing is known", function()
			helpers.assert_eq(CrashReport.build({}), {
				version = "unknown", driver = "unknown", timestamp = "", module = "", error_msg = "",
				stack_trace = "", os_version = "unknown", hs_version = "unknown", screen_res = "unknown",
				locale = "unknown", config_dir = "", script_dir = "", git_hash = "unknown",
				commit_source = "unknown", active_app = "", active_title = "", uptime_sec = "0",
				adapters_ok = "", adapters_failed = "", session_warnings = "0", session_errors = "0", log_tail = "",
			})
		end)

		helpers.it("keeps a false or empty fact instead of its default, and leaves the facts as they were", function()
			local facts = { version = "", driver = false, uptime_sec = 7 }
			local record = CrashReport.build(facts)
			helpers.assert_eq({ record.version, record.driver, record.uptime_sec }, { "", "false", "7" })
			helpers.assert_eq(facts, { version = "", driver = false, uptime_sec = 7 })
		end)

		helpers.it("refuses facts that are not a table and names the unknown field", function()
			refuses("a crash report needs its facts", CrashReport.build, "facts")
			refuses("unknown crash report field: hostname", CrashReport.build, { hostname = "x" })
			refuses("unknown crash report field: 1", CrashReport.build, { "x" })
		end)

		helpers.it("redacts every value once, in the documented order, into a fresh record", function()
			local record, expected_calls, expected = {}, {}, {}
			for index, field in ipairs(CrashReport.FIELDS) do
				record[field[1]] = "value " .. index
				expected_calls[index] = "value " .. index
				expected[field[1]] = "<value " .. index .. ">"
			end
			local calls = {}
			local redacted = CrashReport.redact(record, function(text)
				calls[#calls + 1] = text
				return "<" .. text .. ">"
			end)
			helpers.assert_eq(calls, expected_calls)
			helpers.assert_eq(redacted, expected)
			helpers.assert_eq(record.version, "value 1", "the built record is not rewritten")
		end)

		helpers.it("drops the whole record at the first value the redactor refuses", function()
			for _, refusal in ipairs({ false, 12 }) do
				local calls = 0
				local redacted = CrashReport.redact(CrashReport.build({}), function(text)
					calls = calls + 1
					if calls == 3 then return refusal end
					return text
				end)
				helpers.assert_nil(redacted)
				helpers.assert_eq(calls, 3, "no value is redacted after a refusal")
			end
		end)

		helpers.it("refuses to redact without a record or a redactor", function()
			refuses("a crash report needs its record", CrashReport.redact, nil, tostring)
			refuses("a crash report needs its redactor", CrashReport.redact, {}, "redactor")
		end)

		helpers.it("refuses to encode a record that was not built", function()
			refuses("a crash report needs its record", CrashReport.encode, "record")
			refuses("crash report field is not built: version", CrashReport.encode, {})
			local record = CrashReport.build({})
			record.uptime_sec = 12
			refuses("crash report field is not built: uptime_sec", CrashReport.encode, record)
		end)
	end)
end

--- The report file names and the retention cap.
local function file_cases(helpers, CrashReport, refuses)
	helpers.describe("crash report behaviour: file names", function()
		helpers.it("returns the stem alone", function()
			helpers.assert_eq({ CrashReport.stem("2026-10-25T21:04:11Z") }, { STEM })
		end)

		helpers.it("refuses a timestamp that is not exactly the UTC form", function()
			for _, timestamp in ipairs({ "x2026-10-25T21:04:11Z", "2026-10-25T21:04:11Zx", "2026-10-25T21:04:11",
				"2026-10-25T21-04-11Z", 20261025 }) do
				refuses("a crash report timestamp is YYYY-MM-DDTHH:MM:SSZ", CrashReport.stem, timestamp)
			end
			refuses("a crash report timestamp is YYYY-MM-DDTHH:MM:SSZ", CrashReport.stem, nil)
		end)

		helpers.it("names the first report plainly when no attempt is given", function()
			helpers.assert_eq(CrashReport.file_name(STEM), STEM .. ".json")
		end)

		helpers.it("refuses an attempt that is not a positive integer", function()
			for _, attempt in ipairs({ 0, -1, 0.5, 1.5, 2.5, "2" }) do
				refuses("a crash report attempt is a positive integer", CrashReport.file_name, STEM, attempt)
			end
		end)

		helpers.it("parses only a complete report name", function()
			helpers.assert_eq({ CrashReport.parse_name(STEM .. ".json") }, { STEM, 1 })
			helpers.assert_eq({ CrashReport.parse_name(STEM .. "-2.json") }, { STEM, 2 })
			helpers.assert_eq({ CrashReport.parse_name(STEM .. "-123.json") }, { STEM, 123 })
			for _, name in ipairs({ "x" .. STEM .. ".json", STEM .. ".json.bak", STEM .. "--2.json", STEM .. "-1.json",
				STEM .. "xjson", 12, true }) do
				helpers.assert_eq({ CrashReport.parse_name(name) }, {}, "not a report: " .. tostring(name))
			end
			helpers.assert_nil(CrashReport.parse_name(nil))
		end)
	end)

	helpers.describe("crash report behaviour: retention", function()
		helpers.it("orders reports of one second by attempt and of several seconds by time", function()
			local expired = CrashReport.expired({
				"2026-10-25T10-00-01Z.json", "2026-10-25T10-00-00Z-10.json", "2026-10-25T10-00-02Z.json",
				"2026-10-25T10-00-00Z-9.json", "2026-10-25T10-00-01Z-2.json", "2026-10-25T10-00-00Z.json",
			}, 1)
			helpers.assert_eq(expired, {
				"2026-10-25T10-00-00Z.json", "2026-10-25T10-00-00Z-9.json", "2026-10-25T10-00-00Z-10.json",
				"2026-10-25T10-00-01Z.json", "2026-10-25T10-00-01Z-2.json",
			})
		end)

		helpers.it("deletes nothing from an empty folder", function()
			helpers.assert_eq(CrashReport.expired({}, 1), {})
		end)

		helpers.it("refuses a listing that is not a list and a cap that is not a positive integer", function()
			refuses("the crash folder listing is a list of names", CrashReport.expired, "a.json", 2)
			for _, limit in ipairs({ 0, -1, 0.5, 1.5, "2" }) do
				refuses("the report limit is a positive integer", CrashReport.expired, {}, limit)
			end
		end)
	end)
end

return function(helpers)
	local raises = require("tests.lua.diagnostics.raised_message")
	local CrashReport = require("diagnostics.engine.reports.crash_report")

	--- Asserts that a call raises exactly one message, blamed on the module.
	--- @param message string
	--- @param call function
	--- @param first any
	--- @param second any
	local function refuses(message, call, first, second)
		raises("crash_report.lua", function() call(first, second) end, message)
	end

	record_cases(helpers, CrashReport, refuses)
	file_cases(helpers, CrashReport, refuses)
end
