--- tests/unit/ai/ui/menu/models/mutation_manager/test_mutation_selector_page_actions_1.lua

--- ==============================================================================
--- MODULE: Model Selector Page Actions Behaviour
--- DESCRIPTION:
--- Behaviour of the model selector page: actions. The doubles and shared
--- assertions live in tests/support/ai/models_mutation/.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.selector_fixture")
local Kit = require("tests.support.ai.models_mutation.selector_kit")

local eq, same, download, act, count, calls = Kit.eq, Kit.same, Kit.download, Kit.act, Kit.count, Kit.calls
local lines, with, group, all_installed, add, delete = Kit.lines, Kit.with, Kit.group, Kit.all_installed, Kit.add, Kit.delete





helpers.describe("model selector page: action gates", function()
	helpers.it("refuses everything while the pause state is unreadable", function()
		with(function(f)
			f.ctx.is_paused = function() return nil end
			eq(act(f, { action = "disable_model" }), false)
			eq(count(f, "disable_model"), 0)
			eq(lines(f, "warn"), { "Model selector action 'disable_model' refused: the pause state is unreadable." })
		end)
	end)

	helpers.it("holds only what contacts a runtime until resume", function()
		for _, body in ipairs({
			{ action = "row_action", id = "test" }, { action = "group_action", id = "mlx_port" },
			{ action = "group_action", id = "mlx_port_reset" },
		}) do
			with(function(f)
				f.paused = true
				eq(act(f, body), false, body.id)
				eq(lines(f, "warn"), { "Model selector action '" .. body.action .. "' waits for resume." })
				eq(count(f, "set_mlx_port") + count(f, "reset_mlx_port"), 0)
			end)
		end
		for _, body in ipairs({
			{ action = "row_action", id = "mlx_port" }, { action = "group_action", id = "test" },
			{ action = "other", id = "test" },
		}) do
			with(function(f)
				f.paused = true
				act(f, body)
				for _, line in ipairs(lines(f, "warn")) do
					helpers.assert_nil(line:find("waits for resume", 1, true), body.action .. "/" .. body.id)
				end
			end)
		end
		with(function(f)
			f.port_answer = true
			eq(group(f, "mlx", "mlx_port"), true, "a resumed driver changes the port")
		end)
	end)

	helpers.it("refuses every action while config.toml refuses writes", function()
		with(function(f)
			f.read_only = "read.only"
			eq(act(f, { action = "disable_model" }), false)
			eq(count(f, "disable_model"), 0)
			eq(lines(f, "warn"),
				{ "Model selector action 'disable_model' refused: config.toml refuses writes (read.only)." })
		end)
	end)

	helpers.it("disables through the API entry or the switcher, on a literal true only", function()
		for _, case in ipairs({ { true, true }, { "yes", false }, { false, false } }) do
			with(function(f)
				f.disable_answer, f.clear_answer = case[1], case[1]
				eq(act(f, { action = "disable_model" }), case[2])
				eq(count(f, "disable_model"), 1)
				eq(count(f, "clear_active_entry"), 0)
				f.state.llm_backend = "api"
				eq(act(f, { action = "disable_model" }), case[2])
				eq(count(f, "disable_model"), 1)
				same(calls(f, "clear_active_entry")[1][1], f.ctx)
			end)
		end
	end)

	helpers.it("collects the panel actions when none are passed", function()
		with(function(f)
			local added = 0
			f.state.llm_backend = "api"
			f.api_build = function(panel) panel.collect.add = { p = function() added = added + 1 end } end
			eq(f.Page.handle_action(f.ctx, { action = "add_provider", provider = "p" }), true)
			eq(added, 1)
		end)
	end)
end)

helpers.describe("model selector page: action gates", function()
	helpers.it("warns about an action it does not know", function()
		with(function(f)
			all_installed(f)
			eq(act(f, { action = "explode", backend = "ollama", name = "A" }), false)
			eq(lines(f, "warn"), { "Unknown model selector action 'explode'." })
		end)
	end)
end)

helpers.describe("model selector page: add provider", function()
	helpers.it("warns about a provider it cannot add", function()
		with(function(f)
			eq(act(f, { action = "add_provider", provider = "nope" }), false)
			eq(lines(f, "warn"), { "API provider 'nope' cannot be added now." })
		end)
	end)

	helpers.it("adds directly on the API backend, refused only by a literal false", function()
		for _, case in ipairs({ { nil, true }, { false, false }, { "x", true } }) do
			with(function(f)
				f.state.llm_backend = "api"
				f.collected.add.p = function() f.log("add"); return case[1] end
				f.collected.select.api = function() f.log("activate") end
				eq(act(f, { action = "add_provider", provider = "p" }), case[2])
				eq(count(f, "add"), 1)
				eq(count(f, "activate"), 0)
			end)
		end
	end)

	helpers.it("switches to the API backend first, then adds", function()
		for _, case in ipairs({ { nil, true }, { false, false }, { "raise", false }, { true, true } }) do
			with(function(f)
				local add = function() end
				local passed
				f.collected.add.p = add
				f.collected.select.api = function(after)
					passed = after
					if case[1] == "raise" then error("x") end
					return case[1]
				end
				eq(act(f, { action = "add_provider", provider = "p" }), case[2], tostring(case[1]))
				same(passed, add)
				eq(calls(f, "callback")[1], { "API backend selection" })
			end)
		end
		with(function(f)
			f.collected.add.p = function() f.log("add") end
			eq(act(f, { action = "add_provider", provider = "p" }), false)
			eq(count(f, "add"), 0)
		end)
	end)
end)

helpers.describe("model selector page: add model", function()
	helpers.it("persists a valid identifier and downloads it unless installed", function()
		with(function(f)
			f.add_answer = true
			eq(add(f, "ollama", "new:1b"), true)
			eq(calls(f, "custom.add"), { { "ollama", "new:1b" } })
			eq(calls(f, "pull_ollama_model"), { { "new:1b" } })
			eq(add(f, "mlx", "o/new"), true)
			eq(calls(f, "pull_mlx_repo"), { { "o/new" } })
			f.installed = { ollama = { ["have:1b"] = true } }
			eq(add(f, "ollama", "have:1b"), true)
			eq(count(f, "pull_ollama_model"), 1)
		end)
	end)

	helpers.it("refuses a bad identifier, a refused save and a group without an add field", function()
		with(function(f)
			f.add_answer = true
			eq(add(f, "ollama", "Bad Name"), false)
			eq(lines(f, "warn"), { "Refused adding 'Bad Name': not a valid ollama identifier." })
			eq(add(f, "api", "x"), false)
			eq(add(f, "nowhere", "x"), false)
			f.deps_state.ollama.available = false
			eq(add(f, "ollama", "new:1b"), false)
			eq(count(f, "custom.add"), 0)
		end)
		with(function(f)
			f.add_answer = "yes"
			eq(add(f, "ollama", "new:1b"), false)
			eq(count(f, "pull_ollama_model"), 0)
		end)
	end)
end)

helpers.describe("model selector page: downloads", function()
	helpers.it("downloads through each backend's own pull, with the settlement in both slots", function()
		with(function(f)
			eq(download(f, "ollama", "A"), true)
			eq(calls(f, "pull_ollama_model"), { { "ollama:A" } })
			eq(calls(f, "callback")[1], { "Ollama model download" })
			same(f.pull.done, f.pull.cancelled)
			eq(download(f, "mlx", "A"), true)
			eq(calls(f, "pull_mlx_model"), { { "A" } })
			eq(calls(f, "callback")[2], { "MLX model download" })
			same(f.pull.done, f.pull.cancelled)
			eq(lines(f, "info"), { "Model download requested via the selector page: ollama/A.",
				"Model download requested via the selector page: mlx/A." })
			eq(count(f, "refresh"), 0)
			f.pull.done()
			eq(count(f, "refresh"), 1)
			eq(Fixture.row(Fixture.build(f), "mlx", "A").pending, nil)
			eq(Fixture.row(Fixture.build(f), "ollama", "A").pending, "download")
		end)
	end)

	helpers.it("downloads a custom model under its own identifier", function()
		with(function(f)
			f.custom_rows = { ollama = { { name = "mine:1b" } }, mlx = { { name = "o/mine" } } }
			eq(download(f, "ollama", "mine:1b"), true)
			eq(calls(f, "pull_ollama_model"), { { "mine:1b" } })
			eq(download(f, "mlx", "o/mine"), true)
			eq(calls(f, "pull_mlx_repo"), { { "o/mine" } })
			eq(calls(f, "callback")[2], { "MLX repository download" })
			same(f.pull.done, f.pull.cancelled)
		end)
	end)

	helpers.it("refuses a second download of a pending row", function()
		with(function(f)
			eq(download(f, "ollama", "A"), true)
			eq(download(f, "ollama", "A"), false)
			eq(count(f, "pull_ollama_model"), 1)
		end)
	end)

	helpers.it("forgets a download its backend refused", function()
		for index, hook in ipairs({ function() return false end, function() return "yes" end,
			function() error("pull") end }) do
			with(function(f)
				f.pull_hook = hook
				eq(download(f, "ollama", "A"), false, index)
				eq(lines(f, "error"), { "Model download of ollama/A was refused." })
				eq(Fixture.row(Fixture.build(f), "ollama", "A").pending, nil)
				f.pull_hook = nil
				eq(download(f, "ollama", "A"), true)
			end)
		end
		with(function(f)
			f.pull_hook = function(done) done(); return false end
			eq(download(f, "ollama", "A"), false)
			eq(count(f, "refresh"), 1)
		end)
	end)

	helpers.it("refuses a download of an installed, unusable or remote row", function()
		with(function(f)
			f.installed = { ollama = { A = true } }
			eq(download(f, "ollama", "A"), false)
			f.deps_state.mlx.installed = false
			eq(download(f, "mlx", "A"), false)
			f.entries[1] = { id = "e", name = "P/m", provider = "p", model = "m" }
			f.views = { { id = "up", display_name = "Up", status = "up", models = { "m" } } }
			eq(download(f, "api", "Up/m"), false)
			eq(count(f, "pull_ollama_model") + count(f, "pull_mlx_model"), 0)
		end)
	end)
end)

helpers.describe("model selector page: downloads", function()
	helpers.it("pulls an MTPLX pack behind its prelude and reports its progress", function()
		with(function(f)
			eq(download(f, "mtplx", "A"), true)
			eq(calls(f, "opaque_prelude"), { { "MTPLX-PULL" } })
			local pull = f.mtp.pulls[1]
			eq(pull.repo, Fixture.MTP_REPO)
			eq(pull.options, { prelude = "PRELUDE" })
			eq(calls(f, "callback")[1], { "MTPLX pack download" })
			pull.progress(33)
			eq(calls(f, "progress"), { { { backend = "mtplx", name = "A", percent = 33 } } })
			eq(Fixture.row(Fixture.build(f), "mtplx", "A").progress, 33)
			f.browser.inject_progress = "nope"
			pull.progress(34)
			package.loaded["ai.ui.model_browser"] = nil
			pull.progress(35)
			eq(Fixture.row(Fixture.build(f), "mtplx", "A").progress, 35)
			package.loaded["ai.ui.model_browser"] = f.browser
			pull.done(true)
			eq(Fixture.row(Fixture.build(f), "mtplx", "A").pending, nil)
			eq(count(f, "refresh"), 1)
		end)
	end)

	helpers.it("pulls with the live MTPLX runtime when no probes are passed", function()
		with(function(f)
			eq(f.Page.handle_action(f.ctx, { action = "download_model", backend = "mtplx", name = "A" }, nil,
				f.collected), true)
			eq(f.mtp.pulls[1].repo, Fixture.MTP_REPO)
		end)
	end)

	helpers.it("refuses a row it does not know", function()
		with(function(f)
			eq(download(f, "ollama", "Z"), false)
			eq(act(f, { action = "download_model", backend = "ollama", name = 5 }), false)
			eq(lines(f, "warn"), {
				"Refused model selector action 'download_model' for an unknown row 'Z'.",
				"Refused model selector action 'download_model' for an unknown row '5'." })
		end)
	end)

	helpers.it("finds a row in any backend when none is named", function()
		with(function(f)
			eq(act(f, { action = "download_model", name = "B" }), true)
			eq(calls(f, "pull_ollama_model"), { { "ollama:B" } })
		end)
	end)
end)

helpers.describe("model selector page: deletions", function()
	helpers.it("asks before deleting and deletes from the row's own runtime", function()
		with(function(f)
			all_installed(f)
			f.alert_answer, f.delete_answer = "button.delete", true
			eq(delete(f, "ollama", "A"), true)
			eq(calls(f, "alert"), { { "menu.llm.delete_model_title", "DELETE? A", "button.delete", "button.cancel",
				"warning" } })
			eq(calls(f, "delete_ollama_model"), { { "ollama:A" } })
			eq(count(f, "refresh"), 1)
			eq(delete(f, "mlx", "B"), true)
			eq(calls(f, "delete_mlx_model"), { { "B" } })
			eq(count(f, "delete_ollama_model"), 1)
		end)
	end)

	helpers.it("answers the deletion, refreshing even when it failed", function()
		with(function(f)
			all_installed(f)
			f.alert_answer, f.delete_answer = "button.delete", "yes"
			eq(delete(f, "ollama", "A"), false)
			eq(count(f, "refresh"), 1)
		end)
	end)

	helpers.it("deletes nothing without the confirmation", function()
		for _, hook in ipairs({ function() return "button.cancel" end,
			function() error("button.delete", 0) end }) do
			with(function(f)
				all_installed(f)
				f.alert_hook = hook
				eq(delete(f, "ollama", "A"), false)
				eq(count(f, "delete_ollama_model"), 0)
				eq(count(f, "refresh"), 0)
			end)
		end
	end)

	helpers.it("offers no deletion of a custom, missing, unusable or remote row", function()
		with(function(f)
			f.alert_answer = "button.delete"
			f.custom_rows = { ollama = { { name = "mine" } } }
			f.installed = { ollama = { mine = true }, mlx = { A = true } }
			f.views = { { id = "up", display_name = "Up", status = "up", models = { "m" } } }
			f.deps_state.mlx.installed = false
			eq(delete(f, "ollama", "mine"), false)
			eq(delete(f, "ollama", "B"), false)
			eq(delete(f, "mlx", "A"), false)
			eq(delete(f, "api", "Up/m"), false)
			eq(count(f, "alert"), 0)
		end)
	end)

	helpers.it("removes a custom row only, through the custom-model owner", function()
		with(function(f)
			f.custom_rows = { ollama = { { name = "mine" } } }
			local function remove(name)
				return act(f, { action = "remove_custom_model", backend = "ollama", name = name })
			end
			f.remove_answer = true
			eq(remove("mine"), true)
			eq(calls(f, "custom.remove"), { { "ollama", "mine" } })
			f.remove_answer = "yes"
			eq(remove("mine"), false)
			eq(remove("A"), false)
			eq(count(f, "custom.remove"), 2)
		end)
	end)
end)
