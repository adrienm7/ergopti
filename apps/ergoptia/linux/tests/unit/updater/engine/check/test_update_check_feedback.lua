--- linux/tests/unit/updater/engine/check/test_update_check_feedback.lua

--- ==============================================================================
--- MODULE: A Manual Update Check Answers The User (Linux)
--- DESCRIPTION:
--- "Check for updates" used to answer with log lines, or with a notification
--- that named neither the channel nor the other channels. The updater's check
--- now hands the update-check window a structured answer, and the About row
--- opens that window:
--- 1. up to date, a release to offer, no release on the channel, a release
---    whose Linux bundle lacks its checksum, and a failed request each have their
---    phase (a newer release for another OS only is skipped),
---    with every other channel whose latest release is newer than the build;
--- 2. a failure names the reason the window translates;
--- 3. the check row opens the window over the updater and the menu's hooks,
---    and only a window that cannot open falls back to the notification.
--- ==============================================================================

local helpers = require("tests.helpers")

local BUNDLE = "ergoptia-linux.tar.gz"

--- One release object of the GitHub list, with or without the Linux bundle;
--- "no_checksum" publishes the bundle without its checksum.
local function release(tag, published_at, with_bundle)
	local assets = ""
	if with_bundle then
		local base = "https://github.com/adrienm7/ergopti/releases/download/" .. tag .. "/" .. BUNDLE
		assets = '{"name":"' .. BUNDLE .. '","browser_download_url":"' .. base .. '"}'
		if with_bundle ~= "no_checksum" then
			assets = assets .. ',{"name":"' .. BUNDLE .. '.sha256","browser_download_url":"' .. base .. '.sha256"}'
		end
	end
	return '{"tag_name":"' .. tag .. '","prerelease":' .. tostring(tag:find("-dev", 1, true) ~= nil)
		.. ',"published_at":"' .. published_at .. '","assets":[' .. assets .. ']}'
end

--- Runs one manual check over a scripted list and returns the callback's arguments.
--- @param health table|nil { record, now }: the stored check record and the clock.
local function check(list, channel, current, fetch_error, reason, health)
	local M = helpers.load_module("updater.engine.manager")
	local real_fetch, real_version, real_feed = M._fetch_releases, M.current_version, M._fetch_feed
	local real_load, real_now = M._load_check_state, M._now
	if health then
		M._load_check_state = function() return health.record end
		M._now = function() return health.now end
	end
	-- The public feed is the check's second source when the API gave no list; this fixture has none.
	M._fetch_feed = function(callback) callback(nil, "feed unavailable in this fixture"); return true end
	M._fetch_releases = function(_, callback)
		if fetch_error then callback(nil, 0, fetch_error, reason) else callback(list, 200, nil) end
		return true
	end
	M.current_version = function() return current end
	M.clear_cached_release()
	local told = nil
	local ok, err = pcall(M.check_for_updates, channel, function(...) told = { ... } end)
	M._fetch_releases, M.current_version, M._fetch_feed = real_fetch, real_version, real_feed
	M._load_check_state, M._now = real_load, real_now
	M.clear_cached_release()
	if not ok then error(err, 0) end
	helpers.assert_not_nil(told, "the check answers")
	return told
end

helpers.describe("updater: a manual check answers the update-check window (Linux)", function()
	-- Field report 2026-11-26: on dev, v1.0.10-dev.179 was offered and v1.0.10
	-- only as a switch to the main channel.
	helpers.it("offers on dev the stable release over its prereleases, without a switch", function()
		local list = "[" .. release("v1.0.10", "2026-11-26T16:23:00Z", true) .. ","
			.. release("v1.0.10-dev.179", "2026-11-26T14:54:00Z", true) .. ","
			.. release("v1.0.10-dev.170", "2026-11-01T00:00:00Z", true) .. "]"
		local told = check(list, "dev", "1.0.10-dev.170")
		local result = told[4]
		helpers.assert_eq(told[1], true, "the release is available")
		helpers.assert_eq(result.state, "available")
		helpers.assert_eq(result.latest, "v1.0.10")
		helpers.assert_eq(result.current, "1.0.10-dev.170")
		helpers.assert_eq(result.channel, "dev")
		helpers.assert_eq(result.others, {}, "the dev view already offers main's release")
	end)

	helpers.it("offers a newer release with its bundle, and lists a newer other channel", function()
		local list = "[" .. release("v1.0.11-dev.180", "2026-11-27T00:00:00Z", true) .. ","
			.. release("v1.0.10", "2026-11-26T16:23:00Z", true) .. ","
			.. release("v1.0.9", "2026-11-01T00:00:00Z", true) .. "]"
		local told = check(list, "main", "1.0.9")
		local result = told[4]
		helpers.assert_eq(told[1], true, "the release is available")
		helpers.assert_eq(result.state, "available")
		helpers.assert_eq(result.latest, "v1.0.10")
		helpers.assert_eq(result.channel, "main")
		helpers.assert_eq(result.others, { { channel = "dev", tag = "v1.0.11-dev.180" } })
	end)

	helpers.it("says up to date, and a stable release older than the build is not listed", function()
		local list = "[" .. release("v1.0.11-dev.180", "2026-11-27T00:00:00Z", true) .. ","
			.. release("v1.0.10", "2026-11-26T16:23:00Z", true) .. "]"
		local result = check(list, "dev", "1.0.11-dev.180")[4]
		helpers.assert_eq(result.state, "up_to_date")
		helpers.assert_eq(result.latest, "v1.0.11-dev.180")
		helpers.assert_eq(result.others, {})
	end)

	helpers.it("says the channel has no release yet", function()
		local list = "[" .. release("v0.0.0-dev.140", "2026-08-01T00:00:00Z", true) .. "]"
		local result = check(list, "main", "0.0.0-dev.140")[4]
		helpers.assert_eq(result.state, "no_release")
		helpers.assert_eq(result.channel, "main")
	end)

	-- v1.1.6-dev.1 to .3 were published by hand with the Windows executables
	-- only: every Linux check failed with no_asset on the newest dev tag.
	helpers.it("offers the newest release with the Linux bundle, past newer releases for another OS", function()
		local list = "[" .. release("v1.1.6-dev.3", "2026-12-14T12:00:00Z", false) .. ","
			.. release("v1.1.6-dev.2", "2026-12-14T11:00:00Z", false) .. ","
			.. release("v1.1.6-dev.1", "2026-12-14T10:00:00Z", true) .. ","
			.. release("v1.1.5", "2026-12-13T00:00:00Z", true) .. "]"
		local told = check(list, "dev", "1.1.5")
		helpers.assert_eq(told[1], true, "the Linux release is available")
		helpers.assert_eq(told[4].state, "available")
		helpers.assert_eq(told[4].latest, "v1.1.6-dev.1", "the window names the release offered")
		helpers.assert_eq(told[2] and told[2].tag, "v1.1.6-dev.1")
	end)

	-- The other-channel list named dev's v1.1.6-dev.3, Windows files only, as a
	-- release to switch to (newer-elsewhere-platform)
	helpers.it("lists another channel by its newest release with the Linux bundle (newer-elsewhere-platform)", function()
		local list = "[" .. release("v1.1.6-dev.3", "2026-12-14T12:00:00Z", false) .. ","
			.. release("v1.1.6-dev.2", "2026-12-14T11:00:00Z", false) .. ","
			.. release("v1.1.6-dev.1", "2026-12-14T10:00:00Z", true) .. ","
			.. release("v1.1.5", "2026-12-13T00:00:00Z", true) .. "]"
		helpers.assert_eq(check(list, "main", "1.1.5")[4].others, { { channel = "dev", tag = "v1.1.6-dev.1" } })
		local foreign = "[" .. release("v1.1.6-dev.3", "2026-12-14T12:00:00Z", false) .. ","
			.. release("v1.1.5", "2026-12-13T00:00:00Z", true) .. "]"
		helpers.assert_eq(check(foreign, "main", "1.1.5")[4].others, {}, "no dev release carries the bundle")
	end)

	helpers.it("says the channel has no Linux release when none carries the bundle", function()
		local list = "[" .. release("v0.0.0-dev.150", "2026-09-02T00:00:00Z", false) .. "]"
		local told = check(list, "dev", "0.0.0-dev.140")
		helpers.assert_eq(told[1], false, "nothing is installable")
		helpers.assert_eq(told[4].state, "no_release", "a release for another OS is skipped, not a failure")
	end)

	helpers.it("shows a release with the bundle but no checksum as a failure naming it", function()
		local list = "[" .. release("v0.0.0-dev.150", "2026-09-02T00:00:00Z", "no_checksum") .. "]"
		local told = check(list, "dev", "0.0.0-dev.140")
		helpers.assert_eq(told[1], false, "nothing is installable")
		helpers.assert_eq(told[4].state, "error")
		helpers.assert_eq(told[4].reason_key, "update_check.error_no_asset")
		helpers.assert_eq(told[4].latest, "v0.0.0-dev.150", "the reason names the release")
	end)

	helpers.it("names the reason of a failed request", function()
		local offline = check(nil, "dev", "0.0.0-dev.140", "Could not resolve host", "no_connection")[4]
		helpers.assert_eq(offline.state, "error")
		helpers.assert_eq(offline.reason_key, "updater.no_connection")
		helpers.assert_eq(offline.detail, "Could not resolve host; Atom feed: feed unavailable in this fixture",
			"a connection failure names the API and then the public feed it fell back on")
		local garbled = check(nil, "dev", "0.0.0-dev.140", "invalid release page JSON", "parse_failed")[4]
		helpers.assert_eq(garbled.reason_key, "updater.parse_failed")
		local unclassified = check(nil, "dev", "0.0.0-dev.140", "empty body", nil)[4]
		helpers.assert_eq(unclassified.reason_key, "update_check.error_unexpected",
			"a failure without a reason is not shown as a connection failure")
	end)

	-- Circut-inspired: a failed check says when one last succeeded, and after
	-- a week of failures what may block them, instead of only « offline ».
	helpers.it("tells when a check last succeeded and flags a week of failures", function()
		local now = 1700000000
		local stale = check(nil, "dev", "0.0.0-dev.140", "Could not resolve host", "no_connection", {
			now = now,
			record = { seed = "ab12", last_check_at = now, last_success_at = now - 9 * 86400, failures = 12 },
		})
		local recent = check(nil, "dev", "0.0.0-dev.140", "Could not resolve host", "no_connection", {
			now = now,
			record = { seed = "ab12", last_check_at = now, last_success_at = now - 3600, failures = 1 },
		})
		helpers.assert_eq(stale[4].last_success_at, now - 9 * 86400, "the last success is named")
		helpers.assert_eq(stale[4].stale, true, "nine days without a success past a daily interval is flagged")
		helpers.assert_eq(recent[4].last_success_at, now - 3600)
		helpers.assert_eq(recent[4].stale, false, "an hour-old success is not flagged")
	end)

	helpers.it("tags every transport failure with a reason the window knows", function()
		local M = helpers.load_module("updater.engine.manager")
		local real_client = M._http_client
		local answers = {}
		M._http_client = { get = function(_, _, _, callback) callback({ ok = false, status = 0, error = "timeout" }); return true end }
		M._http_client = require("tests.support.updater.release_http_fixture").attach(M._http_client)
		local ok, err = pcall(M._fetch_releases, "dev", function(...) answers[#answers + 1] = { ... } end)
		M._http_client = real_client
		helpers.assert_true(ok, tostring(err))
		helpers.assert_eq(answers[1][4], "no_connection")
	end)

	helpers.it("names an exhausted GitHub rate limit and its reset time", function()
		local M = helpers.load_module("updater.engine.manager")
		local real_client = M._http_client
		local answers = {}
		M._http_client = { get = function(_, _, _, callback)
			callback({ ok = false, status = 403, error = "HTTP 403",
				rate_limit = { remaining = "0", reset = "86400" } })
			return true
		end }
		M._http_client = require("tests.support.updater.release_http_fixture").attach(M._http_client)
		local ok, err = pcall(M._fetch_releases, "dev", function(...) answers[#answers + 1] = { ... } end)
		M._http_client = real_client
		helpers.assert_true(ok, tostring(err))
		helpers.assert_eq(answers[1][4], "no_connection")
		helpers.assert_contains(answers[1][3], "rate limit is exhausted")
		helpers.assert_contains(answers[1][3], "1970-01-02 00:00:00 UTC")
	end)
end)

helpers.describe("menu: the check row opens the update-check window (Linux)", function()
	--- The About rows over a fake updater, with the bridge replaced by a recorder.
	local function check_row(opened)
		local recorded = { opens = {}, checks = 0 }
		local saved = package.loaded["updater.ui.update_check"]
		package.loaded["updater.ui.update_check"] = {
			open = function(ctx) recorded.opens[#recorded.opens + 1] = ctx; return opened end,
		}
		local real = require("updater.engine.manager")
		local fake = {
			CHANNELS = real.CHANNELS, TIMING = real.TIMING, INTERVAL_PRESETS = {},
			get_channel = function() return "dev" end,
			get_check_interval = function() return 3600 end,
			current_version = function() return "0.0.0-dev.133" end,
			get_menu_label = function() return "check" end,
			get_state = function() return "idle" end,
			get_cached_release = function() return nil end,
			check_for_updates = function(_, callback)
				recorded.checks = recorded.checks + 1
				callback(false, nil, nil, { state = "up_to_date", channel = "dev", current = "0.0.0-dev.133", others = {} })
				return true
			end,
		}
		local mb = helpers.load_module("menu.ui.builder.builder")
		local hooks = {
			on_menu_changed = function() end,
			on_update_finished = function() end,
			on_open_today_log = function() return true end,
			on_update_checked = function(result) recorded.notified = result end,
		}
		-- An installed build's rows: the checkout the suite runs from greys them.
		local Installation = require("core.lifecycle.engine.installation")
		local real_is_source_run = Installation.is_source_run
		Installation.is_source_run = function() return false end
		local built, rows = pcall(mb._about_update_rows, {
			updater = fake, on_menu_changed = hooks.on_menu_changed, on_update_finished = hooks.on_update_finished,
			on_open_today_log = hooks.on_open_today_log, on_update_checked = hooks.on_update_checked,
		})
		Installation.is_source_run = real_is_source_run
		if not built then error(rows, 0) end
		for _, row in ipairs(rows) do
			if row.label == "check" then row.action() end
		end
		package.loaded["updater.ui.update_check"] = saved
		recorded.fake, recorded.hooks = fake, hooks
		return recorded
	end

	helpers.it("opens the window over the updater and the menu's hooks", function()
		local recorded = check_row(true)
		helpers.assert_eq(#recorded.opens, 1, "the click opens the update-check window")
		local ctx = recorded.opens[1]
		helpers.assert_true(ctx.updater == recorded.fake, "the window checks through the updater")
		helpers.assert_true(ctx.on_menu_changed == recorded.hooks.on_menu_changed)
		helpers.assert_true(ctx.on_update_finished == recorded.hooks.on_update_finished,
			"an install restarts the daemon through the menu's hook")
		helpers.assert_true(ctx.on_open_today_log == recorded.hooks.on_open_today_log)
		helpers.assert_eq(recorded.checks, 0, "the window runs the check, not the row")
		helpers.assert_nil(recorded.notified, "no notification when the window answers")
	end)

	helpers.it("notifies the answer only when the window cannot open", function()
		local recorded = check_row(false)
		helpers.assert_eq(recorded.checks, 1, "the check still runs")
		helpers.assert_eq(type(recorded.notified), "table", "the answer is notified instead")
		helpers.assert_eq(recorded.notified.state, "up_to_date", "with the check's own structured answer")
	end)
end)

-- The fallback notification read only (available, release, err): a release
-- without the Linux bundle or a channel with no release said « up to date »,
-- a parse failure said « no connection », and a failed check with a release
-- already known said « new version ». Windows words each outcome
-- (Updater_ShowAvailableUpdateCallback); the notice now follows the result
-- the window shows (UPL-002, check-notice-wording).
helpers.describe("updater: the fallback notification words the check's answer (check-notice-wording)", function()
	local Notice = helpers.load_module("updater.engine.check_notice")
	local CheckResult = require("updater.engine.check_result")
	--- A locale double that shows each key with its substitutions.
	local function get(key)
		return key .. "[{1}|{channel}|{tag}|{current}]"
	end
	local function label(id) return "label:" .. id end

	helpers.it("names a release without the Linux checksum, not an up-to-date build (check-notice-wording)", function()
		local list = "[" .. release("v0.0.0-dev.150", "2026-09-02T00:00:00Z", "no_checksum") .. "]"
		local told = check(list, "dev", "0.0.0-dev.140")
		helpers.assert_eq(told[1], false, "nothing to install")
		helpers.assert_eq(Notice.body(told[4], get, label),
			"update_check.error_no_asset[{1}|label:dev|v0.0.0-dev.150|0.0.0-dev.140]")
	end)

	helpers.it("says the channel has no release yet (check-notice-wording)", function()
		local list = "[" .. release("v0.0.0-dev.140", "2026-08-01T00:00:00Z", true) .. "]"
		helpers.assert_eq(Notice.body(check(list, "main", "0.0.0-dev.140")[4], get, label),
			"updater.no_release_on_channel[{1}|label:main|{tag}|{current}]")
	end)

	helpers.it("names a parse failure, not a lost connection (check-notice-wording)", function()
		local told = check(nil, "dev", "0.0.0-dev.140", "the list could not be read", "parse_failed")
		helpers.assert_eq(Notice.body(told[4], get, label),
			"updater.parse_failed[{1}|label:dev|{tag}|0.0.0-dev.140]")
	end)

	helpers.it("reports a failed check as failed, a release being known or not (check-notice-wording)", function()
		local failed = CheckResult.failure({ channel = "dev", current = "0.0.0-dev.140" }, "no_connection", "offline")
		helpers.assert_eq(Notice.body(failed, get, label),
			"updater.no_connection[{1}|label:dev|{tag}|0.0.0-dev.140]")
	end)

	helpers.it("announces an available release and an up-to-date build (check-notice-wording)", function()
		local list = "[" .. release("v0.0.0-dev.150", "2026-09-02T00:00:00Z", true) .. "]"
		helpers.assert_eq(Notice.body(check(list, "dev", "0.0.0-dev.140")[4], get, label),
			"updater.tray_new_version_body[v0.0.0-dev.150|{channel}|{tag}|{current}]")
		helpers.assert_eq(Notice.body(check(list, "dev", "0.0.0-dev.150")[4], get, label),
			"updater.up_to_date[0.0.0-dev.150|{channel}|{tag}|{current}]")
	end)

	-- A background check read from the public feed names a release it cannot
	-- install; Windows says so in the balloon (_Updater_AnnounceCheckOnlyRelease),
	-- Linux sent the plain sentence (UPL-003, check-only-notice).
	helpers.it("says a feed-only release cannot be installed yet (check-only-notice)", function()
		helpers.assert_eq(Notice.release_body({ tag = "v1.4.0", check_only = true }, get),
			"updater.tray_new_version_body[v1.4.0|{channel}|{tag}|{current}] update_check.check_only[{1}|{channel}|{tag}|{current}]")
		helpers.assert_eq(Notice.release_body({ tag = "v1.4.0" }, get),
			"updater.tray_new_version_body[v1.4.0|{channel}|{tag}|{current}]", "an installable release, the plain sentence")
		helpers.assert_eq(Notice.release_body({ tag = "v2.1%-rc1" }, get),
			"updater.tray_new_version_body[v2.1%-rc1|{channel}|{tag}|{current}]", "a % in the tag is text")
	end)

	helpers.it("refuses an answer it cannot read (check-notice-wording)", function()
		helpers.assert_throws(function() Notice.body(nil, get, label) end)
		helpers.assert_throws(function() Notice.body({ state = "checking" }, get, label) end)
	end)
end)

helpers.describe("menu: the About rows of the version and the last check (Linux)", function()
	-- Circut-inspired: the version names a build, and a click opens its notes.
	helpers.it("opens the release notes from the version row", function()
		local shown = {}
		local mb = helpers.load_module("menu.ui.builder.builder")
		local real = require("updater.engine.manager")
		local fake = {
			CHANNELS = real.CHANNELS, TIMING = real.TIMING, INTERVAL_PRESETS = {},
			get_channel = function() return "dev" end,
			get_check_interval = function() return 3600 end,
			get_menu_label = function() return "check" end,
			get_state = function() return "idle" end,
			get_cached_release = function() return nil end,
		}
		local rows = mb._about_update_rows({
			updater = fake,
			webview = { show = function(id) shown[#shown + 1] = id end },
		})
		helpers.assert_true(rows[1].disabled ~= true, "the version row is not greyed")
		helpers.assert_eq(type(rows[1].action), "function", "a click on the version row does something")
		rows[1].action()
		helpers.assert_eq(shown, { "changelog" }, "the click opens the release notes window")
	end)

	helpers.it("(last-check-row) names the found release and closes with the last automatic check", function()
		local mb = helpers.load_module("menu.ui.builder.builder")
		local real = require("updater.engine.manager")
		local get = require("core.i18n.engine.i18n").get
		local record, found = nil, nil
		local up = {
			CHANNELS = real.CHANNELS, TIMING = real.TIMING, INTERVAL_PRESETS = {},
			get_channel = function() return "dev" end,
			get_check_interval = function() return 3600 end,
			get_menu_label = function() return "check" end,
			get_state = function() return "idle" end,
			get_cached_release = function() return found end,
			check_record = function() return record end,
		}
		local rows = mb._about_update_rows({ updater = up })
		local plain = rows[1].label
		helpers.assert_eq(rows[#rows].label, get("menu.about.last_check_never"))
		helpers.assert_true(rows[#rows].disabled == true and rows[#rows].action == nil, "it informs and runs nothing")
		found = { tag = "v9.9.9" }
		rows = mb._about_update_rows({ updater = up })
		helpers.assert_eq(rows[1].label, (get("menu.about.version_pending"):gsub("{(%w+)}", { label = plain, tag = "v9.9.9" })))
	end)
end)
