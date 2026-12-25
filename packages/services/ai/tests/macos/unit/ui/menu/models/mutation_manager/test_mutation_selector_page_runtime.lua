--- tests/unit/ai/ui/menu/models/mutation_manager/test_mutation_selector_page_runtime.lua

--- ==============================================================================
--- MODULE: Model Selector Page Runtime Behaviour
--- DESCRIPTION:
--- Behaviour of the model selector page: runtime. The doubles and shared
--- assertions live in tests/support/ai/models_mutation/.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.selector_fixture")
local Kit = require("tests.support.ai.models_mutation.selector_kit")

local eq, same, availability, state, click, ollama_missing = Kit.eq, Kit.same, Kit.availability, Kit.state, Kit.click, Kit.ollama_missing
local install, download = Kit.install, Kit.download





helpers.describe("model selector page: backend availability", function()
	helpers.it("answers MLX from the chip and the runtime owner", function()
		Fixture.with({}, function(f)
			eq(availability(f, "mlx"), { true })
			f.apple = "yes"
			eq(availability(f, "mlx"), { false, "model_browser.reason_mlx_intel" })
			f.apple = false
			eq(availability(f, "mlx"), { false, "model_browser.reason_mlx_intel" })
			f.apple = true
			local d = f.deps_state.mlx
			d.installed = "yes"
			eq(availability(f, "mlx"), { false, "model_browser.reason_mlx_missing" })
			d.installed = true
			d.failed, d.broken = "no", "no"
			eq(availability(f, "mlx"), { true })
			d.failed = true
			eq(availability(f, "mlx"), { false, "model_browser.reason_mlx_missing" })
			d.failed, d.broken = false, true
			eq(availability(f, "mlx"), { false, "model_browser.reason_mlx_missing" })
		end)
	end)

	helpers.it("answers Ollama from its runtime owner", function()
		Fixture.with({}, function(f)
			local d = f.deps_state.ollama
			eq(availability(f, "ollama"), { true })
			d.failed = "no"
			eq(availability(f, "ollama"), { true })
			d.failed = true
			eq(availability(f, "ollama"), { false, "model_browser.reason_ollama_missing" })
			d.failed, d.available = false, "yes"
			eq(availability(f, "ollama"), { false, "model_browser.reason_ollama_missing" })
		end)
	end)

	helpers.it("answers MTPLX from its support and runtime, and refuses any other backend", function()
		Fixture.with({}, function(f)
			eq(availability(f, "mtplx"), { true })
			f.mtp.installed = "yes"
			eq(availability(f, "mtplx"), { false, "model_browser.reason_mtplx_missing" })
			f.mtp.installed, f.mtp.supported, f.mtp.reason = true, false, "why.not"
			eq(availability(f, "mtplx"), { false, "why.not" })
			local ok, err = pcall(f.Page.backend_availability, "api", f.probes)
			eq(ok, false)
			helpers.assert_true(err:find("model_selector_page.backend_availability: unknown local backend api", 1, true)
				~= nil, err)
		end)
	end)
end)

helpers.describe("model selector page: install state", function()
	helpers.it("is unsupported while config.toml refuses writes, before anything else", function()
		Fixture.with({}, function(f)
			for _, backend in ipairs({ "ollama", "mlx", "mtplx" }) do
				eq(state(f, backend, true, "read.only"), { state = "unsupported", reason_key = "read.only" })
			end
		end)
	end)

	helpers.it("is unsupported for MLX on anything but Apple silicon, only for MLX", function()
		Fixture.with({}, function(f)
			f.apple = false
			eq(state(f, "mlx", true), { state = "unsupported", reason_key = "model_browser.reason_mlx_intel" })
			eq(state(f, "ollama", true), { state = "installed" })
			f.apple = "yes"
			eq(state(f, "mlx", true).reason_key, "model_browser.reason_mlx_intel")
		end)
	end)

	helpers.it("walks Ollama and MLX through running, installed, checking, paused and available", function()
		Fixture.with({}, function(f)
			for _, backend in ipairs({ "ollama", "mlx" }) do
				local d = f.deps_state[backend]
				eq(state(f, backend, true), { state = "installed" }, backend)
				eq(state(f, backend, false), { state = "available" }, backend)
				eq(state(f, backend, false, nil, "yes"), { state = "available" }, backend)
				eq(state(f, backend, false, nil, true),
					{ state = "unsupported", reason_key = "model_browser.install_paused" }, backend)
				eq(state(f, backend, true, nil, true), { state = "installed" }, backend)
				d.running = true
				eq(state(f, backend, true), { state = "running" }, backend)
				d.running = "yes"
				eq(state(f, backend, true), { state = "installed" }, backend)
				d.running = false
			end
			f.deps_state.ollama.pending = true
			eq(state(f, "ollama", false, nil, true), { state = "checking" })
			eq(state(f, "ollama", true), { state = "installed" })
			f.deps_state.ollama.pending = "yes"
			eq(state(f, "ollama", false), { state = "available" })
			f.deps_state.mlx.pending = true
			eq(state(f, "mlx", false), { state = "available" }, "only Ollama has a metadata probe")
		end)
	end)

	helpers.it("walks MTPLX through unsupported, running, installed, paused, needing MLX and available", function()
		Fixture.with({}, function(f)
			f.mtp.supported, f.mtp.reason = false, "why.not"
			eq(state(f, "mtplx", true), { state = "unsupported", reason_key = "why.not" })
			f.mtp.supported, f.mtp.installing = true, true
			eq(state(f, "mtplx", true), { state = "running" })
			f.mtp.installing = "yes"
			eq(state(f, "mtplx", true), { state = "installed" })
			eq(state(f, "mtplx", true, nil, true), { state = "installed" })
			eq(state(f, "mtplx", false, nil, true),
				{ state = "unsupported", reason_key = "model_browser.install_paused" })
			eq(state(f, "mtplx", false, nil, "yes"), { state = "available" })
			f.deps_state.mlx.installed = "yes"
			eq(state(f, "mtplx", false),
				{ state = "unsupported", reason_key = "model_browser.reason_mtplx_needs_mlx" })
		end)
	end)
end)

helpers.describe("model selector page: install state", function()
	helpers.it("shows the run of the page's own install, with its percentage", function()
		Fixture.with({}, function(f)
			f.deps_state.ollama.available = false
			f.deps_state.mlx.installed = false
			f.mtp.installed = false
			eq(Fixture.act(f, { action = "group_action", backend = "ollama", id = "install" }), true)
			eq(state(f, "ollama", false), { state = "running" })
			eq(state(f, "ollama", true), { state = "running" })
			f.Page.on_download_percent("ollama_install", 12)
			eq(state(f, "ollama", false), { state = "running", percent = 12 })
			eq(state(f, "mlx", false), { state = "available" })
			f.deps_state.mlx.installed = true
			eq(Fixture.act(f, { action = "group_action", backend = "mtplx", id = "install" }), true)
			eq(state(f, "mtplx", true), { state = "running" })
		end)
	end)
end)

helpers.describe("model selector page: runtime install", function()
	helpers.it("starts an offered install, logs it and reports success once", function()
		Fixture.with({}, function(f)
			ollama_missing(f)
			eq(click(f, "ollama"), true)
			eq(Fixture.calls(f, "install_runtime"), { { "ollama" } })
			eq(Fixture.calls(f, "callback")[1], { "Runtime install" })
			eq(Fixture.lines(f, "start"), { "Installing the ollama runtime from the model selector page…" })
			eq(Fixture.count(f, "refresh"), 0)
			f.installs[1].done(true)
			eq(Fixture.lines(f, "success"), { "The ollama runtime installed from the model selector page." })
			eq(Fixture.lines(f, "error"), {})
			eq(Fixture.count(f, "refresh"), 1)
			f.installs[1].done(false)
			eq(Fixture.lines(f, "error"), {})
			eq(Fixture.count(f, "refresh"), 1, "a settled install settles once")
		end)
	end)

	helpers.it("reports a failed install, anything but a literal true", function()
		for _, answer in ipairs({ false, "yes" }) do
			Fixture.with({}, function(f)
				ollama_missing(f)
				click(f, "ollama")
				f.installs[1].done(answer)
				eq(Fixture.lines(f, "error"), { "The ollama runtime install from the model selector page failed." })
				eq(Fixture.lines(f, "success"), {})
				eq(Fixture.count(f, "refresh"), 1)
			end)
		end
	end)

	helpers.it("ignores the settlement of an earlier install", function()
		Fixture.with({}, function(f)
			ollama_missing(f)
			click(f, "ollama")
			f.installs[1].done(true)
			click(f, "ollama")
			f.installs[1].done(true)
			eq(f.Page.install_state("ollama", false, f.probes, nil, false), { state = "running" })
		end)
	end)

	helpers.it("offers the button again with a reason when the install does not start", function()
		for _, hook in ipairs({ function() return "yes" end, function() error("boom") end }) do
			Fixture.with({}, function(f)
				ollama_missing(f)
				f.install_hook = hook
				eq(click(f, "ollama"), false)
				eq(Fixture.count(f, "refresh"), 1)
				eq(Fixture.lines(f, "error"),
					{ "The ollama runtime install from the model selector page was not started." })
				eq(f.Page.install_state("ollama", false, f.probes, nil, false),
					{ state = "available", failed_key = "model_browser.install_not_started" })
				f.install_hook = nil
				eq(click(f, "ollama"), true)
				eq(f.Page.install_state("ollama", false, f.probes, nil, false), { state = "running" })
				f.installs[2].done(false)
				eq(f.Page.install_state("ollama", false, f.probes, nil, false), { state = "available" })
			end)
		end
	end)

	helpers.it("accepts an install that settled before refusing", function()
		Fixture.with({}, function(f)
			ollama_missing(f)
			f.install_hook = function(_, done) done(true); return false end
			eq(click(f, "ollama"), false)
			eq(Fixture.count(f, "refresh"), 1)
			eq(Fixture.lines(f, "error"), {})
			eq(f.Page.install_state("ollama", false, f.probes, nil, false), { state = "available" })
		end)
	end)
end)

helpers.describe("model selector page: runtime install", function()
	helpers.it("records an MTPLX refusal on its own button", function()
		Fixture.with({}, function(f)
			f.mtp.installed, f.install_answer = false, false
			eq(click(f, "mtplx"), false)
			eq(f.Page.install_state("mtplx", false, f.probes, nil, false),
				{ state = "available", failed_key = "model_browser.install_not_started" })
		end)
	end)

	helpers.it("refuses an install that is not offered now, or of no local backend", function()
		for _, setup in ipairs({
			function() end,
			function(f) ollama_missing(f); f.paused = true end,
			function(f) ollama_missing(f); f.deps_state.ollama.pending = true end,
		}) do
			Fixture.with({}, function(f)
				setup(f)
				eq(click(f, "ollama"), false)
				eq(Fixture.count(f, "install_runtime"), 0)
				eq(Fixture.lines(f, "warn"),
					{ "Refused installing the ollama runtime from the page: it is not offered now." })
			end)
		end
		Fixture.with({}, function(f)
			eq(click(f, "api"), false)
			eq(Fixture.count(f, "install_runtime"), 0)
			eq(Fixture.lines(f, "warn"), {})
		end)
		Fixture.with({}, function(f)
			ollama_missing(f)
			f.paused = false
			f.ctx.is_paused = function() return nil end
			eq(f.Page.group_action("ollama", "install"), false)
		end)
	end)
end)

helpers.describe("model selector page: default runtime probes", function()
	helpers.it("reads the chip, the runtime owners and MTPLX from their modules", function()
		Fixture.with({}, function(f)
			local payload = f.Page.build_payload(f.ctx, nil, f.collected)
			eq(Fixture.count(f, "backend_panel.is_apple_silicon") > 0, true)
			eq(Fixture.backend(payload, "mlx").available, true)
			f.apple_panel = false
			eq(Fixture.backend(f.Page.build_payload(f.ctx, nil, f.collected), "mlx").reason_key,
				"model_browser.reason_mlx_intel")
			f.deps_state.ollama.available = false
			f.mtp.installed = false
			payload = f.Page.build_payload(f.ctx, nil, f.collected)
			eq(Fixture.backend(payload, "ollama").reason_key, "model_browser.reason_ollama_missing")
			eq(Fixture.backend(payload, "mtplx").reason_key, "model_browser.reason_mtplx_missing")
		end)
	end)

	helpers.it("runs the tray's Ollama and MLX installs", function()
		for _, case in ipairs({ { "ollama", "install_ollama" }, { "mlx", "select_mlx" } }) do
			Fixture.with({}, function(f)
				f.deps_state.ollama.available, f.deps_state.mlx.installed = false, false
				eq(install(f, case[1]), true)
				eq(Fixture.count(f, case[2]), 1)
				eq(Fixture.count(f, "mtplx.install"), 0)
				f.offer_done(true)
				eq(Fixture.lines(f, "success")[1], "The " .. case[1] .. " runtime installed from the model selector page.")
			end)
		end
	end)

	helpers.it("installs MTPLX behind its network prelude with the native pythons", function()
		Fixture.with({}, function(f)
			f.mtp.installed = false
			eq(install(f, "mtplx"), true)
			eq(Fixture.calls(f, "opaque_prelude"), { { "MTPLX-DEPS", { pac_probe_client = "uv" } } })
			eq(Fixture.calls(f, "mtplx.install"), { { { prelude = "PRELUDE", native_pythons = "/py/a:/py/b" } } })
			f.mtp.install_done(false)
			eq(Fixture.lines(f, "error"), { "The mtplx runtime install from the model selector page failed." })
		end)
		Fixture.with({}, function(f)
			f.mtp.installed, f.prelude = false, nil
			eq(install(f, "mtplx"), false)
			eq(Fixture.count(f, "mtplx.install"), 0)
		end)
	end)
end)

helpers.describe("model selector page: tray caption", function()
	helpers.it("names the model the backend runs, else that none is set", function()
		Fixture.with({ bind = false }, function(f)
			local caption = f.Page.caption
			local none = "menu.llm.no_model_none"
			eq(caption({ llm_backend = "ollama", llm_model = "m" }, "Shown", "api/x"), "ollama|Shown")
			eq(caption({ llm_backend = "mlx", llm_model = "m" }), "mlx|m")
			eq(caption({ llm_backend = "ollama", llm_model = "" }, "Shown"), "ollama|" .. none)
			eq(caption({ llm_backend = "ollama" }, "Shown"), "ollama|" .. none)
			eq(caption({ llm_backend = "ollama", llm_model = 3 }, "Shown"), "ollama|" .. none)
			eq(caption({ llm_backend = "ollama", llm_model = "m" }, ""), "ollama|" .. none)
			eq(caption({ llm_backend = "ollama", llm_model = "m" }, 5), "ollama|" .. none)
			eq(caption({ llm_backend = "api", llm_model = "m" }, "Shown", "P/x"), "api|P/x")
			eq(caption({ llm_backend = "api", llm_model = "m" }, "Shown"), "api|" .. none)
			eq(caption({ llm_backend = "api" }, nil, ""), "api|" .. none)
		end)
	end)
end)

helpers.describe("model selector page: download window percentages", function()
	helpers.it("reports the one pending download of a backend to the page", function()
		Fixture.with({}, function(f)
			local percent = f.Page.on_download_percent
			same(f.listener, percent)
			eq(percent("ollama_model", 5), false)
			eq(download(f, "ollama", "B"), true)
			eq(download(f, "mlx", "B"), true)
			eq(percent("mlx_install", 5), false)
			eq(percent("unknown", 5), false)
			eq(percent("ollama_model", "5"), false)
			eq(percent("ollama_model", 42), true)
			eq(Fixture.calls(f, "progress"), { { { backend = "ollama", name = "B", percent = 42 } } })
			local payload = Fixture.build(f)
			eq(Fixture.row(payload, "ollama", "B").progress, 42)
			eq(Fixture.row(payload, "mlx", "B").progress, nil)
			eq(download(f, "ollama", "A"), true)
			eq(percent("ollama_model", 50), false, "two rows of one backend: none is guessed")
			eq(Fixture.count(f, "progress"), 1)
		end)
	end)

	helpers.it("keeps the figure but answers false without a page that takes it", function()
		Fixture.with({}, function(f)
			download(f, "ollama", "B")
			local percent = f.Page.on_download_percent
			f.browser.inject_progress = function() return "yes" end
			eq(percent("ollama_model", 1), false)
			f.browser.inject_progress = "nope"
			eq(percent("ollama_model", 2), false)
			package.loaded["ai.ui.model_browser"] = nil
			eq(percent("ollama_model", 3), false)
			eq(Fixture.row(Fixture.build(f), "ollama", "B").progress, 3)
		end)
	end)

	helpers.it("reports the percentage of its own install only", function()
		Fixture.with({}, function(f)
			local percent = f.Page.on_download_percent
			eq(percent("ollama_install", 5), false, "no install running")
			ollama_missing(f)
			click(f, "ollama")
			eq(percent("ollama_install", "5"), false)
			eq(percent("mlx_install", 5), false)
			eq(percent("ollama_install", 7), true)
			eq(Fixture.calls(f, "install_progress"), { { { backend = "ollama", percent = 7 } } })
			f.browser.inject_install_progress = function() return "yes" end
			eq(percent("ollama_install", 8), false)
			f.browser.inject_install_progress = "nope"
			eq(percent("ollama_install", 9), false)
			package.loaded["ai.ui.model_browser"] = nil
			eq(percent("ollama_install", 10), false)
			eq(f.Page.install_state("ollama", false, f.probes, nil, false), { state = "running", percent = 10 })
		end)
	end)
end)
