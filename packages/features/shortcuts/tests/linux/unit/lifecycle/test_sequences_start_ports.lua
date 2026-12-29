--- tests/unit/shortcuts/lifecycle/test_sequences_start_ports.lua

--- ==============================================================================
--- MODULE: The daemon ports of the shortcut sequences (Linux)
--- DESCRIPTION:
--- A replayed chord goes to the uinput emitter, a notice to the desktop, an
--- action without an executor and a refused start are logged, and every
--- effect is scheduled on the daemon's loop.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.lua.shortcuts.sequences_world")

local replace, put_back = World.replacements()

--- Starts over a recorded engine; answers its ports and what reached the daemon.
local function started(daemon, start)
	local seen = { logs = {} }
	replace("core.logger.engine.shim", setmetatable({}, { __index = function(_, level)
		return function(_, message, ...) seen.logs[#seen.logs + 1] = level .. ": " .. string.format(message, ...) end
	end }))
	replace("shortcuts.engine.sequences", { start = start or function(deps) seen.deps = deps end })
	replace("gestures.engine.combo_emitter", { press = function(combo) seen.pressed = combo return true, "detail" end })
	replace("platform.system.notifier", { send = function(message, notice)
		seen.notice = { message, notice.title }
		return true
	end })
	local previous = package.loaded["shortcuts.engine.sequences_start"]
	package.loaded["shortcuts.engine.sequences_start"] = nil
	local ports = { defer = function(fn, delay) seen.deferred = { fn, delay } return true end,
		app = function() return "editor" end, paused = function() return false end,
		blocks_text = function() return false end, enabled = function() return true end }
	for name, port in pairs(daemon) do ports[name] = port end
	local ok, err = pcall(require("shortcuts.engine.sequences_start").start, ports)
	package.loaded["shortcuts.engine.sequences_start"] = previous
	helpers.assert_true(ok, tostring(err))
	return seen
end

helpers.describe("Linux shortcut sequences: the daemon's ports", function()
	helpers.it("(mutation-sequences-start) hands each effect to the daemon's own", function()
		local seen = started({})
		helpers.assert_eq(seen.deps.press("ctrl+c"), true)
		helpers.assert_eq(seen.pressed, "ctrl+c")
		helpers.assert_eq(seen.deps.notify("body", { title = "title" }), true)
		helpers.assert_eq(seen.notice, { "body", "title" })
		local function later() end
		helpers.assert_eq(seen.deps.defer(later, 40), true)
		helpers.assert_eq(seen.deferred, { later, 40 })
		helpers.assert_eq(seen.deps.app(), "editor")
		helpers.assert_eq(seen.deps.enabled(), true)
		put_back()
	end)

	helpers.it("(mutation-sequences-start) names an action by the gestures' label when they have one", function()
		local seen = started({ gestures = { get_action_label = function(action) return "<" .. action .. ">" end } })
		helpers.assert_eq(seen.deps.action_label("copy"), "<copy>")
		put_back()
		helpers.assert_eq(started({ gestures = {} }).deps.action_label("copy"), "copy")
		put_back()
	end)

	helpers.it("(mutation-sequences-start) an action with no executor is logged by name", function()
		for _, gestures in ipairs({ false, {} }) do
			local seen = started({ gestures = gestures or nil })
			helpers.assert_eq(seen.deps.execute("copy", "sequence__x"), nil)
			helpers.assert_eq(seen.logs, { "error: No action executor: the sequence bound to copy cannot run." })
			put_back()
		end
	end)

	helpers.it("(mutation-sequences-start) a refused start is logged with its reason", function()
		local seen = started({}, function() error("unreadable", 0) end)
		helpers.assert_eq(seen.logs, { "error: Shortcut sequences not started: unreadable" })
		put_back()
	end)
end)
