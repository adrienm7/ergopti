--- tests/unit/updater/ui/changelog/test_window_close_obligations.lua

--- ==============================================================================
--- MODULE: Versions Window Close And Reuse Obligations
--- DESCRIPTION:
--- A window is retired only by its own native events, releases its view, bridge
--- and channel owner exactly once, and an open one is reused safely.
--- ==============================================================================

local helpers = require("tests.helpers")
local probe = require("tests.support.changelog_probe")
local with_probe = probe.with_probe

--- A channel owner recording its subscriptions.
local function channel_owner()
	local owner = { subscriptions = {} }
	owner.get = function() return "dev" end
	owner.set = function() return true end
	owner.subscribe = function(name, fn) owner.subscriptions[#owner.subscriptions + 1] = { name, fn } end
	return owner
end

--- Counts the handler releases asked of each controller.
local function count_releases()
	local create, releases = hs.webview.usercontent.new, {}
	hs.webview.usercontent.new = function(name)
		local controller = create(name)
		local set = controller.setCallback
		controller.setCallback = function(self, fn)
			if fn == nil then releases[#releases + 1] = controller end
			return set(self, fn)
		end
		return controller
	end
	return releases
end

helpers.describe("changelog close", function()
	helpers.it("answers true and logs nothing when no window was open", function()
		with_probe(function(env)
			helpers.assert_eq(env.changelog.close(), true)
			env.expect("info", "Changelog window closed.", 0)
		end)
	end)

	helpers.it("deletes the view once and releases the bridge once", function()
		with_probe(function(env)
			local releases = count_releases()
			env.ready()
			helpers.assert_true(env.changelog.window() == env.state.view)
			helpers.assert_eq(env.changelog.close(), true)
			helpers.assert_eq(env.changelog.window(), nil)
			env.expect("info", "Changelog window closed.")
			env.ready()
			helpers.assert_eq(#releases, 1)
			helpers.assert_eq(env.state.deletes, 1)
		end)
	end)

	helpers.it("deletes nothing after the native window already closed", function()
		with_probe(function(env)
			env.ready()
			env.state.view.options.on_close()
			helpers.assert_eq(env.state.deletes, 0)
			helpers.assert_eq(env.changelog.window(), nil)
		end)
	end)

	helpers.it("ignores the late native close of a previous window", function()
		with_probe(function(env)
			env.ready()
			local former = env.state.view
			env.changelog.close()
			env.ready()
			former.options.on_close()
			helpers.assert_true(env.changelog.window() == env.state.view)
			env.list()
			helpers.assert_eq(#env.calls("injectReleases"), 1)
		end)
	end)

end)

helpers.describe("changelog close that does not commit", function()
	helpers.it("refuses a close requested while its view is being deleted", function()
		with_probe(function(env)
			env.ready()
			local view, nested = env.state.view, nil
			local delete = view.delete
			view.delete = function(self)
				view.delete = delete
				nested = env.changelog.close()
				return delete(self)
			end
			helpers.assert_eq(env.changelog.close(), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(env.state.deletes, 1)
		end)
	end)

	helpers.it("keeps a view whose deletion closed it and then raised", function()
		with_probe(function(env)
			env.ready()
			local view = env.state.view
			view.delete = function()
				view.options.on_close()
				error("deletion fault")
			end
			helpers.assert_eq(env.changelog.close(), false)
			helpers.assert_eq(env.changelog.open(), false)
			helpers.assert_eq(env.state.creates, 1)
			env.expect("error", "Changelog window close did not commit; exact WebView retained (error content withheld).", 2)
		end)
	end)

	helpers.it("keeps a bridge whose release answers another object", function()
		with_probe(function(env)
			env.ready()
			local controller = env.state.view.options.usercontent
			local set = controller.setCallback
			controller.setCallback = function(self, fn) set(self, fn); return {} end
			helpers.assert_eq(env.changelog.close(), false)
			env.expect("error", "Changelog bridge release did not commit; exact controller retained (error content withheld).")
			helpers.assert_eq(env.changelog.open(), false)
			controller.setCallback = set
			helpers.assert_eq(env.changelog.open(), true)
		end)
	end)

	helpers.it("forgets the channel owner of the closed window", function()
		with_probe(function(env)
			local owner = channel_owner()
			env.ready({ channel_owner = owner })
			env.changelog.close()
			env.ready()
			helpers.assert_eq(env.seed():find("window.__subscribed_channel", 1, true), nil)
		end)
	end)
end)

helpers.describe("changelog channel owner", function()
	for _, mode in ipairs({ "string", "get", "set", "subscribe" }) do
		helpers.it("refuses an owner without " .. mode, function()
			with_probe(function(env)
				local owner = channel_owner()
				if mode == "string" then owner = "dev" else owner[mode] = nil end
				helpers.assert_eq(env.changelog.open({ channel_owner = owner }), false)
				helpers.assert_eq(env.state.creates, 0)
				env.expect("error", "Refused to open the changelog: the channel owner is not an update-channel owner.")
			end)
		end)
	end

	helpers.it("adopts the owner of a reopen and tells the open page", function()
		with_probe(function(env)
			env.ready()
			local owner = channel_owner()
			helpers.assert_true(env.changelog.open({ channel_owner = owner }))
			helpers.assert_eq(owner.subscriptions[1][1], "changelog")
			helpers.assert_eq(owner.subscriptions[1][2]("main"), true)
			helpers.assert_eq(env.calls("setSubscribedChannel"), { '"dev",true', '"main",true' })
		end)
	end)
end)

helpers.describe("changelog reuse of the open window", function()
	--- Captures what the window asks of the focus helper.
	local function focus_spy(env)
		local seen = {}
		env.builder.force_focus = function(view, activate, opts)
			seen.view, seen.activate, seen.is_current = view, activate, opts.is_current
			if seen.hook then seen.hook() end
		end
		return seen
	end

	helpers.it("focuses it without stealing activation, current only while it lives", function()
		with_probe(function(env)
			local seen = focus_spy(env)
			env.ready()
			helpers.assert_eq(env.changelog.open(), true)
			env.expect("info", "Changelog window already open — bringing to front.")
			helpers.assert_true(seen.view == env.state.view)
			helpers.assert_eq(seen.activate, false)
			helpers.assert_eq(seen.is_current(), true)
			env.changelog.close()
			helpers.assert_eq(seen.is_current(), false)
		end)
	end)

	helpers.it("gives a closed window no focus back once another one is open", function()
		with_probe(function(env)
			local seen = focus_spy(env)
			env.ready()
			env.changelog.open()
			local former = seen.is_current
			env.changelog.close()
			env.ready()
			helpers.assert_eq(former(), false)
		end)
	end)

	helpers.it("focuses nothing when it closes as the reuse is logged", function()
		with_probe(function(env)
			local seen = focus_spy(env)
			env.ready()
			env.on_log = function(line)
				if line.text:find("already open", 1, true) then env.on_log = nil; env.changelog.close() end
			end
			helpers.assert_eq(env.changelog.open(), false)
			helpers.assert_eq(seen.view, nil)
		end)
	end)

	helpers.it("adopts and fetches nothing when the focus closes it", function()
		with_probe(function(env)
			local seen, owner = focus_spy(env), channel_owner()
			env.ready()
			seen.hook = function() env.changelog.close() end
			helpers.assert_eq(env.changelog.open({ channel_owner = owner }), false)
			helpers.assert_eq(#owner.subscriptions, 0)
		end)
	end)
end)
