--- tests/unit/layouts/engine/registry/test_rows_build_steps.lua

--- ==============================================================================
--- MODULE: Layout Rows Build: Each Step's Refusal (macOS)
--- DESCRIPTION:
--- macOS can refuse a live build at any step: the write, the enabled list, the
--- fresh process, the selection, the probe. Whatever the step, the caller gets
--- one closed code, the previous layout types again, the failed build leaves
--- neither a file nor an enabled source, and the next build is free to run.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Build = require("layouts.engine.registry.rows_build")
local FakeMac = require("tests.support.layouts.rows_fake_mac")
local Scope = require("tests.support.layouts.registry_engine_scope")

local SOURCE = require("tests.support.layouts.rows_small_source").SOURCE
local SYMBOLS = { order = "symbols", edges = false }
local RECORD, FILE = "/C/rows_builds.json", "/L/ErgoptiRows-%d.keylayout"

--- Runs one replacement and returns its only answer.
local function replace(deps, rows, source, module)
	local answers = {}
	local dispatched = (module or Build).replace(source or SOURCE, rows or SYMBOLS,
		function(...) answers[#answers + 1] = table.pack(...) end, deps)
	helpers.assert_eq(#answers, 1, "exactly one answer")
	return answers[1], dispatched
end

local function record_of(mac) return Json.decode(mac.files[RECORD]) end

--- Each step that can refuse: the collaborator, its refusal, the code and the detail.
local STEPS = {
	{ "enable_source", function(_, _, done) done(false, "", "not listed") end, "enable_failed", "not listed" },
	{ "confirm_enabled", function(_, _, done) done(false, nil, "no fresh read") end, "enable_failed", "no fresh read" },
	{ "confirm_enabled", function(_, _, done) done(true, { enabled = false }) end, "requires_logout", "reads the build off" },
	{ "confirm_source", function(_, _, done) done(false, nil, "unreadable") end, "select_refused", "unreadable" },
	{ "confirm_source", function(_, _, done) done(true, { selected = false, id = "ABC" }) end, "select_refused", "does not see the build selected (ABC)" },
	{ "confirm_source", function(_, _, done) done(true, { selected = true }) end, "select_refused", nil },
	{ "probe", function(_, done) done(nil, "source_changed") end, "readback_mismatch", "the keyboard probe answered source_changed" },
}

local function refusal_cases()
	helpers.it("undoes the build and answers the closed code of the step that refused", function()
		for _, with_previous in ipairs({ false, true }) do
			for index, step in ipairs(STEPS) do
				local label = step[1] .. " " .. index
				Build._reset()
				local mac, deps = FakeMac.new()
				if with_previous then replace(deps) end
				local working = deps[step[1]]
				deps[step[1]] = step[2]
				local answer, dispatched = replace(deps, { order = "symbols", edges = true })
				local n = with_previous and 2 or 1
				helpers.assert_eq(dispatched, true, label)
				helpers.assert_eq({ answer[1], answer[2] }, { false, step[3] }, label)
				if step[4] then helpers.assert_contains(answer[3], step[4], label) end
				helpers.assert_eq(answer[4].report.order, "symbols", label)
				helpers.assert_eq(mac.selected, with_previous and "Ergo-L 1" or "Ergo-L", label)
				helpers.assert_nil(mac.files[FILE:format(n)], label)
				helpers.assert_nil(mac.enabled["Ergo-L " .. n], label)
				local record = record_of(mac)
				helpers.assert_eq({ record.n, #record.pending_removal }, { n, 0 }, label)
				helpers.assert_eq(record.current and record.current.name, with_previous and "Ergo-L 1" or nil, label)
				deps[step[1]] = working
				helpers.assert_eq(replace(deps)[1], true, label .. ": the next build runs")
			end
		end
	end)

	helpers.it("undoes a build macOS will not select", function()
		Build._reset()
		local mac, deps = FakeMac.new({ unselectable = { ["Ergo-L 1"] = true } })
		local answer = replace(deps)
		helpers.assert_eq({ answer[1], answer[2], answer[3] }, { false, "select_refused", "invalid_output" })
		helpers.assert_nil(mac.files[FILE:format(1)])
	end)

	helpers.it("keeps a failed build it cannot delete for the next retirement", function()
		Build._reset()
		local mac, deps = FakeMac.new({ undeletable = true, stale_cells = true })
		helpers.assert_eq(replace(deps)[2], "readback_mismatch")
		local pending = record_of(mac).pending_removal
		helpers.assert_eq({ #pending, pending[1].name, pending[1].path }, { 1, "Ergo-L 1", FILE:format(1) })
	end)
end

local function early_refusal_cases()
	helpers.it("touches no input source for a layout or a file it refuses", function()
		local function with(changes) return setmetatable(changes, { __index = SOURCE }) end
		for _, case in ipairs({
			{ with({ convention = "jis" }), "layout_refused", false, "jis" },
			{ with({ text = "not a layout" }), "layout_refused", false, "" },
			{ with({ keyboard_name = "Bad\1" }), "layout_refused", true, "not printable" },
			{ SOURCE, "foreign_file", true, "ErgoptiRows-1.keylayout already exists" },
		}) do
			Build._reset()
			local mac, deps = FakeMac.new()
			if case[2] == "foreign_file" then mac.files[FILE:format(1)] = "the user's own" end
			local answer, dispatched = replace(deps, SYMBOLS, case[1])
			helpers.assert_eq({ answer[1], answer[2], dispatched }, { false, case[2], case[3] })
			helpers.assert_contains(answer[3], case[4], "why " .. case[2])
			helpers.assert_eq(answer[4].report ~= nil, case[3], "the report is there once the options were read")
			helpers.assert_eq(#mac.calls, 0)
			helpers.assert_nil(mac.files[RECORD], "nothing is recorded")
			helpers.assert_eq(mac.files[FILE:format(1)], case[2] == "foreign_file" and "the user's own" or nil)
			mac.files = {}
			helpers.assert_eq(replace(deps)[1], true, "the next build runs")
		end
	end)

	helpers.it("refuses a renamed layout whose cells cannot be read again", function()
		local Rows = require("layouts.engine.composer.keylayout_rows")
		local mac, deps = FakeMac.new()
		Scope.run("layouts.engine.registry.rows_build", { ["layouts.engine.composer.keylayout_rows"] =
			setmetatable({ cells = function() return nil, "no such cell" end }, { __index = Rows }) }, function(Fresh)
			local answer = replace(deps, SYMBOLS, SOURCE, Fresh)
			helpers.assert_eq({ answer[1], answer[2], answer[3] }, { false, "layout_refused", "no such cell" })
			helpers.assert_eq(next(mac.files), nil)
		end)
	end)

	helpers.it("runs one build at a time", function()
		Build._reset()
		local _, deps = FakeMac.new()
		local enable, resume = deps.enable_source, nil
		deps.enable_source = function(path, name, done) resume = function() enable(path, name, done) end end
		local first
		helpers.assert_eq(Build.replace(SOURCE, SYMBOLS, function(...) first = { ... } end, deps), true)
		local second, dispatched = replace(deps)
		helpers.assert_eq({ second[1], second[2], second[4], dispatched }, { false, "busy", {}, false })
		helpers.assert_contains(second[3], "still running")
		helpers.assert_nil(first)
		resume()
		helpers.assert_eq(first[1], true)
		Build.replace(SOURCE, SYMBOLS, function() end, deps)
		deps.enable_source = enable
		helpers.assert_eq(replace(deps)[2], "busy")
		Build._reset()
		helpers.assert_eq(replace(deps)[1], true, "a reset forgets the one in flight")
	end)
end

local function log_cases()
	helpers.it("logs each build and each retirement at the level of its outcome", function()
		Scope.run("layouts.engine.registry.rows_build", {}, function(Fresh, lines)
			local options = {}
			local mac, deps = FakeMac.new(options)
			replace(deps, SYMBOLS, SOURCE, Fresh)
			helpers.assert_eq({ Scope.count(lines, "start"), Scope.count(lines, "success"), lines[1][2] },
				{ 1, 1, "keymap.layout_rows_build" })
			replace(deps, SYMBOLS, SOURCE, Fresh)
			helpers.assert_eq({ Scope.count(lines, "info"), Scope.count(lines, "warn") }, { 1, 0 }, "one build retired")
			options.unselectable = { ["Ergo-L 2"] = true, ["Ergo-L 3"] = true }
			replace(deps, SYMBOLS, SOURCE, Fresh)
			helpers.assert_eq({ Scope.count(lines, "error"), Scope.count(lines, "warn"), mac.selected }, { 1, 1, "Ergo-L" },
				"neither the new build nor the previous one can be selected")
			options.unselectable, options.undeletable = nil, true
			local kept = Scope.count(lines, "warn")
			replace(deps, SYMBOLS, SOURCE, Fresh)
			replace(deps, SYMBOLS, SOURCE, Fresh)
			helpers.assert_true(Scope.count(lines, "warn") > kept, "a file that stays is a warning")
			local disable = deps.disable_source
			deps.disable_source = function(_, _, done) done(false, "", "not listed") end
			local before = Scope.count(lines, "warn")
			replace(deps, SYMBOLS, SOURCE, Fresh)
			deps.disable_source = disable
			helpers.assert_true(Scope.count(lines, "warn") > before, "a retirement refused is a warning")
		end)
	end)
end

local function success_cases()
	helpers.it("reports the build, the keys it proved and the sources still listed", function()
		Build._reset()
		local mac, deps = FakeMac.new()
		local probe, codes = deps.probe, nil
		deps.probe = function(request, done) codes = request.codes; return probe(request, done) end
		local confirm, registered = deps.confirm_enabled, nil
		deps.confirm_enabled = function(name, options, done) registered = options; return confirm(name, options, done) end
		local result = replace(deps)[2]
		local id = "org.unknown.keylayout.Ergo-L 1"
		helpers.assert_eq(result.build, { n = 1, name = "Ergo-L 1", path = FILE:format(1), source_id = "ergol", source_id_seen = id })
		helpers.assert_eq(result.readback, { source_id = id, keys = 13, detail = "13 keys" })
		helpers.assert_eq({ result.ghosts, result.report.order }, { 0, "symbols" })
		helpers.assert_eq(codes, { 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 50, 27, 24 }, "1 to 0, then the edge keys")
		helpers.assert_eq(registered, { register_path = FILE:format(1) })
		helpers.assert_eq(record_of(mac), { schema = 1, n = 1, current = result.build, pending_removal = {} })
		helpers.assert_eq(Build.current(deps), result.build)
	end)

	helpers.it("installs nothing for a choice the layout already types", function()
		Build._reset()
		local mac, deps = FakeMac.new()
		local answer, dispatched = replace(deps, { order = "digits", edges = false })
		helpers.assert_eq(dispatched, true)
		helpers.assert_eq({ answer[1], answer[2].build, answer[2].readback, answer[2].ghosts }, { true, nil, nil, 0 })
		helpers.assert_eq(#mac.calls, 0, "the source layout already types: nothing to select")
	end)

	helpers.it("goes back to the source layout and retires the build for a choice it already types", function()
		Build._reset()
		local mac, deps = FakeMac.new()
		replace(deps)
		local answer = replace(deps, { order = "digits", edges = false })
		helpers.assert_eq({ answer[1], answer[2].build, answer[2].ghosts, mac.selected }, { true, nil, 0, "Ergo-L" })
		helpers.assert_eq({ Build.current(deps), mac.files[FILE:format(1)] }, {})
	end)

	helpers.it("keeps the build typing when the source layout cannot be selected back", function()
		Build._reset()
		local mac, deps = FakeMac.new({ unselectable = { ["Ergo-L"] = true } })
		replace(deps)
		local answer = replace(deps, { order = "digits", edges = false })
		helpers.assert_eq({ answer[1], answer[2], answer[3] }, { false, "select_refused", "invalid_output" })
		helpers.assert_eq(mac.selected, "Ergo-L 1")
		helpers.assert_eq(Build.current(deps).name, "Ergo-L 1")
		helpers.assert_not_nil(mac.files[FILE:format(1)])
	end)
end

helpers.describe("layout rows build: a step macOS refuses", refusal_cases)
helpers.describe("layout rows build: refused before any input source", early_refusal_cases)
helpers.describe("rows build: what a build leaves in the log", log_cases)
helpers.describe("layout rows build: what a build answers", success_cases)
