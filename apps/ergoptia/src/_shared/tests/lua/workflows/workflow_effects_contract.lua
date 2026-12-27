--- _shared/tests/lua/workflows/workflow_effects_contract.lua

--- ==============================================================================
--- MODULE: User Workflow Effects Contract
--- DESCRIPTION:
--- Holds the shared effect performer, on the macOS and Linux runtimes, to the
--- answer of each step: what every port receives, the reason a refusal gives,
--- the conditions read from the clipboard and the front window, the screen
--- steps, and what stopping a pending effect cancels.
---
--- ROOT CAUSE ENCODED:
--- A step must mean the same on both drivers, and a refused step must reach
--- the user with its reason instead of passing as done.
--- ==============================================================================

local Effects = require("shortcuts.engine.workflows.effects")

local M = {}

local PORTS = { "send_shortcut", "type_text", "after", "open", "focus_app", "clipboard_get", "clipboard_set",
	"mouse_move", "mouse_click", "run_action", "menu_command", "notify", "shell", "app_front" }

--- A performer whose ports record their arguments and answer what `world` says.
--- @return table performer, table world
local function harness(screen)
	local world = { calls = {}, ok = true, reason = nil, text = "clip", front = false, ran = true,
		shell_value = "out", cancelled = 0 }
	local ports = {}
	local function record(name)
		ports[name] = function(...)
			local count = select("#", ...)
			local args = { ... }
			local done = args[count]
			args[count] = nil
			world.calls[#world.calls + 1] = { name = name, args = args, count = count - 1 }
			done(world.ok, world.reason)
		end
	end
	for _, name in ipairs({ "send_shortcut", "type_text", "open", "focus_app", "clipboard_set", "mouse_move",
		"mouse_click", "run_action", "notify" }) do
		record(name)
	end
	ports.clipboard_get = function(done) done(world.text, world.reason) end
	ports.menu_command = function(reference, done)
		world.calls[#world.calls + 1] = { name = "menu_command", args = { reference } }
		done(world.ran)
	end
	ports.app_front = function(app, done)
		world.calls[#world.calls + 1] = { name = "app_front", args = { app } }
		done(world.front)
	end
	ports.after = function(ms, fn)
		world.wait_ms, world.wake = ms, fn
		return function() world.cancelled = world.cancelled + 1 end
	end
	ports.shell = function(command, env, deadline, done)
		world.calls[#world.calls + 1] = { name = "shell", args = { command, env, deadline } }
		world.finish_shell = function() done(world.ok, world.shell_value) end
		return function() world.cancelled = world.cancelled + 1 end
	end
	ports.screen = screen
	world.ports = ports
	return Effects.new(ports), world
end

--- Performs one effect and returns every answer it gave.
local function answers(performer, effect, workflow)
	local out = {}
	performer.perform(effect, function(result) out[#out + 1] = result end, workflow)
	return out
end

--- Registers the step checks.
local function register_steps(helpers)
	local STEPS = {
		{ effect = { op = "send_keys", combo = "ctrl+a" }, port = "send_shortcut", args = { "ctrl+a" } },
		{ effect = { op = "type_text", text = "hi" }, port = "type_text", args = { "hi" } },
		{ effect = { op = "open", target_kind = "url", value = "u" }, port = "open", args = { "url", "u" } },
		{ effect = { op = "focus_app", app = "A" }, port = "focus_app", args = { "A" } },
		{ effect = { op = "clipboard_set", text = "t" }, port = "clipboard_set", args = { "t" } },
		{ effect = { op = "mouse_move", x = 3, y = 4 }, port = "mouse_move", args = { 3, 4 } },
		{ effect = { op = "mouse_click", x = 3, y = 4 }, port = "mouse_click", args = { 3, 4, "left", 1 } },
		{ effect = { op = "mouse_click", x = 5, y = 6, button = "right", count = 2 }, port = "mouse_click",
			args = { 5, 6, "right", 2 } },
		{ effect = { op = "run_action", action = "a", parameter = "p" }, port = "run_action", args = { "a", "p" } },
		{ effect = { op = "notify", text = "n" }, port = "notify", args = { "n" } },
	}

	helpers.it("workflows: each step reaches its port and answers its outcome", function()
		for _, row in ipairs(STEPS) do
			local performer, world = harness()
			local out = answers(performer, row.effect)
			helpers.assert_eq(world.calls[1].name, row.port)
			helpers.assert_eq(world.calls[1].args, row.args, row.port)
			helpers.assert_eq(out, { { ok = true } }, row.port)
			world.ok = false
			helpers.assert_eq(answers(performer, row.effect), { { ok = false, reason = "step_failed" } }, row.port)
			world.reason = "timeout"
			helpers.assert_eq(answers(performer, row.effect), { { ok = false, reason = "timeout" } }, row.port)
		end
	end)

	helpers.it("workflows: reading the clipboard answers its text, or why it could not", function()
		local performer, world = harness()
		helpers.assert_eq(answers(performer, { op = "clipboard_get" }), { { ok = true, value = "clip" } })
		world.text = nil
		helpers.assert_eq(answers(performer, { op = "clipboard_get" }), { { ok = false, reason = "step_failed" } })
		world.reason = "timeout"
		helpers.assert_eq(answers(performer, { op = "clipboard_get" }), { { ok = false, reason = "timeout" } })
	end)

	helpers.it("workflows: a menu row is named with its switch or its value", function()
		helpers.assert_eq(Effects.menu_reference({ item = "m/r" }), "m/r")
		helpers.assert_eq(Effects.menu_reference({ item = "m/r", switch = "off" }), "m/r:off")
		helpers.assert_eq(Effects.menu_reference({ item = "m/r", value = "wide" }), "m/r=wide")
		local performer, world = harness()
		helpers.assert_eq(answers(performer, { op = "menu_command", item = "m/r", switch = "on" }), { { ok = true } })
		helpers.assert_eq(world.calls[1].args, { "m/r:on" })
		world.ran = false
		helpers.assert_eq(answers(performer, { op = "menu_command", item = "m/r" }),
			{ { ok = false, reason = "menu_item_refused" } })
	end)

	helpers.it("workflows: a shell step gets prefixed variables and its deadline, and answers its output", function()
		local performer, world = harness()
		local effect = { op = "shell", command = "c", environment = { n = 5 }, deadline_ms = 30 }
		local out = answers(performer, effect)
		helpers.assert_eq(world.calls[1].args, { "c", { ERGOPTI_VAR_n = "5" }, 30 })
		world.finish_shell()
		helpers.assert_eq(out, { { ok = true, value = "out" } })
		world.ok = false
		out = answers(performer, effect)
		world.finish_shell()
		helpers.assert_eq(out, { { ok = false, reason = "out" } })
		world.shell_value = nil
		out = answers(performer, effect)
		world.finish_shell()
		helpers.assert_eq(out, { { ok = false, reason = "step_failed" } })
		helpers.assert_eq(Effects.environment(nil), {})
		helpers.assert_eq(Effects.ENV_PREFIX, "ERGOPTI_VAR_")
	end)

	helpers.it("workflows: the front app condition is true only when the port says true", function()
		local performer, world = harness()
		local effect = { op = "probe", condition = { type = "app_front", app = "A" } }
		for _, row in ipairs({ { front = true, value = true }, { front = false, value = false },
			{ front = "A", value = false } }) do
			world.front = row.front
			helpers.assert_eq(answers(performer, effect), { { ok = true, value = row.value } }, tostring(row.front))
		end
		helpers.assert_eq(world.calls[1].args, { "A" })
	end)
end

--- Registers the clipboard condition checks.
local function register_conditions(helpers)
	local ROWS = {
		{ "empty", nil, "", true }, { "empty", nil, "x", false },
		{ "equals", "ab", "ab", true }, { "equals", "ab", "abc", false }, { "equals", nil, "", true },
		{ "contains", "b.", "ab.c", true }, { "contains", "b.", "abc", false }, { "contains", "ab", "abc", true }, { "contains", nil, "abc", true },
		{ "starts_with", "ab", "abc", true }, { "starts_with", "bc", "abc", false }, { "starts_with", nil, "abc", true },
	}

	helpers.it("workflows: a condition on the clipboard compares it as plain text", function()
		for _, row in ipairs(ROWS) do
			local performer, world = harness()
			world.text = row[3]
			local out = answers(performer, { op = "probe",
				condition = { type = "matches", source = "clipboard", op = row[1], value = row[2] } })
			helpers.assert_eq(out, { { ok = true, value = row[4] } }, row[1] .. " " .. tostring(row[2]) .. " " .. row[3])
		end
	end)

	helpers.it("workflows: a condition on an unreadable clipboard fails once, with its reason", function()
		local performer, world = harness()
		local effect = { op = "probe", condition = { type = "matches", source = "clipboard", op = "empty" } }
		world.text = nil
		helpers.assert_eq(answers(performer, effect), { { ok = false, reason = "step_failed" } })
		world.reason = "timeout"
		helpers.assert_eq(answers(performer, effect), { { ok = false, reason = "timeout" } })
	end)

	helpers.it("workflows: an effect nothing can perform is reported at the caller", function()
		local performer = harness()
		local call = assert((loadstring or load)("local p = ...\np.perform({ op = 'bogus' }, function() end)",
			"=caller_chunk"))
		local ok, message = pcall(call, performer)
		helpers.assert_eq(ok, false)
		helpers.assert_eq(message, "caller_chunk:2: workflow effects: no performer for effect bogus")
		for _, condition in ipairs({ { type = "matches", source = "variable" }, { type = "other", source = "clipboard" } }) do
			ok, message = pcall(performer.perform, { op = "probe", condition = condition }, function() end)
			helpers.assert_eq(ok, false, condition.type)
			helpers.assert_true(tostring(message):find("no performer for effect probe", 1, true) ~= nil, tostring(message))
		end
	end)

	helpers.it("workflows: the performer refuses to start without each port, and says which", function()
		local ok, message = pcall(Effects.new, nil)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(message):find("workflow effects need their ports", 1, true) ~= nil, tostring(message))
		for _, name in ipairs(PORTS) do
			local _, world = harness()
			world.ports[name] = nil
			ok, message = pcall(Effects.new, world.ports)
			helpers.assert_eq(ok, false, name)
			helpers.assert_true(tostring(message):find("workflow effects need the port " .. name, 1, true) ~= nil,
				tostring(message))
		end
	end)
end

--- Registers the check of a front app condition that names no app.
local function register_unnamed_app(helpers)
	helpers.it("workflows: a front app condition naming no app is false on every window", function()
		local performer, world = harness()
		world.front = true
		local out = answers(performer, { op = "probe", condition = { type = "app_front", app = "" } })
		helpers.assert_eq(out, { { ok = true, value = false } })
		helpers.assert_eq(#world.calls, 0, "no window is compared with an empty name")
	end)
end

--- Registers the screen and cancel checks.
local function register_screen(helpers)
	local function recording_screen(world_of_screen)
		local screen = {}
		for _, name in ipairs({ "wait_for", "capture", "ocr", "click_target", "visible" }) do
			screen[name] = function(effect, done, workflow)
				world_of_screen[#world_of_screen + 1] = { name = name, effect = effect, done = done, workflow = workflow }
				return function() world_of_screen.cancelled = (world_of_screen.cancelled or 0) + 1 end
			end
		end
		return screen
	end

	helpers.it("workflows: each screen step and condition goes to the screen service", function()
		local seen = {}
		local performer = harness(recording_screen(seen))
		local flow = { id = "wf_a" }
		local effects = { { op = "wait_for" }, { op = "capture" }, { op = "ocr" }, { op = "click_target" },
			{ op = "probe", condition = { type = "visible" } } }
		for index, effect in ipairs(effects) do
			local out = answers(performer, effect, flow)
			helpers.assert_eq(seen[index].name, effect.op == "probe" and "visible" or effect.op)
			helpers.assert_true(seen[index].effect == effect and seen[index].workflow == flow)
			seen[index].done({ ok = true, value = index })
			helpers.assert_eq(out, { { ok = true, value = index } })
		end
	end)

	helpers.it("workflows: a screen step the driver cannot do is refused by name", function()
		for _, screen in ipairs({ false, "screen", {}, { capture = true } }) do
			local performer = harness(screen or nil)
			helpers.assert_eq(answers(performer, { op = "capture" }),
				{ { ok = false, reason = "screen_service_missing" } }, tostring(screen))
		end
	end)

	helpers.it("workflows: stopping a step cancels its wait, child or scan once", function()
		local seen = {}
		local performer, world = harness(recording_screen(seen))
		local wait = { op = "wait", duration_ms = 40 }
		local out = answers(performer, wait)
		helpers.assert_eq(world.wait_ms, 40)
		performer.cancel(wait)
		performer.cancel(wait)
		helpers.assert_eq(world.cancelled, 1)
		helpers.assert_eq(out, {})
		local shell = { op = "shell", command = "c" }
		answers(performer, shell)
		performer.cancel(shell)
		helpers.assert_eq(world.cancelled, 2)
		local scan = { op = "ocr" }
		answers(performer, scan)
		performer.cancel(scan)
		helpers.assert_eq(seen.cancelled, 1)
	end)

	helpers.it("workflows: a step that answered has nothing left to cancel", function()
		local seen = {}
		local performer, world = harness(recording_screen(seen))
		local wait = { op = "wait", duration_ms = 1 }
		local out = answers(performer, wait)
		world.wake()
		helpers.assert_eq(out, { { ok = true } })
		performer.cancel(wait)
		performer.cancel({ op = "type_text" })
		helpers.assert_eq(world.cancelled, 0)
		local scan = { op = "capture" }
		answers(performer, scan)
		seen[#seen].done({ ok = true })
		performer.cancel(scan)
		helpers.assert_eq(seen.cancelled, nil)
	end)
end

--- Registers the effect checks.
--- @param helpers table Driver test API.
function M.register(helpers)
	helpers.describe("workflows: effects", function()
		register_steps(helpers)
		register_conditions(helpers)
		register_unnamed_app(helpers)
		register_screen(helpers)
	end)
end

return M
