--- tests/unit/platform/focus/windows/test_browser_address.lua

--- ==============================================================================
--- MODULE: Browser Address Reader Tests
--- DESCRIPTION:
--- The command that asks the worker and what its answers mean: the deadline,
--- the interpreter, and a refusal for every output that is no address.
--- ==============================================================================

local helpers = require("tests.helpers")
local BrowserUrl = require("platform.focus.browser_url")

--- Reads with a scripted child.
--- @param timeout_ms number
--- @param ok any
--- @param output any
--- @return string|nil url, string|nil reason, string|nil command
local function read(timeout_ms, ok, output)
	local command
	local url, reason = BrowserUrl.read(timeout_ms, { run = function(composed) command = composed; return ok, output end })
	return url, reason, command
end

helpers.describe("browser address: the child", function()
	helpers.it("is killed at the deadline, in whole seconds rounded up", function()
		for timeout_ms, seconds in pairs({ [1] = 1, [999] = 1, [1000] = 1, [1001] = 2, [2000] = 2, [2001] = 3 }) do
			local _, _, command = read(timeout_ms, true, "")
			helpers.assert_contains(command, "/usr/bin/timeout -s KILL " .. seconds .. "s ", timeout_ms .. " ms")
		end
	end)

	helpers.it("is not started without a positive deadline", function()
		for _, timeout_ms in ipairs({ 0, -5, "1500", false }) do
			local started = false
			local detail = helpers.assert_throws(function()
				BrowserUrl.read(timeout_ms or nil, { run = function() started = true end })
			end)
			helpers.assert_contains(detail, "positive deadline")
			helpers.assert_eq(started, false)
		end
	end)

	helpers.it("runs with the daemon's interpreter, or luajit when there is no command line", function()
		local own = arg
		local commands = {}
		for index, arguments in ipairs({ { [-1] = "/opt/my lua", [0] = "main.lua" }, {} }) do
			arg = arguments
			commands[index] = select(3, read(1000, true, ""))
		end
		arg = own
		helpers.assert_contains(commands[1], "KILL 1s '/opt/my lua' '")
		helpers.assert_contains(commands[2], "KILL 1s 'luajit' '")
	end)
end)

helpers.describe("browser address: its answer", function()
	helpers.it("is the address, without the line feed", function()
		helpers.assert_eq({ read(1000, true, "URL:https://example.org/\nmore\n") }, { "https://example.org/", nil, (select(3, read(1000, true, ""))) })
	end)

	helpers.it("is unavailable for a child that failed or gave no text", function()
		for _, case in ipairs({ { false, "URL:https://example.org/\n" }, { "yes", "URL:https://example.org/\n" }, { true, nil }, { true, "" },
			{ true, "URL:\n" }, { true, "NONE:\n" }, { true, "NONE:something_else\n" }, { true, "said NONE:no_bus\n" } }) do
			local url, reason = read(1000, case[1], case[2])
			helpers.assert_nil(url)
			helpers.assert_eq(reason, "unavailable", tostring(case[2]))
		end
	end)
end)
