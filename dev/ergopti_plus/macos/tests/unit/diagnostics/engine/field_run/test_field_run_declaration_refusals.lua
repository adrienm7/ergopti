--- tests/unit/diagnostics/engine/field_run/test_field_run_declaration_refusals.lua

--- ==============================================================================
--- MODULE: Field Run Declaration Refusals (macOS)
--- DESCRIPTION:
--- Each way a declaration is malformed raises its own sentence at the line that
--- called the validator, and each bound admits its last valid value.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_run_transcript")

local FieldRun = Fixture.load({})
local HERE = "test_field_run_declaration_refusals%.lua:%d+: "

local function refusal(change)
	local declaration = Fixture.declaration()
	change(declaration)
	local function validate() FieldRun.validate(declaration) end
	local ok, message = pcall(validate)
	helpers.assert_eq(ok, false)
	helpers.assert_true(message:match(HERE) ~= nil, "not raised at the caller: " .. message)
	return (message:gsub("^.-" .. HERE, ""))
end

local function admit(change)
	local declaration = Fixture.declaration()
	change(declaration)
	return FieldRun.validate(declaration)
end

local function step(spec, index, key, value) spec.steps[index][key] = value end

local TOP = {
	{ "another schema", function(s) s.schema = 2 end, "field run: unsupported declaration" },
	{ "an absolute folder", function(s) s.folder = "/abs" end, "field run: folder must be a relative plain path" },
	{ "a file name with a slash", function(s) s.files.done = "a/b" end,
		"field run: files.done must be a plain file name" },
	{ "a small request limit", function(s) s.max_request_bytes = 127 end,
		"field run: max_request_bytes must be an integer of at least 128" },
	{ "another identifier policy", function(s) s.request_id_pattern = "^x$" end,
		"field run: request_id_pattern differs from the policy this module enforces" },
	{ "a zero minimum deadline", function(s) s.deadline_seconds.min = 0 end,
		"field run: deadline_seconds needs min <= default <= max" },
	{ "a default under the minimum", function(s) s.deadline_seconds.min = 1001 end,
		"field run: deadline_seconds needs min <= default <= max" },
	{ "a default over the maximum", function(s) s.deadline_seconds.max = 999 end,
		"field run: deadline_seconds needs min <= default <= max" },
	{ "no log window", function(s) s.log_window_max_lines = 0 end,
		"field run: log_window_max_lines must be a positive integer" },
	{ "a missing verdict", function(s) s.verdicts = { "pass", "fail", "skip", "timeout", "needs_person" } end,
		"field run: verdict needs_typing is not declared" },
	{ "no steps", function(s) s.steps = {} end, "field run: steps must be a nonempty list" },
	{ "a default under the step bounds", function(s) s.deadline_seconds.default = 274 end,
		"field run: deadline_seconds.default is below the sum of the step bounds (275 s)" },
	{ "a guard step among the steps", function(s) s.guard_step = "alpha" end,
		"field run: guard_step must name a step outside the requestable list" },
	{ "no guard step", function(s) s.guard_step = nil end,
		"field run: guard_step must name a step outside the requestable list" },
}

local STEP = {
	{ "a step that is no table", function(s) s.steps[1] = "alpha" end,
		"field run: a step has an invalid or duplicate id" },
	{ "a duplicate id", function(s) step(s, 2, "id", "alpha") end, "field run: a step has an invalid or duplicate id" },
	{ "an id with a dash", function(s) step(s, 1, "id", "a-b") end, "field run: a step has an invalid or duplicate id" },
	{ "the id that means every step", function(s) step(s, 1, "id", "all") end,
		"field run: a step has an invalid or duplicate id" },
	{ "an unknown kind", function(s) step(s, 1, "kind", "other") end, "field run: step alpha has an unknown kind" },
	{ "a disabled reason that is no code", function(s) step(s, 1, "disabled", "No") end,
		"field run: step alpha has a disabled reason that is not a code" },
	{ "a signed mark that is not true", function(s) step(s, 1, "signed_app", "yes") end,
		"field run: step alpha has a signed_app mark that is not true" },
	{ "a field check without a check", function(s) step(s, 1, "check", nil) end,
		"field run: field check step alpha names no check" },
	{ "a zero deadline", function(s) step(s, 1, "deadline_seconds", 0) end,
		"field run: step alpha needs a positive deadline" },
	{ "a bound under the deadline", function(s) step(s, 2, "progress_max_seconds", 59) end,
		"field run: step pull needs progress_max_seconds of at least its deadline" },
	{ "a bound on a check", function(s) step(s, 1, "progress_max_seconds", 100) end,
		"field run: step alpha needs progress_max_seconds of at least its deadline" },
	{ "an unknown person verdict", function(s) step(s, 1, "person", "maybe") end,
		"field run: step alpha names an unknown person verdict or no reason" },
	{ "a person verdict without a reason", function(s) step(s, 1, "person", "needs_person") end,
		"field run: step alpha names an unknown person verdict or no reason" },
}

local function refusals(title, rows)
	helpers.describe(title, function()
		for _, row in ipairs(rows) do
			helpers.it("refuses " .. row[1], function()
				helpers.assert_eq(refusal(row[2]), row[3])
			end)
		end
	end)
end

refusals("field run declaration: its own fields", TOP)
refusals("field run declaration: its steps", STEP)

helpers.describe("field run declaration: what each bound admits", function()
	helpers.it("admits the smallest request limit, deadlines, window and step deadline", function()
		local spec = admit(function(s)
			s.max_request_bytes = 128
			s.deadline_seconds = { min = 275, default = 275, max = 275 }
			s.log_window_max_lines = 1
			s.steps[1].deadline_seconds = 45
		end)
		helpers.assert_eq(spec.request_id_max, 64)
		helpers.assert_true(spec.step_by_id.alpha == spec.steps[1])
		helpers.assert_eq({ spec.verdict_set.pass, spec.reason_set.busy }, { true, true })
	end)

	helpers.it("admits a one second step, a one second minimum and a bound at the deadline", function()
		admit(function(s)
			s.deadline_seconds.min = 1
			s.steps[1].deadline_seconds = 1
			s.steps[2].progress_max_seconds = 60
			s.steps[1].signed_app = true
			s.steps[1].disabled = "harmful_2"
		end)
	end)

	helpers.it("hands a guided step and the guided section to their validator", function()
		helpers.assert_eq(refusal(function(s)
			s.steps[1] = { id = "g", kind = "guided", mode = "nope", deadline_seconds = 45 }
		end), "field run: guided step g has an unknown mode")
		helpers.assert_eq(refusal(function(s) s.guided = nil end), "field run: the guided section is missing")
	end)
end)

helpers.describe("field run: the smallest model", function()
	local function model(name, size)
		return { name = name, urls = { ollama = "https://ollama.com/library/" .. name },
			hardware_requirements = { ollama = { download_gb = size } } }
	end
	local function smallest(models, installed)
		return FieldRun.smallest_model({ { families = { { models = models } } } }, "ollama", installed)
	end

	helpers.it("prefers the smaller size, then the earlier name at an equal size", function()
		helpers.assert_eq(smallest({ model("b", 2), model("c", 1) }).name, "c")
		helpers.assert_eq(smallest({ model("b", 1), model("a", 1) }).name, "a")
		helpers.assert_eq(smallest({ model("a", 1), model("b", 1) }).name, "a")
	end)

	helpers.it("prefers an installed model among equals and over a smaller one", function()
		local function holds_b(candidate) return candidate.name == "b" end
		helpers.assert_eq(smallest({ model("a", 1), model("b", 2) }, holds_b).name, "b")
		helpers.assert_eq(smallest({ model("b", 2), model("a", 1) }, holds_b).name, "b")
	end)
end)
