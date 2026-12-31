--- tests/unit/diagnostics/engine/test_hs274_helper_environment.lua

--- ==============================================================================
--- MODULE: HS-274 Helper Environment Fixture Tests
--- DESCRIPTION:
--- The fixture a hosted Mac runs inside Hammerspoon to prove that only the
--- helper's own identity reaches a child. Its published receipt is the verdict:
--- every unexpected answer must be written there as an error.
--- ==============================================================================

local helpers = require("tests.helpers")
local RepoRoot = require("core.text.engine.repo_root")

local DRIVER = helpers.driver_root():gsub("[/\\]+$", "")
local FIXTURE = helpers.driver_root() .. RepoRoot.id_from_tree("tools", "diagnostics/hs274/target/hs274-helper-environment.lua")
local CONFIG_PATH = assert(FIXTURE:match("^(.+)/[^/]+$")) .. "/helper-environment-config.json"
local RUNNER = "core.process.adapters.shell_runner"
local LOGGER = "core.logger.engine.logger"
local OWNER = "hs274_helper_environment"
local SENTINEL = "./hs274-sentinel/?.lua"
local STATUS_ARGUMENT = "--remap-guardian-status"

local function new_config()
	return {
		repo = RepoRoot.above(DRIVER, "ergoptia.macos"),
		helper = "/private/helper",
		result = "/private/result.json",
		wrong_inode = "1002",
		environment = {
			ERGOPTI_LAUNCHER_EXECUTABLE = "/private/helper",
			ERGOPTI_LAUNCHER_DEVICE = "7",
			ERGOPTI_LAUNCHER_INODE = "1001",
		},
	}
end

--- A task runner that records each spawn and lets the test deliver its exit.
local function runner_double(case, run)
	return {
		spawn = function(executable, arguments, on_done, on_chunk, environment)
			local task = { executable = executable, arguments = arguments, done = on_done,
				chunk = on_chunk, environment = environment }
			run.spawned[#run.spawned + 1] = task
			local index = #run.spawned
			function task.start()
				task.started = true
				if case.refused_start == index then return false end
				-- The production adapter refuses a child that would inherit the logger credential.
				if environment and environment.ERGOPTI_LOG_TOKEN then return case.token_admitted == true end
				return true
			end
			return task
		end,
	}
end

local function copy(value)
	local result = {}
	for key, item in pairs(value) do result[key] = item end
	return result
end

--- Loads the fixture as Hammerspoon would, then hands it to the test while every
--- double is still installed. All global state is restored afterwards.
local function with_fixture(case, body)
	local run = { spawned = {}, published = {}, config = new_config() }
	local saved = { hs = rawget(_G, "hs"), owner = rawget(_G, OWNER), getenv = os.getenv,
		path = package.path, runner = package.loaded[RUNNER], logger = package.loaded[LOGGER] }
	_G.hs = { json = {
		read = function(path)
			assert(path == CONFIG_PATH, "read an unexpected file: " .. tostring(path))
			if case.no_config then return nil end
			return run.config
		end,
		write = function(data, path, _, replace)
			assert(path == run.config.result, "published to an unexpected path")
			if case.unwritable then return false end
			-- hs.json.write refuses an existing file unless replacement is requested.
			if run.published[1] and not replace then return false end
			run.published[#run.published + 1] = copy(data)
			return true
		end,
	} }
	_G[OWNER] = nil
	os.getenv = function(name) return (case.parent or {})[name] end
	package.path = SENTINEL
	package.loaded[RUNNER] = runner_double(case, run)
	package.loaded[LOGGER] = nil
	local ok, failure = xpcall(function()
		local chunk = assert(loadfile(FIXTURE))
		run.loaded, run.load_error = pcall(chunk)
		run.path, run.logger, run.owner = package.path, package.loaded[LOGGER], rawget(_G, OWNER)
		body(run)
	end, debug.traceback)
	_G.hs, _G[OWNER], os.getenv = saved.hs, saved.owner, saved.getenv
	package.path, package.loaded[RUNNER], package.loaded[LOGGER] = saved.path, saved.runner, saved.logger
	assert(ok, failure)
end

local function receipt(run)
	return run.published[#run.published]
end

local function assert_refused(run, reason)
	local published = receipt(run)
	helpers.assert_not_nil(published, "no receipt was published")
	helpers.assert_true(tostring(published.error):find(reason, 1, true) ~= nil,
		"expected « " .. reason .. " », got " .. tostring(published.error))
end

local function accept(run, code, stdout, stderr)
	run.spawned[1].done(code or 0, stdout or "ready\n", stderr or "")
end

helpers.describe("HS-274 helper environment fixture", function()
	helpers.it("publishes the full receipt only after the three children answered", function()
		with_fixture({}, function(run)
			helpers.assert_true(run.loaded, tostring(run.load_error))
			helpers.assert_eq(#run.spawned, 1)
			local first = run.spawned[1]
			helpers.assert_eq(first.executable, run.config.helper)
			helpers.assert_eq(first.arguments, { STATUS_ARGUMENT })
			helpers.assert_eq(first.environment, new_config().environment)
			helpers.assert_true(first.started)
			helpers.assert_true(first.chunk == nil)
			accept(run, 0, "  requires_approval \n")
			helpers.assert_eq(#run.published, 0)
			local second = run.spawned[2]
			helpers.assert_eq(second.executable, run.config.helper)
			helpers.assert_eq(second.arguments, { STATUS_ARGUMENT })
			local expected = new_config().environment
			expected.ERGOPTI_LAUNCHER_INODE = "1002"
			helpers.assert_eq(second.environment, expected)
			helpers.assert_eq(run.config.environment, new_config().environment)
			helpers.assert_true(second.started)
			second.done(64, "", "refused")
			local forbidden = run.spawned[3]
			helpers.assert_eq(forbidden.executable, "/usr/bin/true")
			helpers.assert_eq(forbidden.environment, { ERGOPTI_LOG_TOKEN = "fixture-only" })
			helpers.assert_true(forbidden.started)
			helpers.assert_eq(receipt(run), {
				kind = "native-helper-task-environment", bootstrap_verified = false,
				parent_identity_absent = true, good_exit = 0, guardian_status = "requires_approval",
				wrong_identity_exit = 64, forbidden_started = false,
			})
			helpers.assert_true(run.owner.accepted == first, "the first task is not retained")
			helpers.assert_true(run.owner.rejected == second, "the second task is not retained")
		end)
	end)

	helpers.it("accepts each guardian status the helper can answer", function()
		for _, status in ipairs({ "ready", "requires_approval", "unavailable" }) do
			with_fixture({}, function(run)
				accept(run, 0, status)
				helpers.assert_eq(#run.spawned, 2, status)
				run.spawned[2].done(64, "", "")
				helpers.assert_eq(receipt(run).guardian_status, status)
				helpers.assert_true(receipt(run).error == nil, tostring(receipt(run).error))
			end)
		end
	end)

	helpers.it("refuses an unknown guardian status", function()
		for _, status in ipairs({ "", "enabled", "not ready" }) do
			with_fixture({}, function(run)
				accept(run, 0, status)
				assert_refused(run, "Invalid native status")
				helpers.assert_eq(#run.spawned, 1)
				helpers.assert_true(receipt(run).good_exit == nil)
			end)
		end
	end)

end)

helpers.describe("HS-274 helper environment fixture refusals", function()
	helpers.it("refuses a helper that failed with its own identity and says why", function()
		with_fixture({}, function(run)
			accept(run, 1, "ready", "guardian is gone")
			assert_refused(run, "Explicit native identity failed: guardian is gone")
			assert_refused(run, "stack traceback")
			helpers.assert_eq(#run.spawned, 1)
		end)
	end)

	helpers.it("refuses a helper that admits a wrong identity", function()
		for _, answer in ipairs({ { 0, "" }, { 64, "ready" }, { 1, "" } }) do
			with_fixture({}, function(run)
				accept(run)
				run.spawned[2].done(answer[1], answer[2], "")
				assert_refused(run, "Wrong helper identity was admitted")
				helpers.assert_true(receipt(run).wrong_identity_exit == nil)
				helpers.assert_eq(#run.spawned, 2)
			end)
		end
	end)

	helpers.it("refuses a child that started with the logger credential", function()
		with_fixture({ token_admitted = true }, function(run)
			accept(run)
			run.spawned[2].done(64, "", "")
			assert_refused(run, "Launcher logger authority reached a child")
			helpers.assert_true(receipt(run).forbidden_started == nil)
		end)
	end)

	helpers.it("lets a later failure replace a published success", function()
		with_fixture({}, function(run)
			accept(run)
			run.spawned[2].done(64, "", "")
			run.spawned[2].done(0, "ready", "")
			helpers.assert_eq(#run.published, 2)
			assert_refused(run, "Wrong helper identity was admitted")
		end)
	end)

	helpers.it("refuses a parent that already carries a launcher identity", function()
		for _, name in ipairs({ "ERGOPTI_LAUNCHER_DEVICE", "ERGOPTI_LAUNCHER_INODE" }) do
			with_fixture({ parent = { [name] = "7" } }, function(run)
				assert_refused(run, "Parent unexpectedly owns a launcher identity")
				helpers.assert_true(receipt(run).parent_identity_absent == nil)
				helpers.assert_eq(#run.spawned, 0)
			end)
		end
	end)

end)

helpers.describe("HS-274 helper environment fixture boundaries", function()
	helpers.it("reports a helper child that does not start", function()
		with_fixture({ refused_start = 1 }, function(run)
			assert_refused(run, "Explicit native helper did not start")
		end)
		with_fixture({ refused_start = 2 }, function(run)
			accept(run)
			assert_refused(run, "Identity rejection probe did not start")
		end)
	end)

	helpers.it("fails aloud when the receipt cannot be written", function()
		with_fixture({ unwritable = true, parent = { ERGOPTI_LAUNCHER_DEVICE = "7" } }, function(run)
			helpers.assert_eq(run.loaded, false)
			helpers.assert_true(tostring(run.load_error):find("Cannot publish native environment result", 1, true) ~= nil,
				tostring(run.load_error))
		end)
	end)

	helpers.it("spawns nothing without its configuration", function()
		with_fixture({ no_config = true }, function(run)
			helpers.assert_eq(run.loaded, false)
			helpers.assert_eq(#run.spawned, 0)
			helpers.assert_eq(#run.published, 0)
		end)
	end)

	helpers.it("loads the production adapter from the configured checkout and keeps the host path", function()
		with_fixture({}, function(run)
			local function found(name)
				local path = assert(package.searchpath(name, run.path))
				return (path:gsub("\\", "/"))
			end
			local root = DRIVER:gsub("\\", "/")
			helpers.assert_eq(found(RUNNER), root .. "/" .. RUNNER:gsub("%.", "/") .. ".lua")
			helpers.assert_eq(found("tests.helpers"), root .. "/tests/helpers/init.lua")
			helpers.assert_true(run.path:find(SENTINEL, 1, true) ~= nil, "the host search path was dropped")
		end)
	end)

	helpers.it("sends every level of the adapter's log to the Hammerspoon console", function()
		with_fixture({}, function(run)
			for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success" }) do
				helpers.assert_true(run.logger[level] == print, level)
			end
		end)
	end)
end)
