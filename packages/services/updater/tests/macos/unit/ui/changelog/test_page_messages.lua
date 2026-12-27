--- tests/unit/updater/ui/changelog/test_page_messages.lua

--- ==============================================================================
--- MODULE: Versions Window Page Messages And Navigation
--- DESCRIPTION:
--- A page message is data: an unexpected one does nothing, a subscription says
--- how it ended, and native navigation callbacks act only for the live window.
--- ==============================================================================

local helpers = require("tests.helpers")
local probe = require("tests.support.changelog_probe")
local with_probe = probe.with_probe

--- A channel owner whose set() behaves as `set` does.
local function channel_owner(set)
	local owner = { current = "main" }
	owner.get = function() return owner.current end
	owner.set = function(id)
		local result = set(id)
		if result then owner.current = id end
		return result
	end
	owner.subscribe = function() end
	return owner
end

local function subscribe(env, set)
	env.ready({ channel_owner = channel_owner(set) })
	env.post({ action = "set_channel", channel = "dev" })
	return env.calls("setSubscribedChannel")
end

helpers.describe("changelog subscription answers", function()
	helpers.it("confirms a committed subscription", function()
		with_probe(function(env)
			helpers.assert_eq(subscribe(env, function() return true end), { '"dev",true' })
			env.expect("error", "The update channel owner raised", 0)
		end)
	end)

	helpers.it("reports a refusal without logging a fault", function()
		with_probe(function(env)
			helpers.assert_eq(subscribe(env, function() return false end), { '"main",false' })
			env.expect("error", "The update channel owner raised", 0)
		end)
	end)

	helpers.it("logs an owner that raised", function()
		with_probe(function(env)
			helpers.assert_eq(subscribe(env, function() error("storage gone") end), { '"main",false' })
			helpers.assert_eq(env.count("error", "The update channel owner raised: "), 1)
			helpers.assert_eq(env.count("error", "storage gone"), 1)
		end)
	end)

	helpers.it("answers that no channel is held without an owner", function()
		with_probe(function(env)
			env.ready()
			env.post({ action = "set_channel", channel = "dev" })
			helpers.assert_eq(env.calls("setSubscribedChannel"), { "null,false" })
			env.expect("error", "Refused the subscription: the window was opened without an update channel owner.")
		end)
	end)

	helpers.it("pushes a durable change to the open page only", function()
		with_probe(function(env)
			helpers.assert_eq(env.changelog.push_subscribed_channel("dev"), false)
			env.ready()
			helpers.assert_eq(env.changelog.push_subscribed_channel("dev"), true)
		end)
	end)
end)

helpers.describe("changelog unexpected page messages", function()
	helpers.it("ignores what is no message and does not take any string for ready", function()
		with_probe(function(env)
			helpers.assert_true(env.changelog.open())
			env.list()
			local bridge = env.state.bridges[1]
			bridge(nil)
			bridge(5)
			env.post(nil)
			env.post(5)
			env.post("other")
			helpers.assert_eq(env.calls("injectReleases"), {})
			env.post("ready")
			helpers.assert_eq(#env.calls("injectReleases"), 1)
		end)
	end)

	helpers.it("does nothing for install actions with no install, or an unknown action", function()
		with_probe(function(env)
			env.ready()
			env.post({ action = "complete_install_restart" })
			env.post({ action = "install_failure_action", id = "retry" })
			env.post({ action = "unknown", url = probe.REPOSITORY_URL })
			helpers.assert_eq(env.state.urls, {})
			helpers.assert_eq(#env.state.evaluations, 0)
		end)
	end)

	helpers.it("logs a release link only when the system opened it", function()
		with_probe(function(env)
			env.ready()
			env.post({ action = "open_url", url = probe.REPOSITORY_URL })
			env.expect("info", "Opened changelog release URL.")
			env.builder.open_http_url = function() return false end
			env.post({ action = "open_url", url = probe.REPOSITORY_URL })
			env.expect("info", "Opened changelog release URL.")
		end)
	end)

	helpers.it("insists on a function to observe held installs", function()
		with_probe(function(env)
			local ok, err = pcall(env.changelog.set_pending_install_observer, 5)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("the held-install observer must be a function", 1, true) ~= nil, tostring(err))
		end)
	end)
end)

helpers.describe("changelog native window callbacks", function()
	local FINISHED = "didFinishNavigation"

	helpers.it("schedules one labeled flush for a finished navigation only", function()
		with_probe(function(env)
			env.ready()
			local navigate, before = env.state.view.options.on_navigation, #env.state.timers
			helpers.assert_eq(navigate("didStartNavigation"), true)
			helpers.assert_eq(#env.state.timers, before)
			helpers.assert_eq(navigate(FINISHED), true)
			helpers.assert_eq(env.state.timers[#env.state.timers].label, "changelog.navigation")
			env.changelog.close()
			helpers.assert_eq(navigate(FINISHED), false)
		end)
	end)

	helpers.it("accepts one view per construction", function()
		with_probe(function(env)
			env.ready()
			local view = env.state.view
			helpers.assert_eq(view.options.on_webview_created({}), false)
			helpers.assert_true(env.changelog.window() == view)
		end)
	end)
end)
