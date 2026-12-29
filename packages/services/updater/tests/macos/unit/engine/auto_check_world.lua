--- tests/unit/updater/engine/auto_check_world.lua

--- ==============================================================================
--- MODULE: Automatic Check World (macOS)
--- DESCRIPTION:
--- The automatic-check owner over ports a case can each replace or make refuse,
--- with every written line recorded: clock, timers, storage, both transports,
--- pause, channel, notification and menu refresh.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.unit.updater.engine.updater_log_fixture")
local Support = require("tests.support.updater.auto_check_fixture")

local M = {}

M.T0, M.URL, M.FEED_URL, M.ASSETS = Support.T0, Support.URL, Support.FEED_URL, Support.MAC_ASSETS
M.NEW, M.OLD = "v1.0.1-dev.150", "v1.0.1-dev.149"

--- One release list entry; `body` is its notes and `assets` its archive member.
function M.entry(tag, assets, body)
	return '{"tag_name":"' .. tag .. '","prerelease":true,"published_at":"2026-09-02T00:00:00Z",'
		.. (body and ('"body":"' .. body .. '",') or "") .. (assets or M.ASSETS) .. "}"
end

--- A release list answer of the given tags.
function M.answer(tags, headers)
	local entries = {}
	for index, tag in ipairs(tags or { M.NEW, M.OLD }) do entries[index] = M.entry(tag) end
	return { ok = true, status = 200, body = "[" .. table.concat(entries, ",") .. "]", headers = headers or {} }
end

--- An Atom feed answer naming the given tags.
function M.feed(tags)
	local entries = {}
	for index, tag in ipairs(tags) do
		entries[index] = '<entry><link rel="alternate" href="https://github.com/adrienm7/ergopti/releases/tag/'
			.. tag .. '"/><title>' .. tag .. "</title><updated>2026-09-02T00:00:00Z</updated></entry>"
	end
	return { ok = true, status = 200, body = "<feed>" .. table.concat(entries) .. "</feed>" }
end

local function transport(world, name)
	return { get = function(url, headers, callback)
		local request = { url = url, headers = headers, callback = callback, transport = name }
		world.requests[#world.requests + 1] = request
		if world.dispatch then return world.dispatch(request) end
		return true
	end }
end

local function timer(world)
	return {
		after = function(delay, fn)
			local handle = { delay = delay, fn = fn, armed = true }
			world.timers[#world.timers + 1] = handle
			if world.after then return world.after(handle) end
			return handle, true
		end,
		cancel = function(handle)
			world.cancels[#world.cancels + 1] = handle
			if world.cancel_answer == false then return false end
			handle.armed = false
			return true
		end,
	}
end

local function storage(world)
	return {
		get = function(key, default)
			local value = world.values[key]
			if value == nil then return default end
			return value
		end,
		read_exact = function(key)
			world.reads = world.reads + 1
			if world.read then return world.read(key) end
			return true, world.values[key]
		end,
		set = function(key, value)
			world.writes[#world.writes + 1] = { key = key, value = value }
			if world.refuse_write and world.refuse_write(key, value) then return false end
			world.values[key] = value
			return true
		end,
	}
end

--- The options of AutoCheck.new() over this world.
local function options(world, AutoCheck)
	local defaults = Support.read_defaults()
	world.timing = defaults.timing
	world.state_key = defaults.check_state.storage_key
	world.list_key = defaults.check_state.list_storage_key
	return {
		state = world.state,
		save = function()
			world.saves = world.saves + 1
			if world.save then return world.save() end
			return true
		end,
		channel = function() return world.channel end,
		is_paused = function() return world.paused end,
		on_available = function(release)
			world.announced[#world.announced + 1] = release
			if world.on_available then return world.on_available(release) end
			return true
		end,
		config = { timing = defaults.timing, state_key = world.state_key, list_key = world.list_key,
			releases_url = M.URL, feed_url = M.FEED_URL, timeout_sec = 15 },
		timer = timer(world),
		storage = storage(world),
		http = transport(world, "background"),
		manual_http = transport(world, "manual"),
		failure_contract = world.contract or AutoCheck.failure_contract(),
		now = function() return world.now end,
		current_version = function() return "1.0.1-dev.140" end,
		installed_channel = function() return "dev" end,
	}
end

--- Runs a case over a fresh module; world.new(patch) builds an owner.
--- @param case function fn(world, lines).
function M.with_world(case)
	Log.with_recorded_log({ "updater.engine.auto_check" }, function(lines)
		local world = { state = {}, values = {}, timers = {}, cancels = {}, requests = {}, writes = {},
			announced = {}, saves = 0, reads = 0, now = M.T0, channel = "dev", paused = false }
		world.AutoCheck = require("updater.engine.auto_check")
		function world.options(patch)
			local opts = options(world, world.AutoCheck)
			if patch then patch(opts) end
			return opts
		end
		function world.new(patch)
			world.owner = world.AutoCheck.new(world.options(patch))
			return world.owner
		end
		--- Fires the newest armed timer.
		function world.fire()
			local handle = world.timers[#world.timers]
			helpers.assert_true(handle ~= nil and handle.armed, "a timer must be armed")
			handle.armed = false
			handle.fn()
		end
		--- Starts an owner and lets the boot delay pass, so one request is out.
		function world.due(patch)
			local owner = world.new(patch)
			helpers.assert_true(owner.start())
			world.now = world.now + world.timing.boot_check_delay_sec
			world.fire()
			return owner
		end
		--- Runs one manual check, returning its answers and dispatch result.
		function world.check(channel)
			local answers = {}
			local dispatched = world.owner.check_now(channel or "dev", function(result)
				answers[#answers + 1] = result
			end)
			return answers, dispatched
		end
		--- The stored check record.
		function world.record() return world.values[world.state_key] end
		case(world, lines)
	end)
end

--- The texts of one severity, the log fixture's.
M.texts = Log.texts

--- Whether one severity holds this exact line.
function M.wrote(lines, level, expected)
	for _, text in ipairs(Log.texts(lines, level)) do
		if text == expected then return true end
	end
	error("no " .. level .. " line '" .. expected .. "' among: " .. table.concat(Log.texts(lines, level), " | "), 2)
end

return M
