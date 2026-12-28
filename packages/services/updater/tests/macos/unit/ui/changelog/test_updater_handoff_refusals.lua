--- tests/unit/updater/ui/changelog/test_updater_handoff_refusals.lua

--- ==============================================================================
--- MODULE: Versions Window Updater Hand-Off Refusals And Seeds
--- DESCRIPTION:
--- A refused hand-off tells the page and the log why and never reaches the
--- launcher; the seeds tell a new page what this build can install.
--- ==============================================================================

local helpers = require("tests.helpers")
local probe = require("tests.support.changelog_probe")
local with_probe = probe.with_probe

local PREFIX = "changelog_window.install_error_"

--- Opens a ready window on the feed over recording owners.
local function on_feed(opts, body)
	with_probe(function(env)
		local deps, events = probe.owners(opts)
		env.changelog._deps = deps
		env.ready()
		env.list_feed()
		body(env, events, deps)
	end)
end

local function hand(env, tag, channel)
	return env.changelog._hand_off_to_updater(tag, channel or "dev")
end

--- Asserts one refusal: false, the page reason, the log and no launcher call.
local function assert_refused(env, events, result, reason)
	helpers.assert_eq(result, false)
	helpers.assert_eq(env.last("setInstallProgress"),
		{ tag = probe.TAG, phase = "failed", reason_key = PREFIX .. reason })
	for _, event in ipairs(events) do helpers.assert_true(event:find("handoff:", 1, true) == nil, event) end
end

helpers.describe("changelog updater hand-off", function()
	helpers.it("offers the feed's tags to the newest-release rule and hands over the channel", function()
		on_feed(nil, function(env, events)
			helpers.assert_eq(hand(env, probe.TAG), true)
			helpers.assert_eq(events.offered,
				{ tags = { probe.TAG }, channel = "dev", current = "0.0.0-dev.140", installed = "dev" })
			helpers.assert_eq(events[#events], "handoff:dev")
			env.expect("info", "Handed " .. probe.TAG .. " to Sparkle on channel dev: ")
			helpers.assert_eq(env.last("setInstallProgress"), { tag = probe.TAG, phase = "handed_off" })
		end)
	end)

	for _, tag in ipairs({ "", 7 }) do
		helpers.it("refuses a hand-off without a release tag: " .. type(tag), function()
			on_feed(nil, function(env, events)
				helpers.assert_eq(hand(env, tag), false)
				helpers.assert_eq(events, {})
				helpers.assert_eq(env.calls("setInstallProgress"), {})
				env.expect("error", "Refused an updater hand-off without a release tag.")
			end)
		end)
	end

	helpers.it("refuses a build that cannot install", function()
		on_feed({ source = true }, function(env, events)
			assert_refused(env, events, hand(env, probe.TAG), "unexpected")
			env.expect("error", "Refused to hand " .. probe.TAG
				.. " to the updater: this build cannot install a release (changelog_window.install_blocked_source).")
		end)
	end)

	helpers.it("refuses a channel outside the registry", function()
		on_feed(nil, function(env, events)
			assert_refused(env, events, hand(env, probe.TAG, "beta"), "unexpected")
			env.expect("warn", "Refused the updater hand-off: 'beta' is not a registry channel.")
		end)
	end)

	helpers.it("refuses a tag the newest-release rule does not name", function()
		on_feed({ newest = "v9.9.9" }, function(env, events)
			assert_refused(env, events, hand(env, probe.TAG), "no_details")
			env.expect("warn", "Refused to hand " .. probe.TAG .. " to the updater: Sparkle installs only the newest "
				.. "release it would offer on channel dev (v9.9.9).")
		end)
	end)

end)

helpers.describe("changelog updater hand-off the window cannot make", function()
	helpers.it("refuses an API list, which installs directly", function()
		with_probe(function(env)
			local deps, events = probe.owners()
			env.changelog._deps = deps
			env.ready()
			env.list()
			assert_refused(env, events, hand(env, probe.TAG), "unknown_release")
			env.expect("error", "Refused to hand " .. probe.TAG
				.. " to the updater: the window's list is not the release feed.")
		end)
	end)

	helpers.it("refuses while another release is installing", function()
		with_probe(function(env)
			local deps, events = probe.owners({ defer_stage = true })
			env.changelog._deps = deps
			env.ready()
			env.list()
			env.install()
			assert_refused(env, events, hand(env, probe.TAG), "busy")
			env.expect("warn", "Refused to hand " .. probe.TAG .. " to the updater while another release is being installed.")
		end)
	end)

	for _, case in ipairs({ { opts = { handoff_refused = true }, detail = "refused" },
		{ opts = { handoff_raises = true }, detail = "launcher gone" } }) do
		helpers.it("reports a launcher that did not take it: " .. case.detail, function()
			on_feed(case.opts, function(env)
				helpers.assert_eq(hand(env, probe.TAG), false)
				helpers.assert_eq(env.last("setInstallProgress").reason_key, PREFIX .. "handoff")
				helpers.assert_eq(env.count("error", "The updater did not take the hand-off of " .. probe.TAG .. ": "), 1)
				helpers.assert_eq(env.count("error", case.detail), 1)
			end)
		end)
	end
end)

helpers.describe("changelog install seeds", function()
	helpers.it("seeds an empty state exactly", function()
		with_probe(function(env)
			env.changelog._deps = probe.owners({ no_system_version = true })
			helpers.assert_eq(env.changelog._install_seed(), 'window.__installed_version="0.0.0-dev.140";'
				.. 'window.__install_blocked_key="";window.__restorable_backup=null;window.__install_pending=null;'
				.. 'window.__feed_install_handoff=true;window.__running_system='
				.. env.json.encode({ name = "macOS", version = "" }) .. ";")
		end)
	end)

	helpers.it("logs and offers no button when an owner fails", function()
		with_probe(function(env)
			local deps = probe.owners()
			deps.updater.current_version = function() error("no version") end
			env.changelog._deps = deps
			helpers.assert_eq(env.changelog._install_seed(), "")
			env.expect("error", "The Versions page gets no install buttons: ")
			helpers.assert_eq(env.count("error", "no version"), 1)
		end)
	end)

	helpers.it("takes its owners from the driver when a test names none", function()
		with_probe(function(env)
			local deps = probe.owners()
			local names = {
				["updater.engine"] = deps.updater,
				["updater.engine.config_backup"] = deps.backup,
				["updater.engine.release_installer"] = deps.installer,
				["core.lifecycle.engine.shutdown.termination_coordinator"] = deps.coordinator,
				["updater.engine.feed_handoff"] = deps.handoff,
				["core.events.timer_scheduler"] = deps.timer,
			}
			local previous = {}
			for name, port in pairs(names) do
				previous[name] = package.loaded[name]
				package.loaded[name] = port
			end
			env.changelog._deps = nil
			local ok, err = pcall(function()
				helpers.assert_true(env.changelog._install_seed():find('"0.0.0-dev.140"', 1, true) ~= nil)
				env.ready()
				env.list()
				env.install()
			end)
			for name in pairs(names) do package.loaded[name] = previous[name] end
			if not ok then error(err, 0) end
			helpers.assert_eq(env.last("setInstallProgress").phase, "restarting")
		end)
	end)
end)
