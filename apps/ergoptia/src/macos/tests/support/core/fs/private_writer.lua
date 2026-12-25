--- tests/support/core/fs/private_writer.lua

--- ==============================================================================
--- MODULE: Private Writer Scenario
--- DESCRIPTION:
--- A publication with a private diagnostic owner over the in-memory tree: the
--- owner collects its fixed categories, and nothing but the settlement notice of
--- a stage may reach the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")

local M = {}

--- The classified source of a readable file.
function M.ok(content) return { status = "ok", content = content } end

--- Runs a scenario with a private writer over /w/a.
--- `write(candidate, expected)` publishes; `owner.categories` holds its reports.
function M.with(content, scenario, options)
	World.with(function(world, fs)
		world.directory(World.LOCK_DIRECTORY)
		if content then world.file("/w/a", content) end
		local owner = { categories = {} }
		function owner.on_error(category) owner.categories[#owner.categories + 1] = category end
		local function write(candidate, expected, path)
			return fs.write_private_if_unchanged(path or "/w/a", candidate, expected, owner.on_error)
		end
		scenario(world, fs, write, owner)
		helpers.assert_eq(world.levels():gsub("info,?", ""), "")
	end, options)
end

return M
