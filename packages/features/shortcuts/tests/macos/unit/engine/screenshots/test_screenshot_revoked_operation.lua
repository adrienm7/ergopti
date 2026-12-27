--- tests/unit/shortcuts/engine/screenshots/test_screenshot_revoked_operation.lua

--- ==============================================================================
--- MODULE: Screenshot operations that lost their authority
--- DESCRIPTION:
--- What the screenshot owner answers and still does once an operation was
--- revoked without or within a pause: a temporary file that stays, a pause that
--- arrives inside a start, and a follow-up asked for from inside an answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.screenshots.screenshot_save_world")

local OWNER = "shortcut_bindings"

helpers.describe("a screenshot whose authority was revoked", function()
	for _, case in ipairs({
		{ name = "completes inside its start", start = function(record) record.deliver(0, "", "") return true end },
		{ name = "also settles inside its start", start = function(record) record.settle() return true end },
	}) do
		helpers.it("answers false when its file stays and the process " .. case.name, function()
			World.run({ remove = function() return false, "Permission denied" end }, function(subject, f)
				f.scripts = { { start = function(record)
					f.write(record)
					return case.start(record)
				end } }
				helpers.assert_eq(subject.capture({ "-i" }), false)
				helpers.assert_contains(f.log("error"), "could not be removed: Permission denied")
			end)
		end)
	end

	helpers.it("reads no pasteboard for a completion that a pause inside its start overtook", function()
		local reads = 0
		World.run({ change_count = function() reads = reads + 1 return 1 end }, function(subject, f)
			f.scripts = { { start = function(record)
				record.deliver(0, "", "")
				subject.pause_screenshot_actions(OWNER)
				return true
			end } }
			helpers.assert_eq(subject.save({ "-i" }, "region"), false)
			helpers.assert_eq(reads, 0)
			helpers.assert_eq(#f.tasks, 1)
		end)
	end)

	helpers.it("accepts a new reading asked from inside the answer of a downscale that never ran", function()
		World.run({}, function(subject, f)
			local follow_up
			subject.capture_image({ "-i" }, OWNER, 10, function()
				follow_up = subject.capture_image({ "-i" }, OWNER, 10, function() end)
			end)
			f.write(f.tasks[1], World.png(400, 40))
			f.scripts = { { start = function(record) record.settle() return false end } }
			f.tasks[1].finish(0, "", "")
			helpers.assert_eq(follow_up, true)
		end)
	end)

	helpers.it("answers once when a downscale that refused to start reports from inside the answer", function()
		World.run({}, function(subject, f)
			local answers = 0
			subject.capture_image({ "-i" }, OWNER, 10, function()
				answers = answers + 1
				if answers == 1 then f.tasks[2].deliver(0, "", "") end
			end)
			f.write(f.tasks[1], World.png(400, 40))
			f.scripts = { { start = function(record) record.settle() return false end } }
			f.tasks[1].finish(0, "", "")
			helpers.assert_eq(answers, 1)
		end)
	end)
end)

helpers.describe("screenshot parent names", function()
	helpers.it("keeps one claim for each name it was given", function()
		World.run({}, function(subject)
			for _, parent in ipairs({ "gestures", "mutated", "tap hold" }) do
				helpers.assert_eq(subject.has_screenshot_pause_claim(parent), false, parent)
				subject.pause_screenshot_actions(parent)
				helpers.assert_eq(subject.has_screenshot_pause_claim(parent), true, parent)
			end
		end)
	end)
end)
