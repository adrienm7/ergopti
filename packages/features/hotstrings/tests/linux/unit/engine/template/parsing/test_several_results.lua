--- tests/unit/hotstrings/engine/template/parsing/test_several_results.lua

--- ==============================================================================
--- MODULE: Template Entry Admission And Several Results
--- DESCRIPTION:
--- Which entries the loader admits, why the others are refused, what a personal
--- file may save of their other results, and how one is drawn.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.hotstrings.engine.template.parsing.parsing_world")

local Entry = require("hotstrings.engine.template.entry")
local Results = require("hotstrings.engine.template.results")

--- Admits an entry as a driver with an executor does.
local function admit(entry, executor)
	return Entry.admit(World.engine, entry, { os = "linux", executor = executor ~= false })
end

--- Asserts the refusal of an entry.
local function refused(entry, reason, executor)
	local admitted, refusal = admit(entry, executor)
	helpers.assert_eq(admitted, nil, reason)
	helpers.assert_eq(refusal and refusal.reason, reason)
	return refusal
end

--- An entry with other results.
local function several(alternatives, extra)
	local entry = { template = true, output = "a", alternatives = alternatives }
	for key, value in pairs(extra or {}) do entry[key] = value end
	return entry
end

helpers.describe("template entry admission (hotstring-templates)", function()
	helpers.it("closes the registry file once it is read", function()
		local real_open, handle = io.open, nil
		io.open = function(...)
			handle = real_open(...)
			return handle
		end
		local ok, failure = pcall(Entry.load_engine, World.REGISTRY_PATH, require("core.fs.engine.file_head").read)
		io.open = real_open
		helpers.assert_true(ok, tostring(failure))
		helpers.assert_eq(io.type(handle), "closed file")
	end)

	helpers.it("says why an entry is refused", function()
		refused({ output = "a", alternatives = { "b" } }, "alternatives_without_template")
		refused({ output = "a", template = "yes" }, "template_not_boolean")
		refused({ output = "a", template = true, action = "open" }, "template_with_action")
		refused({ output = "{nope}", template = true }, "unknown_variable")
		refused({ output = "a", template = true }, "executor_missing", false)
	end)
end)

helpers.describe("template entries with several results (hotstring-templates)", function()
	helpers.it("compiles every result of a sound list", function()
		local admitted = admit(several({ "b", "c" }))
		helpers.assert_eq(#admitted.template.results, 3)
		helpers.assert_eq(admitted.template.pick, "choose")
		helpers.assert_eq(admit(several({ "b" }, { pick = "random" })).template.pick, "random")
	end)

	helpers.it("refuses a list that is no list of distinct texts, or too long", function()
		local long = {}
		for index = 1, World.engine.limits.results_max do long[index] = "r" .. index end
		for _, list in ipairs({ "b", {}, { "" }, { 3 }, { "a" }, { "b", "b" }, long }) do
			refused(several(list), "bad_alternatives")
		end
		long[#long] = nil
		helpers.assert_eq(#admit(several(long)).template.results, World.engine.limits.results_max)
	end)

	helpers.it("refuses a mode that does not exist", function()
		refused(several({ "b" }, { pick = "first" }), "bad_pick")
	end)

	helpers.it("names the broken result", function()
		local broken = refused(several({ "b", "{nope}" }), "unknown_variable")
		helpers.assert_eq(broken.result, 3)
		helpers.assert_eq(broken.name, "nope")
		local draw = refused(several({ "{random:#greetings}" }), "not_whole_output")
		helpers.assert_eq(draw.result, 2)
		helpers.assert_eq(draw.pos, 1)
		helpers.assert_eq(draw.name, "random")
	end)

	helpers.it("keeps the whole entry private when one result draws a password", function()
		helpers.assert_eq(World.engine.is_secret(admit(several({ "{password}", "c" })).template), true)
		helpers.assert_eq(World.engine.is_secret(admit(several({ "b" })).template), false)
	end)
end)
