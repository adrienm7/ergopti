--- tests/unit/shortcuts/actions/test_user_action_parameter_limits.lua

--- ==============================================================================
--- MODULE: Limits of the per-binding action parameters
--- DESCRIPTION:
--- What the run_command, open_path, run_apple_shortcut and run_workflow
--- parameters accept at their limits, the one spelling each editor stores, what
--- a menu label shows and what a failed command tells the user.
--- ==============================================================================

local helpers = require("tests.helpers")
local Parameter = require("shortcuts.engine.actions.user_action_parameter")

local UUID = "0A1b2C3d-0000-4f00-9999-abcdefABCDEF"

--- @param overrides table|nil Command fields replaced.
--- @return string value
local function command(overrides)
	local fields = { command = "true", mode = "hidden", output = "none" }
	for key, value in pairs(overrides or {}) do fields[key] = value end
	return Parameter.spell("command", fields)
end

--- @param overrides table|nil Shortcut fields replaced.
--- @return string value
local function shortcut(overrides)
	local fields = { id = UUID, name = "Resize", input = "none", output = "none" }
	for key, value in pairs(overrides or {}) do fields[key] = value end
	return Parameter.spell("apple_shortcut", fields)
end

--- @param kind string
--- @param value any
local function accepted(kind, value)
	helpers.assert_true(Parameter.parse(kind, value) ~= nil, kind .. " must accept " .. tostring(value))
end

--- @param kind string
--- @param value any
local function refused(kind, value)
	helpers.assert_eq(Parameter.parse(kind, value), nil, kind .. " must refuse " .. tostring(value))
end

--- @param call function Raises.
--- @return string message
local function error_of(call)
	local ok, message = pcall(call)
	helpers.assert_eq(ok, false)
	return tostring(message)
end

--- @return table calls Notices, each a list of the arguments of one call.
--- @return function notify
local function recorder()
	local calls = {}
	return calls, function(...) calls[#calls + 1] = { ... } end
end

helpers.describe("action parameters: what is stored", function()
	helpers.it("names its kinds, its version and its editor texts", function()
		helpers.assert_eq(Parameter.KINDS, { command = true, path = true, apple_shortcut = true, workflow = true })
		helpers.assert_eq(Parameter.VERSION, 1)
		for kind, suffix in pairs({
			command = "command", path = "path", apple_shortcut = "apple_shortcut", workflow = "workflow",
		}) do
			helpers.assert_eq(Parameter.PROMPT_KEYS[kind], "dialog.gestures.param_" .. suffix)
			helpers.assert_eq(Parameter.ERROR_KEYS[kind], "dialog.gestures.param_err_" .. suffix)
		end
		helpers.assert_eq(Parameter.COMMAND_MODES, { hidden = true, terminal = true })
		helpers.assert_eq(Parameter.OUTPUTS, { none = true, type = true, copy = true })
		helpers.assert_eq(Parameter.SHORTCUT_INPUTS, { none = true, selection = true })
	end)

	helpers.it("spells one value one way, with the fields in a fixed order", function()
		helpers.assert_eq(command({ command = "ls\t-a\n" }),
			'{"version":1,"command":"ls\\t-a\\n","mode":"hidden","output":"none"}')
		helpers.assert_eq(shortcut(),
			'{"version":1,"id":"' .. UUID .. '","name":"Resize","input":"none","output":"none"}')
		helpers.assert_eq(Parameter.spell("path", { path = "/tmp" }), "/tmp")
		helpers.assert_eq(Parameter.spell("workflow", { id = "w1" }), "w1")
	end)

	helpers.it("encodes only what parses back", function()
		local fields = { command = "true", mode = "hidden", output = "copy" }
		helpers.assert_eq(Parameter.encode("command", fields), command({ output = "copy" }))
		helpers.assert_eq(Parameter.parse("command", command({ output = "copy" })), fields)
		helpers.assert_eq(Parameter.encode("command", { command = "true", mode = "x", output = "none" }), nil)
		helpers.assert_eq(Parameter.encode("path", { path = "relative" }), nil)
	end)

	helpers.it("points a programming error at the caller", function()
		for _, call in ipairs({
			function() Parameter.parse("nope", "x") end,
			function() Parameter.spell("nope", {}) end,
			function() Parameter.spell("path", "x") end,
			function() Parameter.spell("path", { path = 1 }) end,
		}) do
			helpers.assert_contains(error_of(call), "test_user_action_parameter_limits.lua")
		end
		helpers.assert_contains(error_of(function() Parameter.parse("nope", "x") end), "unknown kind 'nope'")
		helpers.assert_contains(error_of(function() Parameter.spell("nope", {}) end), "unknown kind 'nope'")
		helpers.assert_contains(error_of(function() Parameter.spell("path", "x") end), "must be a table")
		helpers.assert_contains(error_of(function() Parameter.spell("path", { path = 1 }) end), "field 'path'")
	end)
end)

helpers.describe("action parameters: limits", function()
	helpers.it("takes a command of 4096 bytes, not one more, and never a blank one", function()
		accepted("command", command({ command = string.rep("a", 4096) }))
		refused("command", command({ command = string.rep("a", 4097) }))
		refused("command", command({ command = " \t\n" }))
		refused("command", command({ command = "" }))
	end)

	helpers.it("takes tabs and line feeds in a command, no other control character", function()
		accepted("command", command({ command = "a\tb\nc ~" }))
		for _, char in ipairs({ "\0", "\13", "\31", "\127" }) do
			refused("command", command({ command = "a" .. char }))
			refused("command", command({ command = char .. "a" }))
		end
	end)

	helpers.it("refuses bytes that are not UTF-8", function()
		refused("command", '{"version":1,"command":"a\255","mode":"hidden","output":"none"}')
		refused("path", "/tmp/a\255")
	end)

	helpers.it("captures no output from a terminal command", function()
		accepted("command", command({ mode = "terminal" }))
		refused("command", command({ mode = "terminal", output = "copy" }))
		refused("command", command({ mode = "terminal", output = "type" }))
		refused("command", command({ output = "x" }))
		refused("command", command({ mode = "x" }))
	end)

	helpers.it("refuses a value that is not exactly the versioned object", function()
		for _, value in ipairs({
			5, "", "5", "null", "[]", "[1]", "{", '"text"',
			'{"version":1,"command":"a","mode":"hidden"}',
			'{"version":2,"command":"a","mode":"hidden","output":"none"}',
			'{"version":1,"command":"a","mode":"hidden","extra":"none"}',
			'{"version":1,"command":"a","mode":"hidden","output":"none","extra":1}',
			'{"command":"a","mode":"hidden","output":"none"}',
		}) do
			refused("command", value)
		end
	end)

	helpers.it("takes an absolute path of 4096 bytes without . or .. components", function()
		accepted("path", "/" .. string.rep("a", 4095))
		refused("path", "/" .. string.rep("a", 4096))
		accepted("path", "/a/.../.b/b..")
		for _, value in ipairs({ "a", "/a/..", "/./a", "/a/\n", "/a\127", "", 4 }) do refused("path", value) end
	end)

	helpers.it("takes a shortcut named within 4096 bytes and identified by a UUID", function()
		accepted("apple_shortcut", shortcut({ name = string.rep("n", 4096), input = "selection", output = "type" }))
		refused("apple_shortcut", shortcut({ name = string.rep("n", 4097) }))
		for _, overrides in ipairs({
			{ name = "" }, { name = "a\nb" }, { name = "a\tb" }, { input = "x" }, { output = "x" },
			{ id = UUID .. "0" }, { id = UUID:sub(2) }, { id = "g" .. UUID:sub(2) },
		}) do
			refused("apple_shortcut", shortcut(overrides))
		end
		helpers.assert_eq(Parameter.is_shortcut_identifier(UUID), true)
		helpers.assert_eq(Parameter.is_shortcut_identifier(UUID:gsub("-", "_", 1)), false)
		helpers.assert_eq(Parameter.is_shortcut_identifier(36), false)
	end)

	helpers.it("takes a workflow id of 64 characters of its alphabet", function()
		accepted("workflow", "Az09_-" .. string.rep("a", 58))
		for _, value in ipairs({ string.rep("a", 65), "", "a b", "a.b", "\195\169", 7 }) do
			refused("workflow", value)
		end
		helpers.assert_eq(Parameter.parse("workflow", "w1"), { id = "w1" })
	end)
end)

helpers.describe("action parameters: what the user reads", function()
	helpers.it("labels a path by its last component and a shortcut by its name", function()
		helpers.assert_eq(Parameter.label_value("path", "/home/ana/Notes"), "Notes")
		helpers.assert_eq(Parameter.label_value("path", "/home/ana/Notes//"), "Notes")
		helpers.assert_eq(Parameter.label_value("path", "/"), "/")
		helpers.assert_eq(Parameter.label_value("apple_shortcut", shortcut()), "Resize")
	end)

	helpers.it("shows nothing for a command, a workflow or an invalid value", function()
		helpers.assert_eq(Parameter.label_value("command", command()), nil)
		helpers.assert_eq(Parameter.label_value("workflow", "w1"), nil)
		helpers.assert_eq(Parameter.label_value("path", "relative"), nil)
	end)

	helpers.it("quotes the first line that is not blank", function()
		helpers.assert_eq(Parameter.first_line("\n  \n  boom  \nrest", 10), "boom")
		helpers.assert_eq(Parameter.first_line("boom", 4), "boom")
		helpers.assert_eq(Parameter.first_line("boom!", 4), "boom\226\128\166")
		helpers.assert_eq(Parameter.first_line("a\195\169b", 2), "a\226\128\166")
		helpers.assert_eq(Parameter.first_line("\195\169", 1), "\226\128\166")
		helpers.assert_eq(Parameter.first_line(" \n\t\n", 9), nil)
		helpers.assert_eq(Parameter.first_line(nil, 9), nil)
		helpers.assert_eq(Parameter.first_line(12, 9), nil)
	end)

	helpers.it("tells why a command failed, with its first error line cut at 200 bytes", function()
		local calls, notify = recorder()
		Parameter.notify_command_failed(notify, nil, "internal reason")
		Parameter.notify_command_failed(notify, 3, "\n\n")
		Parameter.notify_command_failed(notify, 3, string.rep("e", 200))
		Parameter.notify_command_failed(notify, 4, string.rep("e", 201))
		helpers.assert_eq(calls, {
			{ "user_actions.command_not_started" },
			{ "user_actions.command_failed", "3" },
			{ "user_actions.command_failed_detail", "3", string.rep("e", 200) },
			{ "user_actions.command_failed_detail", "4", string.rep("e", 200) .. "\226\128\166" },
		})
	end)

	helpers.it("logs and reports an output over the byte cap", function()
		local calls, notify = recorder()
		local logged = {}
		local logger = { error = function(tag, format, ...) logged[#logged + 1] = tag .. " " .. format:format(...) end }
		Parameter.report_output_overflow(logger, "tag.x", notify, 4096)
		helpers.assert_eq(#logged, 1)
		helpers.assert_contains(logged[1], "tag.x")
		helpers.assert_contains(logged[1], "4096 bytes")
		helpers.assert_eq(calls, { { "user_actions.command_output_too_large", 4096 } })
	end)
end)
