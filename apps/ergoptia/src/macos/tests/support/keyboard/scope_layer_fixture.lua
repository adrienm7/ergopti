--- tests/support/keyboard/scope_layer_fixture.lua

--- ==============================================================================
--- MODULE: Scope Layer Fixture (macOS)
--- DESCRIPTION:
--- Runs the navigation layer participant of a remap scope with the real writer,
--- preset and navigation layer. The file adapter is a disk in memory whose
--- answers a case scripts, and the wheel owner counts what it is asked.
--- ==============================================================================

local M = {}

local helpers  = require("tests.helpers")
local Recorded = require("tests.support.keyboard.recorded_module")

local PATH = "/config/layers.toml"
M.PATH = PATH
M.OWN = "# the user's own layer\n"





-- ====================================
-- ====================================
-- ======= 1/ Doubles and setup =======
-- ====================================
-- ====================================

--- A file adapter holding layers.toml in memory. `world.remove`, `world.write`
--- and `world.read` replace one native answer.
local function memory_disk(world)
	local disk = {}
	function disk.read_with_status(path)
		helpers.assert_eq(path, PATH)
		if world.read then return world.read() end
		if world.content == nil then return nil, "absent" end
		return world.content, "ok"
	end
	function disk.write_if_unchanged(_, content)
		world.writes = world.writes + 1
		if world.write then return world.write(content) end
		world.content = content
		return true
	end
	disk.write_if_unchanged_admitted = disk.write_if_unchanged
	function disk.remove_if_unchanged()
		world.removals = world.removals + 1
		if world.remove then return world.remove() end
		world.content = nil
		return true
	end
	return disk
end

--- Runs one scenario on a fresh participant.
--- @param scenario function(scope, world, log)
function M.with(scenario)
	local world = { writes = 0, removals = 0, reconciles = 0, wheel = true,
		preset = Recorded.read_file(helpers.shared("layouts/data/layers.recommended.toml")) }
	helpers.with_fresh_modules({ "keyboard.engine.layers.nav_layer" }, function()
		Recorded.with("keyboard.engine.layers.scope_layer", {
			["core.fs.engine.paths"] = {
				shared_root = function() return helpers.shared() end,
				shared = function(rel) return helpers.shared(rel) end,
			},
			["settings.engine.paths"] = { get_config_dir = function() return "/config" end },
			["core.fs.adapters.file_system"] = memory_disk(world),
			["shortcuts.engine.layer_wheel"] = { reconcile = function()
				world.reconciles = world.reconciles + 1
				return world.wheel
			end },
		}, function(scope, log) scenario(scope, world, log) end)
	end)
end

--- An acknowledged import and its parent inverse.
function M.committed_import(scope)
	local import = scope.import()
	helpers.assert_eq(import.prepare(), true)
	import.settled(true)
	return assert(scope.inverse(import.receipt()))
end

--- The first two answers of a participant's step.
function M.answer(step)
	local ok, detail = step()
	return { ok, detail }
end

--- A native cleanup that stays pending until `cleanup.settles`.
function M.pending_cleanup(published)
	local cleanup = {}
	function cleanup.run()
		if not cleanup.settles then return false, "lock still held" end
		return true, nil, published
	end
	return cleanup
end

return M
