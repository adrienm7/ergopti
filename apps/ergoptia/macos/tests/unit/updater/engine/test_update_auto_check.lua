--- macos/tests/unit/updater/engine/test_update_auto_check.lua

--- ==============================================================================
--- MODULE: Automatic Update Checks (macOS)
--- DESCRIPTION:
--- The Lua driver owns the automatic-check cadence and the check; Sparkle only
--- installs when the user asks. Sparkle's scheduler ran once a day whatever the
--- menu said (the menu had no frequency at all), could not follow a preset
--- under an hour, and its checks ignored the pause.
---
--- The owner runs over injected ports — a recording timer, a fake Storage port,
--- a scripted HTTP transport and a clock — so every case is deterministic and
--- no request leaves the machine.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local MAC_ASSETS = require("tests.support.updater.macos_release_assets").member()
local SEED = "7f3a9c21e5b04d68"
local T0 = 1700000000
local URL = "https://api.github.com/repos/adrienm7/ergopti/releases?per_page=100"
local FEED_URL = "https://github.com/adrienm7/ergopti/releases.atom"

local function read_defaults()
	local handle = assert(io.open(helpers.shared("updater/data/defaults.json"), "rb"))
	local decoded = Json.decode(handle:read("*a"))
	handle:close()
	return decoded
end

local function load_module()
	package.loaded["updater.engine.auto_check"] = nil
	return require("updater.engine.auto_check")
end

local LIST = '[{"tag_name":"v1.0.1-dev.150","prerelease":true,"published_at":"2026-09-02T00:00:00Z",' .. MAC_ASSETS .. '},'
	.. '{"tag_name":"v1.0.1-dev.149","prerelease":true,"published_at":"2026-09-01T00:00:00Z",' .. MAC_ASSETS .. '}]'

--- Builds an owner over recording ports. ctx: owner, timers, requests,
--- storage (values), clock, announced, state, saves.
local function build(opts)
	local AutoCheck = load_module()
	local defaults = read_defaults()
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
			timing = defaults.timing, state_key = ctx.state_key, list_key = ctx.list_key, releases_url = URL,
			feed_url = FEED_URL, timeout_sec = 15,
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

local function last_timer(ctx) return ctx.timers[#ctx.timers] end

local function fire(ctx)
	local handle = last_timer(ctx)
	helpers.assert_true(handle ~= nil and handle.armed, "a timer must be armed")
	handle.armed = false
	handle.fn()
end

helpers.describe("updater.auto_check (macOS): Lua owns the cadence and the check", function()
	helpers.it("refuses a storage port without exact-read capability", function()
		local ok, err = pcall(load_module().new, {
			state = {}, save = function() end, channel = function() end, is_paused = function() end,
			on_available = function() end, timer = {}, storage = { get = function() end },
			http = {}, manual_http = {}, now = function() end,
		})
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("exact storage read", 1, true) ~= nil)
	end)
	helpers.it("retains the stored check record across an unavailable read", function()
		local original = { seed = SEED, last_check_at = T0 - 120, last_notified_tag = "v1.0.1-dev.150" }
		local ctx = build({ now = T0, record = original, defer = true })
		ctx.record_read_error = true
		helpers.assert_true(ctx.owner.start())
		helpers.assert_eq(ctx.values[ctx.state_key], original, "an unavailable read cannot overwrite stored state")
		helpers.assert_eq(#ctx.requests, 0)
		ctx.record_read_error = false
		ctx.clock.now = ctx.clock.now + ctx.timing.reevaluate_sec
		fire(ctx)
		helpers.assert_eq(ctx.values[ctx.state_key], original)
		helpers.assert_eq(#ctx.requests, 0, "the recovered record still controls the schedule")
	end)
	helpers.it("restarts the boot delay if the wall clock moves behind startup", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		helpers.assert_true(ctx.owner.start())
		ctx.clock.now = T0 - 86400
		fire(ctx)
		helpers.assert_eq(last_timer(ctx).delay, ctx.timing.boot_check_delay_sec)
		ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
		fire(ctx)
		helpers.assert_eq(#ctx.requests, 1, "the check resumes without waiting for the old wall clock")
	end)
	helpers.it("does not check automatically while pause state is unknown", function()
		for _, mode in ipairs({ "pause_error", "pause_unknown" }) do
			local options = { now = T0, record = { seed = SEED }, defer = true }
			options[mode] = true
			local ctx = build(options)
			helpers.assert_true(ctx.owner.start())
			ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
			fire(ctx)
			helpers.assert_eq(#ctx.requests, 0, "unknown pause state must not dispatch")
			helpers.assert_nil(ctx.values[ctx.state_key].last_check_at)
			helpers.assert_true(last_timer(ctx).armed, "pause read failures remain retryable")
			options[mode] = false
			ctx.clock.now = ctx.clock.now + ctx.timing.reevaluate_sec
			fire(ctx)
			helpers.assert_eq(#ctx.requests, 1, "the check resumes after pause state recovers")
		end
	end)
	helpers.it("a retired timer cannot replace the current timer (updater-owner-boundary)", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		helpers.assert_true(ctx.owner.start())
		local retired = last_timer(ctx)
		helpers.assert_true(ctx.owner.stop())
		helpers.assert_true(ctx.owner.start())
		local current = last_timer(ctx)
		retired.fn()
		helpers.assert_eq(#ctx.timers, 2, "a retired callback must not arm a replacement")
		helpers.assert_true(ctx.owner.stop())
		helpers.assert_eq(current.armed, false, "stop must release the current timer")
	end)

	helpers.it("duplicate completions cannot rewrite a recorded check (updater-owner-boundary)", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		helpers.assert_true(ctx.owner.start())
		ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
		fire(ctx)
		ctx.pending[1]({ ok = true, status = 200, body = LIST, headers = {} })
		ctx.pending[1]({ ok = false, status = 0, error = "late failure" })
		helpers.assert_eq(ctx.values[ctx.state_key].failures, 0, "one request has one terminal result")
		helpers.assert_eq(ctx.owner.latest().tag, "v1.0.1-dev.150")
	end)

	helpers.it("transport exceptions are recorded and allow a retry (updater-owner-boundary)", function()
		local opts = { now = T0, record = { seed = SEED }, http_throw = true, defer = true }
		local ctx = build(opts)
		helpers.assert_true(ctx.owner.start())
		ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
		local ok, err = pcall(fire, ctx)
		helpers.assert_true(ok, "transport failure must stay inside its owner: " .. tostring(err))
		helpers.assert_eq(ctx.values[ctx.state_key].failures, 1)
		opts.http_throw = false
		ctx.clock.now = ctx.clock.now + 2 * 86400
		ctx.owner._evaluate()
		helpers.assert_eq(#ctx.requests, 2, "a thrown dispatch must release the in-flight slot")
	end)

	helpers.it("a refused live timer remains owned until cleanup succeeds", function()
		local opts = { now = T0, record = { seed = SEED }, timer_refused = "live", cancel_refused = true }
		local ctx = build(opts)
		helpers.assert_eq(ctx.owner.start(), false)
		helpers.assert_true(last_timer(ctx).armed)
		helpers.assert_eq(ctx.owner.stop(), false, "refused cleanup must remain visible")
		opts.cancel_refused = false
		helpers.assert_true(ctx.owner.stop())
		helpers.assert_eq(last_timer(ctx).armed, false, "the retained timer must be released on retry")
	end)

	helpers.it("a refused timer leaves no active schedule", function()
		local ctx = build({ now = T0, record = { seed = SEED }, timer_refused = true })
		helpers.assert_eq(ctx.owner.start(), false, "start must report failed timer admission")
		ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
		ctx.owner._evaluate()
		helpers.assert_eq(#ctx.requests, 0, "a failed start must revoke evaluation")
	end)

	helpers.it("a stopped session cannot complete into its restarted owner", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		helpers.assert_true(ctx.owner.start())
		ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
		fire(ctx)
		helpers.assert_eq(#ctx.pending, 1)
		helpers.assert_true(ctx.owner.stop())
		helpers.assert_true(ctx.owner.start())
		ctx.pending[1]({ ok = true, status = 200, body = LIST, headers = {} })
		helpers.assert_eq(#ctx.announced, 0, "an old session cannot announce into a new session")
		helpers.assert_nil(ctx.values[ctx.state_key].last_check_at)
	end)

	helpers.it("a channel change discards the previous in-flight offer", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		helpers.assert_true(ctx.owner.start())
		ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
		fire(ctx)
		helpers.assert_eq(#ctx.pending, 1)
		ctx.channel = "main"
		ctx.pending[1]({ ok = true, status = 200, body = LIST, headers = {} })
		helpers.assert_eq(#ctx.announced, 0, "the abandoned channel cannot announce")
		helpers.assert_nil(ctx.owner.latest())
		helpers.assert_nil(ctx.values[ctx.state_key].last_check_at)
	end)

	helpers.it("malformed successful responses use failure backoff", function()
		for _, body in ipairs({ "[", '[{"tag_name":', '[{},]', '[{}]' }) do
			local ctx = build({ now = T0, record = { seed = SEED },
				responses = { { ok = true, status = 200, body = body, headers = {} } } })
			helpers.assert_true(ctx.owner.start())
			ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
			fire(ctx)
			helpers.assert_eq(ctx.values[ctx.state_key].failures, 1, "invalid JSON is a failed check")
			helpers.assert_nil(ctx.values[ctx.state_key].last_success_at)
		end
	end)

	helpers.it("channel changes revoke an old response even after returning to that channel", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		helpers.assert_true(ctx.owner.start())
		ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
		fire(ctx)
		ctx.channel = "main"
		ctx.owner.on_channel_changed()
		ctx.channel = "dev"
		ctx.owner.on_channel_changed()
		ctx.pending[1]({ ok = true, status = 200, body = LIST, headers = {} })
		helpers.assert_eq(#ctx.announced, 0)
		helpers.assert_nil(ctx.values[ctx.state_key].last_check_at)
		ctx.pending[#ctx.pending]({ ok = true, status = 200, body = LIST, headers = {} })
		helpers.assert_eq(#ctx.announced, 1, "the current generation still publishes")
	end)

	helpers.it("does not save an old notification after its callback changes channel", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		helpers.assert_true(ctx.owner.start())
		ctx.notification_hook = function()
			ctx.channel = "main"
			ctx.owner.on_channel_changed()
		end
		ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
		fire(ctx)
		ctx.pending[1]({ ok = true, status = 200, body = LIST, headers = {} })
		helpers.assert_nil(ctx.values[ctx.state_key].last_notified_tag,
			"the retired channel cannot save a notification after reentry")
		helpers.assert_nil(ctx.owner.latest())
	end)

	helpers.it("notification refusal leaves the release retryable", function()
		for _, refusal in ipairs({ "false", "throw" }) do
			local response = { ok = true, status = 200, body = LIST, headers = {} }
			local ctx = build({ now = T0, record = { seed = SEED }, responses = { response, response } })
			ctx.notification_refusal = refusal
			helpers.assert_true(ctx.owner.start())
			ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
			fire(ctx)
			helpers.assert_eq(#ctx.announced, 1, "the refusal must occur at the notification boundary")
			helpers.assert_nil(ctx.values[ctx.state_key].last_notified_tag,
				"a refused notification must not consume the release: " .. refusal)
			ctx.notification_refusal = nil
			ctx.clock.now = ctx.clock.now + 2 * 86400
			ctx.owner.on_wake()
			ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
			fire(ctx)
			helpers.assert_eq(#ctx.announced, 2, "the next successful check must retry the announcement")
			helpers.assert_eq(ctx.values[ctx.state_key].last_notified_tag, "v1.0.1-dev.150")
		end
	end)

	helpers.it("a restart mid-interval does not check at boot", function()
		local ctx = build({ now = T0 + 3600, record = { seed = SEED, last_check_at = T0, failures = 0 } })
		helpers.assert_true(ctx.owner.start())
		helpers.assert_eq(last_timer(ctx).delay, ctx.timing.reevaluate_sec,
			"a far due time is re-evaluated after the bounded period")
		ctx.clock.now = ctx.clock.now + ctx.timing.reevaluate_sec
		fire(ctx)
		helpers.assert_eq(#ctx.requests, 0, "a check done an hour ago is not due")
	end)

	helpers.it("an overdue check catches up, reads the registry and announces once", function()
		local ctx = build({
			now = T0 + 10 * 86400,
			record = { seed = SEED, last_check_at = T0, failures = 0 },
			responses = {
				{ ok = true, status = 200, body = LIST, headers = { ETag = 'W/"abc"' } },
				{ ok = false, status = 304, body = "", headers = {}, error = "HTTP 304" },
			},
		})
		helpers.assert_true(ctx.owner.start())
		helpers.assert_eq(last_timer(ctx).delay, ctx.timing.boot_check_delay_sec, "the boot delay comes first")
		ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
		fire(ctx)
		helpers.assert_eq(#ctx.requests, 1, "the overdue check is sent")
		helpers.assert_eq(ctx.requests[1].url, URL, "the shared release list")
		helpers.assert_nil(ctx.requests[1].headers["If-None-Match"], "a session without the list sends a full request")
		helpers.assert_eq(ctx.announced, { "v1.0.1-dev.150" }, "the dev channel's latest release is announced")
		helpers.assert_eq(ctx.owner.latest().tag, "v1.0.1-dev.150", "and offered by the About row")
		local saved = ctx.values[ctx.state_key]
		helpers.assert_eq(saved.last_check_at, ctx.clock.now)
		helpers.assert_eq(saved.failures, 0)
		helpers.assert_eq(saved.last_notified_tag, "v1.0.1-dev.150", "the announcement is persisted")

		ctx.clock.now = ctx.clock.now + 2 * 86400
		ctx.owner.on_wake()
		ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
		fire(ctx)
		helpers.assert_eq(#ctx.requests, 2, "the next check is sent")
		helpers.assert_eq(ctx.requests[2].headers["If-None-Match"], 'W/"abc"', "the second request is conditional")
		helpers.assert_eq(ctx.owner.latest().tag, "v1.0.1-dev.150", "a 304 keeps the release this session read")
		helpers.assert_eq(#ctx.announced, 1, "a release is announced once")
	end)

	helpers.it("a paused driver sends nothing and leaves the record", function()
		local ctx = build({ now = T0, paused = true, record = { seed = SEED, last_check_at = T0 - 3 * 86400 } })
		helpers.assert_true(ctx.owner.start())
		ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
		fire(ctx)
		helpers.assert_eq(#ctx.requests, 0, "the pause holds the due check")
		helpers.assert_eq(ctx.values[ctx.state_key].last_check_at, T0 - 3 * 86400, "the record is left as it is")
		helpers.assert_true(last_timer(ctx).armed, "the schedule survives the pause")
		ctx.paused = false
		ctx.clock.now = ctx.clock.now + ctx.timing.reevaluate_sec
		ctx.responses[1] = { ok = true, status = 200, body = "[]", headers = {} }
		fire(ctx)
		helpers.assert_eq(#ctx.requests, 1, "the check runs at the first evaluation after the pause")
	end)

	helpers.it("a failed check retries on the shared backoff", function()
		local ctx = build({
			now = T0, record = { seed = SEED },
			responses = { { ok = false, status = 0, body = "", error = "Network request failed" } },
		})
		helpers.assert_true(ctx.owner.start())
		ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
		fire(ctx)
		local saved = ctx.values[ctx.state_key]
		helpers.assert_eq(saved.failures, 1, "the failure is counted")
		helpers.assert_nil(saved.last_success_at)
		helpers.assert_eq(#ctx.announced, 0)
	end)

	helpers.it("the interval is the persisted preference snapped to a preset", function()
		local ctx = build({ now = T0, state = { update_check_interval_seconds = 7200 } })
		helpers.assert_eq(ctx.owner.interval(), 3600, "a retired 2 hours reads as 1 hour")
		helpers.assert_eq(ctx.owner.interval_code(), "1h")
		helpers.assert_true(ctx.owner.set_interval(21600))
		helpers.assert_eq(ctx.state.update_check_interval_seconds, 21600, "the choice is in the preferences state")
		helpers.assert_eq(ctx.saves, 1, "through the preferences transaction")
		helpers.assert_eq(ctx.owner.set_interval(7200), false, "a value outside the presets is refused")
		local fresh = build({ now = T0 })
		helpers.assert_eq(fresh.owner.interval(), fresh.timing.default_check_interval_sec, "absent: the shared default")
	end)

	helpers.it("uses the default for an infinite saved interval", function()
		local ctx = build({ now = T0, state = { update_check_interval_seconds = math.huge } })
		helpers.assert_eq(ctx.owner.interval(), ctx.timing.default_check_interval_sec)
	end)

	-- The shared value schema's declaration (value-validation).
	for _, stored in ipairs({ 2147483648, "3600", 3600.5, 0 / 0 }) do
		helpers.it("uses the default for a saved interval its declaration refuses: " .. tostring(stored), function()
			local ctx = build({ now = T0, state = { update_check_interval_seconds = stored } })
			helpers.assert_eq(ctx.owner.interval(), ctx.timing.default_check_interval_sec)
		end)
	end

	helpers.it("a refused save keeps the previous interval", function()
		local ctx = build({ now = T0, state = { update_check_interval_seconds = 3600 }, save_refused = true })
		helpers.assert_eq(ctx.owner.set_interval(86400), false)
		helpers.assert_eq(ctx.state.update_check_interval_seconds, 3600)
	end)

	helpers.it("a menu session wires the production ports and a wake watcher", function()
		local native = { started = 0, stopped = 0 }
		for _, name in ipairs({ "core.events.wake_watcher", "core.network.adapters.http_client", "core.fs.adapters.storage",
			"core.events.timer_scheduler" }) do
			package.loaded[name] = nil
		end
		local AutoCheck = helpers.load_with_stubs("updater.engine.auto_check", {
			caffeinate = {
				watcher = {
					systemDidWake = 1,
					new = function()
						local object = {}
						function object:start() native.started = native.started + 1; return self end
						function object:stop() native.stopped = native.stopped + 1; return self end
						return object
					end,
				},
			},
		})
		local owner = AutoCheck.start_session({
			-- Never: the session starts without arming a timer or sending a request.
			state = { update_check_interval_seconds = 0 },
			save = function() return true end,
			channel = function() return "dev" end,
			is_paused = function() return false end,
			on_available = function() end,
		})
		helpers.assert_eq(native.started, 1, "the session watches for wakes")
		helpers.assert_eq(owner.interval(), 0)
		owner.on_wake()
		helpers.assert_true(owner.stop(), "the session stops cleanly")
		helpers.assert_eq(native.stopped, 1, "stopping the session stops the wake watcher")
		package.loaded["updater.engine.auto_check"] = nil
	end)

	helpers.it("retains failed startup cleanup until the next session retries it", function()
		local AutoCheck = load_module()
		local old_new, old_config = AutoCheck.new, AutoCheck.load_config
		local created, first_stops = 0, 0
		local ok, err = pcall(function()
			helpers.with_stub_scope({ "core.events.wake_watcher", "core.network.adapters.http_client", "core.fs.adapters.storage",
				"core.events.timer_scheduler" }, function()
				package.loaded["core.events.wake_watcher"] = { new = function() return {
					start = function() return true end, stop = function() return true end,
				} end }
				package.loaded["core.network.adapters.http_client"] = { new = function() return {} end }
				package.loaded["core.fs.adapters.storage"] = {}
				package.loaded["core.events.timer_scheduler"] = {}
				AutoCheck.load_config = function() return { timeout_sec = 1 } end
				AutoCheck.new = function()
					created = created + 1
					local id = created
					return {
						on_wake = function() end,
						start = function() return id ~= 1 end,
						stop = function()
							if id == 1 then first_stops = first_stops + 1; return first_stops > 2 end
							return true
						end,
					}
				end
				local started = pcall(AutoCheck.start_session, {})
				helpers.assert_eq(started, false)
				helpers.assert_eq(first_stops, 1)
				helpers.assert_eq(pcall(AutoCheck.start_session, {}), false, "unreleased cleanup blocks a successor")
				helpers.assert_eq(created, 1)
				local owner = AutoCheck.start_session({})
				helpers.assert_eq(first_stops, 3, "the previous owner is retried before its successor")
				helpers.assert_true(owner.stop())
			end)
		end)
		AutoCheck.new, AutoCheck.load_config = old_new, old_config
		if not ok then error(err, 0) end
	end)

	-- Windows opens its update prompt from the balloon; here a click on the
	-- notification asks Sparkle for the found release on its channel.
	helpers.it("announces a release with a click that asks Sparkle for it", function()
		local sent, checks = {}, {}
		local previous = {
			notifications = package.loaded["core.ui.engine.notifications"],
			launcher = package.loaded["updater.adapters.update_launcher"],
		}
		package.loaded["core.ui.engine.notifications"] = {
			notify = function(title, body, kind, on_click)
				sent[#sent + 1] = { title = title, body = body, kind = kind, on_click = on_click }
				return true
			end,
		}
		package.loaded["updater.adapters.update_launcher"] = {
			request_check = function(channel) checks[#checks + 1] = channel; return true end,
		}
		local ok, err = pcall(function()
			local AutoCheck = load_module()
			helpers.assert_true(AutoCheck.announce({ tag = "v1.0.1-dev.150%", channel = "dev" }))
			helpers.assert_eq(#sent, 1, "one notification")
			helpers.assert_true(sent[1].body:find("v1.0.1-dev.150%", 1, true) ~= nil,
				"the body names the release, a % included")
			-- Notify only: Sparkle hears of the release on the click, never before.
			helpers.assert_eq(#checks, 0, "nothing asks Sparkle for the release before the click")
			sent[1].on_click()
			helpers.assert_eq(checks, { "dev" }, "the click asks Sparkle for the release's channel")
		end)
		package.loaded["core.ui.engine.notifications"] = previous.notifications
		package.loaded["updater.adapters.update_launcher"] = previous.launcher
		package.loaded["updater.engine.auto_check"] = nil
		if not ok then error(err, 0) end
	end)

	helpers.it("never is never checked", function()
		local ctx = build({ now = T0, state = { update_check_interval_seconds = 0 }, record = { seed = SEED } })
		helpers.assert_true(ctx.owner.start())
		helpers.assert_eq(#ctx.timers, 0, "no timer is armed when checks are off")
	end)
end)

-- A list where the installed dev.140 is listed, dev.150 is newer on its own
-- channel and a stable release was published after the installed build.
local MIXED = '[{"tag_name":"v1.0.0","prerelease":false,"published_at":"2026-09-03T00:00:00Z",' .. MAC_ASSETS .. '},'
	.. '{"tag_name":"v1.0.1-dev.150","prerelease":true,"published_at":"2026-09-02T00:00:00Z",' .. MAC_ASSETS .. '},'
	.. '{"tag_name":"v1.0.1-dev.140","prerelease":true,"published_at":"2026-08-01T00:00:00Z",' .. MAC_ASSETS .. '}]'

local UP_TO_DATE = '[{"tag_name":"v1.0.1-dev.140","prerelease":true,"published_at":"2026-08-01T00:00:00Z",' .. MAC_ASSETS .. '},'
	.. '{"tag_name":"v1.0.1-dev.139","prerelease":true,"published_at":"2026-07-31T00:00:00Z",' .. MAC_ASSETS .. '}]'

--- Runs one manual check and returns its answers.
local function check_now(ctx, channel)
	local answers = {}
	local dispatched = ctx.owner.check_now(channel, function(result) answers[#answers + 1] = result end)
	return answers, dispatched
end

helpers.describe("updater.auto_check (macOS): the manual check answers the update-check window", function()
	helpers.it("answers a manual check without overwriting an unreadable record", function()
		local original = { seed = SEED, last_check_at = T0 - 120, last_notified_tag = "v1.0.1-dev.149" }
		local ctx = build({ now = T0, record = original,
			responses = { { ok = true, status = 200, body = MIXED, headers = {} } } })
		ctx.record_read_error = true
		local answers = check_now(ctx, "dev")
		helpers.assert_eq(answers[1].latest, "v1.0.1-dev.150")
		helpers.assert_eq(ctx.values[ctx.state_key], original)
	end)
	helpers.it("a late automatic check cannot overwrite a newer manual check", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		helpers.assert_true(ctx.owner.start())
		ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
		fire(ctx)
		local manual = check_now(ctx, "dev")
		ctx.pending[2]({ ok = true, status = 200, body = MIXED, headers = { etag = '"new"' } })
		helpers.assert_eq(manual[1].latest, "v1.0.1-dev.150")
		ctx.pending[1]({ ok = true, status = 200, body = UP_TO_DATE, headers = { etag = '"old"' } })
		helpers.assert_eq(ctx.owner.latest().tag, "v1.0.1-dev.150")
		helpers.assert_eq(ctx.values[ctx.list_key].etag, '"new"')
		helpers.assert_eq(#ctx.announced, 0)
	end)

	helpers.it("a late manual check cannot overwrite a newer automatic check", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		helpers.assert_true(ctx.owner.start())
		local manual = check_now(ctx, "dev")
		ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
		fire(ctx)
		ctx.pending[2]({ ok = true, status = 200, body = MIXED, headers = { etag = '"new"' } })
		ctx.pending[1]({ ok = true, status = 200, body = UP_TO_DATE, headers = { etag = '"old"' } })
		helpers.assert_eq(manual[1].latest, "v1.0.1-dev.140")
		helpers.assert_eq(ctx.owner.latest().tag, "v1.0.1-dev.150")
		helpers.assert_eq(ctx.values[ctx.list_key].etag, '"new"')
	end)
	helpers.it("a late older manual check cannot replace the latest result", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		local older = check_now(ctx, "dev")
		local newer = check_now(ctx, "dev")
		ctx.pending[2]({ ok = true, status = 200, body = MIXED, headers = { etag = '"new"' } })
		helpers.assert_eq(newer[1].latest, "v1.0.1-dev.150")
		ctx.pending[1]({ ok = true, status = 200, body = UP_TO_DATE, headers = { etag = '"old"' } })
		helpers.assert_eq(older[1].latest, "v1.0.1-dev.140", "the older window still gets its own answer")
		helpers.assert_eq(ctx.owner.latest().tag, "v1.0.1-dev.150", "the newer check owns the About row")
		helpers.assert_eq(ctx.values[ctx.list_key].etag, '"new"', "the older response cannot replace the list cache")
	end)
	helpers.it("a late older failure cannot replace a newer successful check record", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		local older = check_now(ctx, "dev")
		check_now(ctx, "dev")
		ctx.pending[2]({ ok = true, status = 200, body = MIXED, headers = {} })
		ctx.pending[1]({ ok = true, status = 200, body = "[", headers = {} })
		helpers.assert_eq(older[1].reason_key, "updater.parse_failed")
		helpers.assert_eq(ctx.values[ctx.state_key].failures, 0)
		helpers.assert_eq(ctx.values[ctx.state_key].last_notified_tag, "v1.0.1-dev.150")
	end)
	helpers.it("pairs each 304 with the list used by its own request", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true,
			list_copy = { url = URL, etag = '"old"', body = UP_TO_DATE } })
		local first = check_now(ctx, "dev")
		local second = check_now(ctx, "dev")
		helpers.assert_eq(ctx.requests[1].headers["If-None-Match"], '"old"')
		ctx.pending[2]({ ok = true, status = 200, body = MIXED, headers = { etag = '"new"' } })
		helpers.assert_eq(second[1].latest, "v1.0.1-dev.150")
		ctx.pending[1]({ ok = false, status = 304, headers = {} })
		helpers.assert_eq(first[1].latest, "v1.0.1-dev.140", "304 answers only its own validator")
	end)
	helpers.it("does not answer an unconditional 304 from another request's cache", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		local first = check_now(ctx, "dev")
		check_now(ctx, "dev")
		helpers.assert_nil(ctx.requests[1].headers["If-None-Match"])
		ctx.pending[2]({ ok = true, status = 200, body = MIXED, headers = { etag = '"new"' } })
		ctx.pending[1]({ ok = false, status = 304, headers = {} })
		helpers.assert_eq(#first, 0, "an unassociated 304 triggers fallback")
		helpers.assert_eq(ctx.requests[3].url, FEED_URL)
	end)
	helpers.it("ignores duplicate API callbacks while the fallback feed is pending", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		local answers = check_now(ctx, "dev")
		ctx.pending[1]({ ok = false, status = 500, error = "HTTP 500" })
		helpers.assert_eq(#ctx.pending, 2)
		ctx.pending[1]({ ok = true, status = 200, body = MIXED, headers = {} })
		helpers.assert_eq(#answers, 0, "the first completion owns the pending fallback")
		ctx.pending[2]({ ok = false, status = 500, error = "HTTP 500" })
		helpers.assert_eq(#answers, 1)
		-- GitHub answered 500: the service is unavailable, the app did not fail
		helpers.assert_eq(answers[1].state, "unavailable")
		helpers.assert_eq(answers[1].reason_key, "update_check.unavailable")
	end)

	-- Maintainer report 2026-12-18: with the Internet cut, the check showed an
	-- error with a Report button although nothing in the app had failed.
	helpers.it("offline-update-check: an HTTP 503 says the service is unavailable", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		local answers = check_now(ctx, "dev")
		ctx.pending[1]({ ok = false, status = 503, error = "HTTP 503", headers = {} })
		ctx.pending[2]({ ok = false, status = 0, headers = {}, error = "native offline (exit 74)" })
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1].state, "unavailable")
		helpers.assert_eq(answers[1].reason_key, "update_check.unavailable")
	end)
	helpers.it("offline-update-check: a malformed list stays the app's error", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		local answers = check_now(ctx, "dev")
		ctx.pending[1]({ ok = true, status = 200, body = "[", headers = {} })
		helpers.assert_eq(answers[1].state, "error")
		helpers.assert_eq(answers[1].reason_key, "updater.parse_failed")
	end)

	-- UPD-06: an exhausted rate limit read « Could not reach GitHub »
	helpers.it("upd-06: names an exhausted rate limit once the feed failed too", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		local answers = check_now(ctx, "dev")
		ctx.pending[1]({ ok = false, status = 403, error = "HTTP 403",
			headers = { ["X-RateLimit-Remaining"] = "0", ["X-RateLimit-Reset"] = "86400" } })
		ctx.pending[2]({ ok = false, status = 500, error = "HTTP 500" })
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1].reason_key, "update_check.error_rate_limited")
		helpers.assert_contains(answers[1].detail, "rate limit is exhausted")
	end)

	-- UPD-13: hs.http gave status -1 and a localized sentence, so a refusing
	-- proxy, an offline Mac or a refused certificate read « Could not reach
	-- GitHub ». The worker's closed reason now reaches the window through its
	-- receipt, by the vectors Linux and the shared contract replay.
	local Protocol = require("core.network.engine.managed_http_protocol")
	local corpus_file = assert(io.open(helpers.shared("tests/corpus/updater/check_session_vectors.json"), "rb"))
	local native_receipts = Json.decode(corpus_file:read("*a")).native_receipts
	corpus_file:close()
	for _, vector in ipairs(native_receipts) do
		helpers.it("upd-13: " .. vector.id, function()
			helpers.assert_eq(Protocol.failure_receipt(vector.terminal), vector.receipt,
				"the worker protocol proves the corpus receipt")
			local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
			local answers = check_now(ctx, "dev")
			-- The worker's own stdout: one terminal frame naming the reason
			local terminal = '{"version":1,"success":false,"reason":"' .. vector.terminal .. '"}'
			ctx.pending[1](Protocol.result(74, string.pack(">I4", #terminal + 1)
				.. string.char(Protocol.TAG_TERMINAL) .. terminal))
			helpers.assert_eq(ctx.requests[2].url, FEED_URL, "the feed is still read")
			ctx.pending[2]({ ok = false, status = 0, headers = {}, error = "native offline (exit 74)" })
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(answers[1].reason_key, vector.expect)
			-- offline-update-check: an offline Mac or a refused connection is a
			-- calm notice, a timeout an unavailable service, never the app's error
			helpers.assert_eq(answers[1].state, vector.expect_state, "the phase")
		end)
	end

	-- Maintainer report 2026-12-18: an offline Mac logged WARNING « Background
	-- check failed » at every scheduled check, so the errors file filled with
	-- a fault that was none. The background check now reads the worker's receipt.
	for _, case in ipairs({
		{ terminal = "offline", offline = true },
		{ terminal = "connect", offline = true },
		{ terminal = "certificate", offline = false },
	}) do
		helpers.it("offline-update-check: a background " .. case.terminal .. " failure logs at "
			.. (case.offline and "INFO" or "WARNING"), function()
			local previous = package.loaded["core.logger.engine.logger"]
			local stub = helpers.make_logger_stub()
			local lines = { info = {}, warn = {} }
			stub.info = function(_, message, ...) lines.info[#lines.info + 1] = string.format(message, ...) end
			stub.warn = function(_, message, ...) lines.warn[#lines.warn + 1] = string.format(message, ...) end
			package.loaded["core.logger.engine.logger"] = stub
			local ok, err = pcall(function()
				local terminal = '{"version":1,"success":false,"reason":"' .. case.terminal .. '"}'
				local ctx = build({ now = T0, record = { seed = SEED }, responses = {
					Protocol.result(74, string.pack(">I4", #terminal + 1) .. string.char(Protocol.TAG_TERMINAL) .. terminal),
					{ ok = false, status = 0, headers = {}, error = "native " .. case.terminal .. " (exit 74)" },
				} })
				helpers.assert_true(ctx.owner.start())
				ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
				fire(ctx)
				helpers.assert_eq(ctx.requests[2].url, FEED_URL, "the feed is still read")
				helpers.assert_eq(ctx.values[ctx.state_key].failures, 1, "the failure is still counted")
			end)
			package.loaded["core.logger.engine.logger"] = previous
			if not ok then error(err, 0) end
			local warned, calm = false, false
			for _, line in ipairs(lines.warn) do
				if line:find("Background check failed", 1, true) then warned = true end
			end
			for _, line in ipairs(lines.info) do
				if line:find("Background check: offline", 1, true) then calm = true end
			end
			helpers.assert_eq(warned, not case.offline, "only a fault is a WARNING")
			helpers.assert_eq(calm, case.offline, "an offline Mac is logged at INFO")
		end)
	end

	helpers.it("upd-13: the rate limit still wins over a native cause of the feed", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		local answers = check_now(ctx, "dev")
		ctx.pending[1]({ ok = false, status = 403, error = "HTTP 403",
			headers = { ["X-RateLimit-Remaining"] = "0", ["X-RateLimit-Reset"] = "86400" } })
		ctx.pending[2]({ ok = false, status = 0, headers = {}, error = "native proxy (exit 74)",
			failure_receipt = Protocol.failure_receipt("proxy") })
		helpers.assert_eq(answers[1].reason_key, "update_check.error_rate_limited")
	end)

	helpers.it("upd-13: the production session checks through the launcher worker", function()
		local AutoCheck = load_module()
		local old_new, old_config = AutoCheck.new, AutoCheck.load_config
		local workers, worker_opts, seen = {}, {}, nil
		local ok, err = pcall(function()
			helpers.with_stub_scope({ "core.events.wake_watcher", "core.network.adapters.http_client",
				"core.network.adapters.managed_http_worker", "core.fs.adapters.storage", "core.events.timer_scheduler" }, function()
				package.loaded["core.events.wake_watcher"] = { new = function() return {
					start = function() return true end, stop = function() return true end,
				} end }
				package.loaded["core.network.adapters.http_client"] = { new = function() return {} end }
				package.loaded["core.network.adapters.managed_http_worker"] = {
					new = function(opts)
						worker_opts[#worker_opts + 1] = opts
						workers[#workers + 1] = { get = function() end }
						return workers[#workers]
					end,
				}
				package.loaded["core.fs.adapters.storage"] = {}
				package.loaded["core.events.timer_scheduler"] = {}
				AutoCheck.load_config = function() return { timeout_sec = 7 } end
				AutoCheck.new = function(opts)
					seen = opts
					return { on_wake = function() end, start = function() return true end, stop = function() return true end }
				end
				helpers.assert_true(AutoCheck.start_session({}).stop())
			end)
		end)
		AutoCheck.new, AutoCheck.load_config = old_new, old_config
		if not ok then error(err, 0) end
		helpers.assert_eq(#workers, 2, "each check kind owns its own worker transport")
		helpers.assert_true(seen.http == workers[1], "the background check goes through the launcher worker")
		helpers.assert_true(seen.manual_http == workers[2], "the manual check goes through the launcher worker")
		for _, opts in ipairs(worker_opts) do
			helpers.assert_eq(opts.timeout_sec, 7, "the worker gets the configured timeout")
			helpers.assert_eq(type(opts.classify), "function", "the worker classifies its failure receipts")
		end
		helpers.assert_eq(type(seen.failure_contract.classify), "function", "the managed-network contract is passed")
	end)

	helpers.it("offers a newer release of the checked channel without announcing it", function()
		local ctx = build({ now = T0, record = { seed = SEED },
			responses = { { ok = true, status = 200, body = MIXED, headers = {} } } })
		local answers, dispatched = check_now(ctx, "dev")
		helpers.assert_true(dispatched, "the manual check is dispatched")
		helpers.assert_eq(#answers, 1, "one answer")
		helpers.assert_eq(answers[1].state, "available")
		helpers.assert_eq(answers[1].latest, "v1.0.1-dev.150")
		helpers.assert_eq(answers[1].current, "1.0.1-dev.140")
		helpers.assert_eq(answers[1].channel, "dev")
		helpers.assert_eq(answers[1].others, {},
			"the dev view lists main's releases itself: no switch to main is suggested")
		helpers.assert_eq(ctx.owner.latest().tag, "v1.0.1-dev.150", "the About row names the offered release")
		helpers.assert_eq(#ctx.announced, 0, "the window shows it: no notification")
		local record = ctx.values[ctx.state_key]
		helpers.assert_eq(record.last_notified_tag, "v1.0.1-dev.150", "no later announcement of the same release")
		helpers.assert_eq(record.last_check_at, T0, "the manual check is recorded")
		helpers.assert_eq(record.failures, 0)
	end)

	helpers.it("leaves the About row to a channel switched to while the check ran", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		local answers, dispatched = check_now(ctx, "dev")
		helpers.assert_true(dispatched)
		ctx.channel = "main"
		ctx.owner.on_channel_changed()
		ctx.pending[1]({ ok = true, status = 200, body = MIXED, headers = {} })
		helpers.assert_eq(answers[1].state, "available", "the window still gets its answer")
		helpers.assert_nil(ctx.owner.latest(), "the About row offers no release of the previous channel")
		helpers.assert_nil(ctx.values[ctx.state_key].last_notified_tag,
			"a release of the previous channel does not silence the new channel's announcement")
	end)

	helpers.it("does not republish a manual result after the channel changes away and back", function()
		local ctx = build({ now = T0, record = { seed = SEED }, defer = true })
		local answers = check_now(ctx, "dev")
		ctx.channel = "main"
		ctx.owner.on_channel_changed()
		ctx.channel = "dev"
		ctx.owner.on_channel_changed()
		ctx.pending[1]({ ok = true, status = 200, body = MIXED, headers = {} })
		helpers.assert_eq(answers[1].latest, "v1.0.1-dev.150", "the original window still gets its result")
		helpers.assert_nil(ctx.owner.latest(), "a previous channel epoch cannot republish the About row")
		helpers.assert_nil(ctx.values[ctx.state_key].last_notified_tag)
	end)

	-- Field report 2026-11-26: on dev, v1.0.10-dev.179 was offered and v1.0.10
	-- only as a switch to the main channel.
	helpers.it("offers on dev a stable release newer than every prerelease, without a switch", function()
		local list = '[{"tag_name":"v1.0.1","prerelease":false,"published_at":"2026-09-04T00:00:00Z",' .. MAC_ASSETS .. '},'
			.. MIXED:sub(2)
		local ctx = build({ now = T0, record = { seed = SEED },
			responses = { { ok = true, status = 200, body = list, headers = {} } } })
		local answers = check_now(ctx, "dev")
		helpers.assert_eq(answers[1].state, "available")
		helpers.assert_eq(answers[1].channel, "dev", "the check stays on the subscribed channel")
		helpers.assert_eq(answers[1].latest, "v1.0.1")
		helpers.assert_eq(answers[1].others, {})
		helpers.assert_eq(ctx.owner.latest().tag, "v1.0.1", "the About row offers the stable release")
	end)

	helpers.it("says up to date and suggests no more stable channel", function()
		local list = UP_TO_DATE:gsub("^%[", '[{"tag_name":"v1.0.0","prerelease":false,'
			.. '"published_at":"2026-08-05T00:00:00Z",' .. MAC_ASSETS .. '},')
		local ctx = build({ now = T0, record = { seed = SEED },
			responses = { { ok = true, status = 200, body = list, headers = {} } } })
		local answers = check_now(ctx, "dev")
		helpers.assert_eq(answers[1].state, "up_to_date")
		helpers.assert_eq(answers[1].latest, "v1.0.1-dev.140")
		helpers.assert_eq(answers[1].others, {}, "an older stable is neither offered nor suggested")
		helpers.assert_nil(ctx.owner.latest(), "nothing to install on the subscribed channel")
	end)

	helpers.it("says the checked channel has no release yet", function()
		local ctx = build({ now = T0, record = { seed = SEED },
			responses = { { ok = true, status = 200, body = UP_TO_DATE, headers = {} } } })
		local answers = check_now(ctx, "main")
		helpers.assert_eq(answers[1].state, "no_release")
		helpers.assert_eq(answers[1].channel, "main")
		helpers.assert_eq(answers[1].others, {}, "the installed dev build is the newest dev release")
	end)

	helpers.it("answers a failed request with the connection reason and records the failure", function()
		local ctx = build({ now = T0, record = { seed = SEED },
			responses = { { ok = false, status = 0, error = "timed out" } } })
		local answers = check_now(ctx, "dev")
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1].state, "error")
		helpers.assert_eq(answers[1].reason_key, "updater.no_connection")
		helpers.assert_contains(answers[1].detail, "timed out")
		helpers.assert_eq(ctx.values[ctx.state_key].failures, 1)
	end)

	-- Circut-inspired: a failed check says when one last succeeded, and after
	-- a week of failures what may block them, instead of only the error.
	helpers.it("tells when a check last succeeded and flags a week of failures", function()
		local week_ago = T0 - 9 * 86400
		local ctx = build({ now = T0, record = { seed = SEED, last_check_at = T0 - 600,
			last_success_at = week_ago, failures = 20 },
			responses = { { ok = false, status = 0, error = "timed out" } } })
		local answers = check_now(ctx, "dev")
		helpers.assert_eq(answers[1].last_success_at, week_ago, "the last success is named")
		helpers.assert_eq(answers[1].stale, true, "nine days of failures past a daily interval are flagged")
		local fresh = build({ now = T0, record = { seed = SEED, last_check_at = T0 - 600,
			last_success_at = T0 - 3600, failures = 0 },
			responses = { { ok = false, status = 0, error = "timed out" } } })
		local recent = check_now(fresh, "dev")
		helpers.assert_eq(recent[1].last_success_at, T0 - 3600)
		helpers.assert_eq(recent[1].stale, false, "an hour-old success is not flagged")
	end)

	helpers.it("stores the fields it reads from a listed release with its ETag", function()
		local ctx = build({ now = T0, record = { seed = SEED },
			responses = { { ok = true, status = 200, body = LIST, headers = { ETag = '"v1"' } } } })
		check_now(ctx, "dev")
		local copy = ctx.values[ctx.list_key]
		helpers.assert_eq(copy.url, URL)
		helpers.assert_eq(copy.etag, '"v1"')
		local kept = Json.decode(copy.body)
		helpers.assert_eq(#kept, 2)
		helpers.assert_eq(kept[1].tag_name, "v1.0.1-dev.150")
		helpers.assert_eq(kept[1].published_at, "2026-09-02T00:00:00Z")
		helpers.assert_eq(kept[1].prerelease, true)
		local archive = require("tests.support.updater.macos_release_assets").archive_name()
		helpers.assert_eq(#kept[1].assets, 1, "only the macOS archive of the asset list is kept")
		helpers.assert_eq(kept[1].assets[1].name, archive)
		helpers.assert_nil(kept[1].body, "notes are not kept")
	end)

	helpers.it("a restarted owner revalidates the stored copy and reads a 304 from it", function()
		local first = build({ now = T0, record = { seed = SEED },
			responses = { { ok = true, status = 200, body = LIST, headers = { etag = '"v1"' } } } })
		check_now(first, "dev")
		local ctx = build({ now = T0, record = { seed = SEED }, list_copy = first.values[first.list_key],
			responses = { { ok = false, status = 304, headers = {} } } })
		local answers = check_now(ctx, "dev")
		helpers.assert_eq(ctx.requests[1].headers["If-None-Match"], '"v1"')
		helpers.assert_eq(answers[1].state, "available")
		helpers.assert_eq(answers[1].latest, "v1.0.1-dev.150")
	end)

	helpers.it("does not cache or send a malformed release ETag", function()
		for _, etag in ipairs({ "garbage", "   ", '"unfinished' }) do
			local ctx = build({ now = T0, record = { seed = SEED }, responses = {
				{ ok = true, status = 200, body = LIST, headers = { etag = etag } },
				{ ok = true, status = 200, body = LIST, headers = {} },
			} })
			check_now(ctx, "dev")
			helpers.assert_nil(ctx.values[ctx.list_key], "an invalid validator must not be saved")
			check_now(ctx, "dev")
			helpers.assert_nil(ctx.requests[2].headers["If-None-Match"])
		end
		local restored = build({ now = T0, record = { seed = SEED },
			list_copy = { url = URL, etag = "garbage", body = LIST },
			responses = { { ok = true, status = 200, body = LIST, headers = {} } } })
		check_now(restored, "dev")
		helpers.assert_nil(restored.requests[1].headers["If-None-Match"], "a restored invalid ETag is dropped")
	end)

	helpers.it("drops a stored copy of another list URL and sends a full request", function()
		local ctx = build({ now = T0, record = { seed = SEED },
			list_copy = { url = URL .. "&page=2", etag = '"v1"', body = "[]" },
			responses = { { ok = true, status = 200, body = LIST, headers = {} } } })
		check_now(ctx, "dev")
		helpers.assert_nil(ctx.requests[1].headers["If-None-Match"], "no validator from another list")
		helpers.assert_nil(ctx.values[ctx.list_key], "a response without an ETag leaves no copy")
	end)

	helpers.it("drops a damaged stored list before sending a conditional request", function()
		for _, body in ipairs({ '[{"tag_name":"v1.0.1-dev.150"', '[{}]' }) do
			local ctx = build({ now = T0, record = { seed = SEED },
				list_copy = { url = URL, etag = '"v1"', body = body },
				responses = { { ok = true, status = 200, body = LIST, headers = {} } } })
			local answers = check_now(ctx, "dev")
			helpers.assert_nil(ctx.requests[1].headers["If-None-Match"])
			helpers.assert_eq(answers[1].state, "available")
		end
	end)

	helpers.it("names an exhausted GitHub rate limit and its reset time", function()
		local ctx = build({ now = T0, record = { seed = SEED }, responses = { { ok = false, status = 403,
			headers = { ["X-RateLimit-Remaining"] = "0", ["x-ratelimit-reset"] = "86400" } } } })
		local answers = check_now(ctx, "dev")
		-- The window names the limit, not a network failure (UPD-06)
		helpers.assert_eq(answers[1].reason_key, "update_check.error_rate_limited")
		helpers.assert_contains(answers[1].detail, "rate limit is exhausted")
		helpers.assert_contains(answers[1].detail, "1970-01-02 00:00:00 UTC")
	end)

	helpers.it("answers an unusable list with the parse reason", function()
		local ctx = build({ now = T0, record = { seed = SEED },
			responses = { { ok = true, status = 200, body = '[{"name":"no tag"}]', headers = {} } } })
		local answers = check_now(ctx, "dev")
		helpers.assert_eq(answers[1].state, "error")
		helpers.assert_eq(answers[1].reason_key, "updater.parse_failed")
	end)

	helpers.it("answers once when the transport throws", function()
		local ctx = build({ now = T0, record = { seed = SEED }, http_throw = true })
		local answers, dispatched = check_now(ctx, "dev")
		helpers.assert_eq(dispatched, false)
		helpers.assert_eq(#answers, 1, "exactly one answer")
		helpers.assert_eq(answers[1].reason_key, "updater.no_connection")
	end)

	helpers.it("refuses a channel the registry does not declare, without a request", function()
		local ctx = build({ now = T0, record = { seed = SEED } })
		local answers, dispatched = check_now(ctx, "beta")
		helpers.assert_eq(dispatched, false)
		helpers.assert_eq(#ctx.requests, 0, "no request for an unknown channel")
		helpers.assert_eq(answers[1].reason_key, "update_check.error_unexpected")
	end)

	helpers.it("runs while the driver is paused: the user asked for it", function()
		local ctx = build({ now = T0, record = { seed = SEED }, paused = true,
			responses = { { ok = true, status = 200, body = MIXED, headers = {} } } })
		local answers = check_now(ctx, "dev")
		helpers.assert_eq(#ctx.requests, 1)
		helpers.assert_eq(answers[1].state, "available")
	end)

	helpers.it("reuses the session's list on a 304 with the same ETag", function()
		local ctx = build({ now = T0, record = { seed = SEED }, responses = {
			{ ok = true, status = 200, body = MIXED, headers = { ETag = '"abc"' } },
			{ ok = false, status = 304, headers = {} },
		} })
		check_now(ctx, "dev")
		local answers = check_now(ctx, "dev")
		helpers.assert_eq(ctx.requests[2].headers["If-None-Match"], '"abc"', "the second request is conditional")
		helpers.assert_eq(answers[1].state, "available", "the unchanged list still offers the release")
	end)
end)





-- ======================================================================
-- ======================================================================
-- ======= The Atom feed answers when the API gives no list (#99) =======
-- ======================================================================
-- ======================================================================

--- One entry of GitHub's releases feed.
--- @param repo string owner/repo the entry links to.
--- @param tag string URL-encoded tag.
--- @param updated string The entry's <updated>.
--- @return string
local function feed_entry(repo, tag, updated)
	return '<entry><id>tag:github.com,2008:Repository/1/' .. tag .. '</id><updated>' .. updated .. '</updated>'
		.. '<link rel="alternate" type="text/html" href="https://github.com/' .. repo .. '/releases/tag/' .. tag .. '"/>'
		.. '<title>' .. tag .. '</title><content type="html">&lt;p&gt;Notes&lt;/p&gt;</content></entry>'
end

local FEED = '<?xml version="1.0" encoding="UTF-8"?><feed xmlns="http://www.w3.org/2005/Atom">'
	.. feed_entry("adrienm7/ergopti", "v1.0.1-dev.150", "2026-09-02T00:00:00Z")
	.. feed_entry("someone/else", "v9.9.9", "2026-09-03T00:00:00Z")
	.. feed_entry("adrienm7/ergopti", "v1.0.0", "2026-08-05T00:00:00Z")
	.. feed_entry("adrienm7/ergopti", "v1.0.1-dev.149", "2026-09-01T00:00:00Z")
	.. '</feed>'

local RATE_LIMITED = { ok = false, status = 403,
	headers = { ["X-RateLimit-Remaining"] = "0", ["x-ratelimit-reset"] = "86400" } }

helpers.describe("updater.auto_check (macOS): the Atom feed answers when the API gives no list (update-check-feed-99)", function()
	helpers.it("reads the feed's repository tags in order, as the update check's list", function()
		local ReleaseSources = require("updater.engine.release_sources")
		local list = assert(ReleaseSources.feed_release_list(FEED, "adrienm7", "ergopti"))
		helpers.assert_eq(Json.decode(list), {
			{ tag_name = "v1.0.1-dev.150", published_at = "2026-09-02T00:00:00Z" },
			{ tag_name = "v1.0.0", published_at = "2026-08-05T00:00:00Z" },
			{ tag_name = "v1.0.1-dev.149", published_at = "2026-09-01T00:00:00Z" },
		}, "another repository's entry is dropped")
		local encoded = assert(ReleaseSources.feed_release_list('<feed>'
			.. feed_entry("adrienm7/ergopti", "v1.0.0%2Bbuild", '"broken"') .. '</feed>', "adrienm7", "ergopti"))
		helpers.assert_eq(Json.decode(encoded), { { tag_name = "v1.0.0+build", published_at = "" } },
			"an escaped tag is decoded and a non-timestamp date never reaches the JSON")
		helpers.assert_nil(ReleaseSources.feed_release_list("<html>blocked</html>", "adrienm7", "ergopti"))
		helpers.assert_nil(ReleaseSources.feed_release_list("<feed></feed>", "adrienm7", "ergopti"))
	end)

	helpers.it("a manual check offers the release the feed lists when the API rate limit is spent", function()
		local ctx = build({ now = T0, record = { seed = SEED }, responses = {
			RATE_LIMITED, { ok = true, status = 200, body = FEED, headers = {} } } })
		local answers = check_now(ctx, "dev")
		helpers.assert_eq(#ctx.requests, 2, "the API, then the feed")
		helpers.assert_eq(ctx.requests[2].url, FEED_URL)
		helpers.assert_eq(ctx.requests[2].headers.Accept, "application/atom+xml")
		helpers.assert_eq(#answers, 1, "one answer")
		helpers.assert_eq(answers[1].state, "available", "the user can update: Sparkle installs from the appcast")
		helpers.assert_eq(answers[1].latest, "v1.0.1-dev.150")
		helpers.assert_eq(answers[1].others, {})
		helpers.assert_eq(ctx.owner.latest().tag, "v1.0.1-dev.150", "the About row names it too")
		helpers.assert_eq(ctx.values[ctx.state_key].failures, 0, "a check the feed answered succeeded")
		helpers.assert_nil(ctx.values[ctx.list_key], "the feed never replaces the API copy and its ETag")
	end)

	helpers.it("a manual check names both causes when the feed fails too", function()
		local ctx = build({ now = T0, record = { seed = SEED }, responses = {
			RATE_LIMITED, { ok = true, status = 200, body = "<html>proxy page</html>", headers = {} } } })
		local answers = check_now(ctx, "dev")
		-- An exhausted limit is GitHub refusing for a while, not an app failure:
		-- the shared check_result classifies it unavailable (5c48116134).
		helpers.assert_eq(answers[1].state, "unavailable")
		-- The API's exhausted limit names the failure; the detail keeps both causes (UPD-06)
		helpers.assert_eq(answers[1].reason_key, "update_check.error_rate_limited")
		helpers.assert_contains(answers[1].detail, "rate limit is exhausted")
		helpers.assert_contains(answers[1].detail, "Atom feed: HTTP 200 without an Atom feed")
		helpers.assert_eq(ctx.values[ctx.state_key].failures, 1)
	end)

	-- UPD-1 (decided by the maintainer on 2026-11-11): the three drivers read a
	-- 200 that does not open a JSON array as no connection through one shared
	-- rule (updater.release_sources.opens_release_array), then the feed.
	helpers.it("a captive-portal page from the API is no list: the feed answers (upd1-captive-portal)", function()
		local ctx = build({ now = T0, record = { seed = SEED }, responses = {
			{ ok = true, status = 200, body = "<html>Please sign in to the hotel Wi-Fi</html>", headers = {} },
			{ ok = true, status = 200, body = FEED, headers = {} } } })
		local answers = check_now(ctx, "dev")
		helpers.assert_eq(#ctx.requests, 2, "the API, then the feed")
		helpers.assert_eq(ctx.requests[2].url, FEED_URL)
		helpers.assert_eq(answers[1].state, "available")
		helpers.assert_eq(answers[1].latest, "v1.0.1-dev.150")
	end)

	helpers.it("a cut array stays a list that could not be read, with no feed (upd1-captive-portal)", function()
		local ctx = build({ now = T0, record = { seed = SEED }, responses = {
			{ ok = true, status = 200, body = '[{"tag_name":"v1.0.0"}', headers = {} } } })
		local answers = check_now(ctx, "dev")
		helpers.assert_eq(#ctx.requests, 1, "a release list cut short is no connection problem")
		helpers.assert_eq(answers[1].reason_key, "updater.parse_failed")
	end)

	helpers.it("a page opening after a byte-order mark is still read as a list (upd1-captive-portal)", function()
		local ctx = build({ now = T0, record = { seed = SEED }, responses = {
			{ ok = true, status = 200, body = "\239\187\191[]", headers = {} } } })
		local answers = check_now(ctx, "dev")
		helpers.assert_eq(#ctx.requests, 1, "a BOM before the array is the list, not a portal page")
	end)

	helpers.it("a manual check reads no feed for a list the API answered unusable", function()
		local ctx = build({ now = T0, record = { seed = SEED },
			responses = { { ok = true, status = 200, body = '[{"name":"no tag"}]', headers = {} } } })
		local answers = check_now(ctx, "dev")
		helpers.assert_eq(#ctx.requests, 1, "a reachable API with a bad list is no connection problem")
		helpers.assert_eq(answers[1].reason_key, "updater.parse_failed")
	end)

	helpers.it("a background check announces the release the feed lists", function()
		local ctx = build({ now = T0, record = { seed = SEED }, responses = {
			RATE_LIMITED, { ok = true, status = 200, body = FEED, headers = {} } } })
		helpers.assert_true(ctx.owner.start())
		ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
		fire(ctx)
		helpers.assert_eq(#ctx.requests, 2)
		helpers.assert_eq(ctx.requests[2].url, FEED_URL)
		helpers.assert_eq(ctx.announced, { "v1.0.1-dev.150" })
		helpers.assert_eq(ctx.values[ctx.state_key].failures, 0)
		helpers.assert_true(ctx.owner.stop())
	end)
end)

-- v1.1.6-dev.1 to .3 were published by hand with the Windows executables only
-- (2026-12-14): the checks offered the newest dev tag, which Sparkle could not
-- install. They now offer the newest release that carries a macOS archive.
local FOREIGN = '"assets":[{"name":"windows-only.bin","browser_download_url":"https://example.invalid/windows-only.bin"}]'
local HAND_MADE = '[{"tag_name":"v1.1.6-dev.3","prerelease":true,"published_at":"2026-12-14T12:00:00Z",' .. FOREIGN .. '},'
	.. '{"tag_name":"v1.1.6-dev.2","prerelease":true,"published_at":"2026-12-14T11:00:00Z",' .. FOREIGN .. '},'
	.. '{"tag_name":"v1.1.6-dev.1","prerelease":true,"published_at":"2026-12-14T10:00:00Z",' .. MAC_ASSETS .. '},'
	.. '{"tag_name":"v1.0.1","prerelease":false,"published_at":"2026-12-01T00:00:00Z",' .. MAC_ASSETS .. '}]'

--- Records the logger's lines by level while one callback runs.
local function with_logs(callback)
	local Logger = require("core.logger.engine.logger")
	local saved = { info = Logger.info, warn = Logger.warn, error = Logger.error }
	local lines = { info = {}, warn = {}, error = {} }
	for level in pairs(saved) do
		Logger[level] = function(_, fmt, ...) lines[level][#lines[level] + 1] = string.format(fmt, ...) end
	end
	local ok, err = pcall(callback)
	for level, fn in pairs(saved) do Logger[level] = fn end
	if not ok then error(err, 0) end
	return lines
end

local function names_skip(lines, tag)
	for _, line in ipairs(lines) do
		if line:find(tag, 1, true) and line:find("skipped", 1, true) then return true end
	end
	return false
end

helpers.describe("updater.auto_check (macOS): a release for another OS only is skipped", function()
	helpers.it("the real predicate knows the macOS archive from the shared defaults", function()
		local Updater = require("updater.engine")
		helpers.assert_true(Updater.release_carries_platform('{"tag_name":"v1.1.6-dev.1",' .. MAC_ASSETS .. '}'))
		helpers.assert_eq(Updater.release_carries_platform('{"tag_name":"v1.1.6-dev.3",' .. FOREIGN .. '}'), false)
		helpers.assert_eq(Updater.release_carries_platform('{"tag_name":"v1.1.6-dev.3","assets":[]}'), false)
	end)

	helpers.it("a background check announces the newest release with a macOS archive", function()
		local ctx = build({ now = T0, record = { seed = SEED },
			responses = { { ok = true, status = 200, body = HAND_MADE, headers = {} } } })
		local lines = with_logs(function()
			helpers.assert_true(ctx.owner.start())
			ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
			fire(ctx)
		end)
		helpers.assert_eq(ctx.announced, { "v1.1.6-dev.1" }, "the Windows-only releases are skipped")
		helpers.assert_true(names_skip(lines.info, "v1.1.6-dev.3") and names_skip(lines.info, "v1.1.6-dev.2"),
			"each skip is logged at info level")
		helpers.assert_eq(#lines.warn + #lines.error, 0, "a skip is no warning and no error")
		helpers.assert_true(ctx.owner.stop())
	end)

	helpers.it("a manual check names the release it offers, not the newest tag", function()
		local ctx = build({ now = T0, record = { seed = SEED },
			responses = { { ok = true, status = 200, body = HAND_MADE, headers = {} } } })
		local answers
		local lines = with_logs(function() answers = check_now(ctx, "dev") end)
		helpers.assert_eq(answers[1].state, "available")
		helpers.assert_eq(answers[1].latest, "v1.1.6-dev.1")
		helpers.assert_eq(ctx.owner.latest().tag, "v1.1.6-dev.1", "the About row names it too")
		helpers.assert_true(names_skip(lines.info, "v1.1.6-dev.3"), "the skip is logged at info level")
		helpers.assert_eq(#lines.warn + #lines.error, 0, "a skip is no warning and no error")
	end)

	helpers.it("a 304 answered from a restarted owner's stored copy still skips them", function()
		local first = build({ now = T0, record = { seed = SEED },
			responses = { { ok = true, status = 200, body = HAND_MADE, headers = { etag = '"hand"' } } } })
		check_now(first, "dev")
		local ctx = build({ now = T0, record = { seed = SEED }, list_copy = first.values[first.list_key],
			responses = { { ok = false, status = 304, headers = {} } } })
		local answers = check_now(ctx, "dev")
		helpers.assert_eq(ctx.requests[1].headers["If-None-Match"], '"hand"')
		helpers.assert_eq(answers[1].latest, "v1.1.6-dev.1", "the copy keeps which releases carry the archive")
	end)

	helpers.it("the stable channel is unaffected by dev releases without a macOS archive", function()
		local ctx = build({ now = T0, record = { seed = SEED },
			responses = { { ok = true, status = 200, body = HAND_MADE, headers = {} } } })
		local answers = check_now(ctx, "main")
		helpers.assert_eq(answers[1].latest, "v1.0.1")
	end)

	-- The window's other-channel list named dev's v1.1.6-dev.3, Windows files
	-- only, as a release to switch to (newer-elsewhere-platform)
	helpers.it("the other channels name their newest release with a macOS archive (newer-elsewhere-platform)", function()
		local ctx = build({ now = T0, record = { seed = SEED },
			responses = { { ok = true, status = 200, body = HAND_MADE, headers = {} } } })
		local answers = check_now(ctx, "main")
		helpers.assert_eq(answers[1].others, { { channel = "dev", tag = "v1.1.6-dev.1" } })
	end)
end)

-- A Mac below a release's minimum system was offered it, and Sparkle or macOS
-- then refused what the user had accepted (minimum-system, 2026-12-22).
helpers.describe("updater.auto_check (macOS): a release this Mac cannot run is withheld", function()
	local LIST = '[{"tag_name":"v1.4.0","prerelease":false,"published_at":"2027-01-10T10:00:00Z",'
		.. '"body":"Minimum system: macOS 12.3, WebView2 99.0",' .. MAC_ASSETS .. '},'
		.. '{"tag_name":"v1.3.1","prerelease":false,"published_at":"2027-01-09T10:00:00Z",'
		.. '"body":"Minimum system: macOS 11.0",' .. MAC_ASSETS .. '}]'

	--- Runs one callback on a Mac of a given version.
	local function on_macos(version, callback)
		local Updater = require("updater.engine")
		local real = Updater.system_version
		Updater.system_version = function() return version end
		local ok, err = pcall(callback)
		Updater.system_version = real
		if not ok then error(err, 0) end
	end

	helpers.it("a background check announces the newest release this Mac can run", function()
		for _, case in ipairs({ { "11.7.0", "v1.3.1" }, { "12.3.0", "v1.4.0" } }) do
			on_macos(case[1], function()
				local ctx = build({ now = T0, record = { seed = SEED },
					responses = { { ok = true, status = 200, body = LIST, headers = {} } } })
				helpers.assert_true(ctx.owner.start())
				ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
				fire(ctx)
				helpers.assert_eq(ctx.announced, { case[2] })
				helpers.assert_true(ctx.owner.stop())
			end)
		end
	end)

	helpers.it("a manual check names the withheld release and what it needs", function()
		on_macos("11.7.0", function()
			local ctx = build({ now = T0, record = { seed = SEED },
				responses = { { ok = true, status = 200, body = LIST, headers = {} } } })
			local answers = check_now(ctx, "dev")
			helpers.assert_eq(answers[1].latest, "v1.3.1")
			helpers.assert_eq(answers[1].withheld,
				{ tag = "v1.4.0", name = "macOS", minimum = "12.3", current = "11.7.0" })
			helpers.assert_eq(ctx.owner.latest().tag, "v1.3.1", "the About row names the one it can run")
		end)
	end)

	helpers.it("a 304 answered from the stored copy still withholds it", function()
		on_macos("11.7.0", function()
			local first = build({ now = T0, record = { seed = SEED },
				responses = { { ok = true, status = 200, body = LIST, headers = { etag = '"list"' } } } })
			check_now(first, "main")
			local ctx = build({ now = T0, record = { seed = SEED }, list_copy = first.values[first.list_key],
				responses = { { ok = false, status = 304, headers = {} } } })
			helpers.assert_eq(check_now(ctx, "main")[1].latest, "v1.3.1")
		end)
	end)
end)
