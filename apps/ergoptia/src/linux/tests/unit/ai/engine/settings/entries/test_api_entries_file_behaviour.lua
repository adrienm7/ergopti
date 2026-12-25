--- tests/unit/ai/engine/settings/entries/test_api_entries_file_behaviour.lua

--- ==============================================================================
--- MODULE: API Entries File Behaviour
--- DESCRIPTION:
--- How the private file is staged and renamed, and what every refused step
--- leaves: the previous bytes, no staged copy, and the reason in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.api_entries_world")
local PrivateFile = require("core.fs.engine.private_file")

local case, row, unchanged = World.case, World.row, World.unchanged
local CEREBRAS = { provider = "cerebras", token = "key", label = "label" }

--- A world holding two saved entries, "a" selected, over the secret service.
--- @param world table
--- @return table entries
local function two_saved(world)
	world.secrets = { ["secret-service:a"] = "key-a", ["secret-service:b"] = "key-b" }
	world.store({ row("a", { token = "secret-service:a" }), row("b", { token = "secret-service:b" }) }, { active_id = "a" })
	return world.open()
end

helpers.describe("api_entries: staging the private file", function()
	case("lives in the default configuration folder", function(world)
		local entries = world.open()
		entries._set_path_for_test(nil)
		helpers.assert_eq(entries.path(), require("settings.engine.paths").default_config_dir() .. "/api_keys.json")
	end)

	case("creates a missing folder whatever its name", function(world)
		world.path = world.folder .. "/it's new/nested/api_keys.json"
		local entry = world.open().add(CEREBRAS)
		helpers.assert_eq(world.stored_ids(), { entry.id })
		helpers.assert_nil(world.read(world.path .. ".tmp"))
	end)

	case("replaces a copy an interrupted save left staged", function(world)
		world.write("leftover", world.path .. ".tmp")
		local entry = world.open().add(CEREBRAS)
		helpers.assert_eq(world.stored_ids(), { entry.id })
		helpers.assert_nil(world.read(world.path .. ".tmp"))
	end)

	case("a path without a folder is staged beside it, and no folder is created", function(world)
		local entries, staged, commands = world.open(), {}, {}
		os.execute = function(command) commands[#commands + 1] = command; return 0 end
		entries._set_path_for_test("no_folder_api_keys.json")
		entries._set_private_create_for_test(function(path) staged[#staged + 1] = path; return false, "disk full" end)
		helpers.assert_nil(entries.add(CEREBRAS))
		helpers.assert_eq({ staged, commands }, { { "no_folder_api_keys.json.tmp" }, {} })
	end)

	case("a refused creation removes the partial copy and is reported", function(world)
		local entries = two_saved(world)
		entries._set_private_create_for_test(function(path)
			world.write("partial", path)
			return false, "disk full"
		end)
		helpers.assert_eq(unchanged(world, entries, function() return entries.set_active("b") end), false)
		helpers.assert_eq(world.logged("error", "API entries could not be saved: disk full."), 1)
		entries._set_private_create_for_test(nil)
		helpers.assert_eq(entries.set_active("b"), true, "the shipped creation is back")
	end)

	case("a refused rename removes the staged copy and is reported", function(world)
		local entries = two_saved(world)
		os.rename = function() return nil, "rename refused" end
		helpers.assert_eq(unchanged(world, entries, function() return entries.set_active("b") end), false)
		helpers.assert_eq(world.logged("error", "API entries could not be saved: rename refused."), 1)
	end)
end)

helpers.describe("api_entries: a publication owner that raises", function()
	case("is a refused save, not an accepted one", function(world)
		local name = "core.text.engine.toml_codec.writer"
		world.replace(name, setmetatable({ publish_if_unchanged = function() error("writer down", 0) end }, { __index = require(name) }))
		local entries = two_saved(world)
		helpers.assert_eq(unchanged(world, entries, function() return entries.set_active("b") end), false)
		helpers.assert_eq(world.logged("error", "API entries could not be saved: writer down."), 1)
	end)
end)

helpers.describe("api_entries: another writer during the staging", function()
	--- Runs `change` once the private copy is staged.
	local function after_staging(entries, change)
		entries._set_private_create_for_test(function(path, text)
			local created, problem = PrivateFile.create(path, text)
			change()
			return created, problem
		end)
	end

	case("keeps bytes written meanwhile", function(world)
		local entries = two_saved(world)
		after_staging(entries, function() world.write("foreign") end)
		helpers.assert_eq(entries.set_active("b"), false)
		helpers.assert_eq(world.read(), "foreign")
		helpers.assert_nil(world.read(world.path .. ".tmp"))
		helpers.assert_eq(entries.active().id, "a")
		helpers.assert_eq(world.logged("error", "could not be saved: source changed after private staging."), 1)
	end)

	case("does not create again a file deleted meanwhile", function(world)
		local entries = two_saved(world)
		after_staging(entries, function() os.remove(world.path) end)
		helpers.assert_eq(entries.set_active("b"), false)
		helpers.assert_nil(world.read())
		helpers.assert_nil(world.read(world.path .. ".tmp"))
	end)

	case("does not replace a file that appeared meanwhile", function(world)
		local entries = world.open()
		after_staging(entries, function() world.write("foreign") end)
		helpers.assert_nil(entries.add(CEREBRAS))
		helpers.assert_eq(world.read(), "foreign")
		helpers.assert_eq(world.secrets, {}, "the key stored for this save is deleted")
	end)

	case("one publication refuses every other change until it ends", function(world)
		local entries = two_saved(world)
		local receipt, seen = entries.capture_source(), {}
		after_staging(entries, function()
			seen.active, seen.model, seen.removed = entries.set_active("a"), entries.set_model("a", "other"), entries.remove("a")
			seen.added = { select(2, entries.add(CEREBRAS)) }
			seen.captured, seen.current = entries.capture_source() ~= nil, entries.source_is_current(receipt)
		end)
		helpers.assert_eq(entries.set_active("b"), true)
		helpers.assert_eq(seen, { active = false, model = false, removed = false,
			added = { "API entries are already publishing", true }, captured = false, current = false })
		helpers.assert_eq(world.decoded().active_id, "b")
		helpers.assert_eq(world.stored_ids(), { "a", "b" })
		entries._set_private_create_for_test(nil)
		helpers.assert_eq(entries.set_active("a"), true)
	end)
end)

helpers.describe("api_entries: a rename that never answers", function()
	case("leaves an addition unacknowledged and refuses the next one", function(world)
		local entries = two_saved(world)
		os.rename = function() error("interrupted") end
		local entry, reason, settled = entries.add(CEREBRAS)
		helpers.assert_eq({ entry == nil, reason, settled }, { true, "API entry publication remains unacknowledged", false })
		helpers.assert_eq(#world.cleared, 0, "the file may name the new key")
		helpers.assert_eq(#entries.list(), 3)
		helpers.assert_eq(select(2, entries.add(CEREBRAS)), "API entries are already publishing")
		helpers.assert_eq(entries.set_active("b"), false)
	end)

	case("rolls a selection back", function(world)
		local entries = two_saved(world)
		local rename = os.rename
		os.rename = function() error("interrupted") end
		helpers.assert_eq(entries.set_active("b"), false)
		helpers.assert_eq(entries.active().id, "a")
		os.rename = rename
		helpers.assert_eq(entries.set_active("b"), true)
	end)
end)
