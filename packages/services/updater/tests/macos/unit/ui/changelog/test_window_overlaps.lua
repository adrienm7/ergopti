--- tests/unit/updater/ui/changelog/test_window_overlaps.lua

--- ==============================================================================
--- MODULE: Versions Window Overlapping Requests And Endings
--- DESCRIPTION:
--- What the window keeps when a request, or its native close, lands inside the
--- step of another one: no list of an older request, and every failure said.
--- ==============================================================================

local helpers = require("tests.helpers")
local probe = require("tests.support.changelog_probe")
local with_probe = probe.with_probe

helpers.describe("changelog overlapping steps", function()
	helpers.it("forgets the list an older answer left when the newer request fails", function()
		with_probe(function(env)
			env.changelog._deps = probe.owners()
			env.ready()
			env.post({ action = "fetch", channel = "dev" })
			env.answer(403, "")
			local older_feed = env.state.callbacks[#env.state.callbacks]
			env.on_log = function(line)
				if not line.text:find("names no tag", 1, true) then return end
				env.on_log = nil
				env.post({ action = "fetch", channel = "dev" })
			end
			older_feed(200, '<feed xmlns="http://www.w3.org/2005/Atom"></feed>', {})
			helpers.assert_nil(env.on_log)
			env.answer(500, "")
			env.answer(500, "")
			env.install()
			helpers.assert_eq(env.last("setInstallProgress").reason_key,
				"changelog_window.install_error_unknown_release")
		end)
	end)

	helpers.it("still says why a download failed once its opening window was closed natively", function()
		with_probe(function(env)
			local deps, events = probe.owners({ defer_stage = true })
			env.changelog._deps = deps
			local files = package.loaded["core.fs.adapters.file_system"]
			local read = files.read
			files.read = function(path)
				if path:find("managed_network", 1, true) then return nil end
				return read(path)
			end
			local factory = env.builder.show_webview
			env.builder.show_webview = function(options)
				local view = factory(options)
				env.post("ready")
				env.list()
				env.install()
				options.on_close()
				events.staged(nil, "download", "controlled failure", {})
				return view
			end
			helpers.assert_eq(env.changelog.open({ channel = "dev" }), false)
			env.expect("error", "stopped before installing: controlled failure.")
			env.expect("error", "The canonical managed-network policy is unavailable")
		end)
	end)
end)
