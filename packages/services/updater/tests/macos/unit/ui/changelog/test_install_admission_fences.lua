--- tests/unit/updater/ui/changelog/test_install_admission_fences.lua

--- ==============================================================================
--- MODULE: Versions Window Install Admission Fences
--- DESCRIPTION:
--- A click installs only what the window still shows, to the page that asked,
--- while Ergopti is not paused. Each fence is crossed by the window changing
--- under a native read, and nothing may be backed up, handed off or told to a
--- successor.
--- ==============================================================================

local helpers = require("tests.helpers")
local probe = require("tests.support.changelog_probe")
local with_probe = probe.with_probe

local UNKNOWN = "changelog_window.install_error_unknown_release"

--- Opens a listed window over recording owners.
local function listed(body, opts)
	with_probe(function(env)
		local deps, events = probe.owners(opts)
		env.changelog._deps = deps
		env.ready()
		env.list()
		body(env, events)
	end)
end

--- Runs `change` once, during the next native pause read.
local function during_pause_read(env, change)
	env.state.on_pause_read = function()
		env.state.on_pause_read = nil
		change()
	end
end

--- Opens a window whose page reports ready before the builder returns, then
--- runs `body` while the construction is still under way.
local function while_opening(env, body)
	local factory = env.builder.show_webview
	env.builder.show_webview = function(options)
		local view = factory(options)
		env.post("ready")
		env.list()
		body()
		return view
	end
	return env.changelog.open({ channel = "dev" })
end

helpers.describe("changelog install fences across a pause read", function()
	helpers.it("admits nothing when a new list is requested meanwhile", function()
		listed(function(env, events)
			during_pause_read(env, function() env.post({ action = "fetch", channel = "dev" }) end)
			env.install()
			helpers.assert_eq(events, {})
		end)
	end)

	helpers.it("admits nothing when a newer list arrived meanwhile", function()
		listed(function(env, events)
			during_pause_read(env, function() env.list() end)
			env.install()
			helpers.assert_eq(events, {})
		end)
	end)

	helpers.it("admits nothing when the opening window is closed natively", function()
		with_probe(function(env)
			local deps, events = probe.owners()
			env.changelog._deps = deps
			while_opening(env, function()
				during_pause_read(env, function() env.state.view.options.on_close() end)
				env.install()
			end)
			helpers.assert_eq(events, {})
		end)
	end)

	helpers.it("admits nothing when the window closes while it is still opening", function()
		with_probe(function(env)
			local deps, events = probe.owners()
			env.changelog._deps = deps
			local opened = while_opening(env, function()
				during_pause_read(env, function() env.changelog.close() end)
				env.install()
			end)
			helpers.assert_eq(opened, false)
			helpers.assert_eq(events, {})
		end)
	end)

	helpers.it("admits nothing before any list arrived, even from an internal hand-off", function()
		with_probe(function(env)
			local deps, events = probe.owners()
			env.changelog._deps = deps
			env.ready()
			helpers.assert_eq(env.changelog._hand_off_to_updater(probe.TAG, "dev"), false)
			helpers.assert_eq(env.calls("setInstallProgress"), {})
			helpers.assert_eq(events, {})
		end)
	end)

	helpers.it("asks nothing of a pause owner that lacks a port", function()
		listed(function(env, events)
			local reads = 0
			env.state.on_pause_transition_read = function() reads = reads + 1 end
			env.state.script_control.is_paused = nil
			env.install()
			helpers.assert_eq(reads, 0)
			helpers.assert_eq(events, {})
		end)
	end)

	helpers.it("hands nothing to the updater while paused", function()
		with_probe(function(env)
			local deps, events = probe.owners()
			env.changelog._deps = deps
			env.ready()
			env.list_feed()
			env.state.paused = true
			helpers.assert_eq(env.changelog._hand_off_to_updater(probe.TAG, "dev"), false)
			helpers.assert_eq(events, {})
			helpers.assert_eq(env.calls("setInstallProgress"), {})
		end)
	end)
end)

helpers.describe("changelog superseded answers", function()
	helpers.it("never installs from a list that a newer request replaced", function()
		with_probe(function(env)
			local deps, events = probe.owners()
			env.changelog._deps = deps
			env.ready()
			env.post({ action = "fetch", channel = "dev" })
			local older = env.state.callbacks[1]
			env.post({ action = "fetch", channel = "dev" })
			older(200, env.json.encode(probe.releases()), {})
			env.install()
			helpers.assert_eq(events, {})
			helpers.assert_eq(env.last("setInstallProgress").reason_key, UNKNOWN)
		end)
	end)

	helpers.it("drops an error superseded while its sentence is translated", function()
		with_probe(function(env)
			env.ready()
			env.post({ action = "fetch", channel = "dev" })
			local i18n = package.loaded["core.i18n.engine.i18n"]
			i18n.get = function(key)
				i18n.get = function(other) return other end
				env.post({ action = "fetch", channel = "dev" })
				return key
			end
			env.answer(200, "[oops]")
			helpers.assert_eq(env.calls("injectError"), {})
		end)
	end)

	helpers.it("sends no request for a fetch superseded as it is logged", function()
		with_probe(function(env)
			env.ready()
			env.on_log = function(line)
				if line.level ~= "trace" then return end
				env.on_log = nil
				env.post({ action = "fetch", channel = "dev" })
			end
			env.post({ action = "fetch", channel = "dev" })
			helpers.assert_eq(#env.state.urls_requested, 1)
		end)
	end)

	helpers.it("starts no fetch for a window closed by the subscription push", function()
		with_probe(function(env)
			local owner = { get = function() return "dev" end, set = function() return true end,
				subscribe = function() end }
			env.ready({ channel = "dev", channel_owner = owner })
			env.state.on_evaluate = function()
				env.state.on_evaluate = nil
				env.changelog.close()
			end
			env.changelog.open({ channel = "dev", channel_owner = owner })
			env.expect("trace", "Fetching releases", 0)
			helpers.assert_eq(#env.state.urls_requested, 0)
		end)
	end)

	helpers.it("sends a queued answer only if no newer request replaced it", function()
		with_probe(function(env)
			helpers.assert_true(env.changelog.open({ channel = "dev" }))
			env.list()
			env.post({ action = "fetch", channel = "dev" })
			env.post("ready")
			helpers.assert_eq(env.calls("injectReleases"), {})
		end)
	end)
end)

helpers.describe("changelog publication queue", function()
	local function queued_pushes(count)
		local out = {}
		with_probe(function(env)
			helpers.assert_true(env.changelog.open({ channel = "dev" }))
			helpers.assert_true(env.changelog.push_subscribed_channel("main"))
			for _ = 2, count do env.changelog.push_subscribed_channel("dev") end
			env.post("ready")
			env.post("ready")
			out = env.calls("setSubscribedChannel")
		end)
		return out
	end

	helpers.it("keeps the 300 publications of a page not ready yet, once", function()
		local sent = queued_pushes(300)
		helpers.assert_eq(#sent, 300)
		helpers.assert_eq(sent[1], '"main",true')
	end)

	helpers.it("drops the oldest publication past 300", function()
		local sent = queued_pushes(301)
		helpers.assert_eq(#sent, 300)
		helpers.assert_eq(sent[1], '"dev",true')
	end)
end)

helpers.describe("changelog publications of a former state", function()
	helpers.it("takes no queue place for an error superseded before the page is ready", function()
		with_probe(function(env)
			helpers.assert_true(env.changelog.open({ channel = "dev" }))
			env.changelog.push_subscribed_channel("main")
			for _ = 2, 300 do env.changelog.push_subscribed_channel("dev") end
			env.post({ action = "fetch", channel = "dev" })
			local i18n = package.loaded["core.i18n.engine.i18n"]
			i18n.get = function(key)
				i18n.get = function(other) return other end
				env.post({ action = "fetch", channel = "dev" })
				return key
			end
			env.answer(200, "[oops]")
			env.post("ready")
			helpers.assert_eq(env.calls("setSubscribedChannel")[1], '"main",true')
		end)
	end)

	helpers.it("keeps a late reload refusal away from the window being built", function()
		with_probe(function(env)
			local deps, events = probe.owners()
			env.changelog._deps = deps
			env.ready()
			env.post({ action = "restore_backup", id = "pre-install-x" })
			env.changelog.close()
			local geometry = env.builder.get_app_geometry
			env.builder.get_app_geometry = function(app)
				events.aborted("fence refused")
				return geometry(app)
			end
			env.ready()
			local phases = env.messages("setRestoreProgress")
			helpers.assert_eq(#phases, 2, "only the first window heard of the restore")
		end)
	end)
end)

--- Delivers one publication and returns the completion the view was given.
local function publish(env)
	env.ready()
	env.list()
	return env.state.javascript_callbacks[#env.state.javascript_callbacks]
end

helpers.describe("changelog publication reports", function()
	for _, mode in ipairs({ "refused", "raised" }) do
		helpers.it("names a " .. mode .. " submission", function()
			with_probe(function(env)
				env.ready()
				env.state.view.evaluateJavaScript = function()
					if mode == "raised" then error("gone") end
					return nil
				end
				env.changelog.push_subscribed_channel("dev")
				env.expect("error", "Changelog JavaScript submission " .. mode
					.. " (generation=nil; content withheld; repeats suppressed).")
			end)
		end)
	end

	helpers.it("names a failed execution and its generation", function()
		with_probe(function(env)
			local complete = publish(env)
			complete(nil, { message = "private" })
			helpers.assert_eq(env.count("error", "Changelog JavaScript execution failed (generation="), 1)
			helpers.assert_eq(env.count("error", "private"), 0)
		end)
	end)

	helpers.it("numbers the requests of a window one by one in its reports", function()
		for requests, number in ipairs({ "2", "3" }) do
			with_probe(function(env)
				env.ready()
				for _ = 1, requests do env.list() end
				env.state.javascript_callbacks[#env.state.javascript_callbacks](nil, { message = "private" })
				env.expect("error", "Changelog JavaScript execution failed (generation=" .. number .. ";")
			end)
		end
	end)

	helpers.it("logs nothing for a success that arrives after its window closed", function()
		with_probe(function(env)
			local complete = publish(env)
			env.changelog.close()
			complete(nil, nil)
			env.expect("done", "Injected", 0)
		end)
	end)

	helpers.it("logs no release count for a publication that carries none", function()
		with_probe(function(env)
			env.ready()
			env.changelog.push_subscribed_channel("dev")
			env.state.javascript_callbacks[1](nil, nil)
			env.expect("done", "Injected", 0)
		end)
	end)
end)

helpers.describe("changelog pause owner", function()
	helpers.it("takes no answer from a pause owner that is not the driver's module", function()
		listed(function(env, events)
			local foreign = assert(io.tmpfile())
			foreign:close()
			debug.setmetatable(foreign, { __index = env.state.script_control })
			package.loaded["shortcuts.engine.script_control"] = foreign
			env.install()
			helpers.assert_eq(events, {})
		end)
	end)
end)
