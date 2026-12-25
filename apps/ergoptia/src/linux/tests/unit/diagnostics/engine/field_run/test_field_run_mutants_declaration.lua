--- tests/unit/diagnostics/engine/field_run/test_field_run_mutants_declaration.lua

--- ==============================================================================
--- MODULE: Field Run Declaration Edges (Linux)
--- DESCRIPTION:
--- The exact refusal, its blamed caller and each inclusive bound of the
--- declaration, and the reading of a declaration file.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_run_world")
local Doubles = require("tests.support.diagnostics.module_doubles")

local FieldRun = require("diagnostics.engine.field_run.field_run")

local HERE = debug.getinfo(1, "S").short_src

local function refusal(change_protocol, change_steps)
	local shared, steps = World.protocol(), World.linux_steps()
	if change_protocol then change_protocol(shared) end
	if change_steps then change_steps(steps) end
	local ok, err = pcall(FieldRun.declaration, shared, steps)
	helpers.assert_eq(ok, false)
	return err
end

helpers.describe("field run declaration refusal text", function()
	helpers.it("names each refused rule in full", function()
		local cases = {
			{ "documents.ready must be a nonempty list", function(p) p.documents.ready = {} end },
			{ "step_id_pattern is not a rule", function(p) p.step_id_pattern = 3 end },
			{ "code_pattern is not a rule", function(p) p.code_pattern = 3 end },
			{ "request_id_pattern is not a ^[class]{1,N}$ rule this module can enforce",
				function(p) p.request_id_pattern = "abc" end },
			{ "result_file_pattern differs from the <NN>_<step id>.json names this module writes",
				function(p) p.result_file_pattern = "x" end },
			{ "verdicts must be a nonempty list", function(p) p.verdicts = {} end },
			{ "reasons must be a nonempty list", function(p) p.reasons = {} end },
			{ "step_kinds must be a nonempty list", function(p) p.step_kinds = {} end },
			{ "folder.linux needs a base variable and segments", function(p) p.folder.linux = nil end },
			{ "folder.linux needs a base variable and segments", function(p) p.folder.linux.base = 3 end },
			{ "folder.linux needs a base variable and segments", function(p) p.folder.linux.base = "bad" end },
		}
		for _, case in ipairs(cases) do
			helpers.assert_contains(refusal(case[2]), "field run: " .. case[1])
		end
		helpers.assert_contains(refusal(nil, function(s)
			s.steps[#s.steps].check = "x"
		end), "field run: step driver_reload is neither a Linux field check nor the timed reload")
	end)

	helpers.it("points each refusal at the line that asked", function()
		local function at_caller(change, message)
			local shared, steps = World.protocol(), World.linux_steps()
			change(shared)
			local line
			local function ask()
				line = debug.getinfo(1, "l").currentline + 1
				local spec = FieldRun.declaration(shared, steps)
				return spec
			end
			local ok, err = pcall(ask)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, HERE .. ":" .. line .. ": field run: " .. message)
		end
		at_caller(function(p) p.schema = 2 end, "unsupported shared declaration")
		at_caller(function(p) p.reasons = {} end, "reasons must be a nonempty list")
	end)

	helpers.it("points a refused steps file at the line that asked", function()
		local line
		local function ask()
			line = debug.getinfo(1, "l").currentline + 1
			local relative = FieldRun.steps_relative(5)
			return relative
		end
		local ok, err = pcall(ask)
		helpers.assert_eq(ok, false)
		local prefix = require("core.lifecycle.engine.dev_source").DRIVER_SUBPATH:sub(2) .. "/"
		helpers.assert_eq(err, HERE .. ":" .. line .. ": field run: steps_file.linux is not inside " .. prefix)
	end)
end)

helpers.describe("field run declaration inclusive bounds", function()
	helpers.it("accepts a code as long as its rule allows and no longer", function()
		local spec = World.shipped()
		helpers.assert_eq(spec.is_code(("a"):rep(64)), true)
		helpers.assert_eq(spec.is_code(("a"):rep(65)), false)
		helpers.assert_eq(spec.steps_file, World.protocol().steps_file.linux)
	end)

	helpers.it("accepts deadline bounds that meet", function()
		for _, deadline in ipairs({ { min = 1, default = 480, max = 900 }, { min = 480, default = 480, max = 900 },
			{ min = 60, default = 480, max = 480 } }) do
			local steps = World.linux_steps()
			steps.deadline_seconds = deadline
			helpers.assert_eq(FieldRun.declaration(World.protocol(), steps).deadline_seconds, deadline)
		end
	end)

	helpers.it("accepts 98 steps of one second each", function()
		local steps = World.linux_steps()
		local first = steps.steps[1]
		steps.steps = {}
		for index = 1, 98 do
			steps.steps[index] = { id = "s" .. index, kind = first.kind, check = first.check, deadline_seconds = 1,
				proves = first.proves }
		end
		helpers.assert_eq(#FieldRun.declaration(World.protocol(), steps).steps, 98)
	end)

	helpers.it("names the variable an installed folder lacks", function()
		local spec = World.shipped()
		local folder, why = FieldRun.folder(spec, function() return nil end)
		helpers.assert_nil(folder)
		helpers.assert_eq(why, spec.installed_folder.base .. " is not set")
	end)
end)

helpers.describe("field run declaration file reading", function()
	helpers.it("refuses a read or a close that did not succeed", function()
		local function raising() error("broken", 0) end
		local function good_read() return "{}" end
		local function good_close() return true end
		local handles = {
			{ read = raising, close = good_close },
			{ read = function() return nil end, close = good_close },
			{ read = good_read, close = raising },
			{ read = good_read, close = function() return false end },
		}
		for index, handle in ipairs(handles) do
			Doubles.with({ ["core.fs.engine.regular_file_reader"] = { open_source = function() return handle end } },
				nil, function()
					local ok, err = pcall(FieldRun.read_declaration, "/decl")
					helpers.assert_eq(ok, false, "handle " .. index)
					helpers.assert_eq(err, "field run: the declaration could not be read and closed: /decl")
				end)
		end
	end)
end)
