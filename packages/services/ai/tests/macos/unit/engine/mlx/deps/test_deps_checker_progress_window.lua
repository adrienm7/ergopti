--- tests/unit/ai/engine/mlx/deps/test_deps_checker_progress_window.lua

--- ==============================================================================
--- MODULE: MLX Dependency Checker Progress Window
--- DESCRIPTION:
--- Streams the bootstrap script's markers and lines through the real checker
--- and states what the shared progress window receives: which step, which
--- percentage, which lines, and nothing at all when another operation owns the
--- window or a pause lands between two accesses.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.mlx_deps_world_fixture")

-- The script's markers in the order it prints them: the step each one opens,
-- nil when the next step supersedes it, and the bar position.
local MARKERS = {
	{ name = "VENV_REMOVING", step = "mlx.deps_step_remove", percent = 2 },
	{ name = "UV_INSTALLING", step = "mlx.deps_step_uv", percent = 5 },
	{ name = "UV_INSTALLED", percent = 15 },
	{ name = "PYTHON_INSTALLING", step = "mlx.deps_step_python", percent = 25 },
	{ name = "PYTHON_INSTALLED", percent = 40 },
	{ name = "VENV_CREATING", step = "mlx.deps_step_venv", percent = 50 },
	{ name = "VENV_CREATED", percent = 60 },
	{ name = "DEPS_SYNCING", step = "mlx.deps_step_sync", percent = 70 },
	{ name = "DEPS_SYNCED", percent = 85 },
	{ name = "IMPORT_CHECKING", step = "mlx.deps_step_verify", percent = 92 },
}

--- The window request one step opens.
--- @param subtitle string
--- @return table write
local function shown(subtitle)
	return { "show", { kind = "mlx_install", title = "mlx.install_title", subtitle = subtitle } }
end

--- Starts a bootstrap whose window this checker already claimed.
--- @param world table
--- @param checker table
--- @return table task
local function claimed(world, checker)
	local task = World.start(world, checker)
	helpers.assert_true(task.emit("VENV_SYNC_RAN\n", ""))
	helpers.assert_eq(world.window.session, 1)
	world.clear()
	return task
end





-- ===============================
-- ===============================
-- ======= 1/ Script Steps =======
-- ===============================
-- ===============================

helpers.describe("The MLX bootstrap's progress window", function()
	helpers.it("opens once, when the script announces a real sync", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		helpers.assert_true(task.emit("VENV_SYNC_RAN\n", ""))
		helpers.assert_eq(world.window.writes, { shown("mlx.deps_preparing") })
		helpers.assert_eq(world.logged("debug"), { "Slow-path marker observed (real sync in progress)." })
		world.window.active = false
		helpers.assert_true(task.emit("VENV_SYNC_RAN\n", ""))
		helpers.assert_eq(#world.window.writes, 1, "a window the user closed is not reopened by a repeated marker")
	end))

	helpers.it("follows each step and its share of the bar", World.scoped(function(world, checker)
		local task = claimed(world, checker)
		local expected = {}
		for _, marker in ipairs(MARKERS) do
			if marker.step then expected[#expected + 1] = { "set_step", marker.step } end
			expected[#expected + 1] = { "set_progress", marker.percent }
			helpers.assert_true(task.emit(marker.name .. "\r\n", ""))
		end
		helpers.assert_eq(world.window.writes, expected)
		for _, marker in ipairs(MARKERS) do task.emit(marker.name .. "\n", "") end
		helpers.assert_eq(#world.window.writes, #expected, "a repeated marker moves nothing back")
		for _, text in ipairs(world.logged("info")) do
			helpers.assert_nil(text:find("[script]", 1, true), "a marker is no output line: " .. text)
		end
	end))

	for _, marker in ipairs(MARKERS) do
		if marker.step then
			helpers.it("opens on " .. marker.name .. " when no sync was announced", World.scoped(function(world, checker)
				local task = World.start(world, checker)
				task.emit(marker.name .. "\n", "")
				helpers.assert_eq(world.window.writes, { shown(marker.step), { "set_progress", marker.percent } })
				helpers.assert_eq(world.logged("info"),
					{ "Progress marker '" .. marker.name .. "' observed — updating UI." })
			end))
		end
	end

	-- The marker table has no order: every pair is tried, so one is always met backwards.
	helpers.it("jumps to the further of any two markers of a chunk", function()
		for index = 2, #MARKERS do
			for earlier = 1, index - 1 do
				World.scoped(function(world, checker)
					local task = claimed(world, checker)
					task.emit(MARKERS[index].name .. "\n" .. MARKERS[earlier].name .. "\n", "")
					local moves = {}
					for _, write in ipairs(world.window.writes) do
						if write[1] == "set_progress" then moves[#moves + 1] = write[2] end
					end
					helpers.assert_eq(moves, { math.max(MARKERS[index].percent, MARKERS[earlier].percent) })
				end)()
			end
		end
	end)

	helpers.it("jumps once to the furthest marker of a chunk", World.scoped(function(world, checker)
		local task = claimed(world, checker)
		task.emit("PYTHON_INSTALLED\nUV_INSTALLED\nVENV_CREATED\n", "")
		helpers.assert_eq(world.window.writes, { { "set_progress", 60 } })
	end))

	helpers.it("ignores a marker quoted inside a longer line", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		task.emit("got VENV_SYNC_RAN\nVENV_SYNC_RAN now\n", "")
		helpers.assert_eq(world.events, {})
	end))
end)





-- ==================================
-- ==================================
-- ======= 2/ Forwarded Lines =======
-- ==================================
-- ==================================

helpers.describe("The MLX bootstrap's output lines", function()
	helpers.it("reach the log, the detail line and the terminal area, errors first", World.scoped(function(world, checker)
		local task = claimed(world, checker)
		helpers.assert_true(task.emit("out one\r\n \t\r\nout two\n", "err\n"))
		helpers.assert_eq(world.window.writes, {
			{ "set_detail", "err" }, { "append_log", "err" },
			{ "set_detail", "out one" }, { "append_log", "out one" },
			{ "set_detail", "out two" }, { "append_log", "out two" },
		})
		helpers.assert_eq(world.logged("info"), { "[script] err", "[script] out one", "[script] out two" })
	end))

	helpers.it("are logged only while no window was opened for them", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		helpers.assert_true(task.emit("validating\n", ""))
		helpers.assert_eq(world.logged("info"), { "[script] validating" })
		helpers.assert_eq(world.events, {})
	end))

	helpers.it("keep a last line the process left unterminated", World.scoped(function(world, checker)
		local task = claimed(world, checker)
		helpers.assert_true(task.emit("cut", nil))
		helpers.assert_eq(world.window.writes, {}, "half a line is not shown yet")
		task.finish(0)
		helpers.assert_eq(world.window.writes[1], { "set_detail", "cut" })
	end))

	helpers.it("survive a window that refuses to draw", World.scoped(function(world, checker)
		local task = claimed(world, checker)
		for _, name in ipairs({ "set_detail", "append_log", "set_step", "set_progress" }) do
			world.window.raises[name] = true
		end
		helpers.assert_true(task.emit("line\nUV_INSTALLING\n", ""))
		helpers.assert_eq(world.window.writes, {
			{ "set_detail", "line" }, { "append_log", "line" },
			{ "set_step", "mlx.deps_step_uv" }, { "set_progress", 5 },
		})
	end))
end)





-- ===================================
-- ===================================
-- ======= 3/ Window Ownership =======
-- ===================================
-- ===================================

helpers.describe("A progress window the MLX bootstrap does not own", function()
	local ALL = "VENV_SYNC_RAN\nUV_INSTALLING\nline\n"

	helpers.it("is left alone while another operation shows it", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		world.window.active = true
		helpers.assert_true(task.emit(ALL, ""))
		helpers.assert_eq(world.window.writes, {})
	end))

	helpers.it("is left alone when its state cannot be read", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		world.window.raises.is_active = true
		helpers.assert_true(task.emit(ALL, ""))
		helpers.assert_eq(world.window.writes, {})
	end))

	helpers.it("is left alone after another operation took it over", World.scoped(function(world, checker)
		local task = claimed(world, checker)
		world.window.session = world.window.session + 1
		helpers.assert_true(task.emit("UV_INSTALLING\nline\n", "err\n"))
		helpers.assert_eq(world.window.writes, {})
	end))

	helpers.it("is not claimed by a request the window refused", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		world.window.raises.show = true
		task.emit("VENV_SYNC_RAN\n", "")
		task.emit("line\n", "")
		helpers.assert_eq(world.window.writes, { shown("mlx.deps_preparing") })
		world.clear()
		task.emit("UV_INSTALLING\n", "")
		helpers.assert_eq(world.window.writes, { shown("mlx.deps_step_uv") }, "no progress on a window it could not open")
	end))

	helpers.it("still counts as ours when the window names no session", World.scoped(
		function(world) world.no_session_support = true end,
		function(world, checker)
			local task = World.start(world, checker)
			task.emit("VENV_SYNC_RAN\n", "")
			task.emit("UV_INSTALLING\n", "")
			helpers.assert_eq(world.window.writes, {
				shown("mlx.deps_preparing"), { "set_step", "mlx.deps_step_uv" }, { "set_progress", 5 },
			})
		end))

	helpers.it("still counts as ours when the session cannot be read", World.scoped(function(world, checker)
		local task = claimed(world, checker)
		world.window.raises.session_id = true
		task.emit("UV_INSTALLED\n", "")
		helpers.assert_eq(world.window.writes, { { "set_progress", 15 } })
	end))

	helpers.it("keeps an unreadable session at the claim from binding another one", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		world.window.raises.session_id = true
		-- The window already served five operations before this one.
		world.window.session = 5
		task.emit("VENV_SYNC_RAN\n", "")
		world.window.raises.session_id = nil
		task.emit("UV_INSTALLED\n", "")
		helpers.assert_eq(world.window.writes, { shown("mlx.deps_preparing"), { "set_progress", 15 } })
	end))
end)





-- ==================================
-- ==================================
-- ======= 4/ Pause Mid-Chunk =======
-- ==================================
-- ==================================

helpers.describe("A pause that lands while MLX output is processed", function()
	--- States the window accesses a pause after each admission read still allows.
	--- @param name string
	--- @param prepare function Returns the running task.
	--- @param stdout string
	--- @param stderr string
	--- @param allowed table One list of accesses per read; `done` when the chunk completed.
	local function sweep(name, prepare, stdout, stderr, allowed)
		for read, expected in ipairs(allowed) do
			helpers.it(name .. " stops after admission " .. read, World.scoped(function(world, checker)
				local task = prepare(world, checker)
				world.pause_after(read)
				local accepted = task.emit(stdout, stderr)
				helpers.assert_true(world.paused, "the pause must have landed")
				helpers.assert_eq(world.since_pause(), expected[1])
				helpers.assert_eq(accepted, expected.done == true)
				helpers.assert_eq(#world.logged("info"), expected.lines or 0)
			end))
		end
		helpers.it(name .. " asks for no further admission", World.scoped(function(world, checker)
			local task = prepare(world, checker)
			world.pause_after(#allowed + 1)
			helpers.assert_true(task.emit(stdout, stderr))
			helpers.assert_eq(world.paused, false)
		end))
	end

	sweep("opening the window", World.start, "VENV_SYNC_RAN\n", "", {
		{ "" }, { "" }, { "is_active" }, { "show" }, { "session_id" }, { "", done = true },
	})

	sweep("opening the window on a step", World.start, "UV_INSTALLING\n", "", {
		{ "" }, { "" }, { "is_active", lines = 1 }, { "show", lines = 1 }, { "session_id", lines = 1 },
		{ "session_id", lines = 1 }, { "set_progress", lines = 1, done = true },
	})

	sweep("moving an owned window", claimed, "UV_INSTALLING\n", "", {
		{ "" }, { "" }, { "is_active", lines = 1 }, { "session_id", lines = 1 },
		{ "set_step session_id", lines = 1 }, { "set_progress", lines = 1, done = true },
	})

	sweep("forwarding an output line", claimed, "line\n", "", {
		{ "" }, { "" }, { "session_id", lines = 1 }, { "set_detail session_id", lines = 1 },
		{ "append_log", lines = 1, done = true },
	})

	sweep("forwarding an error line", claimed, "", "line\n", {
		{ "" }, { "" }, { "session_id", lines = 1 }, { "set_detail session_id", lines = 1 },
		{ "append_log", lines = 1, done = true },
	})
end)
