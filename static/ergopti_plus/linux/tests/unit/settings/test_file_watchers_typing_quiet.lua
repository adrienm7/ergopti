--- tests/unit/settings/test_file_watchers_typing_quiet.lua

--- ==============================================================================
--- MODULE: File Watcher Stats Wait For A Quiet Keyboard
--- DESCRIPTION:
--- The selected personal file's identity is resolved again every second from
--- the daemon's tick, which shares its thread with the keyboard: with the
--- configuration folder on a network share each stat held the next key for a
--- round trip. The native backend is wrapped by a counter: while the keyboard
--- is busy the pump stats nothing, and the check resumes at the first quiet tick.
--- ==============================================================================

package.loaded["tests.support.settings.file_watchers_fixture"] = nil
local Fixture = require("tests.support.settings.file_watchers_fixture")
local helpers, native_ok, native_luv = Fixture.helpers, Fixture.native_ok, Fixture.native_luv

local STAT_CALLS = { fs_stat = true, fs_lstat = true, fs_scandir = true, fs_realpath = true, fs_statfs = true }

helpers.describe("file watchers: background stats wait for a quiet keyboard", function()
	if not native_ok then
		print("  [File watcher quiet-keyboard check not executed: native luv unavailable]")
		return
	end

	helpers.it("watchers-typing-quiet: the personal file is not stat'ed while keys arrive", function()
		local root = assert(native_luv.fs_mkdtemp("/var/tmp/eg-quiet-XXXXXX"))
		local path = root .. "/selected.toml"
		local file = assert(io.open(path, "w"))
		assert(file:write('[personal]\nvalue = "selected"\n')); assert(file:close())
		local state = { now = 0, quiet = false, stats = 0 }
		local backend = {}
		for key, value in pairs(native_luv) do
			if STAT_CALLS[key] then
				backend[key] = function(...) state.stats = state.stats + 1; return value(...) end
			else
				backend[key] = value
			end
		end
		local watcher = helpers.load_module_with_dependency("core.fs.engine.file_watchers", "luv", backend)
		local ok, failure = pcall(function()
			watcher.start({ personal_dir = path, hotstrings_dir = path, on_reload = function() end,
				now_ms = function() return state.now end,
				input_quiet = function() return state.quiet end })
			state.stats = 0
			for _ = 1, 40 do
				state.now = state.now + 250
				watcher.pump()
			end
			helpers.assert_eq(state.stats, 0, "stats over 10 s of typing")
			state.quiet = true
			state.now = state.now + 250
			watcher.pump()
			helpers.assert_true(state.stats >= 1, "the identity check resumes once the keyboard is quiet")
		end)
		watcher.stop()
		os.remove(path)
		native_luv.fs_rmdir(root)
		if not ok then error(failure, 0) end
	end)
end)
