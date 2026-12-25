--- tests/unit/ai/ui/menu/models/mutation_manager/test_mutation_selector_page_api.lua

--- ==============================================================================
--- MODULE: Model Selector Page Api Behaviour
--- DESCRIPTION:
--- Behaviour of the model selector page: api. The doubles and shared
--- assertions live in tests/support/ai/models_mutation/.
--- ==============================================================================

local helpers = require("tests.helpers")
local Kit = require("tests.support.ai.models_mutation.selector_kit")

local eq, same, count, calls, lines, with = Kit.eq, Kit.same, Kit.count, Kit.calls, Kit.lines, Kit.with
local UNBOUND, local_rows = Kit.UNBOUND, Kit.local_rows





helpers.describe("model selector page: binding", function()
	helpers.it("refuses a context missing any owner", function()
		local functions = { "switch_model", "disable_model", "save_prefs", "update_menu", "is_paused",
			"get_display_model_name", "hf_token_set", "restart_mlx_for_current_port", "config_reason" }
		local tables = { "state", "models_mgr", "settings_mgr", "DEFAULT_STATE" }
		for _, list in ipairs({ functions, tables }) do
			for _, name in ipairs(list) do
				with(function(f)
					f.ctx[name] = "wrong"
					local ok, err = pcall(f.Page.bind, f.ctx)
					eq(ok, false, name)
					helpers.assert_true(err:find("model_selector_page.bind requires ctx." .. name, 1, true) ~= nil, err)
					eq(f.Page.is_bound(), false)
				end, UNBOUND)
			end
		end
	end)

	helpers.it("builds the custom-model owner over the live context and refreshes on change", function()
		with(function(f)
			local spec = f.custom_spec
			same(spec.state, f.ctx.state)
			same(spec.disable_model, f.ctx.disable_model)
			same(spec.save_prefs, f.ctx.save_prefs)
			same(spec.update_menu, f.ctx.update_menu)
			same(f.ctx.custom, f.custom)
			spec.on_changed()
			eq(count(f, "refresh"), 1)
		end)
		with(function(f)
			same(f.ctx.custom, f.mine)
			eq(f.custom_spec, nil)
		end, { ctx = function(f, ctx) f.mine = { list_for_backend = function() return {} end }; ctx.custom = f.mine end })
	end)

	helpers.it("watches the download window and offers Ollama to the MLX repair", function()
		with(function(f)
			same(f.listener, f.Page.on_download_percent)
			eq(f.alternative(), false)
			local answer
			f.backend_build = function(panel) panel.collect.select = { ollama = function() return answer end } end
			answer = "taken"
			eq(f.alternative(), "taken")
			answer = nil
			eq(f.alternative(), false)
		end)
	end)

	helpers.it("is bound, and collects, only once the menu bound it", function()
		with(function(f)
			eq(f.Page.is_bound(), false)
			eq(f.Page.collected(), nil)
			f.Page.bind(f.ctx)
			eq(f.Page.is_bound(), true)
			eq(type(f.Page.collected().select), "table")
		end, UNBOUND)
	end)
end)

helpers.describe("model selector page: outside callers", function()
	helpers.it("selects a local server's model from outside, once bound", function()
		with(function(f)
			eq(f.Page.use_local_server("up", "m"), false)
			eq(lines(f, "error"), { "Local server 'up' cannot be selected: the AI menu was never built." })
			eq(count(f, "select_model"), 0)
		end, UNBOUND)
		for _, case in ipairs({ { true, true }, { "yes", false } }) do
			with(function(f)
				local_rows(f)
				f.select_answer = case[1]
				local done = function() end
				eq(f.Page.use_local_server("up", "m", done), case[2])
				local call = calls(f, "select_model")[1]
				same(call[1].state, f.ctx.state)
				eq({ call[2], call[3] }, { "up", "m" })
				same(f.on_selected, done)
			end)
		end
	end)

	helpers.it("runs a group tool from outside under the page's checks", function()
		with(function(f)
			eq(f.Page.group_action("api", "rescan"), false)
		end, UNBOUND)
		with(function(f)
			f.read_only = "read.only"
			eq(f.Page.group_action("api", "rescan"), false)
			eq(count(f, "rescan"), 0)
		end)
		with(function(f)
			f.rescan_answer = true
			f.ctx.is_paused = function() return nil end
			eq(f.Page.group_action("api", "rescan"), false)
			eq(count(f, "rescan"), 0)
		end)
		with(function(f)
			f.paused, f.rescan_answer, f.port_answer, f.hf_answer = true, true, true, true
			eq(f.Page.group_action("mlx", "mlx_port"), false)
			eq(f.Page.group_action("mlx", "mlx_port_reset"), false)
			eq(count(f, "set_mlx_port") + count(f, "reset_mlx_port"), 0)
			eq(f.Page.group_action("api", "rescan"), true)
			eq(f.Page.group_action("mlx", "hf_token"), true)
		end)
		with(function(f)
			f.port_answer = true
			eq(f.Page.group_action("mlx", "mlx_port"), true)
			eq(f.Page.group_action("mlx", "mlx_port_reset"), true)
		end)
		with(function(f)
			f.deps_state.ollama.available = false
			eq(f.Page.group_action("ollama", "install"), true)
			eq(count(f, "install_ollama"), 1, "the live probes run the tray's install")
		end)
	end)

	helpers.it("refreshes only a bound, open page", function()
		with(function(f)
			eq(f.Page.refresh(), false)
			eq(count(f, "refresh"), 0)
		end, UNBOUND)
		with(function(f)
			eq(f.Page.refresh(), true)
			f.refresh_answer = "yes"
			eq(f.Page.refresh(), false)
			f.browser.refresh = "nope"
			eq(f.Page.refresh(), false)
			package.loaded["ai.ui.model_browser"] = "text"
			eq(f.Page.refresh(), false)
			package.loaded["ai.ui.model_browser"] = nil
			eq(f.Page.refresh(), false)
			eq(count(f, "refresh"), 2)
		end)
	end)
end)

helpers.describe("model selector page: opening", function()
	helpers.it("refuses to open before the menu bound it", function()
		with(function(f)
			eq(f.Page.open(), false)
			eq(lines(f, "error"), { "Model selector page opened before the menu bound its context." })
			eq(#f.deferred, 0)
		end, UNBOUND)
	end)

	helpers.it("opens on the next tick and wires the page to its payload and actions", function()
		with(function(f)
			eq(f.Page.open(), true)
			eq(lines(f, "info"), { "Model selector page requested (backend=ollama)." })
			eq(#f.deferred, 1)
			eq(f.deferred[1].delay, 0)
			eq(f.deferred[1].label, "model_selector_page.open")
			eq(count(f, "open"), 0)
			eq(f.deferred[1].fn(), true)
			eq(count(f, "open"), 1)
			eq(lines(f, "error"), {})
			local payload = f.open_spec.build_payload()
			eq(payload.backend, "ollama")
			eq(#payload.backends, 4)
			f.disable_answer = true
			eq(f.open_spec.on_action({ action = "disable_model" }), true)
			eq(count(f, "disable_model"), 1)
		end)
	end)

	helpers.it("reports a schedule or an opening that fails", function()
		with(function(f)
			f.defer_answer = "yes"
			eq(f.Page.open(), false)
			eq(lines(f, "error"), { "Model selector page could not be scheduled." })
		end)
		with(function(f)
			f.open_answer = "yes"
			local asked = 0
			f.api_remote.get_active_entry = function() return {} end
			f.api_remote.list_active_models = function() asked = asked + 1 end
			f.Page.open()
			eq(f.deferred[1].fn(), false)
			eq(lines(f, "error"), { "Model selector page could not open." })
			eq(asked, 0)
		end)
	end)

	helpers.it("opens nothing for a context rebound meanwhile", function()
		with(function(f)
			f.Page.open()
			local other = {}
			for k, v in pairs(f.ctx) do other[k] = v end
			f.Page.bind(other)
			eq(f.deferred[1].fn(), false)
			eq(count(f, "open"), 0)
		end)
	end)

	helpers.it("asks the active entry's provider for its models, then refreshes", function()
		with(function(f)
			local done
			f.api_remote.get_active_entry = function() return { id = "e" } end
			f.api_remote.list_active_models = function(cb) done = cb end
			f.Page.open()
			eq(f.deferred[1].fn(), true)
			eq(count(f, "refresh"), 0)
			done()
			eq(count(f, "refresh"), 1)
		end)
	end)
end)

helpers.describe("model selector page: opening", function()
	helpers.it("asks nothing without an active entry or a listing", function()
		for index, remote in ipairs({
			{ get_active_entry = function() return nil end, list_active_models = "count" },
			{ list_active_models = "count" },
			{ get_active_entry = "text", list_active_models = "count" },
			{ get_active_entry = function() return {} end },
			{ get_active_entry = function() return {} end, list_active_models = "text" },
			"text",
		}) do
			with(function(f)
				local asked = 0
				if type(remote) == "table" and remote.list_active_models == "count" then
					remote.list_active_models = function() asked = asked + 1 end
				end
				package.loaded["ai.engine"].api_remote = remote
				f.Page.open()
				eq(f.deferred[1].fn(), true, index)
				eq(asked, 0, index)
			end)
		end
	end)
end)
