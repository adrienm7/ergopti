--- tests/unit/shortcuts/engine/screenshots/test_screenshot_process_ownership.lua

--- ==============================================================================
--- MODULE: Screenshot process and file ownership
--- DESCRIPTION:
--- How the screenshot owner holds each process and temporary file: native
--- answers that refuse, raise or arrive early, pauses raised from inside a
--- native call, and what stays pending until the cleanup is proven.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.screenshots.screenshot_save_world")

local OWNER = "shortcut_bindings"

--- Asserts whether the default parent still owns an operation.
local function pending(subject, expected, label)
	helpers.assert_eq(subject.has_pending_screenshot_action(), expected, label)
end

helpers.describe("screenshot process ownership", function()
	helpers.it("releases a process that settles without a completion", function()
		World.run({}, function(subject, f)
			subject.save({ "-i" }, "region")
			f.tasks[1].settle()
			pending(subject, false)
			helpers.assert_eq(f.tasks[1].registrations, 1)
		end)
	end)

	helpers.it("releases a start that settled at once, with or without a completion", function()
		World.run({}, function(subject, f)
			f.scripts = { { start = function(record) record.settle() return true end } }
			helpers.assert_eq(subject.save({ "-i" }, "region"), true)
			pending(subject, false)
		end)
		World.run({}, function(subject, f)
			f.scripts = { { start = function(record) record.settle() return false end } }
			helpers.assert_eq(subject.save({ "-i" }, "region"), false)
			pending(subject, false)
			helpers.assert_eq(f.tasks[1].terminations, 0)
		end)
	end)

	helpers.it("uses the first completion delivered during start", function()
		World.run({}, function(subject, f)
			f.scripts = { { start = function(record)
				record.deliver(0, "", "")
				record.deliver(1, "", "")
				return true
			end } }
			helpers.assert_eq(subject.save({ "-i" }, "region"), true)
			helpers.assert_eq(#f.tasks, 2, "the folder was created, so the capture runs")
			helpers.assert_eq(#f.notices, 0)
		end)
	end)

	helpers.it("holds a refused start until its process settles", function()
		World.run({}, function(subject, f)
			f.scripts = { { start = function() return false end } }
			helpers.assert_eq(subject.save({ "-i" }, "region"), false)
			helpers.assert_contains(f.log("error"), "Screenshot directory start failed: false.")
			helpers.assert_contains(f.log("error"),
				"Screenshot directory cleanup remains pending: true (pending).")
			pending(subject, true)
			helpers.assert_eq(subject.save({ "-i" }, "region"), false, "no successor while it is held")
			helpers.assert_eq(#f.tasks, 1)
			f.tasks[1].settle()
			pending(subject, false)
			helpers.assert_eq(subject.save({ "-i" }, "region"), true)
		end)
	end)
end)

helpers.describe("screenshot process ownership, part 2", function()
	helpers.it("retries a refused settlement observer and logs it", function()
		World.run({}, function(subject, f)
			f.scripts = { { observe = function() return false end } }
			subject.save({ "-i" }, "region")
			helpers.assert_contains(f.log("error"),
				"Screenshot directory settlement observer failed: false.")
			helpers.assert_eq(subject.pause_screenshot_actions(OWNER), false)
			helpers.assert_eq(f.tasks[1].registrations, 2)
		end)
		World.run({}, function(subject, f)
			f.scripts = { { observe = function() error("observer broke") end } }
			subject.save({ "-i" }, "region")
			helpers.assert_contains(f.log("error"), "observer broke")
		end)
		World.run({}, function(subject, f)
			subject.save({ "-i" }, "region")
			helpers.assert_eq(subject.pause_screenshot_actions(OWNER), false)
			helpers.assert_eq(f.tasks[1].registrations, 1, "one observer per process")
			helpers.assert_eq(f.log("error"):find("observer failed", 1, true), nil)
		end)
	end)

	helpers.it("settles on pause without signaling a process that already exited", function()
		World.run({}, function(subject, f)
			subject.save({ "-i" }, "region")
			f.tasks[1].settled = true
			helpers.assert_eq(subject.pause_screenshot_actions(OWNER), true)
			helpers.assert_eq(f.tasks[1].terminations, 0)
			pending(subject, false)
		end)
		World.run({}, function(subject, f)
			f.scripts = { { terminate = function(record) record.settled = true return true, "settled" end } }
			subject.save({ "-i" }, "region")
			helpers.assert_eq(subject.pause_screenshot_actions(OWNER), true)
			helpers.assert_eq(f.log("error"), "")
			pending(subject, false)
		end)
	end)

	helpers.it("keeps a pause pending while termination is refused or raises", function()
		local cases = {
			{ terminate = function() return false, "refused" end, log = "pending: false (refused)." },
			{ terminate = function() error("signal broke") end, log = "signal broke" },
		}
		for _, case in ipairs(cases) do
			World.run({}, function(subject, f)
				f.scripts = { { terminate = case.terminate } }
				subject.save({ "-i" }, "region")
				helpers.assert_eq(subject.pause_screenshot_actions(OWNER), false, case.log)
				helpers.assert_contains(f.log("error"), case.log)
				helpers.assert_eq(subject.resume_screenshot_actions(OWNER), false)
				f.tasks[1].settle()
				helpers.assert_eq(subject.resume_screenshot_actions(OWNER), true)
			end)
		end
	end)
end)

helpers.describe("screenshot process ownership, part 3", function()
	helpers.it("rejects a process owner missing any method", function()
		for _, missing in ipairs({ "start", "terminate", "isSettled", "onSettled", "everything", "raise" }) do
			World.run({}, function(subject, f)
				f.scripts = { { construct = function(record)
					if missing == "raise" then error("spawn broke") end
					if missing == "everything" then return nil end
					record.handle[missing] = nil
					return record.handle
				end } }
				helpers.assert_eq(subject.save({ "-i" }, "region"), false, missing)
				helpers.assert_contains(f.log("error"), "Screenshot directory construction failed: ")
				if missing == "everything" then
					helpers.assert_contains(f.log("error"), "no task owner")
				end
				pending(subject, false, missing)
				helpers.assert_eq(f.tasks[1].started, 0, missing)
			end)
		end
	end)
end)

helpers.describe("screenshot pause from inside a native call", function()
	helpers.it("never starts a process paused during its construction", function()
		World.run({}, function(subject, f)
			f.scripts = { { construct = function(record)
				helpers.assert_eq(subject.pause_screenshot_actions(OWNER), false)
				return record.handle
			end } }
			helpers.assert_eq(subject.save({ "-i" }, "region"), false)
			helpers.assert_eq(f.tasks[1].started, 0)
			helpers.assert_eq(f.tasks[1].terminations, 1)
			f.tasks[1].settle()
			pending(subject, false)
		end)
	end)

	helpers.it("terminates again after a start that a pause interrupted", function()
		World.run({}, function(subject, f)
			f.scripts = { {
				start = function()
					subject.pause_screenshot_actions(OWNER)
					return true
				end,
				terminate = function(record)
					if record.terminations == 1 then return false, "refused" end
					record.settled = true
					return true, "settled"
				end,
			} }
			helpers.assert_eq(subject.save({ "-i" }, "region"), false)
			helpers.assert_eq(f.tasks[1].terminations, 2)
			pending(subject, false)
		end)
	end)

	helpers.it("stays silent about a start that fails after a pause", function()
		World.run({}, function(subject, f)
			f.scripts = { { start = function(record)
				subject.pause_screenshot_actions(OWNER)
				record.settle()
				return false
			end } }
			helpers.assert_eq(subject.save({ "-i" }, "region"), false)
			helpers.assert_eq(#f.notices, 0)
			helpers.assert_eq(f.log("error"):find("start failed", 1, true), nil)
		end)
	end)

	helpers.it("does not spawn the next process after a pause between the two", function()
		for _, action in ipairs({ "save", "capture" }) do
			local opts = {}
			World.run(opts, function(subject, f)
				opts.change_count = function() subject.pause_screenshot_actions(OWNER) return 1 end
				if action == "save" then
					subject.save({ "-i" }, "region")
					f.tasks[1].finish(0, "", "")
					helpers.assert_eq(#f.tasks, 1, action)
				else
					helpers.assert_eq(subject.capture({ "-i" }), false)
					helpers.assert_eq(#f.tasks, 0, action)
				end
				pending(subject, false, action)
			end)
		end
	end)
end)

helpers.describe("screenshot pause from inside a native call, part 2", function()
	helpers.it("waits for the outer callback before terminating a follow-up process", function()
		World.run({}, function(subject, f)
			local seen
			subject.capture_image({ "-i" }, OWNER, 10, function() end)
			f.write(f.tasks[1], World.png(400, 40))
			f.scripts = { { start = function(record)
				subject.pause_screenshot_actions(OWNER)
				seen = record.terminations
				return true
			end } }
			f.tasks[1].finish(0, "", "")
			helpers.assert_eq(seen, 0, "nothing is signaled while the capture callback is on the stack")
			helpers.assert_eq(f.tasks[2].terminations, 1)
		end)
	end)

	helpers.it("owns nothing for a request paused while the permission was read", function()
		for _, action in ipairs({ "save", "capture", "reading" }) do
			local opts = {}
			World.run(opts, function(subject, f)
				opts.permission = function() subject.pause_screenshot_actions(OWNER) return true end
				local accepted
				if action == "save" then accepted = subject.save({ "-i" }, "region")
				elseif action == "capture" then accepted = subject.capture({ "-i" })
				else accepted = subject.capture_image({ "-i" }, OWNER, 10, function() end) end
				helpers.assert_eq(accepted, false, action)
				helpers.assert_eq(#f.tasks, 0, action)
				helpers.assert_eq(#f.temps, 0, action)
				pending(subject, false, action)
			end)
		end
	end)

	helpers.it("announces nothing once paused during the clipboard write", function()
		local opts = {}
		World.run(opts, function(subject, f)
			opts.copy = function() subject.pause_screenshot_actions(OWNER) return true end
			subject.capture({ "-i" })
			f.write(f.tasks[1])
			f.tasks[1].finish(0, "", "")
			helpers.assert_eq(#f.notices, 0)
			pending(subject, false)
		end)
	end)
end)

--- Completes one copy whose temporary file meets the given removal.
local function copy_with_removal(opts, scenario)
	World.run(opts, function(subject, f)
		subject.capture({ "-i" })
		f.write(f.tasks[1])
		f.tasks[1].finish(0, "", "")
		scenario(subject, f)
	end)
end

helpers.describe("screenshot temporary file ownership", function()

	helpers.it("accepts a refused removal only when the file is proven absent", function()
		copy_with_removal({ remove = function() return false, "No such file" end,
			classify = function() return nil, "absent" end }, function(subject, f)
				f.opts.classify = nil
				pending(subject, false)
			end)
		local cases = {
			{ remove = function() return false, "Permission denied" end, detail = "Permission denied" },
			{ remove = function() return false end, detail = "false" },
			{ remove = function() error("unlink broke") end, detail = "unlink broke" },
		}
		for _, case in ipairs(cases) do
			copy_with_removal({ remove = case.remove }, function(subject, f)
				pending(subject, true, case.detail)
				helpers.assert_contains(f.log("error"), "Screenshot capture file '" .. f.temps[1]
					.. "' could not be removed: ")
				helpers.assert_contains(f.log("error"), case.detail)
				helpers.assert_eq(subject.pause_screenshot_actions(OWNER), false)
				f.opts.remove = nil
				helpers.assert_eq(subject.resume_screenshot_actions(OWNER), true)
				pending(subject, false)
			end)
		end
	end)

	helpers.it("frees the parent at once when the refused removal finds no file", function()
		World.run({ remove = function() return false, "No such file" end }, function(subject, f)
			subject.capture({ "-i" })
			f.write(f.tasks[1])
			f.opts.copy = function() f.files = {} return true end
			-- The completion alone: no later settlement gets a second chance to clean up.
			f.tasks[1].deliver(0, "", "")
			pending(subject, false)
		end)
	end)

	helpers.it("admits no successor while a file is being removed", function()
		local opts = {}
		World.run(opts, function(subject, f)
			local admitted
			opts.remove = function()
				admitted = subject.capture({ "-i" })
				return true
			end
			subject.capture({ "-i" })
			f.write(f.tasks[1])
			f.tasks[1].finish(0, "", "")
			helpers.assert_eq(admitted, false)
		end)
	end)

	helpers.it("lets a logging failure surface and keeps the file retriable", function()
		copy_with_removal({ remove = function() return false, "Permission denied" end },
			function(subject, f)
				f.on_log = function(level) if level == "error" then error("log sink broke") end end
				local ok, err = pcall(subject.pause_screenshot_actions, OWNER)
				helpers.assert_eq(ok, false)
				local first_line = tostring(err):match("^[^\n]*")
				helpers.assert_contains(first_line, "log sink broke")
				helpers.assert_eq(first_line:find("screenshot_save", 1, true), nil,
					"the original failure is re-raised as it was")
				f.on_log, f.opts.remove = nil, nil
				helpers.assert_eq(subject.pause_screenshot_actions(OWNER), true)
			end)
	end)
end)

helpers.describe("screenshot pause claims", function()
	helpers.it("refuses a parent that is not a name", function()
		World.run({}, function(subject)
			for _, parent in ipairs({ "", 5, false }) do
				helpers.assert_eq(subject.pause_screenshot_actions(parent), false, tostring(parent))
				helpers.assert_eq(subject.resume_screenshot_actions(parent), false, tostring(parent))
				helpers.assert_eq(subject.has_screenshot_pause_claim(parent), false, tostring(parent))
			end
			helpers.assert_eq(subject.has_screenshot_pause_claim(5), false)
			helpers.assert_eq(subject.save({ "-i" }, "region"), true)
		end)
	end)

	helpers.it("files an unnamed parent under the shortcuts owner", function()
		World.run({}, function(subject, f)
			subject.pause_screenshot_actions(OWNER)
			helpers.assert_eq(subject.save({ "-i" }, "region", ""), false)
			helpers.assert_eq(subject.capture({ "-i" }, 7), false)
			helpers.assert_eq(#f.tasks, 0)
			helpers.assert_eq(subject.is_screenshot_actions_paused(""), true)
		end)
	end)

	helpers.it("pauses one parent while another keeps its operation", function()
		World.run({}, function(subject, f)
			subject.save({ "-i" }, "region")
			helpers.assert_eq(subject.pause_screenshot_actions("gestures"), true)
			helpers.assert_eq(subject.has_screenshot_pause_claim("gestures"), true)
			helpers.assert_eq(f.tasks[1].terminations, 0)
			helpers.assert_eq(subject.save({ "-i" }, "region", "gestures"), false)
			helpers.assert_eq(#f.notices, 0)
			helpers.assert_eq(subject.save("-i", "region", "gestures"), false)
			helpers.assert_eq(#f.notices, 0, "a paused parent is refused before any check")
			helpers.assert_eq(subject.capture("-i", "gestures"), false)
			helpers.assert_eq(#f.notices, 0)
			helpers.assert_eq(subject.resume_screenshot_actions("gestures"), true)
			helpers.assert_eq(subject.has_screenshot_pause_claim("gestures"), false)
		end)
	end)
end)
