--- tests/unit/menu/engine/test_feature_notice_mut.lua

--- ==============================================================================
--- MODULE: Feature And Refusal Notices Contract
--- DESCRIPTION:
--- Exact log lines, notification texts, levels and failure warnings of the
--- three menu notices, with their call order.
--- ==============================================================================

local helpers = require("tests.helpers")
local Notice = require("menu.engine.feature_notice")

--- An assertion message, whole: the interpreter may put a position before it.
local function assert_message(err, text)
	helpers.assert_true(err == text or err:sub(-#text - 2) == ": " .. text, err)
end


--- Ports recording every call in one ordered list; `behave` answers send.
local function recorder(behave)
	local calls = {}
	local ports = {
		send = function(text, level)
			calls[#calls + 1] = { "send", text, level }
			if behave then return behave() end
			return true
		end,
		info = function(fmt, ...) calls[#calls + 1] = { "info", string.format(fmt, ...) } end,
		warn = function(fmt, ...) calls[#calls + 1] = { "warn", string.format(fmt, ...) } end,
	}
	return ports, calls
end

local function translate(key) return "T[" .. key .. "]" end

helpers.describe("feature notices", function()
	helpers.it("logs then sends an enabled and a disabled feature", function()
		local ports, calls = recorder()
		Notice.feature(ports, "Rolls", true)
		Notice.feature(ports, "Rolls", false)
		helpers.assert_eq(calls, {
			{ "info", "Feature toggled from the menu: 'Rolls' → enabled." },
			{ "send", "Rolls", "success" },
			{ "info", "Feature toggled from the menu: 'Rolls' → disabled." },
			{ "send", "Rolls", "error" },
		})
	end)

	helpers.it("treats only literal true as enabled and stringifies the label", function()
		local ports, calls = recorder()
		Notice.feature(ports, 12, "yes")
		helpers.assert_eq(calls, {
			{ "info", "Feature toggled from the menu: '12' → disabled." },
			{ "send", "12", "error" },
		})
	end)

	helpers.it("warns when the notification is refused or raises", function()
		local ports, calls = recorder(function() return false end)
		Notice.feature(ports, "F", true)
		helpers.assert_eq(calls[3], { "warn", "Feature toggle notification was not shown." })

		ports, calls = recorder(function() error("no daemon", 0) end)
		Notice.feature(ports, "F", true)
		helpers.assert_eq(calls[3], { "warn", "Feature toggle notification failed: no daemon." })
	end)

	helpers.it("stays quiet when the notifier returns nothing", function()
		local ports, calls = recorder(function() return nil end)
		Notice.feature(ports, "F", true)
		helpers.assert_eq(#calls, 2)
	end)

	helpers.it("announces start at login with the confirmed state", function()
		local ports, calls = recorder()
		Notice.start_at_login(ports, translate, true)
		Notice.start_at_login(ports, translate, false)
		Notice.start_at_login(ports, translate, 1)
		helpers.assert_eq(calls, {
			{ "info", "Start at login changed from the menu: enabled." },
			{ "send", "T[notify.start_at_login.enabled]", "success" },
			{ "info", "Start at login changed from the menu: disabled." },
			{ "send", "T[notify.start_at_login.disabled]", "error" },
			{ "info", "Start at login changed from the menu: disabled." },
			{ "send", "T[notify.start_at_login.disabled]", "error" },
		})
	end)

	helpers.it("names start at login and quit in the failure warnings", function()
		local ports, calls = recorder(function() return false end)
		Notice.start_at_login(ports, translate, true)
		helpers.assert_eq(calls[3], { "warn", "Start at login notification was not shown." })
		ports, calls = recorder(function() return false end)
		Notice.quit_refused(ports, translate)
		helpers.assert_eq(calls[3], { "warn", "Quit refusal notification was not shown." })
	end)

	helpers.it("warns then sends the quit refusal", function()
		local ports, calls = recorder()
		Notice.quit_refused(ports, translate)
		helpers.assert_eq(calls, {
			{ "warn", "Quit was refused; the user is notified." },
			{ "send", "T[notify.quit_refused]", "error" },
		})
	end)
end)

helpers.describe("feature notices", function()
	helpers.it("refuses incomplete ports before any effect", function()
		local complete = recorder()
		for _, case in ipairs({
			{ nil, "feature notices need their ports" },
			{ { info = complete.info, warn = complete.warn }, "feature notices need a send port" },
			{ { send = complete.send, warn = complete.warn }, "feature notices need an info log port" },
			{ { send = complete.send, info = complete.info }, "feature notices need a warn log port" },
		}) do
			for _, call in ipairs({
				function() Notice.feature(case[1], "F", true) end,
				function() Notice.start_at_login(case[1], translate, true) end,
				function() Notice.quit_refused(case[1], translate) end,
			}) do
				local ok, err = pcall(call)
				helpers.assert_eq(ok, false)
				assert_message(err, case[2])
			end
		end
	end)

	helpers.it("requires the locale lookup before logging", function()
		local ports, calls = recorder()
		local ok, err = pcall(Notice.start_at_login, ports, nil, true)
		helpers.assert_eq(ok, false)
		assert_message(err, "the start at login notice needs the locale lookup")
		ok, err = pcall(Notice.quit_refused, ports, "t")
		helpers.assert_eq(ok, false)
		assert_message(err, "the quit refusal needs the locale lookup")
		helpers.assert_eq(calls, {})
	end)

	helpers.it("publishes its levels and keys", function()
		helpers.assert_eq(Notice.LEVEL_ENABLED, "success")
		helpers.assert_eq(Notice.LEVEL_DISABLED, "error")
		helpers.assert_eq(Notice.LEVEL_REFUSAL, "error")
		helpers.assert_eq(Notice.QUIT_REFUSED_KEY, "notify.quit_refused")
		helpers.assert_eq(Notice.START_AT_LOGIN_KEYS,
			{ enabled = "notify.start_at_login.enabled", disabled = "notify.start_at_login.disabled" })
	end)
end)
