--- tests/unit/apps/test_picker_chooser_mutation.lua

--- ==============================================================================
--- MODULE: Application Picker Chooser Mutation Guards
--- DESCRIPTION:
--- Chooser presentation, supersession, cleanup debt and exact diagnostics of
--- apps/engine/picker.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.menu.picker_mutation_fixture")

local with_picker = Fixture.with_picker
local messages = Fixture.messages
local build = Fixture.build
local add = Fixture.add
local finish = Fixture.finish


local function selection_cases()
	helpers.it("presents the discovered choices and adds the selection", function()
		with_picker(function(picker, world)
			local kept = { name = "k", appPath = "/k" }
			local apps = { kept, "legacy" }
			add(build(picker, world, apps, "Find it"))
			finish(world, 1, "/A/a.app")
			local chooser = world.choosers[1]
			helpers.assert_eq(chooser.calls[1], { "placeholder", "Find it" })
			helpers.assert_eq(chooser.calls[2][2][1].text, "a")
			helpers.assert_eq(chooser.calls[3], { "dark", false })
			helpers.assert_eq(chooser.calls[4], { "show" })
			helpers.assert_eq(chooser.deleted, 0)
			chooser.callback({ text = "a", appPath = "/A/a.app", bundleID = "id.a" })
			helpers.assert_eq(world.changes,
				{ { kept, "legacy", { name = "a", appPath = "/A/a.app", bundleID = "id.a" } } })
			helpers.assert_eq(chooser.deleted, 1)
			chooser.callback({ text = "b", appPath = "/b" })
			helpers.assert_eq(#world.changes, 1)
			helpers.assert_eq(chooser.deleted, 1)
			local debug_lines = messages(world, "debug")
			helpers.assert_eq(debug_lines[#debug_lines], "Ignoring stale application picker callback for request 1.")
			helpers.assert_eq(debug_lines[#debug_lines - 1], "Application chooser cleanup completed for completed request.")
		end)
	end)

	helpers.it("uses the default placeholder, numbers requests and supersedes the older one", function()
		with_picker(function(picker, world)
			local rows = build(picker, world, {})
			add(rows)
			add(rows)
			local debug_lines = messages(world, "debug")
			helpers.assert_eq(debug_lines[2], "Application picker request 1 started.")
			helpers.assert_eq(debug_lines[4], "Application picker request 2 superseded request 1.")
			finish(world, 1)
			helpers.assert_eq(world.choosers, {})
			finish(world, 2)
			helpers.assert_eq(world.choosers[1].calls[1], { "placeholder", "t:app_picker.search_placeholder" })
		end)
	end)

	helpers.it("changes nothing for a cancellation or an already excluded choice", function()
		with_picker(function(picker, world)
			local rows = build(picker, world, { { name = "a", appPath = "/A/a.app" } })
			add(rows)
			finish(world, 1, "/A/a.app")
			world.choosers[1].callback(nil)
			add(rows)
			world.choosers[2].callback({ text = "a", appPath = "/A/a.app" })
			helpers.assert_eq(world.changes, {})
			helpers.assert_eq(world.choosers[1].deleted, 1)
			helpers.assert_eq(world.choosers[2].deleted, 1)
			local joined = table.concat(messages(world, "debug"), "\n")
			joined = "\n" .. joined .. "\n"
			helpers.assert_true(joined:find("\nApplication picker request 1 cancelled.\n", 1, true) ~= nil)
			helpers.assert_true(joined:find(
				"\nApplication picker request 2 selected an already excluded application.\n", 1, true) ~= nil)
			helpers.assert_true(joined:find("\nApplication picker request 2 started.\n", 1, true) ~= nil,
				"a completed request is retired")
		end)
	end)

end

--- A selection that arrives late, fails, or answers during presentation.
local function selection_ownership_cases()
	helpers.it("releases the chooser before reporting a failing settings callback", function()
		with_picker(function(picker, world)
			local rows = picker.build_menu({}, function() error("settings broke") end)
			add(rows)
			finish(world, 1, "/A/a.app")
			local ok, err = pcall(world.choosers[1].callback, { text = "a", appPath = "/A/a.app" })
			helpers.assert_eq(ok, false)
			helpers.assert_true(err:find("settings broke", 1, true) ~= nil, err)
			helpers.assert_true(not err:find("^[^\n]*engine/picker%.lua:%d+:"), "the callback's error is rethrown as is: " .. err)
			helpers.assert_eq(world.choosers[1].deleted, 1)
		end)
	end)

	helpers.it("ignores a selection in a chooser whose request was superseded", function()
		with_picker(function(picker, world)
			local rows = build(picker, world, {})
			add(rows)
			finish(world, 1)
			world.now = 5000
			add(rows)
			world.choosers[1].callback({ text = "x", appPath = "/x" })
			helpers.assert_eq(world.changes, {})
			helpers.assert_eq(world.choosers[1].deleted, 0)
		end)
	end)

	helpers.it("retires the chooser before applying a selection", function()
		with_picker(function(picker, world)
			local rows
			rows = picker.build_menu({}, function() add(rows) end)
			add(rows)
			finish(world, 1)
			world.choosers[1].callback({ text = "a", appPath = "/a" })
			local joined = table.concat(messages(world, "debug"), "\n")
			helpers.assert_true(joined:find("Application picker request 2 started.", 1, true), joined)
			helpers.assert_true(not joined:find("for active owner", 1, true), joined)
			helpers.assert_eq(world.choosers[1].deleted, 1)
		end)
	end)

	helpers.it("deletes a chooser answered during its own presentation only once", function()
		with_picker(function(picker, world)
			world.on_show = function(chooser)
				chooser.callback(nil)
				return chooser
			end
			add(build(picker, world, {}))
			finish(world, 1)
			helpers.assert_eq(world.choosers[1].deleted, 1)
		end)
	end)
end

local function release_cases()
	helpers.it("frees a chooser once its retried deletion succeeds", function()
		with_picker(function(picker, world)
			local rows = build(picker, world, {})
			add(rows)
			finish(world, 1)
			world.on_delete = function() error("delete refused") end
			add(rows)
			world.on_delete = nil
			add(rows)
			local weak = setmetatable({ world.choosers[1] }, { __mode = "v" })
			world.choosers[1] = false
			world.lines = {}
			collectgarbage()
			collectgarbage()
			helpers.assert_eq(weak[1], nil, "a deleted chooser is released")
		end)
	end)

	helpers.it("never re-enters the deletion of a retained chooser", function()
		with_picker(function(picker, world)
			local rows = build(picker, world, {})
			add(rows)
			finish(world, 1)
			world.on_delete = function() error("delete refused") end
			add(rows)
			local deletes = 0
			world.on_delete = function()
				deletes = deletes + 1
				if deletes == 1 then add(rows) end
			end
			add(rows)
			helpers.assert_eq(deletes, 1)
		end)
	end)

	helpers.it("retires the request and its predecessor on a failed discovery", function()
		with_picker(function(picker, world)
			local rows = build(picker, world, {})
			add(rows)
			finish(world, 1, "/A/a.app")
			world.now = 5000
			add(rows)
			world.spawns[2].done(1, "")
			helpers.assert_eq(#world.choosers, 1)
			helpers.assert_eq(world.choosers[1].deleted, 1)
			local joined = "\n" .. table.concat(messages(world, "debug"), "\n") .. "\n"
			helpers.assert_true(joined:find("Application chooser cleanup completed for failed discovery predecessor.", 1, true))
			helpers.assert_true(joined:find(
				"\nApplication picker request 2 retired after discovery failure; no chooser presented.\n", 1, true))
			helpers.assert_true(not joined:find("superseded during cleanup", 1, true), joined)
			add(rows)
			helpers.assert_true(table.concat(messages(world, "debug"), "\n")
				:find("Application picker request 3 started.", 1, true), "a failed request is retired")
			world.choosers[1].callback({ text = "x", appPath = "/x" })
			helpers.assert_eq(world.changes, {})
		end)
	end)

	helpers.it("replaces the previous chooser before presenting the next", function()
		with_picker(function(picker, world)
			local rows = build(picker, world, {})
			add(rows)
			finish(world, 1)
			add(rows)
			helpers.assert_eq(world.choosers[1].deleted, 1)
			helpers.assert_eq(#world.choosers, 2)
			helpers.assert_eq(world.choosers[2].deleted, 0)
			local joined = table.concat(messages(world, "debug"), "\n")
			helpers.assert_true(joined:find("Application chooser cleanup completed for active owner.", 1, true))
		end)
	end)
end

local function refusal_cases()
	helpers.it("keeps the exact owner of a refused deletion and retries it", function()
		with_picker(function(picker, world)
			local rows = build(picker, world, {})
			add(rows)
			finish(world, 1)
			world.on_delete = function(chooser)
				if chooser == world.choosers[1] then error("delete refused") end
			end
			add(rows)
			helpers.assert_eq(#world.choosers, 1, "no successor beside an undeleted chooser")
			local errors = messages(world, "error")
			helpers.assert_true(errors[1]:find(
				"^Application chooser cleanup failed for active owner; exact owner retained: ") ~= nil, errors[1])
			helpers.assert_true(errors[1]:find("delete refused", 1, true) ~= nil, errors[1])
			helpers.assert_eq(errors[1]:sub(-1), ".")
			add(rows)
			helpers.assert_eq(#world.choosers, 1)
			helpers.assert_true(messages(world, "error")[2]:find("for retained owner;", 1, true) ~= nil)
			world.on_delete = nil
			add(rows)
			helpers.assert_eq(world.choosers[1].deleted, 3)
			helpers.assert_eq(#world.choosers, 2)
			add(rows)
			helpers.assert_eq(world.choosers[1].deleted, 3, "a deleted chooser is not deleted again")
		end)
	end)

	helpers.it("discards a chooser superseded during cleanup or construction", function()
		with_picker(function(picker, world)
			local rows = build(picker, world, {})
			add(rows)
			finish(world, 1)
			world.on_delete = function()
				world.on_delete = nil
				add(rows)
			end
			add(rows)
			local joined = "\n" .. table.concat(messages(world, "debug"), "\n") .. "\n"
			helpers.assert_true(joined:find("\nApplication picker request 2 was superseded during cleanup.\n", 1, true))
			helpers.assert_eq(#world.choosers, 1, "the superseded request builds no chooser")
		end)
		with_picker(function(picker, world)
			local rows = build(picker, world, {})
			local candidate = { deleted = 0, shown = 0, delete = function(self) self.deleted = self.deleted + 1 end }
			function candidate:placeholderText() return self end
			function candidate:choices() return self end
			function candidate:bgDark() return self end
			function candidate:show() self.shown = self.shown + 1; return self end
			world.construct = function()
				world.construct = nil
				add(rows)
				return candidate
			end
			add(rows)
			finish(world, 1)
			helpers.assert_eq(candidate.deleted, 1)
			helpers.assert_eq(candidate.shown, 0)
			local joined = "\n" .. table.concat(messages(world, "debug"), "\n") .. "\n"
			helpers.assert_true(joined:find("Application chooser cleanup completed for stale candidate.", 1, true))
			helpers.assert_true(joined:find("\nDiscarded stale application picker candidate for request 1.\n", 1, true))
		end)
	end)
end

local function presentation_cases()
	helpers.it("logs a chooser that cannot be built", function()
		for _, mode in ipairs({ "raise", "nil", "false" }) do
			with_picker(function(picker, world)
				world.construct = function()
					if mode == "raise" then error("no chooser") end
					if mode == "false" then return false end
					return nil
				end
				add(build(picker, world, {}))
				finish(world, 1)
				local errors = messages(world, "error")
				helpers.assert_eq(#errors, 1)
				helpers.assert_true(errors[1]:find("^Application chooser construction failed: ") ~= nil, errors[1])
				helpers.assert_true(errors[1]:find(mode == "raise" and "no chooser" or mode, 1, true) ~= nil, errors[1])
				helpers.assert_eq(errors[1]:sub(-1), ".")
			end)
		end
	end)

	helpers.it("deletes a chooser that does not present", function()
		for _, mode in ipairs({ "raise", "other" }) do
			with_picker(function(picker, world)
				world.on_show = function()
					if mode == "raise" then error("show refused") end
					return {}
				end
				add(build(picker, world, {}))
				finish(world, 1)
				local errors = messages(world, "error")
				helpers.assert_true(errors[1]:find("^Application chooser presentation failed: ") ~= nil, errors[1])
				helpers.assert_eq(errors[1]:sub(-1), ".")
				helpers.assert_eq(world.choosers[1].deleted, 1)
			end)
		end
	end)

	helpers.it("deletes a chooser superseded while it was shown", function()
		with_picker(function(picker, world)
			local rows = build(picker, world, {})
			world.on_show = function(chooser)
				world.on_show = nil
				add(rows)
				return chooser
			end
			add(rows)
			finish(world, 1)
			helpers.assert_eq(world.choosers[1].deleted, 1)
			local joined = "\n" .. table.concat(messages(world, "debug"), "\n") .. "\n"
			helpers.assert_true(joined:find(
				"\nApplication picker request 1 was superseded during presentation.\n", 1, true))
			helpers.assert_true(joined:find("Application chooser cleanup completed for superseded candidate.", 1, true))
			helpers.assert_eq(messages(world, "error"), {})
		end)
	end)
end

helpers.describe("picker chooser", function()
	selection_cases()
	selection_ownership_cases()
	release_cases()
	refusal_cases()
	presentation_cases()
end)
