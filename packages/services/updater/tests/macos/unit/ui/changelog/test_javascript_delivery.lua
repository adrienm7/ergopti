--- tests/unit/updater/ui/changelog/test_javascript_delivery.lua

--- ==============================================================================
--- MODULE: Changelog JavaScript Delivery
--- DESCRIPTION:
--- Distinguishes native admission from execution through real ready and queued routes.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_changelog = require("tests.support.changelog_fixture").with_changelog

--- Captures diagnostics without replacing the real controller publication path.
--- @return table logs Observable lifecycle and error records.
local function observe_logs()
	local logs = { errors = {}, done = 0 }
	local logger = package.loaded["core.logger.engine.logger"]
	logger.error = function(_, message, ...) logs.errors[#logs.errors + 1] = string.format(message, ...) end
	logger.done = function() logs.done = logs.done + 1 end
	return logs
end

helpers.describe("changelog JavaScript delivery", function()
	helpers.it("bounds repeated failures across distinct submissions in one session (changelog-js-delivery)", function()
		with_changelog(function(changelog, state, post)
			local logs = observe_logs()
			helpers.assert_true(changelog.open())
			post("ready")
			for index = 1, 2 do
				post({ action = "fetch", channel = "main" })
				state.callbacks[index](200, state.main_body, {})
				state.javascript_callbacks[index](nil, { message = "PRIVATE_SCRIPT" })
			end
			helpers.assert_eq(#state.evaluations, 2)
			helpers.assert_eq(#logs.errors, 1)
			helpers.assert_eq(logs.done, 0)
		end)
	end)

	helpers.it("keeps the content until a page that loads slowly can show it (changelog-js-delivery)", function()
		with_changelog(function(changelog, state, post)
			observe_logs()
			helpers.assert_true(changelog.open())
			post({ action = "fetch", channel = "main" })
			state.callbacks[1](200, state.main_body, {})
			local function safety() state.timers[#state.timers].callback() end
			safety()
			helpers.assert_eq(state.evaluations, { "typeof injectReleases" }, "the page is asked, and sent nothing yet")
			state.javascript_callbacks[1]("undefined")
			safety()
			helpers.assert_eq(#state.evaluations, 2, "a blank page is asked again and loses nothing")
			state.javascript_callbacks[2]("function")
			helpers.assert_eq(#state.evaluations, 3)
			helpers.assert_eq(state.evaluations[3]:find("injectReleases(", 1, true), 1, "the loaded page receives the releases")
		end)
	end)

	helpers.it("reports a page that takes no question, then asks again (changelog-js-delivery)", function()
		with_changelog(function(changelog, state)
			local logs = observe_logs()
			helpers.assert_true(changelog.open())
			local evaluate = state.view.evaluateJavaScript
			for index, refusal in ipairs({ function() return nil end, function() error("PRIVATE_SCRIPT") end }) do
				state.view.evaluateJavaScript = refusal
				state.timers[#state.timers].callback()
				helpers.assert_eq(#logs.errors, index)
			end
			helpers.assert_eq(logs.errors, { "Changelog page question: submission refused.",
				"Changelog page question: submission raised." })
			state.view.evaluateJavaScript = evaluate
			state.timers[#state.timers].callback()
			helpers.assert_eq(state.evaluations, { "typeof injectReleases" })
		end)
	end)

	helpers.it("asks a page again after the view refused the question, and says why (changelog-js-delivery)", function()
		with_changelog(function(changelog, state, post)
			local logs = observe_logs()
			helpers.assert_true(changelog.open())
			post({ action = "fetch", channel = "main" })
			state.callbacks[1](200, state.main_body, {})
			local function safety() state.timers[#state.timers].callback() end
			local evaluate = state.view.evaluateJavaScript
			state.view.evaluateJavaScript = function() return nil end
			safety()
			state.view.evaluateJavaScript = function() error("PRIVATE_SCRIPT") end
			safety()
			helpers.assert_eq(logs.errors, { "Changelog page question: submission refused.",
				"Changelog page question: submission raised." })
			state.view.evaluateJavaScript = evaluate
			safety()
			state.javascript_callbacks[1]("function")
			helpers.assert_eq(state.evaluations[2]:find("injectReleases(", 1, true), 1, "the releases still reach the page")
		end)
	end)

	for _, ready in ipairs({ false, true }) do
		helpers.it("observes failed error-state publication, ready=" .. tostring(ready) .. " (changelog-js-delivery)", function()
			with_changelog(function(changelog, state, post)
				local logs = observe_logs()
				helpers.assert_true(changelog.open())
				if ready then post("ready") end
				post({ action = "fetch", channel = "main" })
				state.callbacks[1](503, "", {})
				-- A failed API request tries the Atom feed before the error state.
				state.callbacks[2](503, "", {})
				if not ready then post("ready") end
				helpers.assert_true(state.evaluations[1]:find("injectError", 1, true) ~= nil)
				state.javascript_callbacks[1](nil, { message = "PRIVATE_SCRIPT" })
				helpers.assert_eq(#logs.errors, 1)
				helpers.assert_eq(logs.done, 0)
			end)
		end)
	end

	for _, route in ipairs({ "ready", "queued" }) do
		for _, mode in ipairs({ "throw", "nil", "false", "async_error", "success", "native_success",
			"sync_refused", "sync_success", "sync_native_success" }) do
			helpers.it(route .. " " .. mode .. " observes execution (changelog-js-delivery)", function()
				with_changelog(function(changelog, state, post)
					local logs = observe_logs()
					helpers.assert_true(changelog.open())
					local callbacks, submissions = {}, 0
					state.view.evaluateJavaScript = function(self, code, callback)
						submissions = submissions + 1
						helpers.assert_true(code:find("injectReleases", 1, true) ~= nil)
						callbacks[#callbacks + 1] = callback
						if mode == "throw" then error("PRIVATE_SCRIPT") end
						if mode == "nil" then return nil end
						if mode == "false" then return false end
						if mode:match("^sync") and callback then
							callback(nil, mode == "sync_native_success" and { code = 0 } or nil)
						end
						if mode == "sync_refused" then return nil end
						return self
					end
					if route == "ready" then post("ready") end
					post({ action = "fetch", channel = "main" })
					state.callbacks[1](200, state.main_body, {})
					if route == "queued" then
						helpers.assert_eq(logs.done, 0, "queued content has not executed")
						post("ready")
					end
					helpers.assert_eq(submissions, 1)
					if mode == "success" or mode == "native_success" or mode == "async_error" then
						helpers.assert_eq(logs.done, 0, "admission alone is not success")
						helpers.assert_type(callbacks[1], "function")
						callbacks[1](nil, mode == "async_error" and { message = "PRIVATE_SCRIPT" }
							or (mode == "native_success" and { code = 0 } or nil))
						callbacks[1](nil, nil)
					end
					local succeeded = mode == "success" or mode == "sync_success"
						or mode == "native_success" or mode == "sync_native_success"
					helpers.assert_eq(logs.done, succeeded and 1 or 0)
					helpers.assert_eq(#logs.errors, succeeded and 0 or 1)
					helpers.assert_eq(table.concat(logs.errors):find("PRIVATE_SCRIPT", 1, true), nil)
				end)
			end)
		end
	end

	for _, replacement in ipairs({ "channel", "window" }) do
		helpers.it("rejects completion after " .. replacement .. " replacement (changelog-js-delivery)", function()
			with_changelog(function(changelog, state, post)
				local logs = observe_logs()
				helpers.assert_true(changelog.open())
				post("ready")
				post({ action = "fetch", channel = "main" })
				state.callbacks[1](200, state.main_body, {})
				local old = state.javascript_callbacks[1]
				helpers.assert_type(old, "function")
				if replacement == "window" then changelog.close(); helpers.assert_true(changelog.open()) end
				post("ready")
				post({ action = "fetch", channel = "dev" })
				old(nil, { message = "PRIVATE_SCRIPT" })
				old(nil, nil)
				helpers.assert_eq(logs.done, 0)
				helpers.assert_eq(#logs.errors, 0)
				state.callbacks[2](200, state.dev_body, {})
				state.javascript_callbacks[2](nil, nil)
				helpers.assert_eq(logs.done, 1)
			end)
		end)
	end

	helpers.it("bounds failure diagnostics and fences their reentrant successor (changelog-js-delivery)", function()
		with_changelog(function(changelog, state, post)
			local logs = observe_logs()
			helpers.assert_true(changelog.open())
			post("ready")
			post({ action = "fetch", channel = "main" })
			state.callbacks[1](200, state.main_body, {})
			local old = state.javascript_callbacks[1]
			helpers.assert_type(old, "function")
			local logger, first = package.loaded["core.logger.engine.logger"], true
			local report = logger.error
			logger.error = function(...)
				report(...)
				if first then first = false; changelog.close(); changelog.open() end
			end
			old(nil, { message = "PRIVATE_SCRIPT" })
			old(nil, nil)
			helpers.assert_eq(#logs.errors, 1)
			helpers.assert_eq(state.creates, 2)
			helpers.assert_eq(logs.done, 0)
		end)
	end)
end)
