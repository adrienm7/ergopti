--- tests/unit/shortcuts/engine/screenshots/test_screenshot_screen_reading_refusals.lua

--- ==============================================================================
--- MODULE: Screen reading refusals and downscale
--- DESCRIPTION:
--- What capture_image answers for each request it cannot serve, how it reports
--- an unusable image, where the downscale bound sits, and that a pause during
--- any step keeps the answer from reaching the caller.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.screenshots.screenshot_save_world")

--- Starts a reading and records every answer.
local function start(subject, flags, max_edge)
	local answers = {}
	local accepted = subject.capture_image(flags or { "-i" }, "gestures", max_edge or 100, function(kind, data)
		answers[#answers + 1] = { kind = kind, data = data }
	end)
	return answers, accepted
end

helpers.describe("screen reading refusals", function()
	helpers.it("raises on a caller error and accepts the smallest bounds", function()
		World.run({}, function(subject)
			local ok, err = pcall(subject.capture_image, {}, "gestures", 100, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "on_image must be a function")
			for _, edge in ipairs({ "big", 0, 0.5 }) do
				ok, err = pcall(subject.capture_image, {}, "gestures", edge, function() end)
				helpers.assert_eq(ok, false, tostring(edge))
				helpers.assert_contains(err, "max_edge must be a positive number")
			end
		end)
		for _, edge in ipairs({ 1, 1.5 }) do
			World.run({}, function(subject)
				local _, accepted = start(subject, { "-i" }, edge)
				helpers.assert_eq(accepted, true, tostring(edge))
			end)
		end
	end)

	helpers.it("refuses without starting, and logs why", function()
		local cases = {
			{ name = "paused", pause = true, log = "info",
				reason = "Screen reading capture refused: screenshots are paused for 'gestures'." },
			{ name = "not a list", flags = "-i", log = "error",
				reason = "the flags must be a table without -c." },
			{ name = "clipboard", flags = { "-c" }, log = "error",
				reason = "the flags must be a table without -c." },
			{ name = "no grant", permission = function() return false end, log = "warn",
				reason = "Screen reading refused" },
			{ name = "no file", create = function() return nil, "disk full" end, log = "error",
				reason = "Screen reading capture refused: no temporary file (disk full)." },
		}
		for _, case in ipairs(cases) do
			World.run({ permission = case.permission, create = case.create }, function(subject, f)
				if case.pause then subject.pause_screenshot_actions("gestures") end
				local answers, accepted = start(subject, case.flags)
				helpers.assert_eq(accepted, false, case.name)
				helpers.assert_eq(#answers, 0, case.name)
				helpers.assert_eq(#f.tasks, 0, case.name)
				helpers.assert_contains(f.log(case.log), case.reason, case.name)
				if case.pause then helpers.assert_eq(f.permission_queries, 0, "a paused owner asks nothing") end
				helpers.assert_eq(subject.has_pending_screenshot_action("gestures"), false, case.name)
			end)
		end
	end)

	helpers.it("answers a cancel and a failed capture with the reason", function()
		World.run({}, function(subject, f)
			local answers = start(subject)
			f.files = {}
			f.tasks[1].finish(1, "", "")
			helpers.assert_eq(answers[1].kind, "cancelled")
			helpers.assert_contains(f.log("info"), "Screen reading capture cancel")
			answers = start(subject)
			f.tasks[2].finish(1, "", "display asleep")
			helpers.assert_eq(answers[1].kind, "failed")
			helpers.assert_eq(answers[1].data, "screencapture exited with code 1: display asleep")
			helpers.assert_contains(f.log("error"),
				"Screen reading capture failed: screencapture exited with code 1: display asleep.")
			helpers.assert_eq(#f.notices, 0)
		end)
	end)
end)

helpers.describe("screen reading refusals, part 2", function()
	helpers.it("answers why a saved image is unusable", function()
		local cases = {
			{ name = "unreadable", read = function() return nil, "refused", "EACCES" end,
				reason = "the capture file is unreadable: EACCES" },
			{ name = "status only", read = function() return nil, "refused" end,
				reason = "the capture file is unreadable: refused" },
			{ name = "data with a bad status", read = function() return World.png(1, 1), "partial" end,
				reason = "the capture file is unreadable: partial" },
			{ name = "no data", read = function() return 5, "ok" end,
				reason = "the capture file is unreadable: ok" },
			{ name = "not a PNG", read = function() return "GIF89a, certainly not a PNG file", "ok" end,
				reason = "the capture file is not a PNG" },
			{ name = "not encodable", encode = function() return nil, "encoder gone" end,
				reason = "the capture could not be encoded: encoder gone" },
		}
		for _, case in ipairs(cases) do
			World.run({ read = case.read, encode = case.encode }, function(subject, f)
				local answers = start(subject)
				f.write(f.tasks[1])
				f.tasks[1].finish(0, "", "")
				helpers.assert_eq(#answers, 1, case.name)
				helpers.assert_eq(answers[1].kind, "failed", case.name)
				helpers.assert_eq(answers[1].data, case.reason, case.name)
				helpers.assert_contains(f.log("error"), "Screen reading capture unusable: " .. case.reason,
					case.name)
			end)
		end
	end)

	helpers.it("reads a PNG size from every byte and rejects what is not a header", function()
		World.run({}, function(subject)
			local width, height = subject._png_size(World.png(0x01020304, 0x05060708))
			helpers.assert_eq(width, 0x01020304)
			helpers.assert_eq(height, 0x05060708)
			local good = World.png(1, 1)
			local rejected = {
				false, 12, good:sub(1, 23), "\137PNG\r\n\26\r" .. good:sub(9),
				good:sub(1, 12) .. "IDAT" .. good:sub(17),
			}
			for _, data in ipairs(rejected) do
				helpers.assert_nil((subject._png_size(data)), tostring(data))
			end
		end)
	end)

	helpers.it("keeps an image on the bound and resamples one pixel above it", function()
		World.run({}, function(subject, f)
			local answers = start(subject, { "-i" }, 100)
			f.write(f.tasks[1], World.png(100, 40))
			f.tasks[1].finish(0, "", "")
			helpers.assert_eq(#f.tasks, 1)
			helpers.assert_eq(answers[1].kind, "image")
			start(subject, { "-i" }, 100.5)
			f.write(f.tasks[2], World.png(101, 40))
			f.tasks[2].finish(0, "", "")
			helpers.assert_eq(table.concat(f.tasks[3].args, " "), "-Z 100 " .. f.temps[2])
		end)
	end)
end)

helpers.describe("screen reading refusals, part 3", function()
	helpers.it("says why sips output was not used", function()
		World.run({}, function(subject, f)
			start(subject)
			f.write(f.tasks[1], World.png(400, 40))
			f.tasks[1].finish(0, "", "")
			f.files[f.temps[1]] = "broken"
			f.tasks[2].finish(0, "", "sips stderr")
			helpers.assert_contains(f.log("info"), "sips exit 0: the capture file is not a PNG")
		end)
		World.run({}, function(subject, f)
			start(subject)
			f.write(f.tasks[1], World.png(400, 40))
			f.tasks[1].finish(0, "", "")
			f.tasks[2].finish(5, "", "sips stderr")
			helpers.assert_contains(f.log("info"), "sips exit 5: sips stderr")
		end)
	end)

	helpers.it("sends the original when sips cannot start, and says so once", function()
		World.run({}, function(subject, f)
			local refused = {
				start = function(record) record.settle() return false end,
			}
			for round = 1, 2 do
				local answers = start(subject)
				local capture = f.tasks[#f.tasks]
				f.write(capture, World.png(400, 40))
				f.scripts = { refused }
				capture.finish(0, "", "")
				helpers.assert_eq(#answers, 1, "round " .. round)
				helpers.assert_eq(answers[1].kind, "image")
				helpers.assert_eq(subject.has_pending_screenshot_action("gestures"), false)
			end
			local _, mentions = f.log("info"):gsub("downscale could not start; the original is sent", "")
			helpers.assert_eq(mentions, 1)
			helpers.assert_contains(f.log("error"), "Screenshot downscale start failed: false.")
			helpers.assert_eq(#f.notices, 0, "a screen reading never notifies")
		end)
	end)

	helpers.it("delivers nothing once paused, whichever step the pause interrupts", function()
		for _, step in ipairs({ "classify", "read", "encode" }) do
			local opts = {}
			World.run(opts, function(subject, f)
				local answers = start(subject)
				f.write(f.tasks[1])
				local function pause() subject.pause_screenshot_actions("gestures") end
				if step == "classify" then
					opts.classify = function() pause() return { mode = "file", size = 4 }, "ok" end
				elseif step == "read" then
					opts.read = function() pause() return World.png(1, 1), "ok" end
				else
					opts.encode = function() pause() return "B64" end
				end
				f.tasks[1].finish(0, "", "")
				helpers.assert_eq(#answers, 0, step)
				helpers.assert_eq(subject.has_pending_screenshot_action("gestures"), false, step)
				helpers.assert_eq(subject.resume_screenshot_actions("gestures"), true, step)
			end)
		end
	end)
end)

helpers.describe("screen reading refusals, part 4", function()
	helpers.it("answers neither a cancel nor a bad image after a pause", function()
		for _, step in ipairs({ "cancel", "unreadable" }) do
			local opts = {}
			World.run(opts, function(subject, f)
				local answers = start(subject)
				local function pause() subject.pause_screenshot_actions("gestures") end
				if step == "cancel" then
					opts.classify = function() pause() return nil, "absent" end
					f.tasks[1].finish(1, "", "")
				else
					f.write(f.tasks[1])
					opts.read = function() pause() return "not an image", "ok" end
					f.tasks[1].finish(0, "", "")
				end
				helpers.assert_eq(#answers, 0, step)
				helpers.assert_eq(f.log("error"), "", step)
			end)
		end
	end)

	helpers.it("does not refuse aloud when a pause revokes the temporary file", function()
		local opts = {}
		World.run(opts, function(subject, f)
			opts.create = function()
				subject.pause_screenshot_actions("gestures")
				return "/private/tmp/late"
			end
			local answers, accepted = start(subject)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(#answers, 0)
			helpers.assert_eq(f.log("error"), "")
			helpers.assert_eq(f.removals[1], "/private/tmp/late")
		end)
	end)

	helpers.it("logs a capture that cannot start instead of notifying", function()
		World.run({}, function(subject, f)
			f.scripts = { { start = function(record) record.settle() return false end } }
			local _, accepted = start(subject)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(#f.notices, 0)
			helpers.assert_contains(f.log("error"), "Screenshot capture start failed: false.")
		end)
	end)
end)
