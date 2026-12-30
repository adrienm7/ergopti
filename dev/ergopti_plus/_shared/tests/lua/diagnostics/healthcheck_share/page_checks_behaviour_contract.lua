--- _shared/tests/lua/diagnostics/healthcheck_share/page_checks_behaviour_contract.lua

--- ==============================================================================
--- TEST: Closed diagnostic sharing, page checks and exact text
--- DESCRIPTION:
--- The page check admission, plain-text matching and each refusal word for word.
--- ==============================================================================

local Share = require("diagnostics.engine.healthcheck.share")
local Json = require("core.text.engine.json")

-- Set by the entry point below, before any case is registered.
local helpers, PROJECTION, make_schema

--- Asserts fn raises exactly message; located says the error blames this file's
--- caller rather than the module (error level).
local function raises_exactly(fn, message, located)
	local err = tostring(helpers.assert_throws(fn, message))
	helpers.assert_eq(err:sub(-#message), message)
	if located then helpers.assert_contains(err, "_behaviour_contract.lua:", "the error blames the caller") end
end

local CHECK_SCHEMA = {
	diagnostic_checks = { items = {
		{ id = "auto", scope = "model" }, { id = "ci", scope = "suite", reason = "not_embedded" },
	} },
	share_policy = { projection = { fields = { page_check_observations = { fields = { results = { fields = {
		auto = { kind = "object", fields = { state = { kind = "enum", values = { "ok", "error", "cancelled", "not_run" } },
			scope = { kind = "enum", values = { "model" } }, ms = { kind = "integer", minimum = 0 },
			reason = { kind = "enum", values = { "invalid_diagnostic_model", "opt_in_required", "not_embedded" } } } },
		ci = { kind = "object", fields = { state = { kind = "enum", values = { "not_run", "ok" } },
			scope = { kind = "enum", values = { "suite" } }, ms = { kind = "integer" },
			reason = { kind = "enum", values = { "not_embedded", "opt_in_required" } } } },
	} } } } } } },
}

--- Registers the "diagnostic sharing: page checks" cases.
local function describe_page_checks()
	helpers.describe("diagnostic sharing: page checks", function()
		local CI = { state = "not_run", scope = "suite", reason = "not_embedded" }
		local function check(auto, ci)
			return Share.page_checks({ auto = auto, ci = ci or CI }, CHECK_SCHEMA)
		end

		helpers.it("admits each legal state of a check and rebuilds it", function()
			for _, auto in ipairs({
				{ state = "ok", scope = "model", ms = 4 }, { state = "error", scope = "model", ms = 0 },
				{ state = "error", scope = "model", ms = 1, reason = "invalid_diagnostic_model" },
				{ state = "cancelled", scope = "model" }, { state = "not_run", scope = "model", reason = "opt_in_required" },
			}) do
				helpers.assert_eq(check(auto), { source = "installed_page_reported", qualification = "unqualified",
					results = { auto = auto, ci = CI } })
			end
		end)

		helpers.it("refuses the whole set on any illegal record", function()
			for _, auto in ipairs({
				{ scope = "model", reason = "opt_in_required" },
				{ state = "ok", scope = "model" }, { state = "ok", scope = "model", ms = 1, reason = "opt_in_required" },
				{ state = "ok", scope = "model", ms = -1 }, { state = "bogus", scope = "model" },
				{ state = "cancelled", scope = "model", reason = "opt_in_required" }, { state = "cancelled", scope = "model", ms = 1 },
				{ state = "not_run", scope = "model" }, { state = "not_run", scope = "model", reason = "not_embedded" },
				{ state = "not_run", scope = "model", reason = "opt_in_required", ms = 1 },
				{ state = "ok", scope = "suite", ms = 1 }, { state = "ok", scope = "model", ms = 1, extra = 1 },
				{ state = "ok", scope = "model", ms = 1, reason = "free text" }, "ok",
			}) do
				helpers.assert_eq(check(auto), nil, Json.encode({ a = auto }))
			end
			for _, ci in ipairs({
				{ state = "ok", scope = "suite", reason = "not_embedded" },
				{ state = "not_run", scope = "suite", reason = "opt_in_required" },
				{ state = "not_run", scope = "suite", reason = "not_embedded", ms = 1 },
			}) do
				helpers.assert_eq(check({ state = "cancelled", scope = "model" }, ci), nil)
			end
		end)

		helpers.it("refuses a missing or unexpected check, a non-table and a schema without checks", function()
			local auto = { state = "cancelled", scope = "model" }
			helpers.assert_eq(Share.page_checks({ auto = auto }, CHECK_SCHEMA), nil)
			helpers.assert_eq(Share.page_checks({ auto = auto, ci = CI, other = auto }, CHECK_SCHEMA), nil)
			helpers.assert_eq(Share.page_checks("x", CHECK_SCHEMA), nil)
			helpers.assert_eq(Share.page_checks({ auto = auto, ci = CI }, {}), nil)
		end)

		helpers.it("captures observations only for the current snapshot generation", function()
			local snapshot = { generated_at = "t", export_revision = 2 }
			local function action(stamp, revision)
				return { page_check_observations = { r = 1 }, generated_at = stamp, snapshot_revision = revision }
			end
			helpers.assert_eq(Share.capture_page_checks(snapshot, {}), true)
			helpers.assert_eq(Share.capture_page_checks(snapshot, action("u", 2)), false)
			helpers.assert_eq(Share.capture_page_checks(snapshot, action("t", 1)), false)
			helpers.assert_eq(snapshot.page_check_observations, nil)
			helpers.assert_eq(Share.capture_page_checks(snapshot, action("t", 2)), true)
			helpers.assert_eq(snapshot.page_check_observations, { r = 1 })
		end)
	end)
end

--- Registers the "diagnostic sharing: plain-text matching and positions" cases.
local function describe_plain_text()
	helpers.describe("diagnostic sharing: plain-text matching and positions", function()
		local specs = { recent_error_facts = { owner_prefix = "Own (", failure_marker = " failed. ", rules = {
			{ code = "dot", prefix = "held ", suffix = ".", field = "held_ms", minimum = -9, maximum = 9 },
			{ code = "dash", prefix = "stall ", suffix = "-", field = "held_ms", minimum = -9, maximum = 9 },
			{ code = "marked", message_prefix = "Mark n=", number_marker = "n=", prefix = "n=", suffix = "",
				field = "exit_code", minimum = 0, maximum = 9 },
		} } }
		local function first(entry) return Share.error_facts({ entry }, "ring", specs).events[1] end

		helpers.it("treats the owner, marker and suffix as text, never patterns", function()
			helpers.assert_eq(first("Own (w failed. held 4."), { entry_index = 1, code = "dot", held_ms = 4 })
			helpers.assert_eq(first("Own (w failedX held 4."), nil)
			helpers.assert_eq(first("stall -5-"), nil)
			helpers.assert_eq(first("Own (w failed. stall -5-"), nil, "the first dash ends the value")
			helpers.assert_eq(first("Own (w failed. stall 5-"), { entry_index = 1, code = "dash", held_ms = 5 })
		end)

		helpers.it("looks for the number marker only after the message prefix", function()
			helpers.assert_eq(first("Mark n= x n=3"), { entry_index = 1, code = "marked", exit_code = 3 })
			helpers.assert_eq(first("Mark n=n=3"), { entry_index = 1, code = "marked", exit_code = 3 })
		end)
	end)
end

--- Registers the "diagnostic sharing: number text and labels" cases.
local function describe_labels()
	helpers.describe("diagnostic sharing: number text and labels", function()
		helpers.it("trims a rounded integer, says yes to a non-zero bool and hides table values", function()
			local schema = make_schema()
			local system = {}
			for _, field in ipairs(schema.sections[2].fields) do system[#system + 1] = field end
			system[#system + 1] = { id = "tbl" }
			schema.sections[2].fields = system
			local json = require("core.text.engine.json")
			local projection = json.decode(json.encode(PROJECTION))
			projection.fields.sections.fields.system.fields.tbl = { kind = "array", item = { kind = "number" } }
			schema.share_policy.projection = projection
			local text = Share.document({ driver = "macos", retired_probes = { {} },
				probes = { beta = { state = "ok", ms = 1.256 } },
				sections = { system = { lag = 1.001, flag = 1, tbl = { 1 } } } }, schema).fields.diagnostics
			helpers.assert_contains(text, "<healthcheck.field.lag>: 1 ms\n")
			helpers.assert_contains(text, "<healthcheck.field.flag>: <healthcheck.value.yes>\n")
			helpers.assert_contains(text, "beta: ok (ms=1.26)\n")
			helpers.assert_contains(text, "retired_runs: 1\n")
			helpers.assert_contains(text, "<healthcheck.export.driver>: macOS\n")
			helpers.assert_true(not text:find("field.tbl", 1, true))
		end)

		helpers.it("names each missing policy and English string word for word", function()
			local schema = make_schema()
			schema.share_policy.version = 2
			raises_exactly(function() Share.snapshot({ driver = "linux" }, schema) end, "Diagnostic sharing policy unavailable")
			raises_exactly(function() Share.snapshot({ driver = "x" }, make_schema()) end,
				"Diagnostic sharing identity unavailable")
			raises_exactly(function() Share.snapshot({ driver = "linux" }, make_schema(), true) end,
				"The day log was asked for but the snapshot holds no record of it")
			for key, message in pairs({ N = "English export notice unavailable", T = "English export truncation note unavailable",
				C = "English export full report note unavailable" }) do
				schema = make_schema()
				schema.export_strings = setmetatable({ [key] = "" }, getmetatable(schema.export_strings))
				raises_exactly(function() Share.document({ driver = "linux" }, schema) end, message)
			end
		end)
	end)
end

return function(contract_helpers, fixture)
	helpers = contract_helpers
	PROJECTION = fixture.PROJECTION
	make_schema = fixture.make_schema
	describe_page_checks()
	describe_plain_text()
	describe_labels()
end
