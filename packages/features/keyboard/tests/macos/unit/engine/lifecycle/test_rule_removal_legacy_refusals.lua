--- tests/unit/keyboard/engine/lifecycle/test_rule_removal_legacy_refusals.lua

--- ==============================================================================
--- MODULE: Legacy Rule Removal, Answers and Backups
--- DESCRIPTION:
--- The removal of untagged legacy rules rewrites the user's file on request.
--- Every reason not to is answered and logged before anything is published, and
--- nothing is published without a verified backup under a name of its own.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.rule_removal_fixture")

local PATH = Fixture.PATH
local OWNER = Fixture.OWNER
local PERSONAL = Fixture.PERSONAL
local LEGACY = '{"description":"CapsWord","manipulators":[]}'
local ORIGINAL = Fixture.document(PERSONAL .. "," .. LEGACY)
local CLEANED = Fixture.document(PERSONAL)
local CONTEXT = { kind = "legacy context" }
local START = "start [karabiner] Removing legacy " .. OWNER .. " rules from karabiner.json…"
-- What os.date answers at the epoch, in UTC.
local BACKUP = PATH .. "." .. OWNER:lower() .. "-legacy-19700101-000000-"

--- Builds the classification the generator answers.
--- @param conflicts table Rows of { profile_index, rule_index, description }.
--- @return function classify
local function reporting(conflicts)
	local rows = {}
	for index, conflict in ipairs(conflicts) do
		rows[index] = { profile_index = conflict[1], rule_index = conflict[2],
			description = conflict[3], reasons = { "signature" } }
	end
	return function() return rows end
end

--- Runs a callback over the remover at a fixed date.
--- @param options table with_removal options; the legacy file and its
---   classification are the defaults.
--- @param run function fn(env).
local function with_legacy(options, run)
	local merged = { content = ORIGINAL, classify = reporting({ { 1, 2, "CapsWord" } }) }
	for key, value in pairs(options) do merged[key] = value end
	local real_date = os.date
	os.date = function(format) return real_date("!" .. format, 0) end
	local ok, failure = pcall(Fixture.with_removal, merged, run)
	os.date = real_date
	if not ok then error(failure, 0) end
end

--- Runs a removal that must be refused before anything is published.
--- @param options table with_legacy options.
--- @param detail string Expected refusal.
--- @param path any Path given to the removal; the fixture's by default.
--- @param context any Context given to the removal; the fixture's by default.
--- @return table env
local function assert_refused(options, detail, path, context)
	local seen
	with_legacy(options, function(env)
		local before = env.files[PATH]
		if path == nil then path = PATH end
		if context == nil then context = CONTEXT end
		helpers.assert_eq(table.pack(env.Removal.remove_legacy_rules(path, context)),
			{ n = 4, false, detail, 0, nil })
		helpers.assert_eq(env.lines, { START, "error [karabiner] Legacy-rule removal refused — " .. detail
			.. ". karabiner.json was left untouched." })
		helpers.assert_eq(env.files[PATH], before)
		helpers.assert_eq(#env.writes, 0)
		seen = env
	end)
	return seen
end

helpers.describe("Legacy-rule removal refuses before it writes", function()
	helpers.it("without a path or the merge's context, and reads nothing", function()
		for _, path in ipairs({ "", 42, false }) do
			local env = assert_refused({}, "the karabiner.json path is not resolved", path)
			helpers.assert_eq(#env.reads, 0)
		end
		for _, context in ipairs({ "context", false }) do
			local env = assert_refused({}, "the legacy migration context is missing", PATH, context)
			helpers.assert_eq(#env.reads, 0)
		end
	end)

	helpers.it("when the file cannot be read, by its reason or its status", function()
		for _, case in ipairs({
			{ { nil, "error", "permission denied" }, "permission denied" },
			{ { nil, "error" }, "error" },
			{ { ORIGINAL, "error", "identity changed" }, "identity changed" },
			{ { nil, "ok" }, "ok" },
		}) do
			local env = assert_refused({ read = function() return table.unpack(case[1], 1, 3) end },
				"karabiner.json could not be read: " .. case[2])
			helpers.assert_eq(#env.creates, 0)
		end
	end)

	helpers.it("when the file is not a JSON object or cannot be classified", function()
		local prefix = "karabiner.json is not valid JSON: "
		assert_refused({ content = '"text"' }, prefix .. "not an object")
		assert_refused({ content = "null" }, prefix .. "not an object")
		assert_refused({ decode = function() return nil end }, prefix .. "native JSON decoder returned no value.")
		assert_refused({ classify = function() return nil, "two selected profiles" end },
			"karabiner.json cannot be classified: two selected profiles")
	end)

	helpers.it("when the scan and the classification name different rules", function()
		local mismatch = "profile 1 rule 2 is not the classified legacy rule"
		assert_refused({ classify = reporting({ { 1, 2, "Another rule" } }) }, mismatch)
		assert_refused({
			content = Fixture.document(PERSONAL .. "," .. Fixture.MANAGED),
			classify = reporting({ { 1, 2, Fixture.MANAGED_DESCRIPTION } }),
		}, mismatch)
		assert_refused({ classify = reporting({ { 1, 9, "CapsWord" } }) },
			"the byte scan found 0 of the 1 legacy rules")
		local env = assert_refused({ classify = reporting({ { 1, 2, "CapsWord" }, { 2, 1, "CapsWord" } }) },
			"the byte scan found 1 of the 2 legacy rules")
		helpers.assert_eq(#env.creates, 0)
	end)
end)

helpers.describe("Legacy-rule removal needs a verified backup", function()
	helpers.it("publishes nothing when the backup was not created", function()
		assert_refused({ create = function() return false, "exists" end },
			"backup '" .. BACKUP .. "1.bak' was not created (exists): nil")
		assert_refused({ create = function() return false, "error", "disk full" end },
			"backup '" .. BACKUP .. "1.bak' was not created (error): disk full")
		assert_refused({ create = function() error("link raised", 0) end },
			"backup creation raised: link raised")
	end)

	helpers.it("publishes nothing when the backup does not read back", function()
		for _, case in ipairs({
			{ function(content) return content, "error" end, "error" },
			{ function(content) return content:sub(2), "ok" end, "ok" },
			{ function() return nil, "absent" end, "absent" },
		}) do
			assert_refused({ read_back = case[1] },
				"backup '" .. BACKUP .. "1.bak' does not read back as the original bytes (" .. case[2] .. ")")
		end
	end)

	helpers.it("gives each backup of one launch its own name", function()
		with_legacy({}, function(env)
			for index = 1, 2 do
				env.files[PATH] = ORIGINAL
				local backup = BACKUP .. index .. ".bak"
				helpers.assert_eq(table.pack(env.Removal.remove_legacy_rules(PATH, CONTEXT)),
					{ n = 4, true, "removed", 1, backup })
				helpers.assert_eq(env.files[backup], ORIGINAL)
				helpers.assert_eq(env.files[PATH], CLEANED)
				helpers.assert_eq(env.writes[index],
					{ path = PATH, expected = { status = "ok", content = ORIGINAL } })
				helpers.assert_eq(env.lines[2 * index], "success [karabiner] Removed 1 legacy " .. OWNER .. " "
					.. "rule(s) from karabiner.json; the original is kept at '" .. backup .. "'.")
			end
			helpers.assert_eq(env.lines[1], START)
		end)
	end)

	helpers.it("keeps the backup and names it when the publication fails", function()
		for _, case in ipairs({
			{ function() return false, "source changed" end, "source changed" },
			{ function() return false end, "write failed" },
			{ function() error("disk full", 0) end, "disk full" },
		}) do
			with_legacy({ write = case[1] }, function(env)
				local detail = "karabiner.json publication refused: " .. case[2]
				local backup = BACKUP .. "1.bak"
				helpers.assert_eq(table.pack(env.Removal.remove_legacy_rules(PATH, CONTEXT)),
					{ n = 4, false, detail, 0, backup })
				helpers.assert_eq(env.files[backup], ORIGINAL)
				helpers.assert_eq(env.lines, { START, "error [karabiner] Legacy-rule removal refused — "
					.. detail .. ". karabiner.json was left untouched." })
			end)
		end
	end)
end)

helpers.describe("Legacy-rule removal with nothing to do", function()
	helpers.it("succeeds on an absent file without classifying it", function()
		with_legacy({ classify = function() error("not asked", 0) end }, function(env)
			env.files[PATH] = nil
			helpers.assert_eq(table.pack(env.Removal.remove_legacy_rules(PATH, CONTEXT)),
				{ n = 3, true, "absent", 0 })
			helpers.assert_eq(env.lines, { START, "success [karabiner] No karabiner.json at '" .. PATH
				.. "' — no legacy " .. OWNER .. " rule to remove." })
		end)
	end)

	helpers.it("answers « unchanged » with zero rules when none is reported", function()
		with_legacy({ classify = reporting({}) }, function(env)
			helpers.assert_eq(table.pack(env.Removal.remove_legacy_rules(PATH, CONTEXT)),
				{ n = 3, true, "unchanged", 0 })
			helpers.assert_eq(#env.creates + #env.writes, 0)
			helpers.assert_eq(env.lines, { START,
				"success [karabiner] karabiner.json holds no legacy " .. OWNER .. " rule — nothing to remove." })
		end)
	end)

	helpers.it("removes a legacy rule from each profile that holds one", function()
		local function profiles(rules)
			local profile = '{"complex_modifications":{"rules":[' .. rules .. "]}}"
			return '{"profiles":[' .. profile .. "," .. profile .. "]}"
		end
		with_legacy({
			content = profiles(LEGACY .. "," .. PERSONAL .. "," .. LEGACY),
			classify = reporting({ { 1, 1, "CapsWord" }, { 1, 3, "CapsWord" }, { 2, 1, "CapsWord" } }),
		}, function(env)
			local ok, detail, removed = env.Removal.remove_legacy_rules(PATH, CONTEXT)
			helpers.assert_eq({ ok, detail, removed }, { true, "removed", 3 })
			local first = '{"complex_modifications":{"rules":[' .. PERSONAL .. "]}}"
			local second = '{"complex_modifications":{"rules":[' .. PERSONAL .. "," .. LEGACY .. "]}}"
			helpers.assert_eq(env.files[PATH], '{"profiles":[' .. first .. "," .. second .. "]}")
		end)
	end)
end)
