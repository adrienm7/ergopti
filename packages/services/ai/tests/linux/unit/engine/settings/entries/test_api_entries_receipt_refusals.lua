--- tests/unit/ai/engine/settings/entries/test_api_entries_receipt_refusals.lua

--- ==============================================================================
--- MODULE: API Entries, A Source Receipt That Is Refused
--- DESCRIPTION:
--- No receipt is handed out for a file this build may not write, nor while a save
--- is under way. The refusal is given at once: nothing about the file is asked,
--- so a configuration folder that cannot be resolved then does no harm.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.api_entries_world")
local ConfigPaths = require("settings.engine.paths")

local case, row = World.case, World.row

--- Runs a body while the configuration folder cannot be resolved.
local function without_folder(body)
	local resolve = ConfigPaths.default_config_dir
	ConfigPaths.default_config_dir = function() error("no configuration folder", 0) end
	local ok, result = pcall(body)
	ConfigPaths.default_config_dir = resolve
	if not ok then error(result, 0) end
	return result
end

--- Opens the entries of the world through the configuration folder itself.
local function open_in_folder(world)
	world.replace("settings.engine.paths", ConfigPaths)
	local entries = world.open()
	entries._set_path_for_test(nil)
	return entries
end

--- Runs a body with the world's folder as the configuration folder.
local function in_folder(world, body)
	local resolve = ConfigPaths.default_config_dir
	ConfigPaths.default_config_dir = function() return world.folder end
	local ok, err = pcall(body, open_in_folder(world))
	ConfigPaths.default_config_dir = resolve
	if not ok then error(err, 0) end
end

helpers.describe("api_entries: a receipt that is refused", function()
	case("for a file of another version", function(world)
		world.store({ row("a") }, { version = 9 })
		in_folder(world, function(entries)
			helpers.assert_eq(#entries.list(), 1, "fixture: the file is read")
			helpers.assert_nil(without_folder(entries.capture_source))
		end)
	end)

	case("while a save is under way", function(world)
		world.store({ row("a") })
		in_folder(world, function(entries)
			local asked = 0
			local added = entries.add({ provider = "cerebras", token = "key-b", label = "b" }, true, function()
				local staged = world.read(world.path .. ".tmp")
				if staged then
					asked = asked + 1
					helpers.assert_nil(without_folder(entries.capture_source))
				end
				return true
			end)
			helpers.assert_not_nil(added)
			helpers.assert_eq(asked, 1, "fixture: the save was under way")
			helpers.assert_not_nil(entries.capture_source(), "a receipt is given once it ended")
		end)
	end)
end)
