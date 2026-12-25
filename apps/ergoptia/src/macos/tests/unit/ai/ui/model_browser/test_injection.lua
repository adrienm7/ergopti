--- tests/unit/ai/ui/model_browser/test_injection.lua

--- ==============================================================================
--- MODULE: Model Browser Page Injection
--- DESCRIPTION:
--- Pins what reaches the page: the catalogue projection and its installed
--- marks, the bounded pre-ready queue, download percentages, refusals and the
--- once-per-window native error reports.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_browser = require("tests.support.ai.ui.model_browser_fixture")

local LOG = "|model_browser|"
local BUILD_FAILED = "error" .. LOG .. "Model catalogue could not be built; the browser was not updated."

local PRESETS = { { label = "P", families = { { label = "F", models = {
	{ name = "Alpha", urls = { mlx = "https://huggingface.co/x/alpha" } },
} } } } }

--- Opens a browser over PRESETS and returns the payload the page received.
local function payload_for(context)
	local payload
	with_browser(function(browser, h)
		browser.open(context)
		h.post("ready")
		payload = h.encoded[1]
	end)
	return payload
end

helpers.describe("model browser catalogue projection", function()
	helpers.it("defaults to the mlx backend and marks the active model", function()
		local payload = payload_for({ presets = PRESETS, active_model = "alpha" })
		helpers.assert_eq(payload.backend, "mlx")
		helpers.assert_eq(payload.active, "Alpha")
		helpers.assert_eq(payload.models[1].installed, false)
		helpers.assert_eq(payload.session, 1)
	end)

	for _, case in ipairs({
		{ "true", function(name) return name == "Alpha" end, true },
		{ "a truthy text", function() return "yes" end, false },
		{ "a raise", function() error("scan") end, false },
		{ "no probe", false, false },
	}) do
		helpers.it("marks a model installed only on " .. case[1], function()
			local payload = payload_for({ presets = PRESETS, active_backend = "mlx",
				models_mgr = { is_model_installed = case[2] or nil } })
			helpers.assert_eq(payload.models[1].installed, case[3])
		end)
	end

	helpers.it("exposes the shared parameter parser and builder", function()
		with_browser(function(browser)
			helpers.assert_eq(browser._parse_billions("750M"), 0.75)
			helpers.assert_eq(browser._build_catalogue({ presets = PRESETS, active_backend = "ollama" }).models, {})
		end)
	end)

	helpers.it("logs the injected count and backend and reports success", function()
		with_browser(function(browser, h)
			browser.open({ presets = PRESETS })
			h.post("ready")
			helpers.assert_eq(h.views[1].scripts, { "injectModels(J1)" })
			helpers.assert_eq(h.logged("done" .. LOG .. "Injecting 1 model(s) (backend=mlx)."), 1)
			helpers.assert_eq(browser.refresh(), true)
			helpers.assert_eq(h.views[1].scripts[2], "injectModels(J2)")
		end)
	end)
end)

helpers.describe("model browser catalogue refusals", function()
	helpers.it("refuses a payload that is not a catalogue", function()
		with_browser(function(browser, h)
			browser.open(h.context("a"))
			h.post("ready")
			helpers.assert_eq(browser.open({ build_payload = function() return "text" end }), false)
			helpers.assert_eq(h.logged(BUILD_FAILED), 1)
			helpers.assert_eq(#h.views[1].scripts, 1)
		end)
	end)

	for _, kind in ipairs({ "nil", "raise" }) do
		helpers.it("refuses an unencodable catalogue and percentages: " .. kind, function()
			with_browser(function(browser, h)
				browser.open(h.context("a"))
				h.post("ready")
				h.encode = function()
					if kind == "raise" then error("encode") end
					return nil
				end
				helpers.assert_eq(browser.refresh(), false)
				helpers.assert_eq(h.logged("warn" .. LOG .. "Failed to encode the model catalogue as JSON."), 1)
				helpers.assert_eq(browser.inject_progress({ percent = 1 }), false)
				helpers.assert_eq(h.logged("warn" .. LOG .. "Failed to encode a download percentage as JSON."), 1)
				helpers.assert_eq(browser.inject_install_progress({ percent = 1 }), false)
				helpers.assert_eq(h.logged("warn" .. LOG .. "Failed to encode a runtime install percentage as JSON."), 1)
				helpers.assert_eq(#h.views[1].scripts, 1)
			end)
		end)
	end

	helpers.it("drops a catalogue whose window changed while it was announced", function()
		for _, action in ipairs({ "close", "reopen" }) do
			with_browser(function(browser, h)
				browser.open(h.context("a"))
				h.post("ready")
				h.on_log = function(level)
					if level ~= "done" then return end
					h.on_log = nil
					if action == "close" then browser.close() else browser.open(h.context("b")) end
				end
				helpers.assert_eq(browser.refresh(), false)
				helpers.assert_eq(#h.views[1].scripts, action == "close" and 1 or 2)
			end)
		end
	end)

	helpers.it("drops a catalogue superseded while it was built", function()
		with_browser(function(browser, h)
			local successor = h.context("b")
			browser.open(h.context("a"))
			h.post("ready")
			helpers.assert_eq(browser.open({ build_payload = function()
				browser.open(successor)
				return { backend = "stale", models = {} }
			end }), false)
			for _, value in ipairs(h.encoded) do helpers.assert_true(value.backend ~= "stale") end
			helpers.assert_eq(h.encoded[#h.encoded].backend, "b")
		end)
	end)
end)

helpers.describe("model browser updates and queue", function()
	helpers.it("sends only the declared percentage fields", function()
		with_browser(function(browser, h)
			helpers.assert_eq(browser.inject_progress({ percent = 1 }), false)
			helpers.assert_eq(browser.inject_install_progress({ percent = 1 }), false)
			browser.open(h.context("a"))
			h.post("ready")
			helpers.assert_eq(browser.inject_progress("20"), false)
			helpers.assert_eq(browser.inject_install_progress(20), false)
			helpers.assert_eq(browser.inject_progress({ backend = "mlx", name = "m", percent = 20, extra = 1 }), true)
			helpers.assert_eq(h.encoded[#h.encoded], { backend = "mlx", name = "m", percent = 20 })
			helpers.assert_eq(browser.inject_install_progress({ backend = "o", name = "m", percent = 30 }), true)
			helpers.assert_eq(h.encoded[#h.encoded], { backend = "o", percent = 30 })
			local scripts = h.views[1].scripts
			helpers.assert_eq(scripts[#scripts - 1], "injectProgress(J2)")
			helpers.assert_eq(scripts[#scripts], "injectInstallProgress(J3)")
		end)
	end)

	helpers.it("keeps the newest fifty queued scripts, in order, and sends them once", function()
		with_browser(function(browser, h)
			browser.open(h.context("a"))
			for index = 1, 52 do helpers.assert_eq(browser.inject_progress({ percent = index }), true) end
			helpers.assert_eq(h.views[1].scripts, {})
			h.post("ready")
			local scripts = h.views[1].scripts
			helpers.assert_eq(#scripts, 51)
			helpers.assert_eq(scripts[1], "injectProgress(J3)")
			helpers.assert_eq(scripts[50], "injectProgress(J52)")
			helpers.assert_eq(scripts[51], "injectModels(J53)")
			h.post("ready")
			helpers.assert_eq(#scripts, 52)
		end)
	end)

	helpers.it("discards scripts queued for a superseded context", function()
		with_browser(function(browser, h)
			browser.open(h.context("a"))
			browser.inject_progress({ percent = 1 })
			browser.open(h.context("b"))
			h.post("ready")
			helpers.assert_eq(h.views[1].scripts, { "injectModels(J2)", "injectModels(J3)" })
		end)
	end)

	helpers.it("names each native failure once per window", function()
		with_browser(function(browser, h)
			local prefix = "error" .. LOG .. "Model browser JavaScript "
			local suffix = "; repeats suppressed for this window."
			for round = 1, 2 do
				browser.open(h.context("a"))
				h.post("ready")
				local view = h.views[#h.views]
				view.completions[#view.completions](nil, { code = 3 })
				h.on_script = function() return nil end
				helpers.assert_eq(browser.refresh(), false)
				helpers.assert_eq(browser.refresh(), false)
				h.on_script = function() error("native") end
				helpers.assert_eq(browser.refresh(), false)
				h.on_script = nil
				for _, category in ipairs({ "execution failed", "submission refused", "submission raised" }) do
					helpers.assert_eq(h.logged(prefix .. category .. suffix), round)
				end
				browser.close()
			end
		end)
	end)

	helpers.it("reports a send that closed its own window as not delivered", function()
		with_browser(function(browser, h)
			browser.open(h.context("a"))
			h.post("ready")
			h.on_script = function(view) browser.close(); return view end
			helpers.assert_eq(browser.inject_progress({ percent = 1 }), false)
		end)
	end)
end)
