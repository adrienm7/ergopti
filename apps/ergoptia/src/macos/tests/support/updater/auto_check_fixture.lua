--- tests/support/updater/auto_check_fixture.lua

--- ==============================================================================
--- MODULE: Automatic Update Check Fixture (macOS)
--- DESCRIPTION:
--- An owner of the automatic update check over recording ports (clock, timer,
--- storage, transport), with the actions its tests share: fire the armed timer,
--- run one manual check.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local M = {}

M.MAC_ASSETS = require("tests.support.updater.macos_release_assets").member()
M.SEED = "7f3a9c21e5b04d68"
M.T0 = 1700000000
M.URL = "https://api.github.com/repos/adrienm7/ergopti/releases?per_page=100"
M.FEED_URL = "https://github.com/adrienm7/ergopti/releases.atom"

function M.read_defaults()
	local handle = assert(io.open(helpers.shared("updater/data/defaults.json"), "rb"))
	local decoded = Json.decode(handle:read("*a"))
	handle:close()
	return decoded
end

function M.load_module()
	package.loaded["updater.engine.auto_check"] = nil
	return require("updater.engine.auto_check")
end

M.LIST = '[{"tag_name":"v1.0.1-dev.150","prerelease":true,"published_at":"2026-09-02T00:00:00Z",' .. M.MAC_ASSETS .. '},'
	.. '{"tag_name":"v1.0.1-dev.149","prerelease":true,"published_at":"2026-09-01T00:00:00Z",' .. M.MAC_ASSETS .. '}]'

--- Builds an owner over recording ports. ctx: owner, timers, requests,
--- storage (values), clock, announced, state, saves.
function M.build(opts)
	local AutoCheck = M.load_module()
	local defaults = M.read_defaults()
	local ctx = {
		timers = {}, requests = {}, values = {}, clock = { now = opts.now }, announced = {},
		state = opts.state or {}, saves = 0, paused = opts.paused == true, responses = opts.responses or {},
		channel = "dev", pending = {},
	}
	ctx.state_key = defaults.check_state.storage_key
	ctx.list_key = defaults.check_state.list_storage_key
	if opts.record then ctx.values[ctx.state_key] = opts.record end
	if opts.list_copy then ctx.values[ctx.list_key] = opts.list_copy end
	ctx.timing = defaults.timing
	local function transport()
		return {
			get = function(url, headers, callback)
				ctx.requests[#ctx.requests + 1] = { url = url, headers = headers }
				if opts.http_throw then error("transport refused") end
				if opts.defer then ctx.pending[#ctx.pending + 1] = callback; return true end
				local response = table.remove(ctx.responses, 1)
				callback(response)
				return true
			end,
		}
	end
	ctx.owner = AutoCheck.new({
		state = ctx.state,
		save = function() ctx.saves = ctx.saves + 1; return opts.save_refused ~= true end,
		channel = function() return ctx.channel end,
		is_paused = function()
			if opts.pause_error then error("pause state unavailable") end
			if opts.pause_unknown then return nil end
			return ctx.paused
		end,
		on_available = function(release)
			ctx.announced[#ctx.announced + 1] = release.tag
			if ctx.notification_hook then ctx.notification_hook() end
			if ctx.notification_refusal == "throw" then error("notification unavailable") end
			return ctx.notification_refusal ~= "false"
		end,
		config = {
			timing = defaults.timing, state_key = ctx.state_key, list_key = ctx.list_key, releases_url = M.URL,
			feed_url = M.FEED_URL, timeout_sec = 15,
		},
		timer = {
			after = function(delay, fn)
				if opts.timer_refused == true then return nil, false end
				local handle = { delay = delay, fn = fn, armed = true }
				ctx.timers[#ctx.timers + 1] = handle
				return handle, opts.timer_refused ~= "live"
			end,
			cancel = function(handle)
				if opts.cancel_refused then return false end
				handle.armed = false
				return true
			end,
		},
		storage = {
			get = function(key, default)
				if key == ctx.state_key and ctx.record_read_error then return default end
				local v = ctx.values[key]; if v == nil then return default end; return v
			end,
			read_exact = function(key)
				if key == ctx.state_key and ctx.record_read_error then return false, nil end
				return true, ctx.values[key]
			end,
			set = function(key, value) ctx.values[key] = value; return true end,
		},
		http = transport(), manual_http = transport(),
		failure_contract = AutoCheck.failure_contract(),
		now = function() return ctx.clock.now end,
		current_version = function() return "1.0.1-dev.140" end,
		installed_channel = function() return "dev" end,
	})
	return ctx
end

function M.last_timer(ctx) return ctx.timers[#ctx.timers] end

function M.fire(ctx)
	local handle = M.last_timer(ctx)
	helpers.assert_true(handle ~= nil and handle.armed, "a timer must be armed")
	handle.armed = false
	handle.fn()
end

--- Runs one manual check and returns its answers.
function M.check_now(ctx, channel)
	local answers = {}
	local dispatched = ctx.owner.check_now(channel, function(result) answers[#answers + 1] = result end)
	return answers, dispatched
end

return M
