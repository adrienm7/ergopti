--- tests/unit/ai/ui/model_browser/test_retirement.lua

--- ==============================================================================
--- MODULE: Model Browser Mid-Operation Retirement
--- DESCRIPTION:
--- Retires the window, or re-opens it on the same native view, while a flush, a
--- catalogue build, a selector action or a selection is running: nothing may
--- reach the page or close the successor afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_browser = require("tests.support.ai.ui.model_browser_fixture")

--- Closes through a native delete that raises, leaving the window uncommitted.
local function refused_close(browser, h)
	h.on_delete = function() error("delete refused") end
	assert(browser.close() == false)
	h.on_delete = nil
end

--- Opens a ready browser over one context.
local function ready(browser, h, context)
	assert(browser.open(context or h.context("a")))
	h.post("ready")
end

helpers.describe("model browser refused close during an injection", function()
	helpers.it("stops the flush", function()
		with_browser(function(browser, h)
			browser.open(h.context("a"))
			browser.inject_progress({ percent = 1 })
			browser.inject_progress({ percent = 2 })
			h.on_script = function(view)
				h.on_script = nil
				refused_close(browser, h)
				return view
			end
			h.post("ready")
			helpers.assert_eq(h.views[1].scripts, { "injectProgress(J1)" })
		end)
	end)

	helpers.it("does not encode the catalogue being built", function()
		with_browser(function(browser, h)
			local closing = false
			ready(browser, h, { build_payload = function()
				if closing then refused_close(browser, h) end
				return { models = {} }
			end })
			local encoded = #h.encoded
			closing = true
			helpers.assert_eq(browser.refresh(), false)
			helpers.assert_eq(#h.encoded, encoded)
		end)
	end)

	helpers.it("does not queue or send the announced catalogue", function()
		with_browser(function(browser, h)
			ready(browser, h)
			h.on_log = function(level)
				if level ~= "done" then return end
				h.on_log = nil
				refused_close(browser, h)
			end
			helpers.assert_eq(browser.refresh(), false)
			helpers.assert_eq(#h.views[1].scripts, 1)
		end)
	end)

	helpers.it("leaves a successor opened before the delete raised", function()
		with_browser(function(browser, h)
			ready(browser, h)
			h.on_delete = function()
				h.on_delete = nil
				h.options[1].on_close()
				assert(browser.open(h.context("b")))
				error("raised after the successor")
			end
			helpers.assert_eq(browser.close(), false)
			helpers.assert_true(browser.window() == h.views[2])
		end)
	end)

	helpers.it("keeps a stale navigation job from readying the successor", function()
		with_browser(function(browser, h)
			browser.open(h.context("a"))
			h.options[1].on_navigation("didFinishNavigation")
			local stale = h.job("model_browser.navigation")
			browser.close()
			browser.open(h.context("b"))
			stale.run()
			browser.inject_progress({ percent = 1 })
			helpers.assert_eq(h.views[2].scripts, {})
		end)
	end)
end)

helpers.describe("model browser retirement during a page action", function()
	helpers.it("does not close twice after the owner's close was refused", function()
		with_browser(function(browser, h)
			ready(browser, h, h.context("a", { on_action = function()
				refused_close(browser, h)
				return true
			end }))
			h.post({ action = "disable_model", session = 1 })
			helpers.assert_eq(h.views[1].deletes, 1)
		end)
	end)

	helpers.it("keeps the page the owner re-opened on the same context", function()
		with_browser(function(browser, h)
			local context = h.context("a")
			context.on_action = function()
				browser.open(context)
				return true
			end
			ready(browser, h, context)
			h.post({ action = "select_model", session = 1 })
			helpers.assert_eq(browser.is_open(), true)
		end)
	end)

	helpers.it("labels an owner that raised", function()
		with_browser(function(browser, h)
			ready(browser, h, h.context("a", { on_action = function() error("owner") end }))
			h.post({ action = "row_action", session = 1 })
			helpers.assert_eq(h.logged("callback|model_browser|Model selector action"), 1)
		end)
	end)

	for _, same in ipairs({ true, false }) do
		helpers.it("keeps the page a selection re-opened, same context=" .. tostring(same), function()
			with_browser(function(browser, h)
				local context
				local function select_model()
					browser.open(same and context or h.context("b", { on_select = context.on_select }))
				end
				context = h.context("a", { on_select = select_model })
				ready(browser, h, context)
				h.post({ action = "select_model", name = "m", session = 1 })
				helpers.assert_eq(browser.is_open(), true)
			end)
		end)
	end

	helpers.it("says nothing of a refusal once the selection closed the window", function()
		with_browser(function(browser, h)
			ready(browser, h, h.context("a", { on_select = function()
				browser.close()
				return false
			end }))
			h.post({ action = "select_model", name = "m", session = 1 })
			for _, line in ipairs(h.logs) do helpers.assert_eq(line:find("was refused", 1, true), nil) end
		end)
	end)

	helpers.it("does not select when the announcement's close was refused", function()
		with_browser(function(browser, h)
			local calls = 0
			ready(browser, h, h.context("a", { on_select = function() calls = calls + 1 end }))
			h.on_log = function(_, line)
				if line:find("Model selected", 1, true) then h.on_log = nil; refused_close(browser, h) end
			end
			h.post({ action = "select_model", name = "m", session = 1 })
			helpers.assert_eq(calls, 0)
		end)
	end)
end)

helpers.describe("model browser same-context re-entry and stale bridges", function()
	helpers.it("drops a build that re-opened its own context", function()
		with_browser(function(browser, h)
			local context, reopen = nil, false
			context = { build_payload = function()
				if reopen then
					reopen = false
					browser.open(context)
					return { backend = "stale", models = {} }
				end
				return { backend = "fresh", models = {} }
			end }
			ready(browser, h, context)
			reopen = true
			helpers.assert_eq(browser.refresh(), false)
			for _, payload in ipairs(h.encoded) do helpers.assert_eq(payload.backend, "fresh") end
		end)
	end)

	helpers.it("reports an open superseded while focusing the same context", function()
		with_browser(function(browser, h)
			local context = h.context("a")
			ready(browser, h, context)
			h.on_focus = function()
				h.on_focus = nil
				browser.open(context)
			end
			helpers.assert_eq(browser.open(context), false)
		end)
	end)

	helpers.it("ignores a retired controller's readiness", function()
		with_browser(function(browser, h)
			browser.open(h.context("a"))
			local stale = h.controllers[1].receive
			browser.close()
			local successor = h.context("b")
			browser.open(successor)
			browser.inject_progress({ percent = 1 })
			stale({ body = "ready" })
			helpers.assert_eq(successor.builds, 0)
			helpers.assert_eq(h.views[2].scripts, {})
		end)
	end)

	helpers.it("obeys no page message after a refused close", function()
		with_browser(function(browser, h)
			local acted = 0
			ready(browser, h, h.context("a", { on_action = function() acted = acted + 1 end }))
			refused_close(browser, h)
			h.post({ action = "row_action", session = 1 })
			h.post({ action = "open_url", url = "https://x.test", session = 1 })
			h.post({ action = "close", session = 1 })
			helpers.assert_eq(acted, 0)
			helpers.assert_eq(h.urls, {})
			helpers.assert_eq(h.views[1].deletes, 1)
		end)
	end)
end)
