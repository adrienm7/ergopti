--- tests/unit/metrics/ui/test_category_edit_prompts.lua

--- ==============================================================================
--- MODULE: Category Edit Dialogs Of The Application Dashboard
--- DESCRIPTION:
--- The dashboard's pencil opens two native dialogs (category, then score). They
--- must not block the daemon: with the loop stopped, neither the layout emulation
--- nor the hotstrings type in the dialog's own field (maintainer decision of
--- 2026-11-25). The real dialog owner runs; only its process and the statistics
--- store are scripted.
--- ==============================================================================

local H = require("tests.helpers")
local Fakes = require("tests.fakes.metrics_keystats")

local EDIT = { action = "edit", app = "Editor", cat = "Work", score = 1 }

--- Runs one case over a page of epoch 1 whose dialogs answer when the case says so.
--- @param body function Receives the world.
local function with_world(body)
	package.loaded["core.ui.ui.text_prompt"] = nil
	local Shell = require("core.process.adapters.shell_runner")
	local NativeDialog = require("core.ui.ui.native_dialog")
	local Modal = require("core.ui.ui.modal")
	local world = { dialogs = {}, delivered = {}, saved = {}, blocked = 0, epoch = 1 }
	local held_argv, held_modal, held_exec = NativeDialog.argv, Modal.run, Shell.exec_checked
	NativeDialog.argv = function() return "/usr/bin/luajit", "/driver/dialog_host.lua" end
	Modal.run = function(fn, ...) world.blocked = world.blocked + 1; return fn(...) end
	Shell.exec_checked = function() return true, "Work" end
	Shell._set_async_runner(function(_, args, _, callback)
		world.dialogs[#world.dialogs + 1] = { args = args, answer = function(value)
			callback(value and { ok = true, code = 0, stdout = value .. "\n" }
				or { ok = false, code = NativeDialog.EXIT_CANCELLED, error = "exit code 1" })
		end }
		return { cancel = function() end, on_settled = function() end }
	end)
	world.keystats = Fakes.synchronous({
		get_dashboard_payload = function() return { metrics_manifest = {} } end,
		capture_app_category_edit = function() return {} end,
		set_app_category = function(app, category, score)
			world.saved[#world.saved + 1] = { app, category, score }
			return true
		end,
	})
	world.state = { keystats = world.keystats, webview_manager = {
		page_current = function(_, epoch) return epoch == world.epoch end,
	} }
	world.bridge = H.load_module("metrics.ui.metrics_apps.bridge")
	world.bridge._push = function(reply) world.delivered[#world.delivered + 1] = reply; return true end
	function world.edit() return world.bridge.on_message(EDIT, world.state, { app_name = "metrics_apps", epoch = 1 }) end
	local ok, err = pcall(body, world)
	world.bridge._reset()
	Shell._reset_async_runner()
	NativeDialog.argv, Modal.run, Shell.exec_checked = held_argv, held_modal, held_exec
	if not ok then error(err, 0) end
end

H.describe("application dashboard: the category edit never blocks (own-fields-recording)", function()
	H.it("asks one dialog after the other, then stores and answers the page", function()
		with_world(function(world)
			H.assert_nil(world.edit(), "the page is answered later")
			H.assert_eq(world.blocked, 0, "the keyboard is never handed to the desktop")
			H.assert_eq(#world.dialogs, 1, "the category is asked first")
			H.assert_eq(#world.saved, 0, "the loop goes on while the dialog is open")
			world.dialogs[1].answer("Research")
			H.assert_eq(#world.dialogs, 2, "then the score")
			H.assert_eq(#world.saved, 0)
			world.dialogs[2].answer("1,5")
			H.assert_eq(world.saved, { { "Editor", "Research", 1.5 } })
			H.assert_eq(#world.delivered, 1)
			H.assert_eq(world.delivered[1].saved, true)
		end)
	end)

	H.it("stores nothing when either dialog is cancelled, and a new edit can start", function()
		with_world(function(world)
			world.edit()
			world.dialogs[1].answer(nil)
			world.edit()
			H.assert_eq(#world.dialogs, 2, "the cancelled edit is over")
			world.dialogs[2].answer("Research")
			world.dialogs[3].answer(nil)
			H.assert_eq(#world.saved, 0)
			H.assert_eq(#world.delivered, 0)
		end)
	end)

	H.it("opens no second pair of dialogs while one is waiting", function()
		with_world(function(world)
			world.edit()
			world.edit()
			H.assert_eq(#world.dialogs, 1)
		end)
	end)

	H.it("drops the answer of a dashboard that was closed or reopened meanwhile", function()
		with_world(function(world)
			world.edit()
			world.bridge.on_window_closed(1)
			world.epoch = 2
			world.dialogs[1].answer("Research")
			H.assert_eq(#world.dialogs, 1, "no score is asked for a page that is gone")
			H.assert_eq(#world.saved, 0)
		end)
	end)

	H.it("stores the answers after a statistics write that ran while the dialogs were open", function()
		with_world(function(world)
			local pending, generation, settle = false, 1, nil
			world.keystats.get_flush_status = function()
				return { phase = pending and "writing" or "idle", pending = pending, has_debt = pending,
					read_safe = not pending, committed = not pending, stopping = false, generation = generation }
			end
			world.keystats.is_flush_pending = function() return pending end
			world.keystats.has_flush_debt = world.keystats.is_flush_pending
			world.keystats.when_flush_settled = function(callback) settle = callback; return true end
			world.edit()
			pending, generation = true, 2
			world.dialogs[1].answer("Research")
			world.dialogs[2].answer("2")
			H.assert_eq(#world.saved, 0, "nothing is written during the flush")
			pending = false
			settle(world.keystats.get_flush_status())
			H.assert_eq(world.saved, { { "Editor", "Research", 2 } })
			H.assert_eq(world.delivered[1].saved, true)
		end)
	end)
end)
