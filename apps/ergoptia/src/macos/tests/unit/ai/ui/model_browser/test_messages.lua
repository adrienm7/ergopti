--- tests/unit/ai/ui/model_browser/test_messages.lua

--- ==============================================================================
--- MODULE: Model Browser Page Messages
--- DESCRIPTION:
--- Drives the bridge with each page message and the native-facing updates: the
--- selector actions and their outcomes, the legacy selection, the queue, the
--- catalogue injection and the download percentages.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_browser = require("tests.support.ai.ui.model_browser_fixture")

local LOG = "|model_browser|"

--- Opens a ready selector page whose owner answers with one value.
--- @return table context, table received
local function selector(browser, h, answer)
	local received = {}
	local context = h.context("a", { on_action = function(body)
		received[#received + 1] = body
		if answer == "raise" then error("owner") end
		return answer
	end })
	assert(browser.open(context))
	h.post("ready")
	return context, received
end

local PAGE_ACTIONS = { "select_model", "download_model", "delete_model", "remove_custom_model",
	"disable_model", "add_model", "add_provider", "group_action", "row_action" }

helpers.describe("model browser selector actions", function()
	for _, action in ipairs(PAGE_ACTIONS) do
		helpers.it("routes an accepted " .. action .. " and settles the page", function()
			with_browser(function(browser, h)
				local context, received = selector(browser, h, true)
				local body = { action = action, session = 1 }
				h.post(body)
				helpers.assert_true(received[1] == body)
				helpers.assert_eq(h.logged("info" .. LOG .. "Model selector action: " .. action .. "."), 1)
				local closes = action == "select_model" or action == "disable_model"
				helpers.assert_eq(browser.is_open(), not closes)
				helpers.assert_eq(context.builds, closes and 1 or 2)
			end)
		end)
		for _, answer in ipairs({ false, "yes", "raise" }) do
			helpers.it("keeps a " .. tostring(answer) .. " answer to " .. action .. " open", function()
				with_browser(function(browser, h)
					local context = selector(browser, h, answer)
					h.post({ action = action, session = 1 })
					helpers.assert_eq(browser.is_open(), true)
					helpers.assert_eq(context.builds, action == "group_action" and 2 or 1)
				end)
			end)
		end
	end

	helpers.it("leaves a successor alone when the owner replaced the page", function()
		with_browser(function(browser, h)
			local successor = h.context("b")
			local first = h.context("a", { on_action = function()
				browser.open(successor)
				return true
			end })
			browser.open(first)
			h.post("ready")
			h.post({ action = "disable_model", session = 1 })
			helpers.assert_eq(browser.is_open(), true)
			helpers.assert_eq(first.builds, 1)
			helpers.assert_eq(successor.builds, 1)
		end)
	end)
end)

helpers.describe("model browser other page messages", function()
	helpers.it("ignores unknown messages and keeps non-selector actions from the owner", function()
		with_browser(function(browser, h)
			local context, received = selector(browser, h, true)
			local receive = h.controllers[1].receive
			receive(nil)
			receive("ready")
			h.post(7)
			h.post("steady")
			h.post({ action = "unknown", name = "m", url = "https://x.test", session = 1 })
			h.post({ action = "open_url", url = "https://x.test", session = 1 })
			helpers.assert_eq(received, {})
			helpers.assert_eq(context.builds, 1)
			helpers.assert_eq(h.urls, { "https://x.test" })
			h.post({ action = "close", session = 1 })
			helpers.assert_eq(browser.is_open(), false)
		end)
	end)

	helpers.it("ignores messages sent before the window is committed", function()
		with_browser(function(browser, h)
			local selected = 0
			h.show = function(options, new_view)
				local view = new_view(h)
				options.on_webview_created(view)
				h.post("ready")
				h.post({ action = "select_model", name = "early", session = 1 })
				return view
			end
			local context = h.context("a", { on_select = function() selected = selected + 1 end })
			helpers.assert_eq(browser.open(context), true)
			helpers.assert_eq(selected, 0)
			helpers.assert_eq(context.builds, 0)
			helpers.assert_eq(browser.inject_progress({ percent = 1 }), true)
			helpers.assert_eq(h.views[1].scripts, {}, "an early ready does not mark the page ready")
		end)
	end)
end)

--- Opens a browser whose context selects through one callback.
local function open(browser, h, on_select)
	assert(browser.open(h.context("a", { on_select = on_select })))
end
local function choose(h, name, session)
	h.post({ action = "select_model", name = name, session = session or 1 })
end

helpers.describe("model browser direct selection", function()
	helpers.it("selects a named model, logs it and closes on an accepted choice", function()
		with_browser(function(browser, h)
			local chosen = {}
			open(browser, h, function(name) chosen[#chosen + 1] = name end)
			choose(h, "")
			choose(h, 4)
			h.post({ action = "download_model", name = "other", session = 1 })
			helpers.assert_eq(chosen, {})
			choose(h, "gemma")
			helpers.assert_eq(chosen, { "gemma" })
			helpers.assert_eq(h.logged("info" .. LOG .. "Model selected via browser: gemma."), 1)
			helpers.assert_eq(browser.is_open(), false)
		end)
	end)

	helpers.it("warns and stays open when the choice is refused", function()
		with_browser(function(browser, h)
			open(browser, h, function() return false end)
			choose(h, "gemma")
			helpers.assert_eq(browser.is_open(), true)
			helpers.assert_eq(h.logged("warn" .. LOG .. "Model browser selection was refused; keeping the browser open."), 1)
		end)
	end)

	helpers.it("labels a selection callback that raised and stays open", function()
		with_browser(function(browser, h)
			open(browser, h, function() error("x") end)
			choose(h, "gemma")
			helpers.assert_eq(browser.is_open(), true)
			helpers.assert_eq(h.logged("callback" .. LOG .. "Model browser selection"), 1)
		end)
	end)

	helpers.it("never calls a selector that is not a function", function()
		with_browser(function(browser, h)
			local calls = 0
			open(browser, h, setmetatable({}, { __call = function() calls = calls + 1 end }))
			choose(h, "gemma")
			helpers.assert_eq(calls, 0)
			helpers.assert_eq(browser.is_open(), true)
		end)
	end)

	helpers.it("runs one selection at a time", function()
		with_browser(function(browser, h)
			local calls = {}
			open(browser, h, function(name)
				calls[#calls + 1] = name
				if name == "first" then choose(h, "second") end
				return false
			end)
			choose(h, "first")
			helpers.assert_eq(calls, { "first" })
			choose(h, "third")
			helpers.assert_eq(calls, { "first", "third" })
		end)
	end)

	helpers.it("keeps the window a selection callback refreshed", function()
		with_browser(function(browser, h)
			open(browser, h, function() browser.open(h.context("b")) end)
			choose(h, "gemma")
			helpers.assert_eq(browser.is_open(), true)
		end)
	end)
end)

helpers.describe("model browser selection ownership", function()
	for _, by_user in ipairs({ true, false }) do
		helpers.it("frees the selection when its window closes, user=" .. tostring(by_user), function()
			with_browser(function(browser, h)
				local nested = 0
				open(browser, h, function()
					if by_user then h.options[1].on_close() else browser.close() end
					browser.open(h.context("b", { on_select = function() nested = nested + 1; return false end }))
					choose(h, "again", 2)
				end)
				choose(h, "gemma")
				helpers.assert_eq(nested, 1)
				helpers.assert_eq(browser.is_open(), true, "the old choice may not close the successor")
			end)
		end)
	end

	helpers.it("abandons a selection whose announcement closed the window", function()
		with_browser(function(browser, h)
			local calls = 0
			open(browser, h, function() calls = calls + 1; return false end)
			h.on_log = function(_, line)
				if line:find("Model selected", 1, true) then h.on_log = nil; browser.close() end
			end
			choose(h, "gemma")
			helpers.assert_eq(calls, 0)
			open(browser, h, function() calls = calls + 1; return false end)
			choose(h, "gemma", 2)
			helpers.assert_eq(calls, 1)
		end)
	end)

	helpers.it("frees the selection abandoned for a refreshed page", function()
		with_browser(function(browser, h)
			local calls = 0
			open(browser, h, function() return false end)
			h.on_log = function(_, line)
				if line:find("Model selected", 1, true) then
					h.on_log = nil
					open(browser, h, function() calls = calls + 1; return false end)
				end
			end
			choose(h, "stale")
			choose(h, "fresh", 2)
			helpers.assert_eq(calls, 1)
		end)
	end)

	helpers.it("announces only a source page that opened", function()
		with_browser(function(browser, h)
			open(browser, h, nil)
			local opened = "info" .. LOG .. "Opened model source URL."
			h.post({ action = "open_url", url = 5, session = 1 })
			helpers.assert_eq(h.urls, {})
			h.url_accepts = false
			h.post({ action = "open_url", url = "ftp://x", session = 1 })
			helpers.assert_eq(h.logged(opened), 0)
			h.url_accepts = true
			h.post({ action = "open_url", url = "https://x.test", session = 1 })
			helpers.assert_eq(h.logged(opened), 1)
		end)
	end)
end)
