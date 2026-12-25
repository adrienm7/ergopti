--- tests/unit/ai/ui/menu/models/mutation_manager/test_mutation_models_manager_router_2.lua

--- ==============================================================================
--- MODULE: Models Manager Router Behaviour
--- DESCRIPTION:
--- Behaviour of the models manager: router. The doubles and shared
--- assertions live in tests/support/ai/models_mutation/.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.manager_fixture")
local Kit = require("tests.support.ai.models_mutation.manager_kit")

local eq, same, with_registry, accept, wrappers = Kit.eq, Kit.same, Kit.with_registry, Kit.accept, Kit.wrappers





helpers.describe("models manager: settlement observation", function()
	helpers.it("watches each backend's own owner and calls back once, after both", function()
		with_registry(accept, function(f, token, watched)
			local calls = 0
			local lease, committed = f.manager.when_requirements_settled(token, function() calls = calls + 1 end)
			eq(committed, true)
			eq(type(lease), "table")
			eq(watched[1].owner, { backend = "mlx" })
			eq(watched[2].owner, { backend = "ollama" })
			eq(calls, 0)
			watched[1].callback()
			eq(calls, 0)
			watched[2].callback()
			eq(calls, 1)
			watched[1].callback()
			watched[2].callback()
			eq(calls, 1)
			eq(Fixture.label_count(f, "Requirement snapshot settlement"), 1)
		end)
	end)

	helpers.it("calls back once, after registration, when both are already idle", function()
		with_registry(function(_, entry) entry.callback(); return entry.lease, true end, function(f, token, watched)
			local calls, during = 0, nil
			local lease, committed = f.manager.when_requirements_settled(token, function()
				calls = calls + 1
				during = #watched
			end)
			eq(committed, true)
			eq(calls, 1)
			eq(during, 2)
			eq(type(lease.cancel), "function")
		end)
	end)

	helpers.it("cancels both observations and silences later settlements", function()
		with_registry(accept, function(f, token, watched)
			local calls = 0
			local lease = f.manager.when_requirements_settled(token, function() calls = calls + 1 end)
			eq(lease.cancel(), true)
			eq(watched[1].cancelled, 1)
			eq(watched[2].cancelled, 1)
			watched[1].callback()
			watched[2].callback()
			eq(calls, 0)
		end)
	end)

	helpers.it("refuses a foreign token or a callback that is no function", function()
		with_registry(accept, function(f, token, watched)
			for index, args in ipairs({ { {}, function() end }, { token, "nope" }, { token } }) do
				local lease, committed = f.manager.when_requirements_settled(args[1], args[2])
				eq(lease, nil, index)
				eq(committed, false, index)
			end
			eq(#watched, 0)
			eq(Fixture.lines(f, "error"), {})
		end)
	end)
end)

helpers.describe("models manager: settlement observation", function()
	helpers.it("cancels what it registered and logs the backend that refused", function()
		local refusals = {
			function() error("boom") end,
			function() return "not a lease", true end,
			function(entry) return entry.lease, "yes" end,
		}
		for index, refuse in ipairs(refusals) do
			for position, backend in ipairs({ "mlx", "ollama" }) do
				with_registry(function(n, entry)
					if n == position then return refuse(entry) end
					return entry.lease, true
				end, function(f, token, watched)
					local calls = 0
					local lease, committed = f.manager.when_requirements_settled(token, function() calls = calls + 1 end)
					eq(lease, nil, "refusal " .. index)
					eq(committed, false)
					eq(#watched, position)
					if position == 2 then eq(watched[1].cancelled, 1) end
					eq(Fixture.lines(f, "error"), { backend .. " requirement settlement observation was refused." })
					watched[1].callback()
					if watched[2] then watched[2].callback() end
					eq(calls, 0)
				end)
			end
		end
	end)
end)

helpers.describe("models manager: MLX-only lifecycle", function()
	helpers.it("forwards each reattachment call with its arguments and answer", function()
		for _, wrapper in ipairs(wrappers) do
			Fixture.with({}, function(f)
				local name, count = wrapper[1], wrapper[2]
				eq(f.manager[name]({}, {}), false, name .. " without the primitive")
				local args = { { "session" }, { "opts" } }
				local seen
				f.mlx[name] = function(...) seen = table.pack(...); return "answer" end
				eq(f.manager[name](table.unpack(args, 1, count)), "answer", name)
				eq(seen.n, count, name)
				for i = 1, count do same(seen[i], args[i]) end
			end)
		end
	end)

	helpers.it("opens the model source page on MLX only", function()
		Fixture.with({}, function(f)
			local opened = {}
			f.backend = "mlx"
			eq(f.manager.open_model_source_page("n"), false)
			f.mlx.open_model_source_page = function(name) opened[#opened + 1] = name; return "page" end
			eq(f.manager.open_model_source_page("n"), "page")
			f.backend = "ollama"
			eq(f.manager.open_model_source_page("m"), false)
			eq(opened, { "n" })
		end)
	end)

	helpers.it("asks for the Hugging Face token, else tells the caller it cannot", function()
		Fixture.with({}, function(f)
			local answers = {}
			local function done(value) answers[#answers + 1] = value end
			eq(f.manager.prompt_hf_login(done), false)
			eq(answers, { false })
			eq(Fixture.label_count(f, "Unavailable HuggingFace prompt"), 1)
			eq(f.manager.prompt_hf_login(), false)
			eq(Fixture.label_count(f, "Unavailable HuggingFace prompt"), 1)
			local seen
			f.mlx.prompt_hf_login = function(cb) seen = cb; return "shown" end
			eq(f.manager.prompt_hf_login(done), "shown")
			same(seen, done)
			eq(#answers, 1)
		end)
	end)

	helpers.it("refuses to stop the MLX server without the primitive", function()
		Fixture.with({}, function(f)
			eq(f.manager.stop_mlx_server_if_needed(), false)
			eq(Fixture.lines(f, "error"), { "MLX server stop refused: lifecycle primitive is unavailable." })
		end)
	end)
end)

helpers.describe("models manager: MLX-only lifecycle", function()
	helpers.it("stops the server and reports the settlement to the caller", function()
		Fixture.with({}, function(f)
			local settle, options
			f.mlx.stop_server_if_needed = function(cb, opts) settle, options = cb, opts; return true end
			local given = { force = true }
			local result
			local calls = 0
			eq(f.manager.stop_mlx_server_if_needed(function() calls = calls + 1; return result end, given), true)
			same(options, given)
			eq(Fixture.lines(f, "info"), {})
			eq(settle(), true)
			eq(Fixture.lines(f, "info"), { "MLX server stopped safely." })
			eq(calls, 1)
			result = false
			eq(settle(), false)
			result = true
			eq(settle(), true)
			eq(Fixture.label_count(f, "MLX public stop settlement"), 3)
			f.manager.stop_mlx_server_if_needed(function() error("observer") end)
			eq(settle(), false)
			f.manager.stop_mlx_server_if_needed()
			eq(settle(), true)
		end)
	end)

	helpers.it("answers true only for a literal acceptance, and logs a raising stop", function()
		Fixture.with({}, function(f)
			f.mlx.stop_server_if_needed = function() return "yes" end
			eq(f.manager.stop_mlx_server_if_needed(), false)
			eq(Fixture.lines(f, "error"), {})
			f.mlx.stop_server_if_needed = function() error("signal boom") end
			eq(f.manager.stop_mlx_server_if_needed(), false)
			local errors = Fixture.lines(f, "error")
			eq(#errors, 1)
			local prefix = "MLX server stop raised before signal acceptance: "
			eq(errors[1]:sub(1, #prefix), prefix)
			helpers.assert_true(errors[1]:find("signal boom", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("models manager: download icon and abort", function()
	helpers.it("keeps the original callbacks and forwards icon updates with their answers", function()
		Fixture.with({}, function(f)
			eq(f.deps.update_icon("t"), true)
			eq(f.icons[1], { "t", n = 1 })
			f.icon_result = false
			eq(f.deps.update_icon("u"), false)
			eq(Fixture.label_count(f, "Download icon update"), 2)
			f.deps._orig_update_icon("direct")
			f.deps._orig_reset_menubar()
			eq({ #f.icons, #f.menubar }, { 3, 1 })
		end)
		Fixture.with({ deps = {} }, function(f)
			eq(f.deps.update_icon("t"), true)
			eq(f.deps.reset_menubar(), false)
			eq(f.deps.mark_download_aborted(), true)
			eq(f.labels, {})
		end)
		Fixture.with({ deps = { update_icon = function() error("icon") end } }, function(f)
			eq(f.deps.update_icon("t"), false)
		end)
	end)

	helpers.it("silences the icon after an abort until the abort is cleared", function()
		Fixture.with({}, function(f)
			eq(f.deps.mark_download_aborted(), true)
			eq({ #f.menubar, #f.icons }, { 1, 1 })
			eq(f.labels, { "Download abort menubar reset", "Download abort icon reset" })
			eq(f.icons[1].n, 0)
			eq(f.deps.update_icon("t"), nil)
			eq(#f.icons, 1)
			eq(f.deps.clear_download_abort(), true)
			eq(f.deps.update_icon("t"), true)
			eq(#f.icons, 2)
		end)
	end)

	helpers.it("answers whether both abort resets settled", function()
		for index, case in ipairs({ { false, nil, false }, { nil, false, false }, { false, false, false },
			{ "x", 1, true } }) do
			Fixture.with({}, function(f)
				f.menubar_result, f.icon_result = case[1], case[2]
				eq(f.deps.mark_download_aborted(), case[3], index)
				eq(#f.icons, 1, "a failed menubar reset still resets the icon")
			end)
		end
		for _, broken in ipairs({ "reset_menubar", "update_icon" }) do
			local deps = { update_icon = function() end, reset_menubar = function() end }
			deps[broken] = function() error("boom") end
			Fixture.with({ deps = deps }, function(f) eq(f.deps.mark_download_aborted(), false, broken) end)
		end
	end)

	helpers.it("resets the menubar, falling back to the icon when that fails", function()
		Fixture.with({}, function(f)
			eq(f.deps.reset_menubar(), true)
			eq(#f.icons, 0)
			eq(f.labels, { "Menubar reset" })
			f.menubar_result = false
			eq(f.deps.reset_menubar(), true)
			eq(#f.icons, 1)
			eq(f.icons[1].n, 0)
			eq(Fixture.label_count(f, "Menubar icon fallback reset"), 1)
			f.icon_result = false
			eq(f.deps.reset_menubar(), false)
		end)
		Fixture.with({ deps = { reset_menubar = function() error("m") end, update_icon = function() error("i") end } },
			function(f) eq(f.deps.reset_menubar(), false) end)
		Fixture.with({ deps = { reset_menubar = function() error("m") end } },
			function(f) eq(f.deps.reset_menubar(), false) end)
		Fixture.with({ deps = { reset_menubar = function() return nil end } },
			function(f) eq(f.deps.reset_menubar(), true) end)
		Fixture.with({ deps = { update_icon = function() end } },
			function(f) eq(f.deps.reset_menubar(), true) end)
	end)
end)
