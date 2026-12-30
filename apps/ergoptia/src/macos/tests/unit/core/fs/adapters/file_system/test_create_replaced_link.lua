--- tests/unit/core/fs/adapters/file_system/test_create_replaced_link.lua

--- ==============================================================================
--- MODULE: FileSystem Creation Through A Replaced Link
--- DESCRIPTION:
--- A parent link can be replaced by another one that names the same folder. The
--- route is no longer the one that was proven, so nothing is published through
--- it, and the answer is one of the three statuses a caller can read.
--- ==============================================================================

local helpers = require("tests.helpers")
local Tree = require("tests.support.core.fs.memory_tree")
local World = require("tests.support.core.fs.memory_world")

local LINK, FOLDER, NEW = "/w/link", "/w/folder", "/w/folder/file"
local STATUSES = { created = true, exists = true, error = true }

--- Creates a file through the link, changing something before its nth look.
--- @param nth number Look concerned, 0 for none.
--- @param change function Receives the world and the path; may answer the look.
--- @return table result Packed answers.
--- @return string|nil bytes Content published in the folder.
--- @return number looks Looks at the link.
--- @return number|nil before Looks made before the file was published.
local function create(nth, change)
	local result, bytes, before
	local looks = 0
	World.with(function(world, fs)
		world.directory(World.LOCK_DIRECTORY)
		world.directory(FOLDER)
		world.link(LINK, FOLDER)
		world.before.symlinkAttributes = function(path)
			if path ~= LINK then return nil end
			looks = looks + 1
			if looks == nth then return change(world, path) end
		end
		world.before.link = function() before = looks end
		result = table.pack(fs.create_if_absent(LINK .. "/file", "abc"))
		bytes = world.bytes(NEW)
	end)
	return result, bytes, looks, before
end

helpers.describe("FileSystem.create_if_absent through a replaced link", function()
	helpers.it("publishes nothing once the proven link is another one to the same folder", function()
		local whole, bytes, looks, before = create(0)
		helpers.assert_eq({ whole[1], whole[2], bytes }, { true, "created", "abc" })
		local refusals = 0
		for nth = 1, looks do
			local result, published = create(nth, function(world)
				world.nodes[LINK] = nil
				world.link(LINK, FOLDER)
			end)
			if result[1] == true then
				helpers.assert_eq({ result[2], published }, { "created", "abc" }, "before look " .. nth)
				-- A link replaced before the first proof is simply the proven one: nothing is owed.
				-- The last look before the publication reads only where the link leads.
				if nth < before then helpers.assert_eq(result[3], nil, "before look " .. nth) end
			else
				refusals = refusals + 1
				helpers.assert_eq({ result[2], published }, { "error", nil }, "before look " .. nth)
			end
		end
		helpers.assert_true(refusals >= before / 2, "most looks compare the link with the proven one: " .. refusals)
	end)

	helpers.it("answers a status its callers know when one look sees another link", function()
		local _, _, looks = create(0)
		for nth = 1, looks do
			local result = create(nth, function(world, path)
				local seen = Tree.describe(world.nodes[path])
				seen.ino = seen.ino + 1000
				return world.reply(seen)
			end)
			helpers.assert_eq(STATUSES[result[2]], true, "look " .. nth .. ": " .. tostring(result[2]))
			helpers.assert_eq(result[1], result[2] == "created", "look " .. nth)
		end
	end)
end)

return true
