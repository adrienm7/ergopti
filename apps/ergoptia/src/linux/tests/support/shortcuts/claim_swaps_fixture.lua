--- tests/support/shortcuts/claim_swaps_fixture.lua

--- ==============================================================================
--- MODULE: Owner swaps that expire a key claim
--- DESCRIPTION:
--- The replacements of a claim frame's collaborators that every key owner must
--- notice: the route table, the route function, the file reader, the module.
--- ==============================================================================

local Writer = require("core.text.engine.toml_codec.writer")

--- @param module_name string The owner's module.
--- @return table changes name -> fn(owner, seen); the fixture restores each.
return function(module_name)
	return {
		["another route table"] = function(_, seen)
			package.loaded["settings.engine.paths"] = { config = seen.routes.config }
		end,
		["another route function"] = function(_, seen)
			local path = seen.path
			seen.routes.config = function() return path end
		end,
		["another reader"] = function()
			local read = Writer.read_classified
			Writer.read_classified = function(...) return read(...) end
		end,
		["another module"] = function() package.loaded[module_name] = {} end,
		["a replaced collector"] = function(owner) owner.capture_collision_inventory = function() end end,
	}
end
