--- tests/unit/core/ui/webview/test_modal.lua

--- ==============================================================================
--- MODULE: Blocking Dialogs Under The Keyboard Grab
--- DESCRIPTION:
--- A blocking dialog runs while the keyboard is released to the desktop, and
--- still runs when there is no hook to release it.
--- ==============================================================================

local h = require("tests.helpers")
local Modal = h.load_module("core.ui.ui.modal")

local HOOK = "platform.input.keyboard_hook"

--- Runs a case with the keyboard hook module replaced.
--- @param hook any The loaded value, or nil for a hook that cannot load.
--- @param body function
local function with_hook(hook, body)
	local held, held_preload = package.loaded[HOOK], package.preload[HOOK]
	package.loaded[HOOK] = hook
	if hook == nil then package.preload[HOOK] = function() error("no native input") end end
	local ok, failure = pcall(body)
	package.loaded[HOOK], package.preload[HOOK] = held, held_preload
	if not ok then error(failure, 0) end
end

h.describe("modal dialogs", function()
	h.it("runs the dialog through the hook's release, forwarding options and results", function()
		local order, options = {}, { observer = function() end }
		local hook = {
			while_released = function(fn, opts)
				h.assert_true(opts == options)
				order[#order + 1] = "released"
				local first, second = fn()
				order[#order + 1] = "grabbed"
				return first, second, "hook"
			end,
		}
		with_hook(hook, function()
			local results = { Modal.run(function()
				order[#order + 1] = "dialog"
				return "a", "b"
			end, options) }
			h.assert_eq(results, { "a", "b", "hook" })
			h.assert_eq(order, { "released", "dialog", "grabbed" })
		end)
	end)

	h.it("runs the dialog directly when nothing can release the keyboard", function()
		local hooks = { absent = false, no_release = {}, not_a_table = true, wrong_type = { while_released = "no" } }
		for name, hook in pairs(hooks) do
			with_hook(hook or nil, function()
				local calls = 0
				local results = { Modal.run(function()
					calls = calls + 1
					return "a", "b"
				end) }
				h.assert_eq(results, { "a", "b" }, name)
				h.assert_eq(calls, 1, name)
			end)
		end
	end)
end)
