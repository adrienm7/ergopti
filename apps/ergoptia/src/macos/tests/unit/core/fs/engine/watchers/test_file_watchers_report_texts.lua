--- tests/unit/core/fs/engine/watchers/test_file_watchers_report_texts.lua

--- ==============================================================================
--- MODULE: File Watchers Report Texts
--- DESCRIPTION:
--- Pins which watcher, timer or path each refusal of the reload watchers names in
--- the log, and how many files a reported change counts.
---
--- WHY:
--- Up to six native watchers start one after the other. A line that says one
--- refused without saying which sends the reader through every folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.file_watcher_reload_world")

local MODULE = "core.fs.engine.file_watchers"
local FULL = {
	hotstrings_dir = "/fake/hot", personal_hotstrings_dir = "/me/hot", personal_info_path = "/info/me.toml",
	config_source = { path = "/cfg/config.toml", on_change = function() end }, base_dir = World.BASE,
	shared_source_dir = "/clone/_shared",
}
-- In the order they are acquired.
local LABELS = { "Hotstrings directory watcher", "Personal hotstrings watcher", "Personal-info configuration watcher",
	"Config source watcher", "Project source watcher", "Shared source watcher" }

--- The texts logged since the last look, at one level.
local function texts(world, level)
	local list = {}
	for _, entry in ipairs(world.logs) do if entry.level == level then list[#list + 1] = entry.text end end
	world.logs = {}
	return list
end

--- Starts every watcher again, `refuse` answering for the nth one built.
local function start_again(nth, refuse)
	local built = 0
	local make = hs.pathwatcher.new
	hs.pathwatcher.new = function(...)
		built = built + 1
		if built == nth then return refuse(...) end
		return make(...)
	end
	local started = require(MODULE).start(FULL)
	hs.pathwatcher.new = make
	return started
end

helpers.describe("file watchers: the watcher a refusal names", function()
	for index, label in ipairs(LABELS) do
		helpers.it("is the " .. label, function()
			World.with_world(function(world)
				helpers.assert_eq(start_again(index, function()
					return { start = function() return nil end, stop = function() return false end }
				end), false)
				helpers.assert_eq(texts(world, "error"), {
					label .. " activation did not commit exact ownership: nil.",
					"File watcher stop failed; exact capability retained for retry: false",
					"File-watcher startup rollback remains incomplete and retryable.",
				})
			end)
		end)
	end

	helpers.it("is told apart from a constructor that raises or gives nothing", function()
		World.with_world(function(world)
			start_again(1, function() return nil end)
			helpers.assert_eq(texts(world, "error"), { LABELS[1] .. " construction did not commit: malformed watcher." })
			start_again(2, function() error("no FSEvents", 0) end)
			helpers.assert_contains(texts(world, "warn")[1], LABELS[2] .. " is unavailable and was skipped: no FSEvents")
		end)
	end)
end)

helpers.describe("file watchers: the timer and the path a refusal names", function()
	helpers.it("tells a replaced timer from the pending one, and why none was armed", function()
		World.with_world(function(world)
			World.edit(world, World.BOOT + 10)
			world.timers[1].stop_result = false
			World.edit(world, World.BOOT + 11)
			local retained = " stop failed; exact capability retained for retry: false"
			helpers.assert_eq(texts(world, "error"), { "Superseded file-watcher debounce timer" .. retained })
			world.timers[2].stop_result = false
			world.owner:stop()
			helpers.assert_eq(texts(world, "error"), { "File-watcher debounce timer" .. retained,
				"Superseded file-watcher debounce timer" .. retained })
		end)
		for _, case in ipairs({ { function() return nil end, "timer unavailable" },
			{ function() error("no run loop", 0) end, "no run loop" } }) do
			World.with_world(function(world)
				hs.timer.doAfter = case[1]
				World.edit(world, World.BOOT + 10)
				helpers.assert_eq(texts(world, "error"), { "Could not arm file-watcher debounce timer: " .. case[2] })
			end)
		end
	end)

	helpers.it("counts the files of a change beside the first one", function()
		World.with_world(function(world)
			for count, line in pairs({ [1] = "file1.lua (+0 more)", [3] = "file1.lua (+2 more)" }) do
				World.edit(world, World.BOOT + 10, World.files(count))
				helpers.assert_eq(texts(world, "debug")[1], "Lua file change detected: " .. World.BASE .. line)
			end
		end)
	end)

	helpers.it("names a path whose identity could not be proven, and why", function()
		World.with_world(function(world)
			local answers = {
				{ function() return "" end, "native resolution refused" },
				{ function() error("denied", 0) end, "denied" },
			}
			for _, case in ipairs(answers) do
				hs.fs.pathToAbsolute = case[1]
				require(MODULE).start({ hotstrings_dir = "/fake/hot", base_dir = World.BASE, self_written_files = { "/x/a.toml" } })
				helpers.assert_eq(texts(world, "warn")[1],
					"File-watcher path identity is unproved for '/x/a.toml': " .. case[2] .. ".")
			end
			hs.fs.pathToAbsolute = function(path) if path == "/" then return "/" end return nil end
			local FileSystem = require("core.fs.adapters.file_system")
			local status = FileSystem.path_status
			for _, case in ipairs({ { "present", nil, "existing path did not resolve" }, { "error", "lstat refused", "lstat refused" } }) do
				FileSystem.path_status = function() return case[1], case[2] end
				require(MODULE).start({ hotstrings_dir = "/fake/hot", base_dir = World.BASE, self_written_files = { "/a.toml" } })
				helpers.assert_eq(texts(world, "warn")[1],
					"File-watcher path identity is unproved for '/a.toml': " .. case[3] .. ".")
			end
			FileSystem.path_status = status
		end)
	end)
end)

return true
