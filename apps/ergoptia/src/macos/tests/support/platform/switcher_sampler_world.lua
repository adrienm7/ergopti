--- tests/support/platform/switcher_sampler_world.lua

--- ==============================================================================
--- MODULE: Switcher Sampler World
--- DESCRIPTION:
--- The native boundary of the read-only switcher helper: its file, its digest,
--- its process and its JSON answer, all under the test's control. The sampler and
--- the environment policy are the real ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local Identifiers = require("core.text._generated.identifiers")

local M = {}

M.PATH = "/Applications/" .. Identifiers.app.bundle .. "/Contents/MacOS/SystemSwitcherState"
M.DIGEST = string.rep("a1", 32)
M.SIZE_LIMIT = 2 * 1024 * 1024

--- The admitted descriptor of the helper, with some fields changed.
--- @param changes table|nil Field -> value; `false` removes the field.
--- @return table config
function M.config(changes)
	local config = { path = M.PATH, sha256 = M.DIGEST, dev = 3, ino = 40 }
	for field, value in pairs(changes or {}) do config[field] = value or nil end
	return config
end

--- A frame the helper prints for one request while no key is held.
--- @param request integer
--- @return table frame
function M.frame(request)
	return {
		version = 1, request = request, source = "hid_system", held = {}, flags = 0,
		listen_access = true, post_access = true, ax_trusted = true,
		session = { version = 1, request = request, source = "combined_session", held = {}, flags = 0 },
	}
end

--- A process double: start, isRunning and terminate answer what `world` says.
local function new_task(world, path, on_exit, arguments)
	local task = { path = path, arguments = arguments, running = false, terminations = 0, exit = on_exit }
	local environment = { PATH = "/usr/bin", ERGOPTI_LOG_TOKEN = "authority" }
	function task:environment() return world.environment and world.environment(environment) or environment end
	function task:setEnvironment(candidate)
		if world.environment_refused then return false end
		environment = candidate
		return self
	end
	function task:start()
		self.started_with, self.running = environment, true
		if world.start then return world.start(self) end
		return self
	end
	function task:isRunning()
		if world.is_running then return world.is_running(self) end
		return self.running
	end
	function task:terminate()
		self.terminations = self.terminations + 1
		if world.terminate then return world.terminate(self) end
		self.running = false
		return self
	end
	--- Ends the process with what it printed.
	function task:finish(code, stdout, stderr)
		self.running = false
		self.exit(code, stdout, stderr)
	end
	return task
end

--- The hs table of the world. `attributes` and `digest` are read at each call.
local function native(world)
	return {
		fs = { symlinkAttributes = function(path)
			helpers.assert_eq(path, M.PATH)
			world.looks = world.looks + 1
			local answer = world.attributes[math.min(world.looks, #world.attributes)]
			if answer == "raise" then error("no such volume") end
			return answer or nil
		end },
		hash = { SHA256 = function(bytes)
			world.hashed = bytes
			return world.digest
		end },
		json = { decode = function(text)
			helpers.assert_eq(text, world.stdout)
			return world.decoded
		end },
		task = { new = function(path, on_exit, arguments)
			if world.construct then return world.construct() end
			world.task = new_task(world, path, on_exit, arguments)
			return world.task
		end },
	}
end

--- Runs `body(world)`; world.new(config) builds the sampler of a fresh module.
--- @param body function
function M.run(body)
	local file = { mode = "file", dev = 3, ino = 40 }
	local world = { attributes = { file }, looks = 0, digest = M.DIGEST, bytes = "helper", closes = true, file = file }
	helpers.with_fresh_modules({ "keyboard.adapters.system_switcher_sampler" }, function()
		local previous_hs, previous_open = rawget(_G, "hs"), io.open
		_G.hs = native(world)
		io.open = function(path, mode)
			if path ~= M.PATH then return previous_open(path, mode) end
			helpers.assert_eq(mode, "rb")
			if world.unreadable then return nil end
			return {
				read = function(_, count)
					world.asked = count
					local bytes = world.bytes
					return type(bytes) == "string" and bytes:sub(1, count) or nil
				end,
				close = function() return world.closes end,
			}
		end
		world.new = require("keyboard.adapters.system_switcher_sampler").new
		local outcome = table.pack(xpcall(body, debug.traceback, world))
		io.open = previous_open
		_G.hs = previous_hs
		if not outcome[1] then error(outcome[2], 0) end
	end)
end

--- Asks the helper once and answers what the sampler makes of its output.
--- @param world table
--- @param sampler table
--- @param change function|nil change(frame) alters or replaces the printed frame.
--- @param receipt table|nil { code, stdout, stderr } replacing a clean exit.
--- @return any taken, table|nil frame
function M.sample(world, sampler, change, receipt)
	local cap = {}
	helpers.assert_eq(sampler.request(cap), true)
	local frame = M.frame(tonumber(world.task.arguments[1]))
	local replaced = change and change(frame)
	world.decoded = replaced == nil and frame or replaced
	receipt = receipt or { 0, "{}", "" }
	world.stdout = receipt[2]
	world.task:finish(receipt[1], receipt[2], receipt[3])
	return sampler.take(cap)
end

return M
