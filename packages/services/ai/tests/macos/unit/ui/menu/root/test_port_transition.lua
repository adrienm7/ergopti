--- tests/unit/ai/ui/menu/root/test_port_transition.lua

--- ==============================================================================
--- MODULE: AI Menu MLX Port Transition
--- DESCRIPTION:
--- The model page changes the MLX port through the menu: the running server
--- stops first, the new port is stored from that exact stop, then the model
--- restarts on the port it was committed with.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")

--- Raises a plain message, without a source position.
local function raising(message)
	return function() error(message, 0) end
end

--- Builds an MLX menu and hands its port transition to the case.
--- @param state table Persisted keys over an enabled MLX state.
--- @param callback function Receives the world, the transition and the commit port.
local function with_transition(state, callback)
	local stored = { llm_backend = "mlx", llm_enabled = true, llm_model = "qwen" }
	for key, value in pairs(state) do stored[key] = value end
	with_root({ state = stored }, function(world)
		world.build()
		local transition = world.last("page.bind")[1].restart_mlx_for_current_port
		world.forget()
		callback(world, transition, world.port("commit", true))
	end)
end





-- =============================
-- =============================
-- ======= 1/ Transition =======
-- =============================
-- =============================

helpers.describe("AI menu MLX port transition", function()
	helpers.it("stops, commits, then restarts the model on the committed port", function()
		with_transition({}, function(world, transition, commit)
			helpers.assert_eq(transition(4567, commit), true)
			helpers.assert_eq(world.count("commit"), 0, "nothing is stored before the stop settles")
			local request = world.last("models.stop_mlx_server_if_needed")
			helpers.assert_eq(request[2], { kind = "port" })
			helpers.assert_eq(request[1](), true)
			helpers.assert_eq(world.order({ "models.stop_mlx_server_if_needed", "commit",
				"switcher.dispatch_resumable_requirements" }),
				{ "models.stop_mlx_server_if_needed", "commit", "switcher.dispatch_resumable_requirements" })
			helpers.assert_eq(world.last("switcher.dispatch_resumable_requirements"),
				{ "qwen", nil, nil, { silent_notifications = true, _mlx_port = 4567 }, n = 4 })
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	helpers.it("needs a commit it can call", function()
		with_transition({}, function(world, transition)
			helpers.assert_eq(transition(4567, nil), false)
			helpers.assert_eq(world.count("models.stop_mlx_server_if_needed"), 0)
			helpers.assert_eq(world.logged("error"), { "MLX port transition refused: commit callback is unavailable." })
		end)
	end)

	helpers.it("only stores the port on another backend", function()
		with_transition({ llm_backend = "ollama" }, function(world, transition, commit)
			helpers.assert_eq(transition(4567, commit), true)
			world.answers["commit"] = "stored"
			helpers.assert_eq(transition(4567, commit), false)
			helpers.assert_eq(world.count("commit"), 2)
			helpers.assert_eq(world.count("models.stop_mlx_server_if_needed"), 0)
		end)
	end)

	helpers.it("refuses without the exact stop", function()
		with_transition({}, function(world, transition, commit)
			world.models.stop_mlx_server_if_needed = nil
			helpers.assert_eq(transition(4567, commit), false)
			helpers.assert_eq(world.count("commit"), 0)
			helpers.assert_eq(world.logged("error"),
				{ "MLX port transition refused: exact stop primitive is unavailable." })
		end)
	end)

	helpers.it("reports a stop that refuses or raises", function()
		with_transition({}, function(world, transition, commit)
			world.answers["models.stop_mlx_server_if_needed"] = "maybe"
			helpers.assert_eq(transition(4567, commit), false)
			world.answers["models.stop_mlx_server_if_needed"] = raising("no server")
			helpers.assert_eq(transition(4567, commit), false)
			helpers.assert_eq(world.logged("error"), { "MLX port transition stop was refused: maybe.",
				"MLX port transition stop was refused: no server <traceback>" })
		end)
	end)
end)

helpers.describe("AI menu MLX port restart", function()
	helpers.it("lets only the latest transition commit", function()
		with_transition({}, function(world, transition, commit)
			transition(4567, commit)
			transition(4568, commit)
			local stops = world.calls("models.stop_mlx_server_if_needed")
			helpers.assert_eq(stops[1][1](), false)
			helpers.assert_eq(world.count("commit"), 0)
			helpers.assert_eq(stops[2][1](), true)
			helpers.assert_eq(world.last("switcher.dispatch_resumable_requirements")[4]._mlx_port, 4568)
			world.state.llm_backend = "ollama"
			transition(4569, commit)
			world.forget()
			helpers.assert_eq(stops[2][1](), false, "a later choice on another backend also supersedes")
			helpers.assert_eq(world.count("commit"), 0)
		end)
	end)

	helpers.it("restarts nothing when the port was not stored", function()
		with_transition({}, function(world, transition, commit)
			world.answers["commit"] = false
			transition(4567, commit)
			helpers.assert_eq(world.last("models.stop_mlx_server_if_needed")[1](), false)
			helpers.assert_eq(world.count("switcher.dispatch_resumable_requirements"), 0)
		end)
	end)

	helpers.it("restarts nothing without a running MLX model", function()
		for _, change in ipairs({ { "llm_enabled", false }, { "llm_model", "" }, { "llm_model", nil },
			{ "llm_backend", "api" } }) do
			with_transition({}, function(world, transition, commit)
				transition(4567, commit)
				world.state[change[1]] = change[2]
				helpers.assert_eq(world.last("models.stop_mlx_server_if_needed")[1](), true)
				helpers.assert_eq(world.count("commit"), 1)
				helpers.assert_eq(world.count("switcher.dispatch_resumable_requirements"), 0, change[1])
			end)
		end
	end)

	helpers.it("names a restart that was refused, raised or has no owner", function()
		with_transition({}, function(world, transition, commit)
			local function restart()
				transition(4567, commit)
				return world.last("models.stop_mlx_server_if_needed")[1]()
			end
			world.answers["switcher.dispatch_resumable_requirements"] = "queued"
			helpers.assert_eq(restart(), false)
			world.answers["switcher.dispatch_resumable_requirements"] = raising("busy")
			helpers.assert_eq(restart(), false)
			world.switcher.dispatch_resumable_requirements = nil
			helpers.assert_eq(restart(), false)
			helpers.assert_eq(world.logged("error"), {
				"MLX server relaunch on port 4567 was refused: queued.",
				"MLX server relaunch on port 4567 was refused: busy <traceback>",
				"MLX port relaunch owner is unavailable.",
				"MLX server relaunch on port 4567 was refused: false.",
			})
		end)
	end)
end)
