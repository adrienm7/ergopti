--- tests/unit/diagnostics/engine/field_run/test_interrupted_in_app.lua

--- ==============================================================================
--- MODULE: Interrupted In-App Field Run
--- DESCRIPTION:
--- Field report 2026-12-09: the in-app field report's window vanished and
--- its run stopped with nothing said, at the next start either. The next
--- start now finds the latest in-app run its driver died under, from its
--- results folder alone:
--- 1. no done file (a crash): the step is the first accepted step without a
---    result file, the cause "lost";
--- 2. a teardown's interrupted done file: its cause and step;
--- 3. a run the person cancelled, a finished run and a run already reported
---    are not told;
--- 4. telling it marks its done file reported, so it is told once.
--- ==============================================================================

-- The application folder names, from the generated app_dirs table.
local APP_FOLDER = require("core.fs._generated.app_dirs").macos.folder_name
local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local MODULES = { "core.logger.engine.logger", "diagnostics.engine.field_run.field_run",
	"core.lifecycle.engine.shutdown.termination_coordinator", "core.lifecycle.engine.shutdown.emergency_exit" }
local FOLDER = "/Users/u/Library/Application Support/" .. APP_FOLDER .. "/field-run"
local RESULTS = FOLDER .. "/results"

local function read(path)
	local file = assert(io.open(path, "rb"))
	local text = assert(file:read("*a"))
	assert(file:close())
	return text
end

local SPEC_TEXT = read(helpers.driver_root() .. "diagnostics/data/field_run.json")

--- A results folder of in-memory files.
--- @param files table path relative to RESULTS → document (encoded) or true.
--- @return table ports, table state
local function world(files)
	local state = { files = {} }
	for path, document in pairs(files) do
		state.files[RESULTS .. "/" .. path] = type(document) == "table" and Json.encode(document) or document
	end
	local ports = {
		read_declaration = function() return SPEC_TEXT end,
		read = function(path)
			if state.files[path] == nil then return nil, "absent" end
			return state.files[path], "ok"
		end,
		write = function(path, text) state.files[path] = text; return true end,
		iso_now = function() return "2026-12-09T10:30:00Z" end,
		list = function(dir)
			local names, seen = {}, {}
			for path in pairs(state.files) do
				local name = path:sub(1, #dir + 1) == dir .. "/" and path:sub(#dir + 2):match("^[^/]+") or nil
				if name and not seen[name] then seen[name] = true; names[#names + 1] = name end
			end
			return names
		end,
	}
	return ports, state
end

local ACCEPTED = { schema = 1, request_id = "app-20261209T0950Z", steps = { "field_lease", "field_menu_build",
	"field_physical_shortcuts", "field_slow_lines" } }

local function with_engine(body)
	helpers.with_stub_scope(MODULES, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["diagnostics.engine.field_run.field_run"] = nil
		body(require("diagnostics.engine.field_run.field_run"))
	end)
end

helpers.describe("field run: the in-app run its driver died under", function()
	helpers.it("finds a crashed run's step from its result files and tells it once", function()
		with_engine(function(FieldRun)
			local ports, state = world({
				["app-20261208T1000Z/accepted.json"] = { schema = 1, steps = { "field_lease" } },
				["app-20261208T1000Z/done.json"] = { interrupted = false },
				["app-20261209T0950Z/accepted.json"] = ACCEPTED,
				["app-20261209T0950Z/01_field_lease.json"] = { verdict = "pass" },
				["app-20261209T0950Z/02_field_menu_build.json"] = { verdict = "pass" },
				["cli-20261209T0800Z/accepted.json"] = ACCEPTED,
			})
			local run = FieldRun.take_interrupted_in_app({ ports = ports, folder = FOLDER })
			helpers.assert_not_nil(run, "a run without a done file is told")
			helpers.assert_eq(run.request_id, "app-20261209T0950Z", "the latest in-app run, never a collector's")
			helpers.assert_eq(run.index, 3)
			helpers.assert_eq(run.total, 4)
			helpers.assert_eq(run.step, "field_physical_shortcuts")
			helpers.assert_eq(run.kind, "lost")
			helpers.assert_eq(run.dir, RESULTS .. "/app-20261209T0950Z")
			local done = Json.decode(state.files[RESULTS .. "/app-20261209T0950Z/done.json"])
			helpers.assert_eq(done.interrupted, true)
			helpers.assert_eq(done.reported, true)
			helpers.assert_eq(done.cause.step, "field_physical_shortcuts")
			helpers.assert_nil(FieldRun.take_interrupted_in_app({ ports = ports, folder = FOLDER }),
				"a run is told once")
		end)
	end)

	helpers.it("names the cause and step a teardown wrote", function()
		with_engine(function(FieldRun)
			local ports = world({
				["app-20261209T0950Z/accepted.json"] = ACCEPTED,
				["app-20261209T0950Z/01_field_lease.json"] = { verdict = "pass" },
				["app-20261209T0950Z/done.json"] = { interrupted = true, order = { "field_lease" },
					cause = { kind = "reload", reason = "watcher", step = "field_menu_build" } },
			})
			local run = FieldRun.take_interrupted_in_app({ ports = ports, folder = FOLDER })
			helpers.assert_eq(run.kind, "reload")
			helpers.assert_eq(run.reason, "watcher")
			helpers.assert_eq(run.step, "field_menu_build")
			helpers.assert_eq(run.index, 2)
		end)
	end)

	helpers.it("tells nothing of a cancelled, finished or reported run", function()
		with_engine(function(FieldRun)
			for _, done in ipairs({
				{ interrupted = true, cause = { kind = "cancelled", reason = "user_cancelled", step = "field_lease" } },
				{ interrupted = false },
				{ interrupted = true, reported = true },
			}) do
				local ports = world({ ["app-20261209T0950Z/accepted.json"] = ACCEPTED,
					["app-20261209T0950Z/done.json"] = done })
				helpers.assert_nil(FieldRun.take_interrupted_in_app({ ports = ports, folder = FOLDER }))
			end
			helpers.assert_nil(FieldRun.take_interrupted_in_app({ ports = world({}), folder = FOLDER }),
				"no run at all")
		end)
	end)
end)
