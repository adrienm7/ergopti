--- tests/unit/shortcuts/engine/screenshots/test_w4_screenshot_late_reports.lua

--- ==============================================================================
--- MODULE: Screenshot process reports that arrive out of order
--- DESCRIPTION:
--- What the screenshot owner answers, and what it still does, when a process
--- reports twice, reports after its handle was released, or settles another
--- process while being stopped.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.screenshots.screenshot_save_world")

local OWNER = "shortcut_bindings"

helpers.describe("what a screenshot completion answers to its process", function()
	helpers.it("accepts a completion once and refuses its repetition", function()
		World.run({}, function(subject, f)
			helpers.assert_eq(subject.capture({ "-i" }), true)
			f.write(f.tasks[1])
			helpers.assert_eq(f.tasks[1].deliver(0, "", ""), true)
			helpers.assert_eq(f.tasks[1].deliver(0, "", ""), false)
		end)
	end)

	helpers.it("accepts a completion that arrives inside the start of its process", function()
		World.run({}, function(subject, f)
			local answer
			f.scripts = { { start = function(record)
				f.write(record)
				answer = record.deliver(0, "", "")
				return true
			end } }
			helpers.assert_eq(subject.capture({ "-i" }), true)
			helpers.assert_eq(answer, true)
		end)
	end)

	helpers.it("ignores a completion that arrives while the settled capture file is removed", function()
		local world
		local opts = { remove = function(path)
			local task = world.tasks[1]
			if not task.late then
				task.late = true
				task.answer = task.deliver(0, "", "")
			end
			world.files[path] = nil
			return true
		end }
		World.run(opts, function(subject, f)
			world = f
			subject.capture({ "-i" })
			f.write(f.tasks[1])
			f.tasks[1].settle()
			helpers.assert_eq(f.tasks[1].answer, false)
			helpers.assert_eq(f.notices, {})
			helpers.assert_eq(subject.has_pending_screenshot_action(OWNER), false)
		end)
	end)
end)

helpers.describe("a pause and the processes it stops", function()
	helpers.it("leaves a released process alone, even when its handle then answers otherwise", function()
		World.run({}, function(subject, f)
			local queries, terminations = 0, 0
			f.scripts = { { construct = function()
				return {
					start = function() return true end,
					isSettled = function()
						queries = queries + 1
						return queries == 1
					end,
					onSettled = function()
						subject.pause_screenshot_actions(OWNER)
						return true
					end,
					terminate = function()
						terminations = terminations + 1
						return true
					end,
				}
			end } }
			helpers.assert_eq(subject.capture({ "-i" }), false)
			helpers.assert_eq(terminations, 0)
			helpers.assert_eq(subject.has_pending_screenshot_action(OWNER), false)
		end)
	end)

	helpers.it("answers false when one stop was refused, even if a later stop settled both", function()
		World.run({}, function(subject, f)
			local stops = 0
			local script = { terminate = function()
				stops = stops + 1
				if stops == 2 then
					f.tasks[1].settle()
					f.tasks[2].settle()
				end
				return true, "pending"
			end }
			f.scripts = { script, script }
			subject.capture({ "-i" })
			subject.capture({ "-i" })
			helpers.assert_eq(subject.pause_screenshot_actions(OWNER), false)
			helpers.assert_eq(subject.pause_screenshot_actions(OWNER), true)
		end)
	end)
end)

helpers.describe("the size read from a capture", function()
	helpers.it("answers a width and a height, both empty, for bytes that are no PNG", function()
		World.run({}, function(subject)
			local answers = table.pack(subject._png_size("not an image"))
			helpers.assert_eq(answers.n, 2)
			helpers.assert_eq(answers[1], nil)
			helpers.assert_eq(answers[2], nil)
		end)
	end)
end)
