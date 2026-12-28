--- tests/unit/updater/ui/downloads/test_install_progress_window.lua

--- ==============================================================================
--- MODULE: Install Progress Window Tests
--- DESCRIPTION:
--- One install shown in the download page: how it opens, how often a byte frame
--- reaches the page, how steps and the outcome are written, and that a refused
--- window leaves the install free to go on.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.downloads.download_window_world")

--- A ready install window over a controlled clock and frame interval.
local function install(body, kind)
	World.with(function(world)
		world.now, world.timing_asked = 1000, {}
		package.loaded["core.logger.engine.monotonic"] = { now_ms = function() return world.now end }
		package.loaded["core.timing.engine.timings"] = { ms = function(section, key)
			world.timing_asked[#world.timing_asked + 1] = section .. "." .. key
			return 250
		end }
		package.loaded["updater.ui.download_window.install_progress"] = nil
		local Progress = require("updater.ui.download_window.install_progress")
		world.texts["step.fetch"] = "Fetching"
		world.texts["step.unpack"] = "Unpacking"
		local port = Progress.open(kind or "python_install", "Python 3", "step.fetch")
		world.ready()
		body(world, port, Progress)
	end)
end

local function frame(code) return code:match("updateTransfer%([^)]*%)") end

helpers.describe("install progress window", function()
	helpers.it("opens a window of the kind with its label and first step", function()
		for _, kind in ipairs({ "python_install", "ollama_install" }) do
			install(function(world, port)
				helpers.assert_eq(type(port.transfer), "function")
				helpers.assert_eq(world.timing_asked[1], "ui.download_progress_frame_ms")
				local drawn = world.last()
				helpers.assert_true(drawn:find('setKind("' .. kind .. '",null,null,1);setModel("Python 3");', 1, true)
					~= nil, drawn)
				helpers.assert_true(drawn:find('setStep("Fetching");update(0,null,null,null,null);', 1, true) ~= nil,
					drawn)
			end, kind)
		end
	end)

	helpers.it("goes on unseen when the window is refused", function()
		install(function(world, _, Progress)
			local before = #world.logs
			helpers.assert_nil(Progress.open("ollama_install", "Ollama", "step.fetch"))
			local line = world.logs[#world.logs]
			helpers.assert_true(#world.logs > before)
			helpers.assert_eq(line.level, "error")
			helpers.assert_eq(line.tag, "download_window.install_progress")
			helpers.assert_eq(line.text, "The ollama_install window did not open; the install goes on without it.")
		end)
	end)

	helpers.it("sends the first frame at once with its floored counts and percentage", function()
		install(function(world, port)
			port.transfer(1.0 * 333, 1000)
			helpers.assert_eq(world.last(), 'setStep("Fetching");updateTransfer(333,1000);')
			helpers.assert_eq(world.bridge.session_id(), 1)
		end)
	end)

	helpers.it("paces the frames by the interval and always sends the last one", function()
		install(function(world, port)
			port.transfer(100, 1000)
			local drawn = #world.codes
			world.now = 1249
			port.transfer(200, 1000)
			port.transfer(999, 1000)
			helpers.assert_eq(#world.codes, drawn)
			world.now = 1250
			port.transfer(300, 1000)
			helpers.assert_eq(frame(world.last()), "updateTransfer(300,1000)")
			world.now = 1499
			port.transfer(400, 1000)
			helpers.assert_eq(#world.codes, drawn + 1, "the interval starts again at the last frame")
			port.transfer(1000, 1000)
			helpers.assert_eq(frame(world.last()), "updateTransfer(1000,1000)")
			port.transfer(1001, 1000)
			helpers.assert_eq(#world.codes, drawn + 3, "a count past the total is never held back")
		end)
	end)

	helpers.it("floors fractional byte counts", function()
		install(function(world, port)
			port.transfer(12.7, 99.9)
			helpers.assert_eq(frame(world.last()), "updateTransfer(12,99)")
		end)
	end)

	helpers.it("remembers the percentage of the bytes received", function()
		install(function(world, port)
			port.transfer(1, 3)
			world.ready()
			local drawn = world.last()
			helpers.assert_true(drawn:find("updateTransfer(1,3);", 1, true) ~= nil, drawn)
			helpers.assert_true(world.bridge.update(1, nil, "x"))
		end)
	end)
end)

helpers.describe("install progress window, part 2", function()
	helpers.it("names the step now running and keeps it for later frames", function()
		install(function(world, port)
			port.step("step.unpack")
			helpers.assert_eq(world.last(), 'setStep("Unpacking");update(0,null,null,null,null);')
			port.transfer(1, 4)
			helpers.assert_eq(world.last(), 'setStep("Unpacking");updateTransfer(1,4);')
		end)
	end)

	helpers.it("settles with the outcome text, success only for true", function()
		install(function(world, port)
			port.finished(true, "Installed")
			helpers.assert_eq(world.last(), 'done(true,"Installed",null);setProgress(100);setStep("Installed");')
		end)
		for _, ok in ipairs({ false, "yes" }) do
			install(function(world, port)
				port.finished(ok, "Refused")
				helpers.assert_true(world.last():find('done(false,"Refused",null);setError("Refused");', 1, true) ~= nil,
					world.last())
			end)
		end
	end)

	helpers.it("hands the failed transfer's receipt to the page's classification", function()
		install(function(world, port)
			port.finished(false, "Refused", World.certificate())
			helpers.assert_true(world.last():find('"cause":"certificate"', 1, true) ~= nil, world.last())
		end)
	end)
end)
