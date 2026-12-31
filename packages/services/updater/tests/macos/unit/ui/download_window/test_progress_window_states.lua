--- tests/unit/updater/ui/download_window/test_progress_window_states.lua

--- ==============================================================================
--- MODULE: Progress Window Steps And Outcomes (macOS)
--- DESCRIPTION:
--- Install steps and logs, progress and transfer counts with their observer,
--- the success and error states with their deferred close, and every producer
--- call on a closed window.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.download_window.progress_window_world")

local with_window, text, texts = World.with_window, World.text, World.texts

--- Opens one kind, clears what it sent and runs the case.
local function opened(kind, case)
	with_window(function(Window, world, lines)
		world.open(kind)
		case(Window, world, lines)
	end)
end

helpers.describe("progress window: install steps", function()
	helpers.it("sends each step, detail and log line and counts only real progress", function()
		opened("mlx_install", function(Window, world, lines)
			local mark = Window.progress_mark()
			Window.set_step("Installing")
			Window.set_step("Installing")
			Window.set_detail("detail")
			Window.append_log("out")
			Window.append_log("")
			Window.set_step(7)
			Window.set_detail(7)
			Window.append_log(7)
			helpers.assert_eq(world.sent(), { 'setStep("Installing")', 'setStep("Installing")',
				'setDetail("detail")', 'addLog("out")' })
			helpers.assert_eq(Window.progress_mark(), mark + 2)
			local debug_lines = texts(lines, "debug")
			helpers.assert_eq(debug_lines[#debug_lines], "Step: Installing")
		end)
	end)

	helpers.it("draws a step log, refusing a malformed one", function()
		opened("remap_runtime_install", function(Window, world, lines)
			local mark = Window.progress_mark()
			Window.set_step_log({ { state = "done", text = "a" }, { state = "running", text = 'b"' },
				{ state = "failed", text = "c" }, { state = "cancelled", text = "d" } })
			helpers.assert_eq(world.sent(), {
				'setStepLog([["done","a"],["running","b\\""],["failed","c"],["cancelled","d"]])' })
			helpers.assert_eq(Window.progress_mark(), mark + 1)
			helpers.assert_eq(Window.set_step_log("x"), false)
			for _, lines_given in ipairs({ { "x" }, { { state = "odd", text = "a" } }, { { state = "done", text = 1 } },
				{ { text = "a" } } }) do
				helpers.assert_eq(Window.set_step_log(lines_given), false)
			end
			helpers.assert_eq(world.sent(), {})
			helpers.assert_eq(texts(lines, "warn")[1], "Invalid step log was refused.")
			helpers.assert_eq(texts(lines, "warn")[2], "Invalid step log line 1 was refused.")
		end)
	end)

	helpers.it("fills or releases the install bar and tells each whole percentage once", function()
		opened("mlx_install", function(Window, world, lines)
			local told = {}
			Window.set_percent_listener(function(...) told[#told + 1] = { ... } end)
			Window.set_progress(12.5)
			Window.set_progress(12.7)
			Window.set_progress(nil)
			Window.set_progress(0)
			Window.set_progress(100)
			helpers.assert_eq(world.sent(), { "setProgress(12.5)", "setProgress(12.7)", "setProgress(null)",
				"setProgress(0)", "setProgress(100)" })
			helpers.assert_eq(told, { { "mlx_install", 12, 1 }, { "mlx_install", 0, 1 } })
			for _, value in ipairs({ -1, 101, 0 / 0, "5" }) do
				helpers.assert_eq(Window.set_progress(value), false)
			end
			helpers.assert_eq(texts(lines, "warn")[4], "Invalid bootstrap progress was refused.")
			Window.set_percent_listener(nil)
			Window.set_progress(50)
			helpers.assert_eq(#told, 2)
		end)
	end)
end)

helpers.describe("progress window: transfers and observers", function()
	helpers.it("words a transfer from its counts and caps what it tells", function()
		opened("mlx_model", function(Window, world, lines)
			local told = {}
			Window.set_percent_listener(function(_, percent) told[#told + 1] = percent end)
			local mark = Window.progress_mark()
			Window.transfer(0)
			Window.transfer(1, 3)
			Window.transfer(3, 3)
			Window.transfer(3, 3)
			helpers.assert_eq(world.sent(), { "updateTransfer(0,null)", "updateTransfer(1,3)",
				"updateTransfer(3,3)", "updateTransfer(3,3)" })
			helpers.assert_eq(told, { 33, 99 })
			helpers.assert_eq(Window.progress_mark(), mark + 3)
			for _, pair in ipairs({ { -1 }, { 1.5 }, { "1" }, { 2 ^ 53 }, { 1, 0 }, { 1, -1 }, { 1, 1.5 } }) do
				helpers.assert_eq(Window.transfer(pair[1], pair[2]), false)
			end
			helpers.assert_eq(texts(lines, "warn")[7], "Invalid transfer counts were refused.")
		end)
	end)

	helpers.it("refuses a listener that is no function and logs one that raises", function()
		opened("mlx_model", function(Window, _, lines)
			local ok, err = pcall(function() Window.set_percent_listener("x") end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(err:find("requires a function or nil", 1, true) ~= nil, err)
			helpers.assert_true(err:find("test_progress_window_states", 1, true) ~= nil, "names the caller")
			Window.set_percent_listener(function() error("page gone") end)
			Window.update(5)
			helpers.assert_eq(texts(lines, "error"), {})
		end)
	end)

	helpers.it("counts a download's progress by percentage, size and file", function()
		opened("ollama_model", function(Window)
			local told = {}
			Window.set_percent_listener(function(_, percent) told[#told + 1] = percent end)
			local mark = Window.progress_mark()
			Window.update(5)
			Window.update(5)
			helpers.assert_eq(Window.progress_mark(), mark + 1)
			Window.update(5, 4000)
			helpers.assert_eq(Window.progress_mark(), mark + 2)
			Window.update(5, 4000, nil, nil, 1)
			helpers.assert_eq(Window.progress_mark(), mark + 3)
			Window.update(5.9, 4000, nil, nil, 1)
			helpers.assert_eq(Window.progress_mark(), mark + 3)
			helpers.assert_eq(told, { 5 })
			Window.show({ kind = "ollama_model" })
			Window.update(5)
			helpers.assert_eq(told, { 5, 5 }, "a new operation is told again")
		end)
	end)
end)

helpers.describe("progress window: outcomes", function()
	helpers.it("shows success and closes after the shared delay, if still its own", function()
		opened("mlx_model", function(Window, world)
			Window.complete(true, "m")
			helpers.assert_eq(world.sent(),
				{ 'done(true,"' .. text("download_window.done_success") .. '",null); showLog()' })
			local after = world.deferred[#world.deferred]
			helpers.assert_eq(after.label, "download_window.success_dismiss")
			helpers.assert_eq(after.delay,
				require("core.timing.engine.timings").sec("ui", "download_window_hide_delay_ms"))
			after.fn()
			helpers.assert_eq(Window.is_active(), false)
		end)
	end)

	helpers.it("shows a failure with its kind and stays open", function()
		opened("mlx_model", function(Window, world)
			Window.complete("yes", "m", "disk")
			helpers.assert_eq(world.sent(),
				{ 'done(false,"' .. text("download_window.done_failed") .. '","disk"); showLog()' })
			helpers.assert_eq(#world.deferred, 0)
		end)
	end)

	for _, outcome in ipairs({ "success", "error" }) do
		helpers.it("leaves a newer operation open when the " .. outcome .. " delay fires", function()
			opened("mlx_model", function(Window, world, lines)
				if outcome == "success" then Window.complete(true) else Window.set_error("x") end
				local after = world.deferred[#world.deferred]
				Window.show({ kind = "mlx_install" })
				after.fn()
				helpers.assert_eq(Window.is_active(), true)
				local debug_lines = texts(lines, "debug")
				helpers.assert_true(debug_lines[#debug_lines]:find("belongs to a newer operation", 1, true) ~= nil,
					debug_lines[#debug_lines])
			end)
		end)
	end
end)

helpers.describe("progress window: errors and retired windows", function()
	helpers.it("shows an error with its words and closes after the shared delay", function()
		opened("mlx_install", function(Window, world, lines)
			Window.set_error(7)
			helpers.assert_eq(world.sent(), { 'setError("' .. text("download_window.error_unknown") .. '")' })
			helpers.assert_eq(texts(lines, "warn"),
				{ "Progress UI flipped to error state: " .. text("download_window.error_unknown") })
			local after = world.deferred[#world.deferred]
			helpers.assert_eq(after.label, "download_window.error_dismiss")
			helpers.assert_eq(after.delay,
				require("core.timing.engine.timings").sec("tooltip", "error_dialog_autodismiss_ms"))
			after.fn()
			helpers.assert_eq(Window.is_active(), false)
			after.fn()
		end)
	end)

	helpers.it("logs an error that has no window to show it", function()
		with_window(function(Window, _, lines)
			helpers.assert_nil(Window.set_error("boom"))
			helpers.assert_eq(texts(lines, "error"), { "set_error called with no active UI: boom" })
		end)
	end)

	helpers.it("discards every producer call on a window that refused to close", function()
		opened("mlx_model", function(Window, world, lines)
			world.delete = function() error("busy") end
			Window.hide()
			world.sent()
			for _, call in ipairs({ { "update", 1 }, { "complete", true }, { "set_step", "s" }, { "set_detail", "d" },
				{ "append_log", "l" }, { "set_step_log", {} }, { "set_progress", 1 }, { "transfer", 1 },
				{ "set_error", "e" }, { "focus" } }) do
				helpers.assert_eq(Window[call[1]](call[2]), false, call[1])
			end
			helpers.assert_eq(world.sent(), {})
			local discards = 0
			for _, line in ipairs(texts(lines, "debug")) do
				if line == "Discarding updates to a retired progress window (session=1)." then discards = discards + 1 end
			end
			helpers.assert_eq(discards, 1, "said once")
		end)
	end)
end)

helpers.describe("progress window: page not loaded or reopened", function()
	helpers.it("draws, once the page loads, only the last step log given before", function()
		with_window(function(Window, world)
			helpers.assert_eq(Window.show({ kind = "remap_runtime_install" }), true)
			Window.set_step_log({ { state = "running", text = "a" } })
			Window.set_step_log({ { state = "done", text = "a" } })
			helpers.assert_eq(world.sent(), {})
			world.options.on_navigation("didFinishNavigation")
			local logs = {}
			for _, code in ipairs(world.sent()) do if code:find("^setStepLog") then logs[#logs + 1] = code end end
			helpers.assert_eq(logs, { 'setStepLog([["done","a"]])' })
		end)
	end)

	helpers.it("names no model in an install window opened after a closed download", function()
		with_window(function(Window, world)
			world.open("ollama_model", { model = "m" })
			helpers.assert_eq(Window.hide(), true)
			world.read = 0
			for _, code in ipairs(world.open("mlx_install")) do
				helpers.assert_nil(code:find("setModel", 1, true), code)
			end
		end)
	end)
end)
