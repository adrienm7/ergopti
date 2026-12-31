--- tests/unit/updater/ui/changelog/test_retired_window_silence.lua

--- ==============================================================================
--- MODULE: Versions Window Retirement Silence
--- DESCRIPTION:
--- A window that closed, or never got its view, takes nothing back: no view, no
--- page message, no failure report prepared for it. Without the shared pages the
--- document builder is never pointed at a relative folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local probe = require("tests.support.changelog_probe")
local with_probe = probe.with_probe

local APP = require("core.text._generated.repo_paths").products["app.file_stem"]

--- Opens a listed window whose download waits for the case to finish it.
local function downloading(body)
	with_probe(function(env)
		local deps, events = probe.owners({ defer_stage = true })
		env.changelog._deps = deps
		env.ready()
		env.list()
		env.install()
		body(env, events)
	end)
end

helpers.describe("changelog after its window retired", function()
	helpers.it("prepares no failure policy for the closed page", function()
		downloading(function(env, events)
			local files = package.loaded["core.fs.adapters.file_system"]
			local read = files.read
			files.read = function(path)
				if path:find("managed_network", 1, true) then return nil end
				return read(path)
			end
			env.changelog.close()
			events.staged(nil, "download", "controlled failure", {})
			env.expect("error", "The canonical managed-network policy is unavailable", 0)
			env.expect("error", "stopped before installing: controlled failure.")
		end)
	end)

	helpers.it("encodes no later phase for the closed page", function()
		downloading(function(env, events)
			env.changelog.close()
			local encode = env.json.encode
			env.json.encode = function() error("encoder fault") end
			local ok, err = pcall(events.staged, "/staged/" .. APP .. ".app")
			env.json.encode = encode
			helpers.assert_true(ok, tostring(err))
			env.expect("error", "A Versions page message could not be encoded.", 0)
			helpers.assert_eq(events[#events], "exit:release_install")
		end)
	end)

	helpers.it("prepares no lapse message when no window is open to show it", function()
		with_probe(function(env)
			local deps, events = probe.owners({ refuse_exit = true })
			env.changelog._deps = deps
			env.ready()
			env.list()
			env.install()
			env.changelog.close()
			local encode = env.json.encode
			env.json.encode = function() error("encoder fault") end
			local ok, err = pcall(events.expire)
			env.json.encode = encode
			helpers.assert_true(ok, tostring(err))
			env.expect("error", "A Versions page message could not be encoded.", 0)
			env.expect("warn", "was not installed: the app did not restart")
		end)
	end)

end)

helpers.describe("changelog windows retired under a caller", function()
	helpers.it("answers nothing to a hand-off whose launcher closed the window", function()
		with_probe(function(env)
			local deps = probe.owners()
			env.changelog._deps = deps
			env.ready()
			env.list_feed()
			local encode = env.json.encode
			deps.handoff.request = function()
				env.changelog.close()
				env.json.encode = function() error("encoder fault") end
				return true
			end
			local ok, result = pcall(env.changelog._hand_off_to_updater, probe.TAG, "dev")
			env.json.encode = encode
			helpers.assert_true(ok and result == true, tostring(result))
			env.expect("error", "A Versions page message could not be encoded.", 0)
			helpers.assert_eq(env.calls("setInstallProgress"), {})
		end)
	end)

	helpers.it("accepts no view after closing before the view existed", function()
		with_probe(function(env)
			local accepted
			env.builder.show_webview = function(options)
				options.on_close()
				accepted = options.on_webview_created({})
				return nil
			end
			helpers.assert_eq(env.changelog.open(), false)
			helpers.assert_eq(accepted, false)
		end)
	end)

	helpers.it("says the click on a list not yet there failed", function()
		with_probe(function(env)
			env.ready()
			env.install()
			helpers.assert_eq(env.last("setInstallProgress").phase, "failed")
		end)
	end)
end)

helpers.describe("changelog without the shared pages", function()
	helpers.it("asks the builder for an absolute folder", function()
		with_probe(function(env)
			local paths = package.loaded["core.fs.engine.paths"]
			local shared, loaded = paths.shared, package.loaded["updater.ui.changelog"]
			paths.shared = function(relative)
				if relative == "ui/changelog" then return nil end
				return shared(relative)
			end
			package.loaded["updater.ui.changelog"] = nil
			local fresh = require("updater.ui.changelog")
			package.loaded["updater.ui.changelog"] = loaded
			paths.shared = shared
			fresh._deps = probe.owners()
			local asked
			env.builder.build_injected_html = function(dir) asked = dir; return nil end
			helpers.assert_eq(fresh.open(), false)
			helpers.assert_eq(asked, "/")
		end)
	end)
end)
