--- tests/unit/diagnostics/engine/field_run/test_field_run_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Behaviour (Linux)
--- DESCRIPTION:
--- Each rule the declaration is refused for, and what the module derives from an
--- admitted one.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_run_world")

local FieldRun = require("diagnostics.engine.field_run.field_run")

local protocol = World.protocol
local linux_steps = World.linux_steps
local shipped = World.shipped

--- A declaration refused with exactly this message.
local function refused(message, change_protocol, change_steps)
	local shared, steps = protocol(), linux_steps()
	if change_protocol then change_protocol(shared) end
	if change_steps then change_steps(steps) end
	local ok, err = pcall(FieldRun.declaration, shared, steps)
	helpers.assert_eq(ok, false, message)
	helpers.assert_contains(err, "field run: " .. message)
end

helpers.describe("field run declaration behaviour", function()
	helpers.it("refuses each broken shared rule by name", function()
		refused("unsupported shared declaration", function(p) p.schema = 2 end)
		local ok, err = pcall(FieldRun.declaration, 5, linux_steps())
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "unsupported shared declaration")
		ok, err = pcall(FieldRun.declaration, protocol(), 5)
		helpers.assert_contains(err, "the Linux steps file is not an object")
		refused("files.ready must be a plain file name", function(p) p.files.ready = "a/b" end)
		refused("files.resume must be a plain file name", function(p) p.files.resume = nil end)
		refused("files.ready must be a plain file name", function(p) p.files = nil end)
		refused("documents must list the keys of each file", function(p) p.documents = nil end)
		for _, kind in ipairs({ "ready", "request", "refused", "running", "accepted", "result", "done", "resume" }) do
			refused("documents." .. kind .. " is missing", function(p) p.documents[kind] = nil end)
		end
		refused("max_request_bytes must be an integer of at least 128", function(p) p.max_request_bytes = 127 end)
		refused("max_request_bytes must be an integer of at least 128", function(p) p.max_request_bytes = 200.5 end)
		refused("all_steps must name the every-step word", function(p) p.all_steps = "" end)
		refused("all_steps must name the every-step word", function(p) p.all_steps = 3 end)
		for _, verdict in ipairs({ "pass", "fail", "skip", "timeout" }) do
			refused("verdict " .. verdict .. " is not declared", function(p)
				for index, value in ipairs(p.verdicts) do
					if value == verdict then p.verdicts[index] = "other_" .. verdict end
				end
			end)
		end
		refused("folder.clone is missing", function(p) p.folder.clone = 4 end)
		refused("folder.clone is missing", function(p) p.folder = nil end)
		for _, path in ipairs({ "/a", "a/", "a//b", "a/../b", "a/b c" }) do
			refused("folder.clone must be a plain relative path", function(p) p.folder.clone = path end)
		end
		refused("folder.linux needs a base variable and segments", function(p) p.folder.linux.base = "x" end)
		refused("folder.linux needs a base variable and segments", function(p) p.folder.linux.segments = {} end)
		refused("folder.linux segments must be plain names", function(p) p.folder.linux.segments = { "a/b" } end)
		refused("folder.linux segments must be plain names", function(p) p.folder.linux.segments = { ".." } end)
		refused("steps_file.linux is missing", function(p) p.steps_file.linux = nil end)
		refused("steps_file.linux is missing", function(p) p.steps_file = nil end)
		refused("request_id_pattern is not a rule", function(p) p.request_id_pattern = 3 end)
	end)

	helpers.it("accepts the 128 byte minimum", function()
		local shared = protocol()
		shared.max_request_bytes = 128
		helpers.assert_eq(FieldRun.declaration(shared, linux_steps()).max_request_bytes, 128)
	end)

end)

helpers.describe("field run step declaration behaviour", function()
	helpers.it("refuses each broken step and deadline", function()
		local function steps_refused(message, change) refused(message, nil, change) end
		for _, deadline in ipairs({ { min = 0, default = 480, max = 900 }, { min = 500, default = 480, max = 900 },
			{ min = 60, default = 901, max = 900 }, { min = 60, default = 480 }, { min = 60.5, default = 480, max = 900 } }) do
			steps_refused("deadline_seconds needs min <= default <= max", function(s) s.deadline_seconds = deadline end)
		end
		steps_refused("steps must be a list of 1 to 98 steps", function(s) s.steps = {} end)
		steps_refused("steps must be a list of 1 to 98 steps", function(s)
			for index = 1, 99 do s.steps[index] = s.steps[1] end
		end)
		steps_refused("a step has an invalid or duplicate id", function(s) s.steps[2].id = s.steps[1].id end)
		steps_refused("a step has an invalid or duplicate id", function(s) s.steps[1].id = "all" end)
		steps_refused("a step has an invalid or duplicate id", function(s) s.steps[1].id = "a b" end)
		steps_refused("step field_composer has an undeclared kind", function(s) s.steps[1].kind = "x" end)
		steps_refused("step field_composer names no Linux field check", function(s) s.steps[1].check = "x" end)
		steps_refused("step field_composer needs a positive deadline", function(s) s.steps[1].deadline_seconds = 0 end)
		steps_refused("step field_composer needs one sentence", function(s) s.steps[1].proves = "no period" end)
		steps_refused("step field_composer needs one sentence", function(s) s.steps[1].proves = nil end)
		steps_refused("deadline_seconds.default is below the sum of the step deadlines (450 s)", function(s)
			s.deadline_seconds.default = 449
		end)
		steps_refused("guard_step must name a step outside the requestable list", function(s) s.guard_step = "field_tray" end)
		steps_refused("guard_step must name a step outside the requestable list", function(s) s.guard_step = nil end)
	end)

	helpers.it("accepts a default equal to the steps' sum", function()
		local steps = linux_steps()
		steps.deadline_seconds.default = 450
		helpers.assert_eq(FieldRun.declaration(protocol(), steps).deadline_seconds.default, 450)
		helpers.assert_eq(FieldRun.RELOAD_TRIGGER, "field run")
		helpers.assert_eq(shipped().guard_step, "config_guard")
		helpers.assert_eq(shipped().clone_folder, protocol().folder.clone)
	end)

	helpers.it("refuses a protocol without a Linux steps file and an unreadable declaration file", function()
		local read_declaration = FieldRun.read_declaration
		for _, broken in ipairs({ {}, { steps_file = {} }, { steps_file = { linux = 5 } } }) do
			FieldRun.read_declaration = function() return broken end
			local loaded, refusal = pcall(FieldRun.load, "/shared", "/driver")
			FieldRun.read_declaration = read_declaration
			helpers.assert_eq(loaded, false)
			helpers.assert_contains(refusal, "field run: steps_file.linux is missing")
		end
		local ok, err = pcall(FieldRun.read_declaration, "/nonexistent/x.json")
		helpers.assert_eq(ok, false)
		helpers.assert_eq(err, "field run: the declaration is unreadable: /nonexistent/x.json")
	end)

	helpers.it("uses the installed folder only for an absolute base", function()
		local spec = shipped()
		helpers.assert_nil(FieldRun.folder(spec, function() return "relative" end, nil))
		helpers.assert_eq(FieldRun.folder(spec, function(name)
			helpers.assert_eq(name, spec.installed_folder.base)
			return "/x//"
		end), "/x/" .. table.concat(spec.installed_folder.segments, "/"))
	end)

	helpers.it("turns a check result into its verdict and codes", function()
		local result = { passed = false, steps = { { id = "a", state = "pass" }, { id = "b", state = "fail" },
			{ id = "c", state = "skip" }, { id = "d", state = "fail" } } }
		helpers.assert_eq({ FieldRun.step_outcome(result) }, { "fail", { "fail_b", "fail_d" }, result })
		local passed = { passed = true }
		helpers.assert_eq({ FieldRun.step_outcome(passed) }, { "pass", {}, passed })
		helpers.assert_eq((FieldRun.step_outcome({ passed = "yes" })), "fail")
		local not_run = { not_run = "no_busctl", passed = true }
		helpers.assert_eq({ FieldRun.step_outcome(not_run) }, { "skip", { "no_busctl" }, not_run })
	end)
end)
