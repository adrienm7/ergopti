--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_start_adoption.lua

--- ==============================================================================
--- MODULE: MLX Server Adoption
--- DESCRIPTION:
--- Answers the synchronous /v1/models probe in every shape. Asserts which answers
--- adopt the listening server, and what each abandoned adoption leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

--- Returns opts whose freshness a test can end from a log line.
--- @param world table
--- @param needle string|nil Log text that makes the request stale.
--- @return table opts
local function fresh_until(world, needle)
	local current = true
	world.expire = function() current = false end
	world.on_log = function(_, text)
		if needle and text:find(needle, 1, true) then current = false end
	end
	return { is_current = function() return current end }
end





-- ===========================
-- ===========================
-- ======= 1/ Adoption =======
-- ===========================
-- ===========================

helpers.describe("MLX adoption of a listening server", function()
	F.it("adopts a server that already serves the model", function(world)
		world.probe_body = F.models("other", "/cache/MODEL-A/snapshot")
		world.obj._server_waiters = { { on_cancel = function(...)
			world.note("old waiter cancelled " .. select("#", ...))
		end } }
		local task, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, true)
		helpers.assert_nil(task)
		F.expect_trace(world, { "repo Model-A", "curl check the MLX adoption probe", "reset",
			"old waiter cancelled 0", "hf path Org/Model-A", "Model-A ready" })
		F.expect_list(world.logs, {
			"info Ensuring MLX server for model Model-A…",
			"info Adopting MLX server from a previous session (already serving 'Model-A' on :3460) — skipping cold restart.",
		})
		local owner = world.obj._server_lifecycle_owner
		helpers.assert_nil(owner.task)
		helpers.assert_eq(owner.phase, "adopted")
		helpers.assert_eq(owner.completion_seen, true)
		helpers.assert_eq(owner.settled, false)
		helpers.assert_eq(owner.stop_requested, false)
		helpers.assert_nil(owner.intent)
		helpers.assert_eq(owner.epoch, 1)
		helpers.assert_eq(type(owner.requirement_requests), "table")
		helpers.assert_eq(owner.identity, world.obj._server_identity)
		helpers.assert_eq(owner.identity.model, "Model-A")
		helpers.assert_eq(world.obj._server_target, "Model-A")
		helpers.assert_eq(world.obj._server_port, 3460)
		helpers.assert_eq(world.obj._server_ready, true)
		helpers.assert_eq(#world.obj._server_waiters, 0)

		world.forget()
		local _, again = F.launch(world, "Model-A")
		helpers.assert_eq(again, true)
		F.expect_trace(world, { "repo Model-A", "Model-A ready" })
		F.expect_log(world, "info MLX server already ready for 'Model-A' — reusing.")
		helpers.assert_eq(world.obj._server_lifecycle_owner, owner)
	end)

	F.it("adopts through the repository name in any case", function(world)
		world.repo = "Org/Weights-4bit"
		world.probe_body = F.models("ORG/WEIGHTS-4BIT")
		F.launch(world, "Model-A")
		helpers.assert_eq(world.obj._server_lifecycle_owner.phase, "adopted")
	end)

	F.it("adopts without an endpoint path setter", function(world)
		world.api.set_model_hf_path = nil
		world.probe_body = F.models("Model-A")
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(world.trace[#world.trace], "Model-A ready")
	end)

	for _, case in ipairs({
		{ "an empty answer", "" }, { "no answer", false }, { "broken JSON", "{" }, { "a scalar", "12" },
		{ "no list", '{"data":"Model.A"}' }, { "a list of scalars", '{"data":["Model.A",3]}' },
		{ "an id that is not text", '{"data":[{"id":12}]}' }, { "another model", F.models("Model-B") },
	}) do
		F.it("launches cold on " .. case[1], function(world)
			world.repo = "Org/Repo"
			world.probe_body = case[2]
			local _, accepted = F.launch(world, "Model.A")
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(#world.servers, 1)
			F.expect_no_error(world)
		end)
	end
end)

helpers.describe("MLX adoption of a listening server (2)", function()
	F.it("probes for a model without a name through its repository", function(world)
		world.repo = "Org/Repo"
		world.probe_body = "{}"
		helpers.assert_eq(world.obj.start_server(nil), true)
		F.expect_log(world, "info Ensuring MLX server for model nil…")
		world.servers[1].complete(1)
		world.probe_body = F.models("org/repo")
		helpers.assert_eq(world.obj.start_server(nil), true)
		helpers.assert_eq(world.obj._server_lifecycle_owner.phase, "adopted")
	end)

	F.it("adopts again after an earlier transition of the same manager", function(world)
		helpers.assert_eq(world.obj.stop_server_if_needed(), true)
		world.probe_body = F.models("Model-A")
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(world.obj._server_lifecycle_owner.phase, "adopted")
	end)

	F.it("matches both names literally", function(world)
		world.repo = "Org/Re.o"
		world.probe_body = F.models("org/rexo", "modelxa")
		F.launch(world, "Model.A")
		helpers.assert_eq(#world.servers, 1)
	end)

	F.it("never decodes an empty answer, and trusts the decoder's error over its value", function(world)
		world.on_decode = function(body)
			assert(body == "partial", "only a printed answer is decoded")
			return { data = { { id = "Model-A" } } }, "truncated"
		end
		F.launch(world, "Model-A")
		helpers.assert_eq(#world.servers, 1)
		world.servers[1].complete(1)
		world.probe_body = false
		F.launch(world, "Model-A")
		helpers.assert_eq(#world.servers, 2)
		world.servers[2].complete(1)
		world.probe_body = "partial"
		F.launch(world, "Model-A")
		helpers.assert_eq(#world.servers, 3)
	end)

	F.it("launches cold when the probe raises or curl is refused", function(world)
		world.probe_body = function() error(F.models("Model-A"), 0) end
		F.launch(world, "Model-A")
		helpers.assert_eq(#world.servers, 1)
		world.servers[1].complete(1)
		world.curl_allowed = false
		F.launch(world, "Model-A")
		helpers.assert_eq(#world.servers, 2)
		helpers.assert_eq(#world.queries, 1)
	end)

	F.it("refuses the adoption when the endpoints cannot reset", function(world)
		world.probe_body = F.models("Model-A")
		world.reset_answer = false
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, false)
		F.expect_trace(world, { "repo Model-A", "curl check the MLX adoption probe", "reset",
			"Model-A cancelled endpoint_reset_refused" })
		F.expect_log(world, "error Cross-session adoption refused MLX endpoint reset: false.")
		helpers.assert_nil(world.obj._server_lifecycle_owner)
	end)

	F.it("abandons a request that expires during the probe", function(world)
		local opts = fresh_until(world)
		world.probe_body = function() world.expire() return F.models("Model-A") end
		local _, accepted = F.launch(world, "Model-A", opts)
		helpers.assert_eq(accepted, false)
		F.expect_trace(world, { "repo Model-A", "curl check the MLX adoption probe", "Model-A cancelled stale" })
	end)
end)

helpers.describe("MLX adoption of a listening server (3)", function()
	F.it("abandons a request that expires while its diagnostic is written", function(world)
		world.probe_body = F.models("Model-A")
		local _, accepted = F.launch(world, "Model-A", fresh_until(world, "Adopting MLX server"))
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(world.trace[#world.trace], "Model-A cancelled stale")
		helpers.assert_nil(world.obj._server_lifecycle_owner)
	end)

	F.it("yields to a transition made while its diagnostic is written", function(world)
		world.probe_body = F.models("Model-A")
		world.on_log = function(_, text)
			if text:find("Adopting", 1, true) then world.obj._server_transition_epoch = 8 end
		end
		local _, accepted = F.launch(world, "Model-A")
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(world.trace[#world.trace], "Model-A cancelled superseded")
		helpers.assert_nil(world.obj._server_lifecycle_owner)
		helpers.assert_eq(world.obj._server_transition_epoch, 8)
	end)

	F.it("withholds readiness from a request that expires during publication", function(world)
		world.probe_body = F.models("Model-A")
		local opts = fresh_until(world)
		world.api.set_model_hf_path = function() world.expire() end
		local _, accepted = F.launch(world, "Model-A", opts)
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(world.trace[#world.trace], "Model-A cancelled stale")
	end)

	F.it("contains a success callback that raises", function(world)
		world.probe_body = F.models("Model-A")
		helpers.assert_eq(world.obj.start_server("Model-A", function() error("caller") end), true)
		F.expect_log(world, "error Callback 'MLX server on_success' raised")
	end)
end)
