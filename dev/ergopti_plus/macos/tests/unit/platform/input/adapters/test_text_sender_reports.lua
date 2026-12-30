--- tests/unit/platform/input/adapters/test_text_sender_reports.lua

--- ==============================================================================
--- MODULE: Text Sender Reports
--- DESCRIPTION:
--- A refused text leaves one report that names its cause, in the words of the step
--- that refused and without a position in the source: it is what a user's log
--- holds when nothing was typed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sender = require("tests.support.platform.input_adapters_sender")

local with_sender, DELAY = Sender.with_sender, Sender.RESTORE_DELAY
local CLIPBOARD = { mode = "clipboard" }

local function answers_false() return false end

--- The report of the last refused call.
local function last_report(world)
	for index = #world.logger.lines, 1, -1 do
		local line = world.logger.lines[index]
		if line.level == "error" and line.text:find("failed", 1, true) then return line.text end
	end
	error("no report was written")
end

--- Asserts the last report names every part of its cause.
local function assert_report(world, ...)
	local report = last_report(world)
	for _, part in ipairs({ ... }) do helpers.assert_contains(report, part) end
end

helpers.describe("text sender reports: a paste refused by one step", function()
	for _, case in ipairs({
		{ "its snapshot", { read = function() return nil end }, "snapshot" },
		{ "its first count", { count = function() return nil end }, "unavailable" },
		{ "its payload", { write = answers_false }, "— clipboard payload refused: ", "acknowledged" },
		{ "its timer", { after = function() return { timer = nil }, false end }, "— clipboard restore timer refused: ", "no committed handle" },
		{ "its keystroke", { emit = answers_false }, "— synthetic paste keystroke refused: ", "false" },
		{ "its seal", { seal = answers_false }, "seal refused" },
	}) do
		helpers.it("names " .. case[1], function()
			with_sender(function(sender, world)
				world.hooks = case[2]
				helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
				assert_report(world, "clipboard", table.unpack(case, 3))
			end)
		end)
	end

	helpers.it("names a copy made during the snapshot", function()
		with_sender(function(sender, world)
			world.at_count_read(4, function() world.copy("new") end)
			sender.send("payload", CLIPBOARD)
			assert_report(world, "changed during")
		end)
	end)

	helpers.it("carries the error a step raised", function()
		for _, step in ipairs({ "after", "emit", "begin" }) do
			with_sender(function(sender, world)
				world.hooks[step] = function() error("native " .. step, 0) end
				helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
				assert_report(world, "native " .. step)
			end)
		end
	end)

	helpers.it("carries the error of a clipboard adapter that raised, and undoes the paste", function()
		with_sender(function(sender, world)
			local adapter = package.loaded["clipboard.adapters.clipboard"]
			local write = adapter.write_transient
			adapter.write_transient = function(...)
				write(...)
				error("adapter raised", 0)
			end
			helpers.assert_eq(sender.send("payload", CLIPBOARD), false)
			assert_report(world, "payload refused", "adapter raised")
			helpers.assert_eq({ world.content, world.borrowed() }, { Sender.ORIGINAL, false })
		end)
	end)
end)

--- Pastes a first text up to the moment its restore is due.
local function first_paste(sender, world)
	helpers.assert_eq(sender.send("first", CLIPBOARD), true)
	world.settle_paste("complete", {}, "dispatched")
end

helpers.describe("text sender reports: a paste refused by the one before", function()
	helpers.it("names the paste that is still being read", function()
		with_sender(function(sender, world)
			first_paste(sender, world)
			sender.send("second", CLIPBOARD)
			assert_report(world, "settling")
		end)
	end)

	helpers.it("names the timer that is not released", function()
		with_sender(function(sender, world)
			first_paste(sender, world)
			world.now = world.now + DELAY
			world.hooks.cancel_timer = answers_false
			sender.send("second", CLIPBOARD)
			assert_report(world, "— prior clipboard timer cleanup remains pending: ")
		end)
	end)

	helpers.it("names the copy that is still owed, and why", function()
		for _, case in ipairs({ { answers_false, "false" }, { function() error("native restore", 0) end, "false" } }) do
			with_sender(function(sender, world)
				first_paste(sender, world)
				world.hooks.restore = case[1]
				world.fire_timers(DELAY)
				sender.send("second", CLIPBOARD)
				assert_report(world, "— previous clipboard recovery remains pending: ", "restore returned " .. case[2])
			end)
		end
	end)

	helpers.it("holds that nobody knows whose copy it is after a restore that raised", function()
		with_sender(function(sender, world)
			first_paste(sender, world)
			local adapter = package.loaded["clipboard.adapters.clipboard"]
			local restore = adapter.restore
			adapter.restore = function() error("adapter raised", 0) end
			world.fire_timers(DELAY)
			sender.send("second", CLIPBOARD)
			assert_report(world, "recovery remains pending: ", "ownership was not captured")
			adapter.restore = restore
			helpers.assert_eq(sender.send("second", CLIPBOARD), false, "the write may have landed before it raised")
			world.copy("new")
			helpers.assert_eq(sender.send("second", CLIPBOARD), true, "the user's next copy settles it")
		end)
	end)

	helpers.it("names the timer that blocks the retry of a restore", function()
		with_sender(function(sender, world)
			first_paste(sender, world)
			world.now = world.now + DELAY
			world.hooks = { cancel_timer = answers_false, restore = answers_false, defer = answers_false }
			sender.send("second", CLIPBOARD)
			helpers.assert_true(world.logger.count("error", "could not be armed — prior restore timer cleanup") > 0)
		end)
	end)

	helpers.it("says that nobody can read whose copy it is, even without a reason", function()
		with_sender(function(sender, world)
			first_paste(sender, world)
			world.now = world.now + DELAY
			local adapter = package.loaded["clipboard.adapters.clipboard"]
			local count = adapter._change_count
			adapter._change_count = function() return nil end
			sender.send("second", CLIPBOARD)
			assert_report(world, "native clipboard ownership cannot be read")
			adapter._change_count = count
		end)
	end)
end)

helpers.describe("text sender reports: a paste refused by the one before, part 2", function()
	helpers.it("says that a payload whose owner was never known is one", function()
		with_sender(function(sender, world)
			world.hooks.write = function() world.hooks.count = function() return nil end; return true end
			sender.send("first", CLIPBOARD)
			world.hooks = {}
			world.fire_timers(DELAY)
			helpers.assert_eq(world.logger.count("error", "not captured"), 1)
		end)
	end)
end)

helpers.describe("text sender reports: refused keys", function()
	helpers.it("say that the synthetic input dispatched nothing", function()
		with_sender(function(sender, world)
			world.hooks = { type = answers_false, key = answers_false }
			sender.send("text")
			assert_report(world, "text could not be dispatched")
			sender.eraseChars(2)
			assert_report(world, "eraseChars(2)", "Backspace could not be dispatched")
			sender.pressKey("return")
			assert_report(world, "return", "keystroke could not be dispatched")
		end)
	end)
end)
