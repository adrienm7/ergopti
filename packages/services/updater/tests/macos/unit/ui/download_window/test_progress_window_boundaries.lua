--- tests/unit/updater/ui/download_window/test_progress_window_boundaries.lua

--- ==============================================================================
--- MODULE: Progress Window Boundaries (macOS)
--- DESCRIPTION:
--- The exact thresholds of the download readings and file counts, what counts
--- as progress, and what is queued for a page that has not loaded yet.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.download_window.progress_window_world")

local with_window, texts = World.with_window, World.texts

--- Opens a download and runs one case `seconds` later.
local function download(seconds, case)
	with_window(function(Window, world, lines)
		world.open("ollama_model", { model = "m" })
		world.now = world.now + seconds
		case(Window, world, lines)
	end)
end

--- The update(...) script of one call.
local function reading(Window, world, ...)
	world.sent()
	Window.update(1, ...)
	for _, code in ipairs(world.sent()) do
		if code:sub(1, 7) == "update(" then return code end
	end
end

--- The file count a line or a watcher count leaves on screen.
local function count(Window, world, line, python)
	return reading(Window, world, 0, nil, line, python):match(',([^,]+)%)$')
end

helpers.describe("progress window: size and time thresholds", function()
	helpers.it("words one byte, and changes unit only past each magnitude", function()
		download(0, function(Window, world)
			helpers.assert_eq(reading(Window, world, 1), 'update(1,"0 Ko",null,null,null)')
			helpers.assert_eq(reading(Window, world, 1, 2), 'update(1,"0 Ko / 0 Ko",null,null,null)')
			helpers.assert_eq(reading(Window, world, 500, 1), 'update(1,"0 Ko / 0 Ko",null,null,null)')
			helpers.assert_eq(reading(Window, world, 1000001, 1000000001),
				'update(1,"1 Mo / 1.0 Go",null,null,null)')
		end)
	end)

	helpers.it("rounds gigabytes and megabytes against the decimal magnitudes", function()
		download(0, function(Window, world)
			helpers.assert_eq(reading(Window, world, 2500001, 1050000000),
				'update(1,"3 Mo / 1.1 Go",null,null,null)')
		end)
	end)

	helpers.it("gives a speed and a time left to the slowest download", function()
		download(4, function(Window, world)
			helpers.assert_eq(reading(Window, world, 1), 'update(1,"0 Ko","0 Ko/s",null,null)')
			helpers.assert_eq(reading(Window, world, 2, 10), 'update(1,"0 Ko / 0 Ko","0 Ko/s","16s",null)')
		end)
	end)

	helpers.it("words hours past one hour, with their minutes", function()
		download(4, function(Window, world)
			for _, case in ipairs({ { 3601, "1h 00m" }, { 7200, "2h 00m" }, { 7260, "2h 01m" } }) do
				local code = reading(Window, world, 4000, 4000 + case[1] * 1000)
				helpers.assert_true(code:find('"' .. case[2] .. '"', 1, true) ~= nil, code)
			end
		end)
	end)
end)

helpers.describe("progress window: file count boundaries", function()
	for _, frame in ipairs({ "8/8", "0/8" }) do
		helpers.it("reads " .. frame .. " as the very first frame", function()
			download(0, function(Window, world)
				helpers.assert_eq(count(Window, world, "| " .. frame .. " ["), '"' .. frame .. '"')
			end)
		end)
	end

	helpers.it("reads a bare zero count against the announced total", function()
		download(0, function(Window, world)
			count(Window, world, "Fetching 9 files")
			helpers.assert_eq(count(Window, world, "at 0/9 now"), '"0/9"')
		end)
	end)

	helpers.it("trusts the progress frame over another pair on the same line", function()
		download(0, function(Window, world)
			count(Window, world, "Fetching 10 files")
			helpers.assert_eq(count(Window, world, "a| 4/10 [ then 9/10 now"), '"4/10"')
		end)
	end)

	helpers.it("keeps the watcher's wording until its count advances", function()
		download(0, function(Window, world)
			helpers.assert_eq(count(Window, world, nil, 2), '"2/?"')
			count(Window, world, "Fetching 5 files")
			helpers.assert_eq(count(Window, world, nil, 2), '"2/?"')
		end)
	end)

	helpers.it("separates lines ended by a carriage return and a line feed", function()
		download(0, function(Window, world)
			world.sent()
			Window.update(1, nil, nil, "a\r\nb")
			local sent = world.sent()
			helpers.assert_eq({ sent[#sent - 1], sent[#sent] }, { 'addLog("a")', 'addLog("b")' })
		end)
	end)

	helpers.it("shows the log pane again for the next operation", function()
		download(0, function(Window, world)
			Window.update(1)
			Window.show({ kind = "mlx_model" })
			world.sent()
			Window.update(1)
			helpers.assert_eq(world.sent(), { "update(1,null,null,null,null)", "showLog()" })
		end)
	end)
end)

helpers.describe("progress window: what counts as progress", function()
	helpers.it("starts from no progress", function()
		with_window(function(Window)
			helpers.assert_eq(Window.progress_mark(), 0)
		end)
	end)

	helpers.it("counts the same words again for a new operation", function()
		with_window(function(Window, world)
			world.open("mlx_install")
			Window.set_step("a")
			local mark = Window.progress_mark()
			Window.show({ kind = "mlx_install" })
			Window.set_step("a")
			helpers.assert_eq(Window.progress_mark(), mark + 1)
		end)
	end)

	helpers.it("keeps steps, log lines and bar values apart", function()
		with_window(function(Window, world)
			world.open("mlx_install")
			local mark = Window.progress_mark()
			Window.append_log("x")
			Window.set_step("l|x")
			Window.set_step("y")
			Window.append_log("s|y")
			Window.set_progress(5)
			helpers.assert_eq(Window.progress_mark(), mark + 5)
		end)
	end)

	helpers.it("tells the same percentage pair of different operations", function()
		with_window(function(Window, world)
			local told = {}
			Window.set_percent_listener(function(_, percent, session) told[#told + 1] = session .. ":" .. percent end)
			world.open("mlx_install")
			Window.set_progress(11)
			for _ = 1, 10 do Window.show({ kind = "mlx_install" }) end
			Window.set_progress(1)
			helpers.assert_eq(told, { "1:11", "11:1" })
		end)
	end)

	helpers.it("tells the share of a transfer out of a hundred", function()
		with_window(function(Window, world)
			local told = {}
			Window.set_percent_listener(function(_, percent) told[#told + 1] = percent end)
			world.open("mlx_model")
			Window.transfer(1, 101)
			helpers.assert_eq(told, { 0 })
		end)
	end)

end)

helpers.describe("progress window: what reaches the page", function()
	helpers.it("needs no observer to report progress", function()
		with_window(function(Window, world, lines)
			world.open("mlx_install")
			local labels = {}
			require("core.logger.engine.logger").callback = function(_, label)
				labels[#labels + 1] = label
				return true
			end
			Window.set_progress(5)
			world.message("cancel")
			world.message("resolve")
			world.message("retry")
			helpers.assert_eq(labels, {})
			helpers.assert_eq(texts(lines, "error"), {})
		end)
	end)

	helpers.it("queues every kind of update for a page still loading", function()
		with_window(function(Window, world)
			Window.show({ kind = "mlx_install", title = "T", subtitle = "" })
			Window.set_step("s")
			Window.set_detail("d")
			Window.transfer(1)
			Window.set_error("e")
			world.options.on_navigation("didFinishNavigation")
			local sent = world.sent()
			helpers.assert_eq(sent[1], 'setKind("mlx_install","T","'
				.. World.text("mlx.install_subtitle") .. '",1)')
			helpers.assert_eq({ sent[2], sent[3], sent[4], sent[5] },
				{ 'setStep("s")', 'setDetail("d")', "updateTransfer(1,null)", 'setError("e")' })
		end)
	end)

	helpers.it("sends nothing more once a send closed the window it could not delete", function()
		with_window(function(Window, world)
			world.open("mlx_model")
			local view = world.view()
			local evaluate = view.evaluateJavaScript
			world.delete = function() error("busy") end
			view.evaluateJavaScript = function(self, code)
				evaluate(self, code)
				Window.hide()
				return self
			end
			world.sent()
			Window.update(1)
			helpers.assert_eq(world.sent(), { "update(1,null,null,null,null)" })
		end)
	end)
end)
