--- tests/unit/metrics/engine/privacy/test_left_files.lua

--- ==============================================================================
--- MODULE: Files A Killed Daemon Left (Linux)
--- DESCRIPTION:
--- A daemon killed during a job leaves the staging file it was writing, or the
--- work folder of a statistics copy, with what the user typed in it. They go at
--- the next start, when the history is purged and when the metrics are turned
--- off; a copy still under way is kept. A real collector runs over a real store.
--- ==============================================================================

local helpers = require("tests.helpers")
local Home = require("tests.support.metrics.home_fixture")
local Native = require("tests.support.metrics.native_fixture")
local Purge = require("tests.support.metrics.purge_run")

--- Writes a file holding typed words, its folders made.
--- @param path string
local function leave(path)
	local folder = assert(path:match("^(.*)/[^/]+$"))
	assert(os.execute("mkdir -p '" .. folder .. "'"))
	local handle = assert(io.open(path, "wb"))
	handle:write("typed words")
	assert(handle:close())
end

--- @param path string
--- @return boolean present
local function present(path)
	local handle = io.open(path, "rb")
	if handle then handle:close() end
	return handle ~= nil
end

--- Every temporary file a killed job can leave after a start.
--- @return table files Array of paths that must not survive.
--- @return string live The work folder's file of a copy under way.
local function leave_all()
	local paths = require("settings.engine.paths")
	local views = require("metrics.engine.view.studio_ngrams")
	local files = {
		require("metrics.engine.apps.category_file").path() .. ".tmp",
		views.snapshot_path(Home.path("metrics.sqlite")) .. ".tmp",
		-- A dead process, then a folder an earlier version named without an owner
		paths.cache("transfer-999999999-1-0011/files.tar"),
		paths.cache("transfer-0123456789abcdef/password"),
	}
	local own = require("metrics.engine.left_files").work_folder_name("00ff")
	local live = paths.cache(own .. "/payload")
	for _, path in ipairs(files) do leave(path) end
	leave(live)
	return files, live
end

--- @param files table
--- @return table left The files still there.
local function still_there(files)
	local left = {}
	for _, path in ipairs(files) do
		if present(path) then left[#left + 1] = path end
	end
	return left
end

--- Starts a collector over a fresh store, its ledger held back so that nothing
--- but the clean-up touches the ledger's folder.
--- @param collector table
local function start(collector)
	assert(collector.init(Home.options({ sqlite_path = Home.path("metrics.sqlite"),
		metrics_dir = Home.path("metrics"), defer = function() end })))
end

--- @param body function(collector)
local function scenario(body)
	Native.with(function(collector)
		Home.fresh_db()
		os.execute("rm -rf '" .. require("settings.engine.paths").cache() .. "' '" .. Home.path("metrics") .. "'")
		start(collector)
		require("tests.support.metrics.consent_fixture").enable(collector)
		body(collector)
	end)
end

helpers.describe("files a killed daemon left (Linux)", function()

	Home.it("are removed at the next start, a copy under way kept (left-files-start)", function()
		scenario(function(collector)
			-- One start with the ledger running gives this computer its folder
			assert(collector.init(Home.options({ sqlite_path = Home.path("metrics.sqlite"),
				metrics_dir = Home.path("metrics") })))
			local listed = io.popen("ls '" .. Home.path("metrics/by_device") .. "'")
			local device = assert(listed:read("*l"), "the ledger made no device folder")
			listed:close()
			local files, live = leave_all()
			files[#files + 1] = Home.path("metrics/by_device/" .. device .. "/data.sql.rebuild")
			leave(files[#files])
			start(collector)
			helpers.assert_eq(still_there(files), {})
			helpers.assert_true(present(live), "the folder of this process is a copy under way")
		end)
	end)

	Home.it("are removed when the history is purged (left-files-purge)", function()
		scenario(function(collector)
			local files = leave_all()
			helpers.assert_eq(Purge.run(collector).success, true)
			helpers.assert_eq(still_there(files), {})
		end)
	end)

	Home.it("are removed when the metrics are turned off (left-files-off)", function()
		scenario(function(collector)
			local files = leave_all()
			helpers.assert_true(collector.set_enabled(false))
			helpers.assert_eq(still_there(files), {})
			helpers.assert_true(collector.set_enabled(true))
			files = leave_all()
			local candidate = collector.configuration_snapshot()
			candidate.enabled = false
			helpers.assert_true(collector.apply_configuration(candidate))
			helpers.assert_eq(still_there(files), {}, "through the configuration scope too")
		end)
	end)

	Home.it("report a recorded purge when one cannot be removed (left-files-refused)", function()
		scenario(function(collector)
			local staged = require("metrics.engine.apps.category_file").path() .. ".tmp"
			leave(staged .. "/held")
			local reply = Purge.run(collector)
			assert(os.execute("rm -rf '" .. staged .. "'"))
			helpers.assert_eq({ reply.success, reply.recorded }, { false, true })
		end)
	end)

end)
