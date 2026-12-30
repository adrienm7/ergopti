--- _shared/tests/lua/diagnostics/healthcheck_snapshot_behaviour_contract.lua

--- ==============================================================================
--- TEST: Diagnostics snapshot logic
--- DESCRIPTION:
--- The recent-issue sources and their failures, the bounded tail read, the
--- configuration loaders, the probe states and the schema drift check.
--- ==============================================================================

-- Set by the entry point below, before any case is registered.
local helpers, shared_root

local Snapshot = require("diagnostics.engine.healthcheck.snapshot")

local Json = require("core.text.engine.json")

local STAMP = "2026-01-02 03:04:05:006 "

--- Asserts fn raises exactly message; located says the error blames this file's
--- caller rather than the module (error level).
local function raises_exactly(fn, message, located)
	local err = tostring(helpers.assert_throws(fn, message))
	helpers.assert_eq(err:sub(-#message), message)
	if located then helpers.assert_contains(err, "_behaviour_contract.lua:", "the error blames the caller") end
end

--- A temporary file holding text; removed by the returned function.
local function temp(text)
	local path = os.tmpname()
	local fh = assert(io.open(path, "wb"))
	fh:write(text)
	fh:close()
	return path, function() os.remove(path) end
end

local function fails(fn, message)
	local err = helpers.assert_throws(fn, message)
	helpers.assert_contains(tostring(err), message)
end

--- Registers the "diagnostics snapshot: recent issues from the ring" cases.
local function describe_ring_issues()
	helpers.describe("diagnostics snapshot: recent issues from the ring", function()
		helpers.it("keeps only WARNING and ERROR strings, the newest max, oldest first", function()
			local lines = { "[WARNING] 1", "[INFO] no", 7, "[ERROR] 2", "[WARNING] 3", "WARNING no" }
			helpers.assert_eq(Snapshot.extract_recent_issues(lines, 3), { "[WARNING] 1", "[ERROR] 2", "[WARNING] 3" })
			helpers.assert_eq(Snapshot.extract_recent_issues(lines, 2), { "[ERROR] 2", "[WARNING] 3" })
			helpers.assert_eq(#Snapshot.extract_recent_issues(lines, 3.5), 3, "a bound no list can reach exactly still keeps all")
			helpers.assert_eq(Snapshot.extract_recent_issues("x", 2), {})
			local many = {}
			for index = 1, 101 do many[index] = "[ERROR] " .. index end
			local got = Snapshot.extract_recent_issues(many)
			helpers.assert_eq({ #got, got[1], got[100] }, { 100, "[ERROR] 2", "[ERROR] 101" })
		end)
	end)
end

--- Registers the "diagnostics snapshot: errors tail" cases.
local function describe_errors_tail()
	helpers.describe("diagnostics snapshot: errors tail", function()
		local function parse(chunk, at_start, max) return Snapshot.parse_errors_tail(chunk, at_start, max or 10) end

		helpers.it("drops the partial first line, the BOM only at the start, and normalizes line ends", function()
			local e1, e2 = STAMP .. "[ERROR] one", STAMP .. "[WARNING] two"
			helpers.assert_eq(parse(e1 .. "\r\n" .. e2 .. "\r", false), { e2 })
			helpers.assert_eq(parse("\239\187\191" .. e1 .. "\r" .. e2, true), { e1, e2 })
			helpers.assert_eq(parse("x\n" .. e1, false), { e1 })
			helpers.assert_eq(parse("\239\187\191" .. e1, false), {})
		end)

		helpers.it("joins continuation lines to their entry and drops other levels'", function()
			local e = STAMP .. "[ERROR] one"
			local chunk = "orphan\n" .. e .. "\n  trace a\n\n  trace b\n" .. STAMP .. "[INFO] skip\n  its trace\n" .. e
			helpers.assert_eq(parse(chunk, true), { e .. "\n  trace a\n  trace b", e })
		end)

		helpers.it("keeps the newest max entries and refuses bad arguments", function()
			local chunk = STAMP .. "[ERROR] 1\n" .. STAMP .. "[ERROR] 2\n" .. STAMP .. "[ERROR] 3\n"
			helpers.assert_eq(parse(chunk, true, 1), { STAMP .. "[ERROR] 3" })
			helpers.assert_eq(parse(chunk, true, 3), { STAMP .. "[ERROR] 1", STAMP .. "[ERROR] 2", STAMP .. "[ERROR] 3" })
			helpers.assert_eq(#parse(chunk, true, 3.5), 3, "a bound no list can reach exactly still keeps all")
			fails(function() Snapshot.parse_errors_tail(nil, true, 1) end, "chunk must be a string")
			for _, max in ipairs({ 0, "1" }) do
				fails(function() Snapshot.parse_errors_tail("", true, max) end, "max_entries must be a positive number")
			end
		end)
	end)
end

--- A handle double over the given answers; records calls.
local function handle(spec, calls)
	return function(path, mode)
		calls[#calls + 1] = "open " .. path .. " " .. mode
		return {
			seek = function(_, whence, offset)
				calls[#calls + 1] = whence .. " " .. tostring(offset)
				if whence == "end" then return spec.size, "enddetail" end
				if spec.position ~= nil then return spec.position, "setdetail" end
				return offset
			end,
			read = function(_, count) calls[#calls + 1] = "read " .. count; return spec.content, "readdetail" end,
			close = function()
				calls[#calls + 1] = "close"
				if spec.close_raises then error("closeboom") end
				if spec.close_fails then return false, "closedetail" end
				return true
			end,
		}
	end
end

--- Registers the "diagnostics snapshot: read_tail" cases.
local function describe_read_tail()
	helpers.describe("diagnostics snapshot: read_tail", function()
		local function tail(spec, max, calls)
			return Snapshot.read_tail("/e", max or 3, handle(spec, calls or {}))
		end

		helpers.it("reads the last max_bytes and says whether that is the whole file", function()
			local calls = {}
			helpers.assert_eq({ tail({ size = 5, content = "cde" }, 3, calls) }, { "cde", false })
			helpers.assert_eq(calls, { "open /e rb", "end nil", "set 2", "read 3", "close" })
			helpers.assert_eq({ tail({ size = 3, content = "abc" }, 3) }, { "abc", true })
			helpers.assert_eq({ tail({ size = 2, content = "ab" }, 3) }, { "ab", true })
			calls = {}
			helpers.assert_eq({ tail({ size = 0 }, 3, calls) }, { "", true })
			helpers.assert_eq(calls, { "open /e rb", "end nil", "set 0", "close" })
		end)

		helpers.it("answers the open failure with its errno", function()
			helpers.assert_eq({ Snapshot.read_tail("/e", 1, function() return nil, "denied", 13 end) }, { nil, "denied", 13 })
		end)

		helpers.it("raises on every seek, read and close failure", function()
			for _, case in ipairs({
				{ { size = -1 }, "end seek failed: enddetail" }, { { size = "x" }, "end seek failed" },
				{ { size = 3, position = 1 }, "position seek failed: setdetail" },
				{ { size = 3, content = "ab" }, "tail read did not complete: readdetail" },
				{ { size = 3 }, "tail read did not complete" },
				{ { size = 3, content = "abc", close_fails = true }, "errors file close failed: closedetail" },
				{ { size = 3, content = "abc", close_raises = true }, "closeboom" },
			}) do
				fails(function() tail(case[1]) end, case[2])
			end
			local err = helpers.assert_throws(function() tail({ size = 3, content = "a", close_fails = true }) end)
			helpers.assert_contains(tostring(err), "did not complete")
			helpers.assert_contains(tostring(err), "; errors file close failed: closedetail")
		end)
	end)
end

--- Registers the "diagnostics snapshot: limits and collection" cases.
local function describe_limits()
	helpers.describe("diagnostics snapshot: limits and collection", function()
		helpers.it("loads two positive integer bounds", function()
			local path, remove = temp('{"errors_tail_max_bytes": 1, "max_entries": 7}')
			helpers.assert_eq(Snapshot.load_recent_issue_limits(path), { tail_max_bytes = 1, max_entries = 7 })
			remove()
			for _, case in ipairs({
				{ '{"max_entries": 7}', "tail_max_bytes" }, { '{"errors_tail_max_bytes": 5}', "max_entries" },
				{ '{"errors_tail_max_bytes": 0, "max_entries": 7}', "tail_max_bytes" },
				{ '{"errors_tail_max_bytes": 5, "max_entries": 1.5}', "max_entries" },
				{ '{"errors_tail_max_bytes": "5", "max_entries": 1}', "tail_max_bytes" }, { "3", "tail_max_bytes" },
			}) do
				path, remove = temp(case[1])
				fails(function() Snapshot.load_recent_issue_limits(path) end, case[2] .. " must be a positive integer")
				remove()
			end
			fails(function() Snapshot.load_recent_issue_limits("/nonexistent/x") end, "recent issue limits are unreadable")
		end)

		helpers.it("uses the errors file, the ring only when it is absent, and raises otherwise", function()
			local limits = { tail_max_bytes = 3, max_entries = 1 }
			local ring = { "[ERROR] a", "[ERROR] b" }
			local entries, source = Snapshot.collect_recent_issues("/e", ring, limits,
				function() return nil, "gone", 2 end)
			helpers.assert_eq({ entries, source }, { { "[ERROR] b" }, "ring" })
			local line = STAMP .. "[ERROR] file"
			limits.tail_max_bytes = 100
			entries, source = Snapshot.collect_recent_issues("/e", ring, limits,
				handle({ size = #line, content = line }, {}))
			helpers.assert_eq({ entries, source }, { { line }, "errors_file" })
			fails(function()
				Snapshot.collect_recent_issues("/e", ring, limits, function() return nil, "denied", 13 end)
			end, "today's errors file cannot be read: denied")
		end)
	end)
end

--- Registers the "diagnostics snapshot: schema and documents" cases.
local function describe_documents()
	helpers.describe("diagnostics snapshot: schema and documents", function()
		helpers.it("accepts only a version 2 schema with sections and probes", function()
			local path, remove = temp('{"schema_version":2,"sections":[],"probes":{}}')
			helpers.assert_eq(Snapshot.load_schema(path).schema_version, 2)
			remove()
			for _, body in ipairs({ '{"schema_version":1,"sections":[],"probes":{}}', '{"schema_version":2,"probes":{}}',
				'{"schema_version":2,"sections":[]}' }) do
				path, remove = temp(body)
				fails(function() Snapshot.load_schema(path) end, "is not a version 2 schema")
				remove()
			end
			path, remove = temp("3")
			fails(function() Snapshot.load_schema(path) end, "is not a JSON object")
			remove()
			fails(function() Snapshot.load_schema("/nonexistent/s") end, "is unreadable")
		end)

		helpers.it("loads the five documents, with English healthcheck strings only", function()
			local shared = shared_root .. "/"
			local asked = {}
			local config = Snapshot.load_config(function(rel) asked[#asked + 1] = rel; return shared .. rel end)
			table.sort(asked)
			helpers.assert_eq(asked, { "core/i18n/data/locales/en.json", "diagnostics/data/day_log.json",
				"diagnostics/data/issue_templates.json", "diagnostics/data/redaction.json", "diagnostics/data/schema.json",
				"updater/data/defaults.json" })
			local count = 0
			for key in pairs(config.schema.export_strings) do
				count = count + 1
				helpers.assert_eq(key:sub(1, 12), "healthcheck.")
			end
			helpers.assert_true(count > 20)
			helpers.assert_eq(config.templates.templates.bug.report_field, "diagnostics")
			helpers.assert_eq(config.repository, Json.decode(assert(io.open(shared .. "updater/data/defaults.json")):read("*a")).github)
			helpers.assert_true(config.redaction ~= nil and config.day_log.max_bytes > 0)
		end)
	end)
end

--- Registers the "diagnostics snapshot: collectors, probes and fields" cases.
local function describe_fields()
	helpers.describe("diagnostics snapshot: collectors, probes and fields", function()
		helpers.it("names the slowest collectors, slowest first, without reordering the input", function()
			local timings = { { name = "a", ms = 1 }, { name = "b", ms = 3.5 }, { name = "c", ms = 2 } }
			helpers.assert_eq(Snapshot.slowest_collectors(timings, 2), "; slowest: b=3.5 ms, c=2.0 ms")
			helpers.assert_eq(Snapshot.slowest_collectors(timings, 5), "; slowest: b=3.5 ms, c=2.0 ms, a=1.0 ms")
			helpers.assert_eq(timings[1].name, "a")
			helpers.assert_eq(Snapshot.slowest_collectors({}, 1), "")
			for _, args in ipairs({ { nil, 1 }, { {}, 0 }, { {}, 1.5 }, { {}, "1" } }) do
				fails(function() Snapshot.slowest_collectors(args[1], args[2]) end, "positive integer count")
			end
		end)

		helpers.it("applies an entry to its platforms and finds a field's probe", function()
			helpers.assert_eq(Snapshot.applies({}, "linux"), true)
			helpers.assert_eq(Snapshot.applies({ platforms = { "macos", "linux" } }, "linux"), true)
			helpers.assert_eq(Snapshot.applies({ platforms = { "macos" } }, "linux"), false)
			helpers.assert_eq(Snapshot.probe_for({ probe = "p" }, "linux"), "p")
			helpers.assert_eq(Snapshot.probe_for({ probe = { linux = "l" } }, "linux"), "l")
			helpers.assert_eq(Snapshot.probe_for({ probe = { macos = "m" } }, "linux"), nil)
			helpers.assert_eq(Snapshot.probe_for({}, "linux"), nil)
		end)

		helpers.it("starts probes pending, or not run unless opted in, local ones excepted", function()
			local schema = { probes = { net = {}, disk = { ["local"] = true }, mac = { platforms = { "macos" } } } }
			helpers.assert_eq(Snapshot.pending_probes(schema, "linux"),
				{ net = { state = "pending" }, disk = { state = "pending" } })
			helpers.assert_eq(Snapshot.pending_probes(schema, "linux", true).net, { state = "pending" })
			helpers.assert_eq(Snapshot.pending_probes(schema, "linux", false),
				{ net = { state = "not_run", reason = "opt_in_required" }, disk = { state = "pending" } })
		end)

		helpers.it("formats a UTC instant", function()
			helpers.assert_eq(Snapshot.utc_now(86461), "1970-01-02T00:01:01Z")
			helpers.assert_true(Snapshot.utc_now() >= "2026")
		end)

		helpers.it("names undeclared and missing fields and sections, sorted", function()
			local schema = { sections = {
				{ id = "head", kind = "summary" },
				{ id = "sys", fields = { { id = "os" }, { id = "opt", opt_in = true }, { id = "later", probe = "p" },
					{ id = "mac", platforms = { "macos" } }, { id = "ver" } } },
				{ id = "list", kind = "items" }, { id = "gone" }, { id = "other", platforms = { "macos" } },
				{ id = "bare" },
			} }
			local undeclared, missing = Snapshot.check_fields({ driver = "linux", sections = {
				sys = { os = "x", mac = 1, zzz = 1 }, list = { items = {} }, other = {}, extra = {}, bare = {},
			} }, schema)
			helpers.assert_eq(undeclared, { "extra", "other", "sys.mac", "sys.zzz" })
			helpers.assert_eq(missing, { "gone", "sys.ver" })
			undeclared, missing = Snapshot.check_fields({ driver = "linux", sections = {} },
				{ sections = { { id = "b" }, { id = "a" } } })
			helpers.assert_eq({ undeclared, missing }, { {}, { "a", "b" } })
		end)
	end)
end

--- Registers the "diagnostics snapshot: page sections" cases.
local function describe_page_sections()
	helpers.describe("diagnostics snapshot: page sections", function()
		local function ports(limits_path, errors_path, ring, errors)
			return {
				limits_path = function() return limits_path end,
				errors_path = function() return errors_path end,
				ring = function() return ring end,
				session_issues = function() return { warn_count = 1, err_count = 2, last_error = "boom" } end,
				logger = { error = function(tag, fmt, ...) errors[#errors + 1] = { tag, string.format(fmt, ...) } end },
				tag = "T",
			}
		end

		helpers.it("merges the counters with the recent issues and their source", function()
			local path, remove = temp('{"errors_tail_max_bytes": 1000, "max_entries": 5}')
			local errors = {}
			local got = Snapshot.issues_section(ports(path, "/nonexistent/today.log", { "[ERROR] r" }, errors))
			helpers.assert_eq(got, { warn_count = 1, err_count = 2, last_error = "boom", recent_source = "ring",
				recent = { "[ERROR] r" } })
			helpers.assert_eq(Snapshot.issues_section(ports(path, "/nonexistent/today.log", nil, errors)).recent, {})
			helpers.assert_eq(errors, {})
			remove()
		end)

		helpers.it("logs a collection failure and says the source is unavailable", function()
			local errors = {}
			local got = Snapshot.issues_section(ports("/nonexistent/limits", "/nonexistent/x", {}, errors))
			helpers.assert_eq({ got.recent_source, got.recent, got.err_count }, { "unavailable", {}, 2 })
			helpers.assert_eq(#errors, 1)
			helpers.assert_eq(errors[1][1], "T")
			helpers.assert_contains(errors[1][2], "Recent issues could not be collected:")
			helpers.assert_contains(errors[1][2], "limits are unreadable")
		end)

		helpers.it("gives the first export revision and keeps a later one", function()
			local documents = { schema = { s = 1 }, redaction = { r = 1 } }
			local session = { snapshot = {} }
			local message = Snapshot.init_message(session, documents, function() return "ctx" end)
			helpers.assert_eq(message, { type = "init", config = { schema = { s = 1 }, redaction = { r = 1 }, context = "ctx",
				capabilities = { diagnostic_collection = false } }, snapshot = { export_revision = 1 } })
			helpers.assert_true(message.snapshot == session.snapshot)
			session.snapshot.export_revision = 4
			Snapshot.init_message(session, documents, function() return "ctx" end)
			helpers.assert_eq(session.snapshot.export_revision, 4)
		end)
	end)
end

--- Registers the "diagnostics snapshot: exact errors blame the caller" cases.
local function describe_exact_errors()
	helpers.describe("diagnostics snapshot: exact errors blame the caller", function()
		helpers.it("says each argument and file error word for word", function()
			raises_exactly(function() Snapshot.parse_errors_tail(1, true, 1) end,
				"parse_errors_tail: chunk must be a string", true)
			raises_exactly(function() Snapshot.parse_errors_tail("", true, 0) end,
				"parse_errors_tail: max_entries must be a positive number", true)
			raises_exactly(function() Snapshot.read_tail("/e", 3, handle({ size = 3, content = "abc", close_fails = true }, {})) end,
				"errors file close failed: closedetail", true)
			local err = tostring(helpers.assert_throws(function()
				Snapshot.read_tail("/e", 3, handle({ size = 3, content = "a" }, {}))
			end))
			helpers.assert_contains(err, "_behaviour_contract.lua:")
			helpers.assert_true(not err:find("close failed", 1, true), "a clean close is not reported")
			raises_exactly(function()
				Snapshot.collect_recent_issues("/e", {}, { tail_max_bytes = 1, max_entries = 1 },
					function() return nil, "denied", 13 end)
			end, "today's errors file cannot be read: denied", true)
			raises_exactly(function() Snapshot.slowest_collectors({}, 0) end,
				"slowest_collectors: a timing list and a positive integer count are required")
			local path, remove = temp('{"errors_tail_max_bytes": 0, "max_entries": 1}')
			raises_exactly(function() Snapshot.load_recent_issue_limits(path) end,
				"recent issue limits: tail_max_bytes must be a positive integer in " .. path, true)
			remove()
			err = tostring(helpers.assert_throws(function() Snapshot.load_recent_issue_limits("/nonexistent/x") end))
			helpers.assert_contains(err, "_behaviour_contract.lua:")
			helpers.assert_contains(err, "recent issue limits are unreadable: /nonexistent/x")
			path, remove = temp('{"schema_version":1}')
			raises_exactly(function() Snapshot.load_schema(path) end,
				"diagnostics: " .. path .. " is not a version 2 schema", true)
			remove()
			path, remove = temp("3")
			raises_exactly(function() Snapshot.load_schema(path) end, "diagnostics: " .. path .. " is not a JSON object", true)
			remove()
			err = tostring(helpers.assert_throws(function() Snapshot.load_schema("/nonexistent/s") end))
			helpers.assert_contains(err, "_behaviour_contract.lua:")
			helpers.assert_contains(err, "diagnostics: /nonexistent/s is unreadable: /nonexistent/s")
		end)

		helpers.it("logs the collection failure with its sentence", function()
			local logged
			Snapshot.issues_section({
				limits_path = function() return "/nonexistent/l" end, errors_path = function() return "/x" end,
				ring = function() return {} end, session_issues = function() return {} end,
				logger = { error = function(_, fmt) logged = fmt end }, tag = "T",
			})
			helpers.assert_eq(logged, "Recent issues could not be collected: %s.")
		end)
	end)
end

return function(contract_helpers, contract_root)
	helpers = contract_helpers
	shared_root = contract_root
	describe_ring_issues()
	describe_errors_tail()
	describe_read_tail()
	describe_limits()
	describe_documents()
	describe_fields()
	describe_page_sections()
	describe_exact_errors()
end
