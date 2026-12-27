--- tests/unit/updater/ui/download_window/test_review_progress_window_inputs.lua

--- ==============================================================================
--- MODULE: Progress Window Unusual Inputs (macOS)
--- DESCRIPTION:
--- Readings and retirements at the edges: counts that are not finite, file
--- counts a later line completes, any log word, and a window that closes or
--- retires while an update or a dismissal is still pending.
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
	Window.update(...)
	for _, code in ipairs(world.sent()) do
		if code:sub(1, 7) == "update(" then return code end
	end
end

helpers.describe("progress window: counts that are not finite", function()
	helpers.it("gives no time left toward an unbounded total", function()
		download(4, function(Window, world)
			local code = reading(Window, world, 1, 4e6, math.huge)
			helpers.assert_eq(code:sub(-22), '"1000 Ko/s",null,null)')
		end)
	end)

	helpers.it("words no size for a byte count that is not a number", function()
		download(0, function(Window, world)
			helpers.assert_eq(reading(Window, world, 1, 0 / 0), "update(1,null,null,null,null)")
		end)
	end)
end)

helpers.describe("progress window: file counts from the log", function()
	helpers.it("shows no count of more files than the total", function()
		download(0, function(Window, world)
			helpers.assert_eq(reading(Window, world, 1, nil, nil, "| 12/10 ["), "update(1,null,null,null,null)")
		end)
	end)

	helpers.it("completes an unknown total from a line naming the same count", function()
		for _, line in ipairs({ "| 4/10 [", "Fetching 10 files: 4/10 done" }) do
			download(0, function(Window, world)
				helpers.assert_eq(reading(Window, world, 1, nil, nil, nil, 4), 'update(1,null,null,null,"4/?")')
				helpers.assert_eq(reading(Window, world, 1, nil, nil, line), 'update(1,null,null,null,"4/10")', line)
			end)
		end
	end)
end)

helpers.describe("progress window: log words", function()
	helpers.it("appends every non-empty line, whatever its word", function()
		for _, word in ipairs({ "ready", "mutated" }) do
			download(0, function(Window, world)
				world.sent()
				Window.update(1, nil, nil, word)
				local scripts = world.sent()
				helpers.assert_eq(scripts[#scripts], 'addLog("' .. word .. '")')
			end)
		end
	end)
end)

helpers.describe("progress window: retirement with work pending", function()
	helpers.it("reports the rest of an update that retired its own window", function()
		download(0, function(Window, world, lines)
			local view = world.view()
			world.delete = function() error("still busy") end
			view.evaluateJavaScript = function(self)
				Window.hide()
				return self
			end
			Window.update(1)
			local discarded = 0
			for _, text in ipairs(texts(lines, "debug")) do
				if text == "Discarding updates to a retired progress window (session=1)." then discarded = discarded + 1 end
			end
			helpers.assert_eq(discarded, 1)
		end)
	end)

	helpers.it("leaves a closed window alone when the error dismissal fires", function()
		with_window(function(Window, world)
			world.open("ollama_model")
			Window.set_error("boom")
			local releases = 0
			world.release = function(fn)
				if fn ~= nil then return end
				releases = releases + 1
				error("still bound")
			end
			world.options.on_close()
			helpers.assert_eq(releases, 1)
			world.deferred[#world.deferred].fn()
			helpers.assert_eq(releases, 1)
		end)
	end)
end)
