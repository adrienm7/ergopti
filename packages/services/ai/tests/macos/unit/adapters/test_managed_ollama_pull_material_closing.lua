--- tests/unit/ai/adapters/test_managed_ollama_pull_material_closing.lua

--- ==============================================================================
--- MODULE: Managed Pull Material Closing
--- DESCRIPTION:
--- While the operation directory is being emptied, every step looks again: an
--- entry that appears late stops the next unlink or the directory removal, a
--- foreign directory resumes no lock, and a file already removed stays settled.
--- ==============================================================================

local helpers = require("tests.helpers")
local Pull = require("tests.support.ai.managed_pull_anchor_fixture")
local sealed = Pull.sealed
local refused = Pull.refused

--- Lists the owned directory and runs `after` once the names are collected.
local function listing_then(world, after)
	local calls = 0
	world.listing = function(path)
		calls = calls + 1
		local names = {}
		for name in pairs(world.files) do
			if name:sub(1, #path + 1) == path .. "/" then names[#names + 1] = name:sub(#path + 2) end
		end
		after(calls, names, path)
		return { names = names, truncated = false }
	end
end

--- The capture looks twice before the closing takes its first census.
local FIRST_CLOSING_CENSUS = 3

helpers.describe("closing the operation directory", function()
	helpers.it("unlinks nothing once an entry appears after the closing began", function()
		sealed(function(adapter, world, pull)
			listing_then(world, function(calls, _, path)
				if calls == FIRST_CLOSING_CENSUS then world.put(path .. "/extra", "x") end
			end)
			refused(adapter, pull, 0, "operation_files_not_removed")
			helpers.assert_eq(world.removals, {})
		end)
	end)

	helpers.it("keeps the directory when an entry appears after the last unlink", function()
		sealed(function(adapter, world, pull)
			local added = false
			listing_then(world, function(_, names, path)
				if #names == 0 and not added then
					added = true
					world.put(path .. "/extra", "x")
				end
			end)
			refused(adapter, pull, 0, "operation_files_not_removed")
			helpers.assert_eq(world.removals, { pull.authority, pull.window })
			helpers.assert_eq(world.rmdirs, {})
		end)
	end)

	helpers.it("resumes no retained lock inside a directory that turned foreign", function()
		sealed(function(adapter, world, pull)
			local resumed = 0
			world.remove = { [pull.authority] = function()
				world.remove, world.files[pull.authority] = nil, nil
				return false, "pending", { removed = true }, function()
					resumed = resumed + 1
					return true
				end
			end }
			Pull.unsettled(adapter, pull)
			world.files[pull.directory].permissions = "rwxr-xr-x"
			refused(adapter, pull, 0, "operation_files_not_removed")
			helpers.assert_eq(resumed, 0)
		end)
	end)

	helpers.it("does not examine a removed file again", function()
		sealed(function(adapter, world, pull)
			world.refuse_removal = pull.window
			Pull.unsettled(adapter, pull)
			world.refuse_removal = nil
			world.classify = { [pull.authority] = { nil, "error" } }
			helpers.assert_eq(adapter.retire(pull.task, 0), true)
			helpers.assert_eq(world.rmdirs, { pull.directory })
		end)
	end)
end)

return true
