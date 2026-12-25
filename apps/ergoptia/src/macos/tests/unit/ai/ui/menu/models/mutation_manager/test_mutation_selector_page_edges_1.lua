--- tests/unit/ai/ui/menu/models/mutation_manager/test_mutation_selector_page_edges_1.lua

--- ==============================================================================
--- MODULE: Model Selector Page Download And Payload Edges
--- DESCRIPTION:
--- Boundaries of the page the mutation campaign showed unpinned: injected
--- probes, overlapping downloads, window kinds and active-row ownership.
---
--- FEATURES & RATIONALE:
--- 1. Injected probes answer differently from the live modules where it matters.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.selector_fixture")

local eq = helpers.assert_eq
local act, count, calls = Fixture.act, Fixture.count, Fixture.calls

local function add(f, name) return act(f, { action = "add_model", backend = "ollama", name = name }) end

local function download(f, backend, name) return act(f, { action = "download_model", backend = backend, name = name }) end





helpers.describe("model selector page: injected probes", function()
	helpers.it("judges an action with the probes it was given", function()
		Fixture.with({}, function(f)
			f.probes.ollama_deps = function()
				return { runtime_available = function() return false end, has_failed = function() return false end,
					is_task_running = function() return false end, runtime_pending = function() return false end }
			end
			eq(download(f, "ollama", "A"), false)
			eq(count(f, "pull_ollama_model"), 0)
		end)
	end)

	helpers.it("pulls an MTPLX pack through the probes it was given", function()
		Fixture.with({}, function(f)
			local pulled
			local injected = setmetatable({ pull = function(repo) pulled = repo; return true end },
				{ __index = f.mtplx_module })
			f.probes.mtplx = function() return injected end
			eq(download(f, "mtplx", "A"), true)
			eq(pulled, Fixture.MTP_REPO)
			eq(#f.mtp.pulls, 0)
		end)
	end)

	helpers.it("shows each installed local runtime and offers MTPLX while Ollama installs", function()
		Fixture.with({}, function(f)
			local payload = Fixture.build(f)
			for _, id in ipairs({ "ollama", "mlx", "mtplx" }) do
				eq(Fixture.backend(payload, id).install, { state = "installed" }, id)
			end
			f.deps_state.ollama.running = true
			eq(f.Page.install_state("mtplx", false, f.probes, nil, false), { state = "available" })
		end)
	end)

	helpers.it("reports a successful MTPLX install", function()
		Fixture.with({}, function(f)
			f.mtp.installed = false
			eq(f.Page.group_action("mtplx", "install"), true)
			f.mtp.install_done(true)
			eq(Fixture.lines(f, "success"), { "The mtplx runtime installed from the model selector page." })
			eq(Fixture.lines(f, "error"), {})
		end)
	end)
end)

helpers.describe("model selector page: overlapping downloads", function()
	helpers.it("refuses a second pull of a pending added model", function()
		Fixture.with({}, function(f)
			f.add_answer = true
			eq(add(f, "new:1b"), true)
			eq(add(f, "new:1b"), false)
			eq(count(f, "pull_ollama_model"), 1)
		end)
	end)

	helpers.it("ignores the late settlement of an earlier pull", function()
		Fixture.with({}, function(f)
			download(f, "ollama", "A")
			local first = f.pull.done
			first()
			download(f, "ollama", "A")
			first()
			eq(Fixture.row(Fixture.build(f), "ollama", "A").pending, "download")
			eq(count(f, "refresh"), 1)
		end)
	end)

	helpers.it("keeps the newer pull when the older one is then refused", function()
		Fixture.with({}, function(f)
			f.browser.refresh = function()
				f.pull_hook, f.browser.refresh = nil, function() return true end
				download(f, "ollama", "A")
				return true
			end
			f.pull_hook = function(done) done(); return false end
			eq(download(f, "ollama", "A"), false)
			eq(Fixture.row(Fixture.build(f), "ollama", "A").pending, "download")
		end)
	end)

	helpers.it("reports the MLX window's download and install", function()
		Fixture.with({}, function(f)
			download(f, "mlx", "A")
			eq(f.Page.on_download_percent("mlx_model", 11), true)
			eq(calls(f, "progress"), { { { backend = "mlx", name = "A", percent = 11 } } })
			f.deps_state.mlx.installed = false
			eq(f.Page.group_action("mlx", "install"), true)
			eq(f.Page.on_download_percent("mlx_install", 12), true)
			eq(calls(f, "install_progress"), { { { backend = "mlx", percent = 12 } } })
		end)
	end)
end)

helpers.describe("model selector page: rows and the active model", function()
	helpers.it("lists an entry without provider table or hint", function()
		Fixture.with({}, function(f)
			f.api_remote.PROVIDERS = nil
			f.entries[1] = { id = "e1", name = "P/m", provider = "p", model = "m", key_missing = false,
				key_absent = false }
			local row = Fixture.row(Fixture.build(f), "api", "P/m")
			eq(row.hint_key, nil)
			eq(row.available, true)
		end)
	end)

	helpers.it("names only the active entry's own row, not another entry's row of that model", function()
		Fixture.with({}, function(f)
			f.state.llm_backend = "api"
			f.plans.y = { models = { { model = "y" }, { model = "x" } } }
			f.entries[1] = { id = "e1", name = "P1/y", provider = "p", model = "y" }
			f.entries[2] = { id = "e2", name = "P2/x", provider = "p", model = "x", active = true }
			eq(Fixture.build(f).active, "P2/x")
		end)
	end)

	helpers.it("marks the served MTPLX row only, whatever other rows name the same pack", function()
		Fixture.with({}, function(f)
			f.catalogue = { { families = { { models = {
				{ name = "Served", urls = { mtplx = "https://huggingface.co/org/Served" } },
				{ name = "Other", urls = { mtplx = "https://huggingface.co/org/Other" } },
			} } } } }
			f.views = { { id = "up", display_name = "Up", status = "up", models = { "org/Served" } } }
			f.mtp.packs["org/Served"] = true
			eq(act(f, { action = "select_model", backend = "mtplx", name = "Served" }), true)
			f.mtp.starts[1].on_ready(true, nil, { model_id = "served" })
			f.state.llm_backend = "api"
			local payload = Fixture.build(f)
			eq(payload.backend, "mtplx")
			eq(payload.active, "Served")
		end)
	end)
end)
