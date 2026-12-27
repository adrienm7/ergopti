--- tests/unit/shortcuts/engine/mouse_and_pixel/test_pixel_task_refusals.lua

--- ==============================================================================
--- MODULE: Pixel Task Refusals and Lifecycle
--- DESCRIPTION:
--- A capture process that cannot be built, started or ended is logged and stays
--- owned until it is really gone; a pause or resume landing inside a native call
--- never lets the revoked capture continue.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.shortcuts.pixel_capture_fixture")

--- Applies a change to the first task as it is built.
local function on_first_task(fx, change)
	fx.on_native = function(task)
		if #fx.tasks == 1 then return change(task) or task end
		return task
	end
end

local function assert_released(fx)
	helpers.assert_eq(fx.subject.has_pending_pixel_action(), false)
	helpers.assert_eq(fx.removed, fx.created)
end

helpers.describe("capture task construction", function()
	for _, case in ipairs({
		{ name = "raises", native = function() error("no task") end, detail = "no task" },
		{ name = "returns nothing", native = function() return nil end, detail = "nil" },
	}) do
		helpers.it("owns nothing when the factory " .. case.name, function()
			F.with_pixel(function(fx)
				fx.on_native = case.native
				helpers.assert_eq(fx.subject.interactive_screenshot(), false)
				helpers.assert_true(fx.logged("error",
					"Interactive screenshot task construction failed", case.detail))
				assert_released(fx)
			end)
		end)
	end

	helpers.it("rejects a task that completes while it is being built", function()
		F.with_pixel(function(fx)
			on_first_task(fx, function(task)
				task.deliver(0, "", "")
				task.deliver(0, "", "")
			end)
			helpers.assert_eq(fx.subject.interactive_screenshot(), false)
			helpers.assert_true(fx.logged("error", "completed during construction"))
			helpers.assert_eq({ fx.tasks[1].starts, #fx.settles, #fx.notifications }, { 0, 0, 0 })
			assert_released(fx)
		end)
	end)

	for _, call in ipairs({ "pause_pixel_actions", "resume_pixel_actions", "stop_pixel_actions" }) do
		helpers.it("never starts a task revoked by " .. call .. " during construction", function()
			F.with_pixel(function(fx)
				local nested
				on_first_task(fx, function() nested = fx.subject[call]() end)
				helpers.assert_eq(fx.subject.copy_pixel_color(), false)
				helpers.assert_eq(nested, false)
				helpers.assert_eq(fx.subject.is_pixel_actions_paused(), true)
				helpers.assert_eq({ fx.tasks[1].starts, fx.tasks[1].terminations }, { 0, 0 },
					"a task that never ran needs no termination")
				helpers.assert_true(fx.logged("error", "construction lost lifecycle admission"))
				assert_released(fx)
			end)
		end)
	end

	helpers.it("names the construction rollback that could not end a task", function()
		F.with_pixel(function(fx)
			on_first_task(fx, function(task)
				task.running, task.terminate_result = true, false
				fx.subject.pause_pixel_actions()
			end)
			helpers.assert_eq(fx.subject.copy_pixel_color(), false)
			helpers.assert_true(fx.logged("error",
				"Pixel screencapture construction rollback retained exact"))
			helpers.assert_eq(fx.subject.has_pending_pixel_action(), true)
		end)
	end)

	helpers.it("builds no task when a pause lands while the clipboard is marked", function()
		F.with_pixel(function(fx)
			fx.on_mark = function() fx.subject.pause_pixel_actions() end
			helpers.assert_eq(fx.subject.interactive_screenshot(), false)
			helpers.assert_eq(#fx.tasks, 0)
			assert_released(fx)
		end)
	end)
end)

helpers.describe("capture task start refusals", function()
	for _, case in ipairs({
		{ name = "a clean refusal", clean = true, probe = function() return false end },
		{ name = "a task still running", probe = function() return true end },
		{ name = "a raising probe", probe = function() error("probe") end },
		{ name = "a non-boolean probe", probe = function() return "no" end },
		{ name = "no probe", probe = false },
	}) do
		helpers.it("releases only a proven clean refusal: " .. case.name, function()
			F.with_pixel(function(fx)
				on_first_task(fx, function(task)
					task.start_result = false
					if case.probe then task.probe = case.probe
					else task.isRunning = false end
				end)
				helpers.assert_eq(fx.subject.copy_pixel_color(), false)
				helpers.assert_true(fx.logged("error", "Pixel screencapture task failed to start"))
				helpers.assert_eq(fx.tasks[1].terminations, case.clean and 0 or 1)
				helpers.assert_eq(fx.subject.has_pending_pixel_action(), not case.clean)
				if case.clean then assert_released(fx) end
			end)
		end)
	end

	helpers.it("names the rollback of a refused start it could not end", function()
		F.with_pixel(function(fx)
			on_first_task(fx, function(task)
				task.start_result, task.terminate_result = false, false
				task.probe = function() return true end
			end)
			fx.subject.copy_pixel_color()
			helpers.assert_true(fx.logged("error", "Pixel screencapture start rollback retained exact"))
			fx.subject.copy_pixel_color()
			helpers.assert_true(fx.logged("error",
				"Pixel color read admission cleanup retained exact"))
			helpers.assert_eq(#fx.tasks, 1)
		end)
	end)

	for _, running in ipairs({ false, true }) do
		for _, sync in ipairs({ false, true }) do
			local name = (running and "running" or "stopped")
				.. (sync and " after its result" or " without a result")
			helpers.it("rolls back a start a pause crossed, task " .. name, function()
				F.with_pixel(function(fx)
					local nested
					on_first_task(fx, function(task)
						task.probe = function() return running end
						task.on_start = function()
							if sync then task.deliver(0, "", "") end
							nested = fx.subject.pause_pixel_actions()
						end
					end)
					helpers.assert_eq(fx.subject.copy_pixel_color(), false)
					helpers.assert_eq(nested, false, "a start on the stack is not settled")
					helpers.assert_true(fx.logged("error", "start lost lifecycle admission"))
					helpers.assert_eq(#fx.tasks, 1)
					local again = running and 1 or 0
					helpers.assert_eq(fx.tasks[1].terminations, (sync and 0 or 1) + again)
					if running then
						helpers.assert_eq(fx.subject.has_pending_pixel_action(), true)
						fx.tasks[1].deliver(-15, "", "")
					end
					assert_released(fx)
				end)
			end)
		end
	end
end)

helpers.describe("capture task start refusals, part 2", function()
	helpers.it("rolls back a start a resume crossed", function()
		F.with_pixel(function(fx)
			on_first_task(fx, function(task)
				task.on_start = function() fx.subject.resume_pixel_actions() end
			end)
			helpers.assert_eq(fx.subject.copy_pixel_color(), false)
			helpers.assert_true(fx.logged("error", "start lost lifecycle admission"))
		end)
	end)

	helpers.it("names the superseded start it could not end", function()
		F.with_pixel(function(fx)
			on_first_task(fx, function(task)
				task.terminate_result = false
				task.on_start = function() fx.subject.pause_pixel_actions() end
			end)
			fx.subject.copy_pixel_color()
			helpers.assert_true(fx.logged("error",
				"Pixel screencapture superseded start rollback retained exact"))
		end)
	end)
end)

helpers.describe("pause, stop and resume of a running capture", function()
	for _, case in ipairs({
		{ call = "pause_pixel_actions", word = "pixel action pause" },
		{ call = "stop_pixel_actions", word = "pixel action stop" },
	}) do
		helpers.it("cancels once and says which boundary: " .. case.word, function()
			F.with_pixel(function(fx)
				fx.subject.copy_pixel_color()
				helpers.assert_eq(fx.subject[case.call](), false)
				helpers.assert_eq(fx.subject[case.call](), false)
				helpers.assert_eq(fx.count("warn", "Pixel color read cancel", "by " .. case.word), 1)
				helpers.assert_true(fx.logged("debug",
					case.word .. " termination accepted for Pixel screencapture"))
				fx.tasks[1].deliver(-15, "", "")
				fx.tasks[1].deliver(-15, "", "")
				helpers.assert_true(fx.logged("debug", "Ignoring duplicate Pixel screencapture"))
				assert_released(fx)
				helpers.assert_eq(fx.subject.copy_pixel_color(), false)
				helpers.assert_true(fx.logged("warn", "Pixel color read refused while pixel actions are paused"))
			end)
		end)

		helpers.it(case.call .. " settles at once when terminate ends the task", function()
			F.with_pixel(function(fx)
				fx.subject.copy_pixel_color()
				local task = fx.tasks[1]
				task.on_terminate = function() task.deliver(-15, "", "") end
				helpers.assert_eq(fx.subject[case.call](), true)
				assert_released(fx)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "no terminate", log = "cannot terminate Pixel screencapture: native method unavailable",
			change = function(task) task.terminate = false end },
		{ name = "terminate answering false", log = "after termination refusal: false",
			change = function(task) task.terminate_result = false end },
		{ name = "terminate answering nil", log = "after termination refusal: nil",
			change = function(task) task.terminate_result = nil end },
		{ name = "terminate raising", log = "terminate exploded",
			change = function(task) task.terminate_result = "throw" end },
	}) do
		helpers.it("keeps a task with " .. case.name, function()
			F.with_pixel(function(fx)
				fx.subject.copy_pixel_color()
				case.change(fx.tasks[1])
				helpers.assert_eq(fx.subject.pause_pixel_actions(), false)
				helpers.assert_true(fx.logged("error", "pixel action pause", case.log), case.log)
				helpers.assert_eq(fx.count("debug", "termination accepted"), 0)
				helpers.assert_eq(fx.subject.has_pending_pixel_action(), true)
			end)
		end)
	end

	helpers.it("resume without a pause cancels the running capture and stays closed", function()
		F.with_pixel(function(fx)
			fx.subject.copy_pixel_color()
			fx.tasks[1].terminate_result = false
			helpers.assert_eq(fx.subject.resume_pixel_actions(), false)
			helpers.assert_eq(fx.subject.is_pixel_actions_paused(), true)
			helpers.assert_true(fx.logged("error", "pixel action resume cleanup retained exact"))
			fx.tasks[1].deliver(0, "", "")
			helpers.assert_eq(#fx.tasks, 1, "the canceled read starts no decoder")
			helpers.assert_eq(fx.subject.resume_pixel_actions(), true)
			helpers.assert_eq(fx.subject.is_pixel_actions_paused(), false)
		end)
	end)
end)

helpers.describe("pause, stop and resume of a running capture, part 2", function()
	helpers.it("resume succeeds when it can end the capture at once", function()
		F.with_pixel(function(fx)
			fx.subject.copy_pixel_color()
			local task = fx.tasks[1]
			task.on_terminate = function() task.deliver(-15, "", "") end
			helpers.assert_eq(fx.subject.resume_pixel_actions(), true)
			helpers.assert_eq(fx.subject.is_pixel_actions_paused(), false)
			assert_released(fx)
		end)
	end)

	for _, call in ipairs({ "pause_pixel_actions", "resume_pixel_actions" }) do
		helpers.it(call .. " is not settled while the ended task's file cannot be removed", function()
			F.with_pixel(function(fx)
				fx.on_remove = function() return false, "busy" end
				fx.subject.copy_pixel_color()
				local task = fx.tasks[1]
				task.on_terminate = function() task.deliver(-15, "", "") end
				helpers.assert_eq(fx.subject[call](), false)
				helpers.assert_eq(fx.subject.has_pending_pixel_action(), true)
			end)
		end)
	end

	helpers.it("keeps owning a task that runs on after ending inside its own start", function()
		F.with_pixel(function(fx)
			on_first_task(fx, function(task)
				task.probe = function() return true end
				task.on_terminate = function()
					if task.terminations == 1 then task.deliver(-15, "", "")
					else task.terminate_result = false end
				end
				task.on_start = function() fx.subject.pause_pixel_actions() end
			end)
			helpers.assert_eq(fx.subject.copy_pixel_color(), false)
			helpers.assert_eq(fx.tasks[1].terminations, 2)
			helpers.assert_eq(fx.subject.has_pending_pixel_action(), true,
				"the first result predates the start that revived the task")
		end)
	end)

	helpers.it("names the screenshot it refuses while another capture is owned", function()
		F.with_pixel(function(fx)
			fx.subject.copy_pixel_color()
			helpers.assert_eq(fx.subject.interactive_screenshot(), false)
			helpers.assert_true(fx.logged("warn",
				"Interactive screenshot refused while prior pixel work remains owned"))
		end)
	end)

	helpers.it("cannot settle while the verdict is still running", function()
		F.with_pixel(function(fx)
			local paused, resumed, created_before
			fx.on_settle = function()
				paused = fx.subject.pause_pixel_actions()
				created_before = #fx.removed
				resumed = fx.subject.resume_pixel_actions()
			end
			fx.subject.interactive_screenshot()
			fx.tasks[1].deliver(0, "", "")
			helpers.assert_eq({ paused, resumed, created_before }, { false, false, 0 },
				"the file stays until the verdict returns")
			assert_released(fx)
			helpers.assert_eq(fx.subject.resume_pixel_actions(), true)
		end)
	end)
end)

helpers.describe("pause, stop and resume of a running capture, part 3", function()
	helpers.it("settles a pause taken while the cursor is read", function()
		F.with_pixel(function(fx)
			local nested
			fx.on_position = function() nested = fx.subject.pause_pixel_actions() end
			helpers.assert_eq(fx.subject.copy_pixel_color(), false)
			helpers.assert_eq(nested, true)
			helpers.assert_eq({ #fx.tasks, #fx.created }, { 0, 0 })
			helpers.assert_eq(fx.count("error", ""), 0, "a pause is not a failure")
		end)
	end)

	for _, action in ipairs({ "copy_pixel_color", "interactive_screenshot" }) do
		helpers.it(action .. " reports no failure for a pause taken while its file is made", function()
			F.with_pixel(function(fx)
				fx.on_create = function(path)
					fx.subject.pause_pixel_actions()
					return path
				end
				helpers.assert_eq(fx.subject[action](), false)
				helpers.assert_eq({ #fx.tasks, #fx.notifications, fx.count("error", "") }, { 0, 0, 0 })
				assert_released(fx)
			end)
		end)
	end

	helpers.it("treats no parent, an empty one and a non-string as the shortcut bindings", function()
		F.with_pixel(function(fx)
			for _, alias in ipairs({ "", 12 }) do
				fx.subject.pause_pixel_actions(alias)
				helpers.assert_eq(fx.subject.is_pixel_actions_paused("shortcut_bindings"), true)
				fx.subject.resume_pixel_actions(alias)
				helpers.assert_eq(fx.subject.is_pixel_actions_paused("shortcut_bindings"), false)
			end
		end)
	end)
end)

helpers.describe("finished capture tasks are not retained", function()
	for _, case in ipairs({
		{ name = "a delivered task", start_result = true },
		{ name = "a cleanly refused start", start_result = false },
	}) do
		helpers.it("lets " .. case.name .. " be collected", function()
			F.with_pixel(function(fx)
				local weak = setmetatable({}, { __mode = "v" })
				on_first_task(fx, function(task) task.start_result = case.start_result end)
				fx.subject.interactive_screenshot()
				weak.task = fx.tasks[1]
				if case.start_result then fx.tasks[1].deliver(0, "", "") end
				fx.tasks[1] = nil
				collectgarbage("collect")
				collectgarbage("collect")
				helpers.assert_nil(weak.task, "a finished process must leave the GC root")
			end)
		end)
	end
end)
