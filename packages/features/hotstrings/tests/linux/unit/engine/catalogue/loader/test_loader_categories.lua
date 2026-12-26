--- tests/unit/hotstrings/engine/catalogue/loader/test_loader_categories.lua

--- ==============================================================================
--- MODULE: Loader Categories and Priorities — Unit Tests (Linux)
--- DESCRIPTION:
--- How one load names a category, orders its sections, applies the configured
--- magic key and resolves the collision priority from the shared tiers file.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local World = require("tests.support.hotstrings.loader_world")

local function entry(trigger)
	return { trigger = trigger, output = "out" }
end

helpers.describe("loader categories: names and order", function()
	helpers.it("loader categories, names a source without a toml stem « unknown »", function()
		World.run({ ["pack"] = World.probe(entry("aa")) }, function(Loader)
			helpers.assert_eq(Loader.load_catalogue({ "pack" }).mappings[1].group, "unknown")
		end)
	end)

	helpers.it("loader categories, lists each section once across the sources of a category", function()
		local data = World.document({ "a", "-", "a", "b" }, { a = { entry("aa") }, b = { entry("bb") } })
		World.run({ ["one.toml"] = data, ["two.toml"] = data }, function(Loader)
			local catalogue = Loader.load_catalogue({ "one.toml", { path = "two.toml", category = "one" } })
			helpers.assert_eq(catalogue.categories.one.sections_order, { "a", "b" })
		end)
	end)

	helpers.it("loader categories, applies a section's declared priority", function()
		local data = World.document({ "a" }, { a = { entry("aa") } }, { section_priorities = { a = 17 } })
		World.run({ ["one.toml"] = data }, function(Loader)
			local catalogue = Loader.load_catalogue({ "one.toml" })
			helpers.assert_eq(catalogue.mappings[1].priority, 17)
			helpers.assert_eq(catalogue.categories.one.sections.a.priority, 17)
		end)
	end)
end)

-- trigger, configured key, shipped key, expected trigger.
local MAGIC = {
	{ name = "replaces the shipped suffix", "btw*", ";", "*", "btw;" },
	{ name = "replaces a trigger that is the key alone", "*", ";", "*", ";" },
	{ name = "keeps an unrelated trigger", "btw", ";", "*", "btw" },
	{ name = "keeps a trigger shorter than the key", "a", ";", "**", "a" },
	{ name = "ignores an empty configured key", "btw*", "", "*", "btw*" },
	{ name = "ignores a missing configured key", "btw*", nil, "*", "btw*" },
	{ name = "ignores a missing shipped key", "btw*", ";", nil, "btw*" },
	{ name = "ignores an empty shipped key", "", ";", "", "" },
	{ name = "takes any word as the configured key", "btw*", "mutated", "*", "btwmutated" },
	{ name = "takes any word as the shipped key", "btwmutated", ";", "mutated", "btw;" },
}

helpers.describe("loader categories: the magic key", function()
	for _, case in ipairs(MAGIC) do
		helpers.it("loader categories, " .. case.name, function()
			World.run({ ["one.toml"] = World.probe(entry(case[1])) }, function(Loader)
				local mappings = Loader.load({ "one.toml" }, { magic_key = case[2], canonical_magic_key = case[3] })
				helpers.assert_eq(mappings[1].trigger, case[4])
			end)
		end)
	end
end)

--- Loads a common and a personal source over a scripted tiers file.
--- @param read function The answer for the tiers file: content, status.
--- @param body function body(priorities, lines, reads)
local function with_tiers(read, body)
	local Writer = require("core.text.engine.toml_codec.writer")
	local original, reads = Writer.read_classified, 0
	Writer.read_classified = function(path, ...)
		if not path:find("priority.json", 1, true) then return original(path, ...) end
		reads = reads + 1
		return read()
	end
	local ok, problem = pcall(World.run, { ["one.toml"] = World.probe(entry("aa")),
		["personal.toml"] = World.probe(entry("bb")) }, function(Loader, logs)
		local catalogue
		local lines = logs(function() catalogue = Loader.load_catalogue({ "one.toml", "personal.toml" }) end)
		body({ catalogue.mappings[1].priority, catalogue.mappings[2].priority }, lines, reads)
	end)
	Writer.read_classified = original
	if not ok then error(problem, 0) end
end

local function holding(content)
	return function() return content, "ok" end
end

-- A tiers file that cannot be used, with the reason the warning ends on.
local UNUSABLE = {
	{ name = "unreadable", read = function() return '{"common":11}', "error" end, reason = "(nil)." },
	{ name = "raising", read = function() error("disk gone", 0) end, reason = "(disk gone)." },
	{ name = "not a table", read = holding("5"), reason = "(5)." },
}

helpers.describe("loader categories: the shared priority tiers", function()
	helpers.it("loader categories, reads the tiers once and reports them", function()
		with_tiers(holding('{"common":11,"package":31,"personal":51}'), function(priorities, lines, reads)
			helpers.assert_eq(priorities, { 11, 51 })
			helpers.assert_eq(reads, 1)
			helpers.assert_eq(Seams.level(lines, "debug"), { "Priority tiers: common=11, package=31, personal=51." })
			helpers.assert_eq(Seams.level(lines, "warn"), {})
		end)
	end)

	helpers.it("loader categories, keeps the shipped tier for a value that is no number", function()
		with_tiers(holding('{"common":"high","personal":51}'), function(priorities)
			helpers.assert_eq(priorities, { 10, 51 })
		end)
	end)

	for _, case in ipairs(UNUSABLE) do
		helpers.it("loader categories, warns once and keeps the shipped tiers when the file is " .. case.name, function()
			with_tiers(case.read, function(priorities, lines, reads)
				helpers.assert_eq(priorities, { 10, 50 })
				helpers.assert_eq(reads, 1)
				helpers.assert_eq(Seams.level(lines, "warn"),
					{ "priority.json unreadable — keeping the default tiers " .. case.reason })
			end)
		end)
	end
end)

return helpers
