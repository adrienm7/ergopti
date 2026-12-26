--- tests/unit/ai/engine/mlx/deps/test_deps_streamed_sync_marker.lua

--- ==============================================================================
--- MODULE: MLX Sync Announced Only In The Stream
--- DESCRIPTION:
--- The installer prints its real-sync marker first, minutes before it exits, so
--- the marker reaches the streaming callback and the completion never holds it.
---
--- ROOT CAUSE ENCODED:
--- The end of the run looked for the marker in the completion alone. A real sync
--- was taken for a run that had nothing to do: its window closed at once and
--- never showed that the engine was ready.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.mlx_deps_world_fixture")

-- constants.toml: tooltip.success_banner_autohide_ms
local HIDE_SEC = 1.5

--- The texts and values written to one method of the window.
local function written(world, name)
	local values = {}
	for _, write in ipairs(world.window.writes) do
		if write[1] == name then values[#values + 1] = write[2] or true end
	end
	return values
end

helpers.describe("an MLX sync announced only in the stream", function()
	for name, chunks in pairs({
		["on one line"] = { "VENV_SYNC_RAN\n" },
		["cut by two reads"] = { "VENV_SY", "NC_RAN\n" },
	}) do
		helpers.it("shows that the engine is ready, then closes, with the marker " .. name,
			World.scoped(function(world, checker)
				local task = World.start(world, checker)
				for _, chunk in ipairs(chunks) do task.emit(chunk, "") end
				world.install_runtime()
				task.finish(0, "", "")
				helpers.assert_eq(checker.get_state(), "ready")
				helpers.assert_eq(written(world, "set_step"), { "mlx.deps_step_ready" })
				helpers.assert_eq(written(world, "set_progress"), { 100 })
				helpers.assert_eq(#written(world, "hide"), 0, "the user has time to read it")
				world.running(HIDE_SEC)[1].fire()
				helpers.assert_eq(#written(world, "hide"), 1)
			end))
	end

	helpers.it("shows nothing for a run that had nothing to install", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		task.emit("already in sync\n", "")
		world.install_runtime()
		task.finish(0, "", "")
		helpers.assert_eq(checker.get_state(), "ready")
		helpers.assert_eq(world.window.writes, {})
		helpers.assert_eq(#world.running(HIDE_SEC), 0)
	end))
end)
