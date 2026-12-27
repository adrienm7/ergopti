--- tests/unit/keyboard/engine/lifecycle/test_rule_removal_publication.lua

--- ==============================================================================
--- MODULE: Rule Removal, Reading and Publishing karabiner.json
--- DESCRIPTION:
--- What the marked-rule removal answers and logs for each state of the file: a
--- path it does not have, a file it cannot read, nothing to do, a done removal
--- and a refused publication. Only the done removal changes the file.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.rule_removal_fixture")

local PATH = Fixture.PATH
local OWNER = Fixture.OWNER
local ORIGINAL = Fixture.document(Fixture.MANAGED .. "," .. Fixture.PERSONAL .. "," .. Fixture.MANAGED)
local START = "start [karabiner] Removing " .. OWNER .. " rules from karabiner.json…"

--- Runs one removal and lists what it answered.
--- @param options table with_removal options.
--- @param path any Path given to the removal.
--- @return table answer { ok, detail, removed }.
--- @return table env Fixture environment.
local function remove(options, path)
	local answer, seen
	Fixture.with_removal(options, function(env)
		answer = table.pack(env.Removal.remove_managed_rules(path))
		seen = env
	end)
	return answer, seen
end

helpers.describe("Marked-rule removal says what it found", function()
	helpers.it("refuses a path it does not have, without reading", function()
		for _, path in ipairs({ "", 42, false }) do
			local answer, env = remove({ content = ORIGINAL }, path)
			helpers.assert_eq(answer, { n = 3, false, "karabiner.json path is not resolved", 0 })
			helpers.assert_eq(#env.reads, 0)
			helpers.assert_eq(env.lines, { START,
				"error [karabiner] Managed-rule removal refused: the karabiner.json path is not resolved." })
		end
	end)

	helpers.it("has nothing to remove from an absent file", function()
		local answer, env = remove({}, PATH)
		helpers.assert_eq(answer, { n = 3, true, "absent", 0 })
		helpers.assert_eq(env.reads, { PATH })
		helpers.assert_eq(env.lines, { START,
			"success [karabiner] No karabiner.json at '" .. PATH .. "' — no " .. OWNER .. " rule to remove." })
	end)

	helpers.it("refuses a file it could not read, by its reason or its status", function()
		for _, case in ipairs({
			{ { nil, "error", "permission denied" }, "permission denied" },
			{ { nil, "error" }, "error" },
			{ { ORIGINAL, "error", "identity changed" }, "identity changed" },
			{ { nil, "ok" }, "ok" },
		}) do
			local answer, env = remove({
				content = ORIGINAL,
				read = function() return table.unpack(case[1], 1, 3) end,
			}, PATH)
			local detail = "karabiner.json could not be read: " .. case[2]
			helpers.assert_eq(answer, { n = 3, false, detail, 0 })
			helpers.assert_eq(#env.writes, 0)
			helpers.assert_eq(env.lines, { START, "error [karabiner] Managed-rule removal refused — " .. detail .. "." })
		end
	end)

	helpers.it("logs why a malformed file was left alone", function()
		local answer, env = remove({ content = "{" }, PATH)
		local detail = "invalid JSON at byte 2: expected a member name"
		helpers.assert_eq(answer, { n = 3, false, detail, 0 })
		helpers.assert_eq(env.files[PATH], "{")
		helpers.assert_eq(env.lines, { START, "error [karabiner] Managed-rule removal refused — " .. detail
			.. ". karabiner.json was left untouched." })
	end)

	helpers.it("answers « unchanged » with zero rules for a file without a marked one", function()
		local answer, env = remove({ content = Fixture.document(Fixture.PERSONAL) }, PATH)
		helpers.assert_eq(answer, { n = 3, true, "unchanged", 0 })
		helpers.assert_eq(#env.writes, 0)
		helpers.assert_eq(env.lines, { START,
			"success [karabiner] karabiner.json holds no " .. OWNER .. " rule — nothing to remove." })
	end)
end)

helpers.describe("Marked-rule removal publishes over the bytes it read", function()
	helpers.it("counts and logs the removed rules", function()
		local answer, env = remove({ content = ORIGINAL }, PATH)
		helpers.assert_eq(answer, { n = 3, true, "removed", 2 })
		helpers.assert_eq(env.files[PATH], Fixture.document(Fixture.PERSONAL))
		helpers.assert_eq(env.writes, { { path = PATH, expected = { status = "ok", content = ORIGINAL } } })
		helpers.assert_eq(env.lines, { START, "success [karabiner] Removed 2 " .. OWNER .. " rule(s) from "
			.. "karabiner.json; personal rules are byte-identical." })
	end)

	helpers.it("names why a publication did not happen", function()
		for _, case in ipairs({
			{ function() return false, "source changed" end, "source changed" },
			{ function() return false end, "write failed" },
			{ function() return nil end, "write failed" },
			{ function() error("disk full", 0) end, "disk full" },
		}) do
			local answer, env = remove({ content = ORIGINAL, write = case[1] }, PATH)
			local detail = "karabiner.json publication refused: " .. case[2]
			helpers.assert_eq(answer, { n = 3, false, detail, 0 })
			helpers.assert_eq(#env.writes, 1)
			helpers.assert_eq(env.lines, { START, "error [karabiner] Managed-rule removal failed — " .. detail .. "." })
		end
	end)
end)
