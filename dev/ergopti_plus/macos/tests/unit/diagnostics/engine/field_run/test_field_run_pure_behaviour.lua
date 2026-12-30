--- tests/unit/diagnostics/engine/field_run/test_field_run_pure_behaviour.lua

--- ==============================================================================
--- MODULE: Developer Field Run, Declaration and Result Helpers Behaviour
--- DESCRIPTION:
--- Each refusal of the declaration at its bound, the log window between two
--- ring snapshots and the choice of the smallest catalogue model.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local FieldRun = require("diagnostics.engine.field_run.field_run")

--- A minimal valid declaration, a fresh copy per call.
local function declaration()
	return {
		schema = 1, folder = "build/field-run",
		files = { ready = "a", request = "b", refused = "c", running = "d", results = "e", accepted = "f",
			done = "g.json", resume = "h" },
		max_request_bytes = 128, request_id_pattern = "^[A-Za-z0-9_-]{1,12}$",
		deadline_seconds = { min = 1, default = 100, max = 100 }, log_window_max_lines = 1,
		verdicts = { "pass", "fail", "skip", "timeout", "needs_person", "needs_typing" }, reasons = { "busy" },
		guided = { prompt = "p", answer = "q", poll_seconds = 1 }, guard_step = "guard",
		steps = {
			{ id = "one", kind = "field_check", check = "c", deadline_seconds = 40 },
			{ id = "two", kind = "ai", deadline_seconds = 10, progress_max_seconds = 60 },
		},
	}
end

--- Refuses the declaration after `change`, naming `fragment`.
local function refused(change, fragment)
	local spec = declaration()
	change(spec)
	local ok, err = pcall(FieldRun.validate, spec)
	helpers.assert_eq(ok, false, "accepted: " .. fragment)
	helpers.assert_contains(tostring(err), fragment)
end

helpers.describe("field run declaration", function()
	helpers.it("accepts the minimal declaration and reads the id bound and the sets", function()
		local spec = FieldRun.validate(declaration())
		helpers.assert_eq(spec.request_id_max, 12)
		helpers.assert_eq(spec.verdict_set.needs_typing, true)
		helpers.assert_eq(spec.reason_set.busy, true)
		helpers.assert_eq(spec.step_by_id.two.deadline_seconds, 10)
	end)

	helpers.it("bounds a step by its progress bound, else its deadline", function()
		helpers.assert_eq(FieldRun.step_bound_seconds({ deadline_seconds = 3 }), 3)
		helpers.assert_eq(FieldRun.step_bound_seconds({ deadline_seconds = 3, progress_max_seconds = 9 }), 9)
	end)

	helpers.it("refuses a wrong schema, folder or file name", function()
		for _, bad in ipairs({ 2, "1" }) do
			refused(function(s) s.schema = bad end, "unsupported declaration")
		end
		for _, bad in ipairs({ "/abs", "a.b", "", 4 }) do
			refused(function(s) s.folder = bad end, "folder must be a relative plain path")
		end
		for _, name in ipairs({ "ready", "request", "refused", "running", "results", "accepted", "done", "resume" }) do
			refused(function(s) s.files[name] = nil end, "files." .. name)
			refused(function(s) s.files[name] = "a/b" end, "files." .. name)
		end
		refused(function(s) s.files = nil end, "files.ready")
	end)

	helpers.it("refuses bounds just outside their range", function()
		refused(function(s) s.max_request_bytes = 127 end, "max_request_bytes")
		refused(function(s) s.max_request_bytes = 128.5 end, "max_request_bytes")
		refused(function(s) s.request_id_pattern = "^[a]{1,12}$" end, "request_id_pattern")
		refused(function(s) s.deadline_seconds.min = 0 end, "deadline_seconds needs")
		refused(function(s) s.deadline_seconds.min = 101 end, "deadline_seconds needs")
		refused(function(s) s.deadline_seconds.default = 101 end, "deadline_seconds needs")
		refused(function(s) s.deadline_seconds.max = nil end, "deadline_seconds needs")
		refused(function(s) s.deadline_seconds.default = 99 end, "below the sum of the step bounds (100 s)")
		refused(function(s) s.log_window_max_lines = 0 end, "log_window_max_lines")
	end)

	helpers.it("requires every verdict", function()
		for index, verdict in ipairs(declaration().verdicts) do
			refused(function(s) table.remove(s.verdicts, index) end, "verdict " .. verdict .. " is not declared")
		end
	end)
end)

helpers.describe("field run declaration: steps and requests", function()
	helpers.it("refuses each malformed step", function()
		refused(function(s) s.steps = {} end, "steps must be a nonempty list")
		for _, id in ipairs({ "a-b", "", "one", FieldRun.ALL_STEPS }) do
			refused(function(s) s.steps[2].id = id end, "invalid or duplicate id")
		end
		refused(function(s) s.steps[1].kind = "other" end, "unknown kind")
		refused(function(s) s.steps[1].disabled = "Not A Code" end, "disabled reason")
		refused(function(s) s.steps[1].signed_app = false end, "signed_app mark")
		refused(function(s) s.steps[1].check = nil end, "names no check")
		refused(function(s) s.steps[1].deadline_seconds = 0 end, "positive deadline")
		refused(function(s) s.steps[2].progress_max_seconds = 9 end, "progress_max_seconds")
		refused(function(s) s.steps[1].progress_max_seconds = 50 end, "progress_max_seconds")
		refused(function(s) s.steps[1].person = "maybe"; s.steps[1].reason = "r" end, "unknown person verdict")
		refused(function(s) s.steps[1].person = "skip" end, "unknown person verdict")
		refused(function(s) s.guard_step = "one" end, "guard_step")
		refused(function(s) s.guard_step = nil end, "guard_step")
	end)

	helpers.it("admits progress equal to the deadline and a person step with its reason", function()
		local spec = declaration()
		spec.steps[2].progress_max_seconds = 10
		spec.steps[1].person, spec.steps[1].reason = "skip", "r"
		spec.steps[1].disabled, spec.steps[1].signed_app = "off_now", true
		FieldRun.validate(spec)
	end)

	helpers.it("admits a request id at the declared length, not one longer or outside the class", function()
		local spec = FieldRun.validate(declaration())
		local function parse(id)
			local request = FieldRun.parse_request(spec,
				Json.encode({ schema = 1, request_id = id, steps = Json.array({ "all" }), deadline_seconds = 50 }))
			return request ~= nil
		end
		helpers.assert_eq(parse(string.rep("a", 12)), true)
		helpers.assert_eq(parse("a"), true)
		helpers.assert_eq(parse(string.rep("a", 13)), false)
		helpers.assert_eq(parse(""), false)
		helpers.assert_eq(parse("a.b"), false)
	end)
end)

helpers.describe("field run log window", function()
	local function window(before, after, max)
		local lines, truncated = FieldRun.log_window(before, after, max or 10)
		return table.concat(lines, ","), truncated
	end

	helpers.it("keeps the lines after the overlap", function()
		helpers.assert_eq({ window({ "a", "b", "c" }, { "b", "c", "d", "e" }) }, { "d,e", false })
		helpers.assert_eq({ window({ "a" }, { "a" }) }, { "", false })
		helpers.assert_eq({ window({ "a", "b" }, { "b", "x" }) }, { "x", false })
	end)

	helpers.it("takes the whole ring as truncated without an overlap", function()
		helpers.assert_eq({ window({ "a" }, { "c", "d" }) }, { "c,d", true })
		helpers.assert_eq({ window({}, { "c" }) }, { "c", false })
		helpers.assert_eq({ window(nil, nil) }, { "", false })
	end)

	helpers.it("keeps the newest lines at the bound and says when it dropped some", function()
		helpers.assert_eq({ window({}, { "1", "2", "3" }, 3) }, { "1,2,3", false })
		helpers.assert_eq({ window({}, { "1", "2", "3" }, 2) }, { "2,3", true })
		helpers.assert_eq({ window({ "0" }, { "0", "1", "2" }, 2) }, { "1,2", false })
	end)
end)

helpers.describe("field run smallest model", function()
	local function model(name, size, url)
		return { name = name, ollama_name = name, urls = { ollama = url or "https://ollama.com/library/" .. name,
			mlx = "https://x/" .. name }, hardware_requirements = { ollama = { download_gb = size },
			mlx = { download_gb = size } } }
	end
	local function catalogue(...) return { { families = { { models = { ... } } } } } end

	helpers.it("takes the smallest, then the name, and an installed one over it", function()
		local all = catalogue(model("c", 2), model("b", 1), model("a", 1), model("d", 3))
		helpers.assert_eq(FieldRun.smallest_model(all, "ollama").name, "a")
		local picked = FieldRun.smallest_model(all, "ollama", function(m) return m.name == "d" or m.name == "c" end)
		helpers.assert_eq(picked.name, "c")
		helpers.assert_eq(picked.download_gb, 2)
		helpers.assert_eq(FieldRun.smallest_model(all, "ollama", function() return "yes" end).name, "a")
	end)

	helpers.it("skips what cannot be pulled or sized", function()
		local all = catalogue(model("z", 1, "https://example.com/z"), model("zero", 0), model("ok", 5))
		helpers.assert_eq(FieldRun.smallest_model(all, "ollama").name, "ok")
		helpers.assert_nil(FieldRun.smallest_model(nil, "ollama"))
		helpers.assert_nil(FieldRun.smallest_model({ { families = "x" }, {} }, "ollama"))
	end)
end)
