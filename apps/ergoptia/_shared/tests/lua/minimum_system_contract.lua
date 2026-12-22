--- _shared/tests/lua/minimum_system_contract.lua

--- ==============================================================================
--- MODULE: Minimum System of a Release Contract
--- DESCRIPTION:
--- Replays minimum_system_vectors.json through the shared Lua port on each Lua
--- driver: what a release's notes state, which running systems it refuses, and
--- which release a channel then offers, from the API's list and from the public
--- feed. Without it, an installed version offered and installed any newer release,
--- even one its own system cannot open (2026-12-22, before the macOS floor rises).
--- ==============================================================================

local Json = require("core.text.engine.json")

local function read(path)
	local handle = assert(io.open(path, "rb"), "cannot open " .. path)
	local text = handle:read("*a")
	handle:close()
	return text
end

--- One release list as the GitHub API gives it.
local function api_list(case)
	local rows = {}
	for index, release in ipairs(case.releases) do
		local line = release.minimum ~= "" and "Minimum system: " .. case.name .. " " .. release.minimum or "Notes"
		rows[index] = string.format('{"tag_name":"%s","published_at":"2026-12-2%dT10:00:00Z","body":"## %s\\n\\n%s\\n"}',
			release.tag, 9 - index, release.tag, line)
	end
	return "[" .. table.concat(rows, ",") .. "]"
end

--- The same list as the public Atom feed gives it.
local function feed_list(case)
	local entries = {}
	for index, release in ipairs(case.releases) do
		local line = release.minimum ~= "" and "Minimum system: " .. case.name .. " " .. release.minimum or "Notes"
		entries[index] = string.format('<entry><updated>2026-12-2%dT10:00:00Z</updated><link rel="alternate" '
			.. 'href="https://github.com/o/r/releases/tag/%s"/><content type="html">&lt;p&gt;%s&lt;/p&gt;</content></entry>',
			9 - index, release.tag, line)
	end
	return assert(require("updater.engine.release_sources").feed_release_list("<feed>" .. table.concat(entries) .. "</feed>", "o", "r"))
end

return function(helpers)
	local data_dir = helpers.driver_root() .. "/../_shared/updater/data/"
	local corpus = Json.decode(read(data_dir .. "minimum_system_vectors.json"))
	local MinimumSystem = require("updater.engine.minimum_system")
	local CheckResult = require("updater.engine.check_result")
	local registry = assert(require("updater.engine.channels").load(Json.decode(read(data_dir .. "channels.json"))))

	for _, case in ipairs(corpus.parse) do
		helpers.it("minimum system parse vector " .. case.id, function()
			helpers.assert_eq(MinimumSystem.parse(case.text), case.floors)
		end)
	end

	for index, case in ipairs(corpus.refuse) do
		helpers.it("minimum system refuse vector " .. index, function()
			local refusal = MinimumSystem.refusal("Minimum system: " .. case.name .. " " .. case.minimum, case.name, case.current)
			helpers.assert_eq(refusal ~= nil, case.refused, case.current .. " against " .. case.minimum)
		end)
	end

	for _, case in ipairs(corpus.pick) do
		for source, list in pairs({ api = api_list(case), feed = feed_list(case) }) do
			helpers.it("minimum system pick vector " .. case.id .. " (" .. source .. ")", function()
				local result = CheckResult.classify(list, {
					registry = registry, channel = case.channel, current = case.installed, installed = case.channel,
					check_only = source == "feed", carries = function() return true end,
					system_refusal = function(chunk)
						return MinimumSystem.refusal(require("updater.engine.release_parser").parse_notes(chunk), case.name, case.system)
					end,
				})
				local expected = case.releases[case.expect_index]
				helpers.assert_eq(result.state, case.state)
				helpers.assert_eq(result.latest, expected and expected.tag or nil)
				helpers.assert_eq(result.withheld and result.withheld.tag or "", case.withheld)
			end)
		end
	end

	helpers.it("a stated line survives the trimmed list copy", function()
		local floors = { macOS = "12.3", WebKitGTK = "2.36" }
		helpers.assert_eq(MinimumSystem.parse(MinimumSystem.line(floors)), floors)
		helpers.assert_nil(MinimumSystem.line({}))
	end)
end
