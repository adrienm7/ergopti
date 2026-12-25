--- tests/unit/core/ui/engine/test_component_status_report.lua

--- ==============================================================================
--- MODULE: What A Component Problem Must Carry, And Who Reads It
--- DESCRIPTION:
--- The reports component_status refuses, what it keeps of an accepted one
--- whatever becomes of its notice, and which problems still hold. The tray rows
--- drawn over it are tests/unit/core/lifecycle/test_component_status.lua's.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.ui.engine.component_status"

--- Runs a body over a fresh module with a recording logger.
--- @param body function Receives (Status, logged): logged holds { level, tag, text }.
local function with_status(body)
	local restore = helpers.keep_loaded({ MODULE, "core.logger.engine.shim" })
	local logged = {}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "warn", "error" }) do
		logger[level] = function(tag, text, ...)
			logged[#logged + 1] = { level = level, tag = tag, text = string.format(text, ...) }
		end
	end
	local ok, err = pcall(function()
		package.loaded["core.logger.engine.shim"] = logger
		package.loaded[MODULE] = nil
		body(require(MODULE), logged)
	end)
	restore()
	if not ok then error(err, 0) end
end

--- A valid problem with some fields replaced.
--- @param fields table|nil
--- @return table
local function problem(fields)
	local built = { code = "lib_2", title = "A title", body = "A body" }
	for key, value in pairs(fields or {}) do built[key] = value end
	return built
end

helpers.describe("component_status: what a report must carry", function()
	helpers.it("refuses an incomplete or malformed problem by name and records nothing", function()
		local cases = {
			{ nil, "a problem table is required" }, { "lib", "a problem table is required" },
			{ { title = "t", body = "b" }, "code is required" }, { problem({ code = "" }), "code is required" },
			{ problem({ code = 5 }), "code is required" }, { { code = "c", body = "b" }, "title is required" },
			{ problem({ title = "" }), "title is required" }, { { code = "c", title = "t" }, "body is required" },
			{ problem({ body = "" }), "body is required" }, { problem({ body = {} }), "body is required" },
			{ problem({ code = "Lib" }), "invalid code Lib" }, { problem({ code = "lib-2" }), "invalid code lib-2" },
			{ problem({ code = "lib 2" }), "invalid code lib 2" }, { problem({ code = "-lib" }), "invalid code -lib" },
			{ problem({ active = true }), "active must be a function" },
			{ problem({ active = false }), "active must be a function" },
			{ problem({ degraded = "yes" }), "degraded must be a boolean" },
			{ problem({ degraded = 1 }), "degraded must be a boolean" },
		}
		for index, case in pairs(cases) do
			with_status(function(Status, logged)
				local ok, err = pcall(Status.report, case[1])
				helpers.assert_eq(ok, false, "case " .. index)
				helpers.assert_contains(tostring(err), "component_status.report: " .. case[2])
				helpers.assert_eq({ #Status.problems(), #Status.current(), #logged }, { 0, 0, 0 })
			end)
		end
	end)

	helpers.it("records a problem with or without somewhere to post it", function()
		for name, deps in pairs({ none = false, ["no notifier"] = {}, ["odd deps"] = "bus",
			["mute notifier"] = { notifier = {} } }) do
			with_status(function(Status, logged)
				helpers.assert_eq(Status.report(problem(), deps or nil), true, name)
				helpers.assert_eq(Status.has("lib_2"), true, name)
				helpers.assert_eq(Status.has("lib_3"), false, name)
				helpers.assert_eq(#logged, 1, name)
			end)
		end
	end)

	helpers.it("posts the title and body, and keeps the problem when the post fails", function()
		with_status(function(Status, logged)
			local sent = {}
			local notifier = { send = function(...) sent[#sent + 1] = { ... }; error("no session bus") end }
			helpers.assert_eq(Status.report(problem(), { notifier = notifier }), true)
			helpers.assert_eq(sent, { { "A body", { title = "A title", level = "error", persistent = true } } })
			helpers.assert_eq(#Status.current(), 1)
			helpers.assert_eq({ #logged, logged[2].level, logged[2].tag }, { 2, "error", MODULE })
			helpers.assert_contains(logged[2].text, "no session bus")
		end)
	end)

	helpers.it("a posted notice logs no failure", function()
		with_status(function(Status, logged)
			Status.report(problem(), { notifier = { send = function() end } })
			helpers.assert_eq(#logged, 1)
			helpers.assert_eq(logged[1].level, "warn")
			helpers.assert_contains(logged[1].text, "A body")
		end)
	end)

	helpers.it("keeps the first report of a code, silently for the user", function()
		with_status(function(Status, logged)
			local sent = 0
			local deps = { notifier = { send = function() sent = sent + 1 end } }
			Status.report(problem(), deps)
			helpers.assert_eq(Status.report(problem({ title = "Other" }), deps), false)
			helpers.assert_eq({ sent, #Status.problems(), Status.problems()[1].title }, { 1, 1, "A title" })
			helpers.assert_eq({ #logged, logged[2].level }, { 2, "debug" })
			helpers.assert_contains(logged[2].text, "lib_2")
		end)
	end)
end)

helpers.describe("component_status: who reads the problems", function()
	helpers.it("answers them oldest first, as copies nobody can change", function()
		with_status(function(Status)
			local first = problem({ code = "b" })
			Status.report(first)
			Status.report(problem({ code = "a", degraded = true }))
			first.title = "changed by its reporter"
			local expected = {
				{ code = "b", title = "A title", body = "A body", degraded = false },
				{ code = "a", title = "A title", body = "A body", degraded = true },
			}
			for _, read in ipairs({ "problems", "current" }) do
				local copies = Status[read]()
				helpers.assert_eq(copies, expected, read)
				copies[1].title = "changed by a reader"
				helpers.assert_eq(Status[read](), expected, read)
			end
		end)
	end)

	helpers.it("drops from the current ones only what is proven over", function()
		with_status(function(Status, logged)
			local answers = {
				{ "over", function() return false end }, { "holds", function() return true end },
				{ "unsure", function() return nil end }, { "broken", function() error("cannot look") end }, { "always" },
			}
			for _, answer in ipairs(answers) do Status.report(problem({ code = answer[1], active = answer[2] })) end
			local before = #logged
			local codes = {}
			for index, entry in ipairs(Status.current()) do codes[index] = entry.code end
			helpers.assert_eq(codes, { "holds", "unsure", "broken", "always" })
			helpers.assert_eq(#Status.problems(), 5, "every report stays recorded")
			helpers.assert_eq({ #logged - before, logged[#logged].level }, { 1, "error" })
			helpers.assert_contains(logged[#logged].text, "cannot look")
		end)
	end)
end)
