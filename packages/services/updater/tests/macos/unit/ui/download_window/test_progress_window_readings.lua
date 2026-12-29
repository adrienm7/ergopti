--- tests/unit/updater/ui/download_window/test_progress_window_readings.lua

--- ==============================================================================
--- MODULE: Progress Window Download Readings (macOS)
--- DESCRIPTION:
--- What a download update shows: sizes, speed, time left and file counts, from
--- byte counts, Ollama and MLX log lines and the size watcher.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.download_window.progress_window_world")

local with_window, texts = World.with_window, World.texts

--- The update(...) script of one call.
local function reading(Window, world, ...)
	world.sent()
	Window.update(...)
	for _, code in ipairs(world.sent()) do
		if code:sub(1, 7) == "update(" then return code end
	end
end

--- Opens a download and runs one case `seconds` later.
local function download(seconds, case)
	with_window(function(Window, world, lines)
		world.open("ollama_model", { model = "m" })
		world.now = world.now + seconds
		case(Window, world, lines)
	end)
end

helpers.describe("progress window: sizes, speed and time left", function()
	helpers.it("words bytes by magnitude against the total", function()
		download(0, function(Window, world)
			for _, case in ipairs({
				{ 500, 2000, '"0 Ko / 2 Ko"' }, { 1e6, 2e6, '"1000 Ko / 2 Mo"' },
				{ 2e6, 1e9, '"2 Mo / 1000 Mo"' }, { 1.5e9, 3e9, '"1.5 Go / 3.0 Go"' },
				{ 0, 2000, "null" }, { 500, 0, '"0 Ko"' }, { 500, "x", '"0 Ko"' }, { 0, nil, "null" },
				{ "500", nil, "null" },
			}) do
				local code = reading(Window, world, 10, case[1], case[2])
				helpers.assert_eq(code, "update(10," .. case[3] .. ",null,null,null)", tostring(case[1]))
			end
		end)
	end)

	helpers.it("adds speed and time left only after two seconds", function()
		download(2, function(Window, world)
			helpers.assert_eq(reading(Window, world, 1, 4e6, 8e6), 'update(1,"4 Mo / 8 Mo",null,null,null)')
		end)
		download(4, function(Window, world)
			helpers.assert_eq(reading(Window, world, 1, 4e6, 8e6), 'update(1,"4 Mo / 8 Mo","1000 Ko/s","4s",null)')
			helpers.assert_eq(reading(Window, world, 1, 4e6, 4e6), 'update(1,"4 Mo / 4 Mo","1000 Ko/s",null,null)')
			helpers.assert_eq(reading(Window, world, 1, 4e6), 'update(1,"4 Mo","1000 Ko/s",null,null)')
			helpers.assert_eq(reading(Window, world, 1, 0, 8e6), "update(1,null,null,null,null)")
		end)
	end)

	helpers.it("words the time left in hours, minutes or seconds", function()
		download(4, function(Window, world)
			for _, case in ipairs({ { 59, "59s" }, { 60, "60s" }, { 61, "1m 01s" }, { 3600, "60m 00s" },
				{ 3661, "1h 01m" }, { 0.5, "0s" } }) do
				-- Four seconds for 4000 bytes is 1000 bytes a second.
				local code = reading(Window, world, 1, 4000, 4000 + case[1] * 1000)
				helpers.assert_true(code:find('"' .. case[2] .. '"', 1, true) ~= nil, code)
			end
		end)
	end)

	helpers.it("caps the percentage and refuses what is no number", function()
		download(0, function(Window, world, lines)
			helpers.assert_eq(reading(Window, world, 150), "update(99,null,null,null,null)")
			helpers.assert_eq(reading(Window, world, -4), "update(0,null,null,null,null)")
			helpers.assert_eq(reading(Window, world, "12.9"), "update(12,null,null,null,null)")
			helpers.assert_eq(reading(Window, world, "abc"), "update(0,null,null,null,null)")
			helpers.assert_eq(reading(Window, world, nil), "update(0,null,null,null,null)")
			for _, value in ipairs({ true, {}, 0 / 0, math.huge, -math.huge }) do
				helpers.assert_eq(Window.update(value), false)
			end
			helpers.assert_eq(#texts(lines, "warn"), 5)
			helpers.assert_eq(texts(lines, "warn")[1], "Invalid download progress was refused.")
			helpers.assert_eq(texts(lines, "warn")[5], "Invalid download progress was refused.")
		end)
	end)

	helpers.it("shows the log pane once and sends each non-empty line", function()
		download(0, function(Window, world)
			world.sent()
			Window.update(1, nil, nil, "one\r\n\ntwo\rthree")
			helpers.assert_eq(world.sent(), { "update(1,null,null,null,null)", "showLog()", 'addLog("one")',
				'addLog("two")', 'addLog("three")' })
			Window.update(2, nil, nil, "")
			helpers.assert_eq(world.sent(), { "update(2,null,null,null,null)" })
		end)
	end)
end)

helpers.describe("progress window: Ollama's own lines", function()
	helpers.it("reads percentage, sizes, speed and time left without byte counts", function()
		download(0, function(Window, world)
			local line = "\27[32mpulling x 45%  1.2 GB / 2.7 GB  12.5 MB/s  2m3s\27[0m  "
			helpers.assert_eq(reading(Window, world, 0, nil, nil, line),
				'update(45,"1.2 GB / 2.7 GB","12.5 MB/s","2m3s",null)')
			helpers.assert_eq(reading(Window, world, 7, nil, nil, "verifying 1234"),
				"update(7,null,null,null,null)")
		end)
	end)

	helpers.it("leaves a line alone when byte counts are given", function()
		download(0, function(Window, world)
			helpers.assert_eq(reading(Window, world, 3, 0, nil, "45% 12.5 MB/s 2m3s"),
				"update(3,null,null,null,null)")
		end)
	end)
end)

--- The file count a line leaves on screen.
local function count(Window, world, line, python)
	local code = reading(Window, world, 1, 0, nil, line, python)
	return code:match(',([^,]+)%)$')
end

helpers.describe("progress window: file counts", function()
	helpers.it("reads tqdm frames and keeps the count between lines", function()
		download(0, function(Window, world)
			helpers.assert_eq(count(Window, world, "Fetching 10 files"), "null")
			helpers.assert_eq(count(Window, world, "a| 4/10 [00:01"), '"4/10"')
			helpers.assert_eq(count(Window, world, "other"), '"4/10"')
			helpers.assert_eq(count(Window, world, "| 2/10 [ back"), '"4/10"')
			helpers.assert_eq(count(Window, world, "| 4/10 [ same"), '"4/10"')
			helpers.assert_eq(count(Window, world, "| 11/10 [ past"), '"4/10"')
			helpers.assert_eq(count(Window, world, "| 5/12 [ other total"), '"4/10"')
			helpers.assert_eq(count(Window, world, nil), '"4/10"')
			helpers.assert_eq(count(Window, world, ""), '"4/10"')
			helpers.assert_eq(Window._total_files, 10)
		end)
	end)

	helpers.it("learns the total from the first frame", function()
		download(0, function(Window, world)
			helpers.assert_eq(count(Window, world, "| 3 / 8 ["), '"3/8"')
			helpers.assert_eq(Window._total_files, 8)
			helpers.assert_eq(count(Window, world, "| 8/8 ["), '"8/8"')
		end)
	end)

	helpers.it("reads a bare count only against the announced total", function()
		download(0, function(Window, world)
			helpers.assert_eq(count(Window, world, "done 3/9 now"), "null")
			count(Window, world, "Fetching 9 files")
			helpers.assert_eq(count(Window, world, "done 3/9 now"), '"3/9"')
			helpers.assert_eq(count(Window, world, "3/9"), '"3/9"')
			helpers.assert_eq(count(Window, world, "size 1.5/9 MB"), '"3/9"')
			helpers.assert_eq(count(Window, world, "at 2/9 now"), '"3/9"')
			helpers.assert_eq(count(Window, world, "at 10/9 now"), '"3/9"')
			helpers.assert_eq(count(Window, world, "at 5/7 now"), '"3/9"')
			helpers.assert_eq(count(Window, world, "9/9"), '"9/9"')
		end)
	end)

	helpers.it("takes the watcher's count forward, bounded by the total", function()
		download(0, function(Window, world)
			helpers.assert_eq(count(Window, world, nil, 2), '"2/?"')
			helpers.assert_eq(count(Window, world, nil, 1), '"2/?"')
			helpers.assert_eq(count(Window, world, nil, 0), '"2/?"')
			count(Window, world, "Fetching 5 files")
			helpers.assert_eq(count(Window, world, nil, 9), '"5/5"')
		end)
		download(0, function(Window, world)
			helpers.assert_eq(count(Window, world, nil, 0), "null")
			helpers.assert_eq(count(Window, world, nil, "3"), "null")
		end)
	end)

	helpers.it("forgets the counts of the previous operation", function()
		download(0, function(Window, world)
			count(Window, world, "| 3/8 [")
			Window.show({ kind = "mlx_model" })
			helpers.assert_eq({ Window._total_files, Window._last_file_count }, {})
			world.sent()
			helpers.assert_eq(count(Window, world, nil), "null")
		end)
	end)
end)
