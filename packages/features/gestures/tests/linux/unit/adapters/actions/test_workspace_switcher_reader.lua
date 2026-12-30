--- tests/unit/gestures/adapters/actions/test_workspace_switcher_reader.lua

--- ==============================================================================
--- MODULE: Current-Workspace Reader (Linux Wayland)
--- DESCRIPTION:
--- The reader the metrics poll: each compositor's one query, the answer it
--- keeps between two queries, and no answer (with its debug line) for an empty,
--- unexpected or failed one.
--- ==============================================================================

local helpers = require("tests.helpers")
local capture = require("tests.support.logger_capture")

local SWITCHER = "gestures.adapters.workspace_switcher"
local DEBUG = "debug " .. SWITCHER .. " "

local SESSIONS = {
	sway = { desktop = "sway", tool = "swaymsg", argv = "swaymsg -t get_workspaces -r" },
	Hyprland = { desktop = "hyprland", tool = "hyprctl", argv = "hyprctl -j activeworkspace" },
	KWin = { desktop = "kde", tool = "qdbus6", argv = "qdbus6 org.kde.KWin /KWin org.kde.KWin.currentDesktop" },
}

--- Runs `body` with a reader of one compositor and a scripted asynchronous child.
--- @param name string Key of SESSIONS.
--- @param body function Receives (poll, finish, world): poll(ms) reads at that
---   time, finish(result) settles the child in flight.
--- @param refusal string|boolean|nil When set, the runner refuses to start.
--- @return table lines The logged lines.
local function reading(name, body, refusal)
	local spec = SESSIONS[name]
	local Display = require("core.ui.engine.display_server")
	local Shell = require("core.process.adapters.shell_runner")
	local SystemCommands = require("core.process.engine.system_commands")
	local world = { started = {}, timeouts = {} }
	local real_async, real_getenv = Shell.HAS_ASYNC, os.getenv
	local callback
	Shell.HAS_ASYNC = true
	os.getenv = function(variable)
		if variable == "HYPRLAND_INSTANCE_SIGNATURE" or variable == "SWAYSOCK" then return nil end
		return real_getenv(variable)
	end
	Display._set_for_test("wayland", spec.desktop)
	SystemCommands._set_available(function(tool, question)
		if question ~= "has" then return nil end
		return tool == spec.tool
	end)
	Shell._set_async_runner(function(executable, args, options, done)
		world.started[#world.started + 1] = executable .. " " .. table.concat(args, " ")
		world.timeouts[#world.timeouts + 1] = options.timeout_ms
		if refusal then return nil, refusal ~= true and refusal or nil end
		callback = done
		return {}
	end)
	local ok, result = pcall(capture, function()
		local now = 0
		local read = helpers.load_module(SWITCHER).current_workspace_source(function() return now end)
		body(function(ms) now = ms; return read() end, function(answer) callback(answer) end, world)
	end)
	Shell._reset_async_runner()
	SystemCommands._set_available(nil)
	Shell.HAS_ASYNC = real_async
	os.getenv = real_getenv
	Display._set_for_test(nil, nil)
	if not ok then error(result, 0) end
	return result
end

--- What one answer of the compositor is read as, and what is logged about it.
local function answered(name, result)
	local value
	local lines = reading(name, function(poll, finish, world)
		helpers.assert_nil(poll(0))
		helpers.assert_eq(world.started, { SESSIONS[name].argv })
		helpers.assert_eq(world.timeouts, { 1000 })
		finish(result)
		value = poll(1)
	end)
	return value, lines
end

local function output(text) return { ok = true, stdout = text } end





-- ===============================
-- ===============================
-- ======= 1/ The reader =========
-- ===============================
-- ===============================

helpers.describe("current workspace reader", function()
	helpers.it("reads each compositor's normal answer", function()
		helpers.assert_eq(answered("sway", output('[{"name":"a","focused":false},{"name":"b","focused":true}]')), "b")
		helpers.assert_eq(answered("Hyprland", output('{"id":4}')), 4)
		helpers.assert_eq(answered("KWin", output(" 3 \n")), 3)
	end)

	helpers.it("an empty or unexpected answer is no workspace, and says why", function()
		for _, case in ipairs({
			{ "sway", "[]", "sway reports no focused workspace" },
			{ "sway", '[{"name":"","focused":true}]', "sway reports a focused workspace without a name" },
			{ "sway", '[{"name":2,"focused":true}]', "sway reports a focused workspace without a name" },
			{ "sway", "7", "/usr/bin/swaymsg -t get_workspaces is not JSON: 7" },
			{ "Hyprland", "{}", "Hyprland reports no active workspace" },
			{ "Hyprland", "7", "/usr/bin/hyprctl activeworkspace is not JSON: 7" },
			{ "KWin", "", "KWin answered ''" },
			{ "KWin", "a3", "KWin answered 'a3'" },
			{ "KWin", "3a", "KWin answered '3a'" },
		}) do
			local value, lines = answered(case[1], output(case[2]))
			helpers.assert_nil(value, case[2])
			helpers.assert_eq(lines, { DEBUG .. case[1] .. " did not report its current workspace (" .. case[3] .. ")." })
		end
		local value, lines = answered("KWin", { ok = true })
		helpers.assert_nil(value)
		helpers.assert_eq(lines, { DEBUG .. "KWin did not report its current workspace (KWin answered '')." })
	end)

	helpers.it("a failed child drops the last answer and says why", function()
		for _, case in ipairs({
			{ result = { ok = false, error = "exit code 1" }, reason = "exit code 1" },
			{ result = "lost", reason = "lost" },
		}) do
			local lines = reading("KWin", function(poll, finish)
				poll(0); finish(output("2"))
				helpers.assert_eq(poll(1000), 2)
				finish(case.result)
				helpers.assert_nil(poll(1001))
			end)
			helpers.assert_eq(lines, { DEBUG .. "KWin did not report its current workspace (" .. case.reason .. ")." })
		end
	end)

	helpers.it("asks again only after a second, and never twice at once", function()
		reading("KWin", function(poll, finish, world)
			poll(5)
			poll(1005); poll(9000)
			helpers.assert_eq(#world.started, 1, "one query in flight")
			finish(output("1"))
			helpers.assert_eq(poll(1004), 1)
			helpers.assert_eq(#world.started, 1, "999 ms is too early")
			poll(1005)
			helpers.assert_eq(#world.started, 2, "one second is due")
		end)
	end)

	helpers.it("a child that cannot start is no answer and is tried again later", function()
		for _, case in ipairs({ { "spawn failed", "spawn failed" }, { true, "refused" } }) do
			local lines = reading("sway", function(poll, _, world)
				helpers.assert_nil(poll(0))
				helpers.assert_nil(poll(1000))
				helpers.assert_eq(#world.started, 2)
			end, case[1])
			local line = DEBUG .. "sway did not report its current workspace (" .. case[2] .. ")."
			helpers.assert_eq(lines, { line, line })
		end
	end)

	helpers.it("needs a clock", function()
		local ok, err = pcall(helpers.load_module(SWITCHER).current_workspace_source, nil)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "workspace_switcher: the reader needs a millisecond clock")
	end)
end)
