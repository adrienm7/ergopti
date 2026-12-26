--- tests/unit/keyboard/engine/generator_deploy/world.lua

--- ==============================================================================
--- MODULE: Generator Deploy World
--- DESCRIPTION:
--- The managed-lease fixture with the log lines written through it, the native
--- functions a scenario replaces for its duration, and one personal
--- karabiner.json. Shared by the deploy and the legacy ownership tests.
--- ==============================================================================

local helpers = require("tests.helpers")
local support = require("tests.support.generator_managed_lease_fixture")
local LeaseContract = require("keyboard.adapters.karabiner.lease_contract")

local M = { support = support }

M.PATH = "/home/karabiner/karabiner.json"

-- The start of every managed description, and the name its messages use.
M.MANAGED_TAG = "[" .. LeaseContract.MANAGED_TAG_LABEL .. ":"
M.PRODUCT = LeaseContract.MANAGED_TAG_LABEL:match("^%S+")

local LEVELS = { "trace", "debug", "done", "info", "warn", "error" }

--- Formats a log call as the logger prints it.
--- @param pattern string Format string.
--- @return string line
local function formatted(pattern, ...)
	return select("#", ...) == 0 and pattern or string.format(pattern, ...)
end

--- Runs one scenario over the lease fixture.
--- @param scenario function Receives the fixture with `log`, `replace` and `lines`.
function M.run(scenario)
	support.with_fixture(function(fixture)
		local replaced = {}
		fixture.log = {}

		--- Replaces one field until the scenario ends.
		function fixture.replace(owner, name, value)
			replaced[#replaced + 1] = { owner = owner, name = name, value = rawget(owner, name) }
			owner[name] = value
		end

		--- The lines of one level, in order.
		function fixture.lines(level)
			local found = {}
			for _, entry in ipairs(fixture.log) do
				if entry.level == level then found[#found + 1] = entry.text end
			end
			return found
		end

		local logger = package.loaded["core.logger.engine.logger"]
		for _, level in ipairs(LEVELS) do
			logger[level] = function(_, pattern, ...)
				fixture.log[#fixture.log + 1] = { level = level, text = formatted(pattern, ...) }
			end
		end
		fixture.files = package.loaded["core.fs.adapters.file_system"]

		local ok, failure = xpcall(function() scenario(fixture) end, debug.traceback)
		for index = #replaced, 1, -1 do
			local entry = replaced[index]
			entry.owner[entry.name] = entry.value
		end
		if not ok then error(failure, 0) end
	end)
end

--- One generated document holding one managed rule of the current generation.
--- @return table config
function M.incoming()
	return support.generated_config({ support.managed_rule(support.TOKEN, "normal", "current") })
end

--- A karabiner.json whose only profile holds the given rules.
--- @param rules table|nil Rules of the selected profile.
--- @return table config
function M.personal(rules)
	return { profiles = { {
		name = "Personal", selected = true,
		complex_modifications = { rules = rules or { support.personal_rule("keep me") } },
	} } }
end

--- Puts a document at the karabiner.json path and returns its bytes.
--- @param fixture table Running fixture.
--- @param document table Document to encode.
--- @return string bytes
function M.install(fixture, document)
	local bytes = _G.hs.json.encode(document)
	fixture.file_data[M.PATH] = bytes
	return bytes
end

--- Asserts that a merge refuses, says why in its answer and in one ERROR line,
--- and leaves the file as it was.
--- @param fixture table Running fixture.
--- @param expected string Complete reason.
--- @param ... any Arguments of merge_into_existing_config.
function M.refuses_merge(fixture, expected, ...)
	local before = fixture.file_data[M.PATH]
	fixture.log = {}
	local merged, reason, snapshot, changed = fixture.Generator.merge_into_existing_config(...)
	helpers.assert_nil(merged, "a refused merge gives no document to write")
	helpers.assert_eq(reason, expected)
	helpers.assert_nil(snapshot)
	helpers.assert_nil(changed)
	helpers.assert_eq(fixture.lines("error"), { "Merge aborted: " .. expected .. "." })
	helpers.assert_eq(fixture.file_data[M.PATH], before, "the user's file is untouched")
end

return M
