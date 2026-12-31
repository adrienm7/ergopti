--- tests/unit/updater/engine/release_installer_fixture.lua

--- ==============================================================================
--- MODULE: Chosen Release Installer Fixture (macOS)
--- DESCRIPTION:
--- A fresh installer over recording ports: the launcher environment, the child
--- processes, the size poll, the shared data files and the central logger.
--- Nothing is downloaded, spawned or installed.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The application's file name comes from the products manifest.
local APP_NAME = require("core.text._generated.repo_paths").products["app.file_stem"]
local Log = require("tests.unit.updater.engine.updater_log_fixture")

local M = {}

M.TAG = "v0.0.0-dev.139"
M.APP = "/Applications/" .. APP_NAME .. ".app"
M.EXECUTABLE = M.APP .. "/Contents/MacOS/" .. APP_NAME
M.URL = "https://github.com/adrienm7/ergopti/releases/download/" .. M.TAG .. "/" .. APP_NAME .. ".app.zip"
M.DIGEST = string.rep("ab", 32)

--- One well-formed Installer.stage() asset.
function M.asset(fields)
	local asset = { tag = M.TAG, version = "0.0.0-dev.139", url = M.URL, digest = M.DIGEST, format = "zip" }
	for key, value in pairs(fields or {}) do asset[key] = value end
	return asset
end

--- Proxies the file system so a case can replace one shared data file or add a
--- lstat answer for the previous-app path.
local function file_system(world, real)
	return setmetatable({
		read = function(path)
			for suffix, content in pairs(world.files) do
				if tostring(path):sub(-#suffix) == suffix then return content or nil end
			end
			return real.read(path)
		end,
		path_status = function(path)
			if world.path_status then return world.path_status(path) end
			return real.path_status(path)
		end,
		classify_no_follow = world.classify,
	}, { __index = function(_, key)
		if key == "classify_no_follow" then return nil end
		return real[key]
	end })
end

--- Records spawns, polls and cancellations on the module's seams.
local function install_seams(Installer, world)
	Installer._getenv = function(name) return world.env[name] end
	Installer._spawn = function(executable, args, on_done, on_chunk, environment)
		world.spawns[#world.spawns + 1] = { executable = executable, args = args, on_done = on_done,
			on_chunk = on_chunk, environment = environment }
		if world.spawn then return world.spawn(on_done) end
		return { start = function() return true end }
	end
	Installer._every = function(seconds, fn)
		world.polls[#world.polls + 1] = { seconds = seconds, fn = fn }
		return world.polls[#world.polls]
	end
	Installer._cancel = function(poll)
		world.cancels = world.cancels + 1
		world.cancelled[#world.cancelled + 1] = poll
	end
end

--- Runs a case against a fresh installer.
--- @param options table { env, files, path_status, classify, spawn, curl }.
--- @param case function fn(Installer, world, lines).
function M.with_installer(options, case)
	Log.with_recorded_log({ "updater.engine.release_installer", "core.fs.adapters.file_system",
		"core.network.adapters.system_curl" }, function(lines)
		local world = { files = options.files or {}, spawns = {}, polls = {}, cancelled = {}, cancels = 0, curl_checks = {},
			path_status = options.path_status, classify = options.classify, spawn = options.spawn,
			env = options.env or { ERGOPTI_LAUNCHER_EXECUTABLE = M.EXECUTABLE, ERGOPTI_LAUNCHER_PID = "4242" } }
		package.loaded["core.fs.adapters.file_system"] = file_system(world,
			require("core.fs.adapters.file_system"))
		package.loaded["core.network.adapters.system_curl"] = { check = function(label)
			world.curl_checks[#world.curl_checks + 1] = label
			return options.curl ~= false
		end }
		local Installer = require("updater.engine.release_installer")
		install_seams(Installer, world)
		case(Installer, world, lines)
	end)
end

--- Asserts that exactly these lines were written at one severity.
function M.logged(lines, level, expected)
	helpers.assert_eq(Log.texts(lines, level), expected)
end

return M
