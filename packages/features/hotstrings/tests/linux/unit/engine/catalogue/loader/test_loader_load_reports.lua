--- tests/unit/hotstrings/engine/catalogue/loader/test_loader_load_reports.lua

--- ==============================================================================
--- MODULE: Loader Aggregate Reports — Unit Tests (Linux)
--- DESCRIPTION:
--- What one catalogue load answers and says: refused arguments, sources that
--- did not commit, the fallback snapshots and their receipts, and which entries
--- of a section register at all.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local World = require("tests.support.hotstrings.loader_world")

local function entry(trigger, fields)
	local result = { trigger = trigger, output = "out" }
	for key, value in pairs(fields or {}) do result[key] = value end
	return result
end

local function contains(lines, level, text)
	for _, message in ipairs(Seams.level(lines, level)) do
		if message:find(text, 1, true) then return true end
	end
	return false
end

helpers.describe("loader reports: the aggregate", function()
	helpers.it("loader reports, announces the files asked for and what was loaded", function()
		World.run({ ["a/one.toml"] = World.probe(entry("aa")), ["b/one.toml"] = World.probe(entry("bb")) },
			function(Loader, logs)
				local catalogue
				local lines = logs(function() catalogue = Loader.load_catalogue({ "a/one.toml", "b/one.toml" }) end)
				helpers.assert_eq(Seams.level(lines, "start"), { "Loading hotstrings from 2 file(s)…" })
				helpers.assert_eq(Seams.level(lines, "success"), { "Loaded 2 mapping(s) across 1 categor(ies)." })
				helpers.assert_nil(catalogue.source_receipt, "nothing was deferred")
				helpers.assert_eq(Seams.tags(function() Loader.load_catalogue({ "a/one.toml" }) end),
					{ "hotstrings.engine.loader" })
			end)
	end)

	helpers.it("loader reports, refuses a list of files that is no table", function()
		World.run({}, function(Loader, logs)
			local catalogue
			local lines = logs(function() catalogue = Loader.load_catalogue("one.toml") end)
			helpers.assert_eq(catalogue, { mappings = {}, categories = {}, errors = 1, committed = false })
			helpers.assert_eq(Seams.level(lines, "start"), { "Loading hotstrings from 0 file(s)…" })
			helpers.assert_eq(Seams.level(lines, "error"),
				{ "load_catalogue(): expected table of paths, got string." })
		end)
	end)

	helpers.it("loader reports, returns no mapping at all when one source never committed", function()
		World.run({ ["one.toml"] = World.probe(entry("aa")) }, function(Loader)
			helpers.assert_eq(Loader.load({ "one.toml", "gone.toml" }), {})
			helpers.assert_eq(#Loader.load({ "one.toml" }), 1)
		end)
	end)

	helpers.it("loader reports, says whether a failed source has a snapshot to fall back on", function()
		local documents = { ["one.toml"] = World.probe(entry("aa")) }
		World.run(documents, function(Loader, logs)
			Loader.load_catalogue({ "one.toml" })
			documents["one.toml"] = false
			local lines = logs(function() Loader.load_catalogue({ "one.toml", "new.toml" }) end)
			helpers.assert_eq(Seams.level(lines, "warn"),
				{ "Source 'one.toml' did not commit — retaining its last healthy snapshot." })
			helpers.assert_eq(Seams.level(lines, "error"),
				{ "Source 'new.toml' did not commit and has no healthy snapshot." })
		end)
	end)

end)

helpers.describe("loader reports: snapshots and receipts", function()
	-- A snapshot belongs to one path under one category: nothing else reads it.
	local OTHER_SOURCES = {
		{ kept = "ab", asked = { path = "a", category = "b" } },
		{ kept = { path = "p", category = "x" }, asked = { path = "p", category = "y" } },
		{ kept = "p", asked = { path = "p", category = "mutated" } },
	}
	for index, case in ipairs(OTHER_SOURCES) do
		helpers.it("loader reports, never lends a snapshot to another source (case " .. index .. ")", function()
			local path = type(case.kept) == "table" and case.kept.path or case.kept
			local documents = { [path] = World.probe(entry("aa")) }
			World.run(documents, function(Loader)
				helpers.assert_true(Loader.load_catalogue({ case.kept }).committed)
				documents[path] = false
				helpers.assert_eq(Loader.load_catalogue({ case.asked }).committed, false)
				helpers.assert_true(Loader.load_catalogue({ case.kept }).committed)
			end)
		end)
	end

	helpers.it("loader reports, hands out a receipt only for a committed deferred load", function()
		World.run({ ["one.toml"] = World.probe(entry("aa")) }, function(Loader)
			local deferred = { defer_source_snapshots = true }
			helpers.assert_not_nil(Loader.load_catalogue({ "one.toml" }, deferred).source_receipt)
			helpers.assert_nil(Loader.load_catalogue({ "gone.toml" }, deferred).source_receipt)
			helpers.assert_nil(Loader.load_catalogue({ "one.toml" }).source_receipt)
			helpers.assert_eq(Loader.commit_source_snapshots({}), false, "a foreign receipt commits nothing")
		end)
	end)

	helpers.it("loader reports, frees a dropped receipt's parsed sources", function()
		local documents = { ["one.toml"] = World.probe(entry("aa")) }
		local watched = setmetatable({ documents["one.toml"] }, { __mode = "v" })
		World.run(documents, function(Loader)
			local empty = Loader.capture_source_snapshots()
			Loader.load_catalogue({ "one.toml" })
			local receipt = Loader.capture_source_snapshots()
			helpers.assert_true(Loader.commit_source_snapshots(empty))
			documents["one.toml"] = nil
			receipt = nil
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_nil(receipt)
			helpers.assert_nil(watched[1], "nothing else may hold the source")
		end)
	end)

	helpers.it("loader reports, captures a personal source before its file is read", function()
		local PersonalFiles = require("hotstrings.engine.catalogue.personal_files")
		local root = "/virtual/personal"
		local descriptor = PersonalFiles.describe({ "notes.toml" })
		local expected = PersonalFiles.copy(descriptor)
		World.run({ [root .. "/notes.toml"] = World.probe(entry("aa")) }, function(Loader)
			local catalogue = Loader.load_catalogue({ { path = root .. "/notes.toml", personal_source = descriptor } })
			helpers.assert_eq(catalogue.mappings[1].personal_source, expected)
		end, function()
			for key in pairs(descriptor) do descriptor[key] = nil end
		end)
	end)
end)

-- Entries that must not register, with what the loader says about each.
local SKIPPED = {
	{ name = "turned off", entry = entry("aa", { enabled = false }), level = "debug",
		say = "A hotstring of section 'probe' (entry 1) is turned off." },
	{ name = "with a bad action", entry = entry("aa", { action = 5 }), level = "warn",
		say = "A hotstring of section 'probe' was skipped: its action fields are invalid (bad_action)." },
	{ name = "a template this OS cannot run", entry = entry("aa", { template = true, output = "{clipboard_history:1}" }),
		level = "warn", say = "A template hotstring of section 'probe' (entry 1) was skipped: unavailable_on_os (tag " },
	{ name = "without an output", entry = { trigger = "aa" } },
	{ name = "without a trigger", entry = { output = "out" } },
	{ name = "a template without an output", entry = { trigger = "aa", template = true } },
}

helpers.describe("loader reports: which entries register", function()
	for _, case in ipairs(SKIPPED) do
		helpers.it("loader reports, skips an entry " .. case.name, function()
			World.run({ ["one.toml"] = World.probe(case.entry) }, function(Loader, logs)
				local catalogue
				local lines = logs(function() catalogue = Loader.load_catalogue({ "one.toml" }) end)
				helpers.assert_eq(#catalogue.mappings, 0)
				helpers.assert_eq(catalogue.categories.one.count, 0)
				if case.say then helpers.assert_true(contains(lines, case.level, case.say), case.say) end
				helpers.assert_eq(#Seams.level(lines, "warn"), case.level == "warn" and 1 or 0)
			end)
		end)
	end

	helpers.it("loader reports, keeps what an action entry and a template carry", function()
		World.run({ ["one.toml"] = World.probe(
			entry("run", { action = "run_workflow", workflow = "morning" }),
			entry("tpl", { template = true, output = "{date}" })) }, function(Loader)
			local catalogue = Loader.load_catalogue({ "one.toml" })
			local run = World.mapping(catalogue, "run")
			helpers.assert_eq(run.action, "run_workflow")
			helpers.assert_eq(run.workflow, "morning")
			helpers.assert_eq(run.erase_trigger, true)
			helpers.assert_not_nil(World.mapping(catalogue, "tpl").template)
		end)
	end)

	helpers.it("loader reports, names the unknown conflict languages and keeps the known ones", function()
		World.run({ ["one.toml"] = World.probe(entry("aa", { conflicts = { "fr", "xx" } }),
			entry("bb", { conflicts = { "fr" } })) }, function(Loader, logs)
			local catalogue
			local lines = logs(function() catalogue = Loader.load_catalogue({ "one.toml" }) end)
			helpers.assert_eq(World.mapping(catalogue, "aa").conflicts, { "fr" })
			helpers.assert_eq(Seams.level(lines, "error"),
				{ "A hotstring of 'one/probe' names unknown conflict languages: xx." })
			local tags = Seams.tags(function() Loader.load_catalogue({ "one.toml" }) end)
			helpers.assert_eq(tags, { "hotstrings.engine.loader", "hotstrings.loader" })
		end)
	end)
end)

return helpers
