--- tests/unit/updater/ui/changelog/test_install_page_outcomes.lua

--- ==============================================================================
--- MODULE: Versions Window Install And Restore Outcomes
--- DESCRIPTION:
--- What the page and the log are told when an install, a held restart or a
--- restore is refused, and that nothing runs behind a refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local probe = require("tests.support.changelog_probe")
local with_probe = probe.with_probe

local PREFIX = "changelog_window."

--- Opens a ready window over recording owners.
local function opened(opts, body)
	with_probe(function(env)
		local deps, events = probe.owners(opts)
		env.changelog._deps = deps
		env.ready()
		body(env, events, deps)
	end)
end

--- The same with an API list already published.
local function listed(opts, body, releases)
	opened(opts, function(env, events, deps)
		env.list(releases)
		body(env, events, deps)
	end)
end

local function restore(env)
	env.post({ action = "restore_backup", id = "pre-install-x" })
	return env.last("setRestoreProgress")
end

helpers.describe("changelog install release lookup", function()
	helpers.it("refuses a listed tag that belongs to no channel", function()
		listed(nil, function(env, events)
			env.install("nightly")
			helpers.assert_eq(events, {})
			helpers.assert_eq(env.last("setInstallProgress").reason_key, PREFIX .. "install_error_unknown_release")
		end, { { tag_name = "nightly", assets = {} } })
	end)

	helpers.it("refuses to install from the feed, which names no digest", function()
		opened(nil, function(env, events)
			env.list_feed()
			env.install()
			helpers.assert_eq(events, {})
			helpers.assert_eq(env.last("setInstallProgress").reason_key, PREFIX .. "install_error_no_details")
		end)
	end)

	helpers.it("backs nothing up without a backup owner and logs why", function()
		listed({ no_backup_owner = true }, function(env, events)
			env.install()
			helpers.assert_eq(events, {})
			helpers.assert_eq(env.last("setInstallProgress").reason_key, PREFIX .. "install_error_backup")
			helpers.assert_eq(env.count("error", "backup folder refused"), 1)
		end)
	end)

	helpers.it("escapes a tag that would close the script", function()
		opened(nil, function(env)
			env.install("</script>")
			local raw = env.calls("setInstallProgress")[1]
			helpers.assert_true(raw:find("<", 1, true) == nil, raw)
			helpers.assert_true(raw:find("\\u003c", 1, true) ~= nil, raw)
		end)
	end)
end)

--- Makes the message encoder return no string, or raise.
local function broken_encoder(env, mode)
	env.json.encode = function()
		if mode == "raise" then error("encoder fault") end
		return 5
	end
end

helpers.describe("changelog messages that cannot be encoded", function()
	for _, mode in ipairs({ "return", "raise" }) do
		helpers.it("sends the page nothing when the encoder " .. mode .. "s no string", function()
			local encode = require("core.text.engine.json").encode
			listed(nil, function(env, events)
				env.list_feed()
				broken_encoder(env, mode)
				env.post({ action = "install_through_updater", tag = probe.TAG, channel = "dev" })
				env.post({ action = "restore_backup", id = "pre-install-x" })
				env.post({ action = "fetch", channel = "dev" })
				env.install()
				env.json.encode = encode
				helpers.assert_eq(env.calls("setInstallProgress"), {})
				helpers.assert_eq(env.calls("setRestoreProgress"), {})
				helpers.assert_true(env.count("error", "A Versions page message could not be encoded.") >= 4)
				helpers.assert_eq(events[1], "handoff:dev")
			end)
			require("core.text.engine.json").encode = encode
		end)

		helpers.it("sends no install phase when the encoder " .. mode .. "s no string", function()
			local encode = require("core.text.engine.json").encode
			listed(nil, function(env, events)
				broken_encoder(env, mode)
				env.install()
				env.json.encode = encode
				helpers.assert_eq(env.calls("setInstallProgress"), {})
				helpers.assert_eq(events[#events], "exit:release_install")
			end)
			require("core.text.engine.json").encode = encode
		end)
	end
end)

helpers.describe("changelog held restart", function()
	local function held(opts, body)
		opts.refuse_exit = true
		listed(opts, function(env, events)
			env.install()
			body(env, events)
		end)
	end
	local UNBOUNDED = "could not be bounded (refused)."

	helpers.it("bounds the wait and announces no menu change without an observer", function()
		held({}, function(env, events)
			helpers.assert_eq(events[#events], "expiry:120")
			env.expect("error", "could not be bounded", 0)
			env.expect("error", "The held install could not be announced", 0)
		end)
	end)

	helpers.it("says the wait is unbounded when the timer refuses it", function()
		held({ uncommitted = true }, function(env) env.expect("error", UNBOUNDED) end)
	end)

	helpers.it("arms no expiry without a wait", function()
		held({ wait = false }, function(env, events)
			env.expect("error", UNBOUNDED)
			helpers.assert_eq(events[#events], "exit:release_install")
		end)
	end)

	for _, timer in ipairs({ false, {} }) do
		helpers.it("arms no expiry without a timer, timer=" .. type(timer), function()
			with_probe(function(env)
				local deps = probe.owners({ refuse_exit = true })
				deps.timer = timer or nil
				env.changelog._deps = deps
				env.ready()
				env.list()
				env.install()
				env.expect("error", UNBOUNDED)
			end)
		end)
	end
end)

helpers.describe("changelog restore refusals", function()
	local RESTORE = PREFIX .. "restore_error_"

	for _, case in ipairs({
		{ restore = "missing", reason = "missing" },
		{ restore = "backup", reason = "backup" },
		{ restore = "io", reason = "unexpected" },
	}) do
		helpers.it("names a restore refused as " .. case.restore, function()
			opened({ restore = case.restore }, function(env, events)
				local message = restore(env)
				helpers.assert_eq(message.phase, "failed")
				helpers.assert_eq(message.reason_key, RESTORE .. case.reason)
				helpers.assert_eq(message.backup_path, "/cfg/pre-restore")
				helpers.assert_eq(events, { "restore:pre-install-x" })
			end)
		end)
	end

	helpers.it("names no pre-restore copy when none was made", function()
		opened({ restore = "io", no_pre = true }, function(env)
			helpers.assert_eq(restore(env).backup_path, nil)
		end)
		opened({ no_pre = true }, function(env)
			local message = restore(env)
			helpers.assert_eq(message.phase, "restored")
			helpers.assert_eq(message.backup_path, nil)
		end)
	end)

	helpers.it("names the pre-restore copy and logs a refused reload", function()
		opened({ refuse_reload = true }, function(env)
			local message = restore(env)
			helpers.assert_eq(message.phase, "failed")
			helpers.assert_eq(message.backup_path, "/cfg/pre-restore")
			env.expect("error", "The configuration is restored but the reload was refused: false.")
		end)
	end)

	helpers.it("restores nothing without a backup owner", function()
		opened({ no_backup_owner = true }, function(env, events)
			local message = restore(env)
			helpers.assert_eq(message.phase, "failed")
			helpers.assert_eq(message.reason_key, RESTORE .. "backup")
			helpers.assert_eq(events, {})
		end)
	end)

	helpers.it("restores nothing while a release is being installed", function()
		listed({ defer_stage = true }, function(env, events)
			env.install()
			local before = #events
			local message = restore(env)
			helpers.assert_eq(message.phase, "failed")
			helpers.assert_eq(message.reason_key, RESTORE .. "unexpected")
			helpers.assert_eq(#events, before)
		end)
	end)
end)
