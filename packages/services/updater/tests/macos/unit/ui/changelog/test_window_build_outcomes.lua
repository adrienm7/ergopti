--- tests/unit/updater/ui/changelog/test_window_build_outcomes.lua

--- ==============================================================================
--- MODULE: Versions Window Build Outcomes
--- DESCRIPTION:
--- What the built window carries, and what every refused or half-built window
--- leaves behind: nothing open, one log line, no work after retirement.
--- ==============================================================================

local helpers = require("tests.helpers")
local probe = require("tests.support.changelog_probe")
local with_probe = probe.with_probe

local FAILED = "Changelog construction did not commit (outcome="

--- Asserts a construction that was refused, released and not reported created.
local function assert_refused(env, result)
	helpers.assert_eq(result, false)
	env.expect("error", FAILED .. "refused; cleanup=complete; error content withheld).")
	env.expect("success", "Changelog window created.", 0)
	helpers.assert_eq(env.changelog.window(), nil)
	for _, controller in ipairs(env.state.controllers) do helpers.assert_eq(controller.callback, nil) end
end

--- Wraps the native view factory.
local function factory(env, wrap)
	local original = env.builder.show_webview
	env.builder.show_webview = function(options) return wrap(original, options) end
end

helpers.describe("changelog window document", function()
	helpers.it("opens a titled, closable window with the shared geometry and one seed", function()
		with_probe(function(env)
			local asked = {}
			local uuid = hs.host.uuid
			hs.host.uuid = function() return "ab-cd-ef" end
			env.builder.build_injected_html = function(dir)
				asked.dir = dir
				return "<html><head></head><head></head></html>"
			end
			env.builder.get_app_geometry = function(app) asked.app = app; return { width = 640, height = 480 } end
			env.ready({ channel = "main" })
			hs.host.uuid = uuid
			local options = env.state.view.options
			helpers.assert_eq(asked, { dir = "/shared/ui/changelog/", app = "changelog" })
			helpers.assert_eq(options.frame, { x = 0, y = 0, w = 640, h = 480 })
			helpers.assert_eq(options.title, "changelog_window.window_title")
			helpers.assert_eq(options.delete_on_close, true)
			helpers.assert_eq(options.allow_new_windows, false)
			helpers.assert_eq(options.style_masks, { "titled", "closable", "miniaturizable", "resizable" })
			local _, seeds = options.html_string:gsub("window%.__changelog_channel=", "")
			helpers.assert_eq(seeds, 1)
			helpers.assert_true(options.html_string:find('nonce="abcdef"', 1, true) ~= nil, options.html_string)
			helpers.assert_true(env.seed():find('window.__changelog_channel="main";', 1, true) ~= nil)
			helpers.assert_eq(env.seed():find("window.__subscribed_channel", 1, true), nil)
			env.expect("start", "Opening changelog window (channel=main)…")
			env.expect("success", "Changelog window created.")
		end)
	end)

	helpers.it("registers the bridge the page posts to", function()
		with_probe(function(env)
			local create, names = hs.webview.usercontent.new, {}
			hs.webview.usercontent.new = function(name) names[#names + 1] = name; return create(name) end
			env.ready()
			hs.webview.usercontent.new = create
			helpers.assert_eq(names, { "changelog_bridge" })
		end)
	end)

	helpers.it("opens on the most stable channel when nothing names one", function()
		with_probe(function(env)
			helpers.assert_true(env.changelog.open())
			helpers.assert_true(env.seed():find('window.__changelog_channel="main";', 1, true) ~= nil, env.seed())
		end)
	end)
end)

helpers.describe("changelog construction refusals", function()
	for _, mode in ipairs({ "no controller", "no handler", "no document", "no nonce", "no uuid",
		"no head", "no geometry", "no view", "another view", "no ready timer" }) do
		helpers.it("refuses with " .. mode, function()
			with_probe(function(env)
				local uuid, create = hs.host.uuid, hs.webview.usercontent.new
				if mode == "no controller" then hs.webview.usercontent.new = function() return nil end end
				if mode == "no handler" then
					hs.webview.usercontent.new = function(name)
						local controller = create(name)
						local set = controller.setCallback
						controller.setCallback = function(self, fn)
							set(self, fn)
							if fn then return nil end
							return self
						end
						return controller
					end
				end
				if mode == "no document" then env.builder.build_injected_html = function() return nil end end
				if mode == "no nonce" then hs.host.uuid = function() return "--" end end
				if mode == "no uuid" then hs.host.uuid = function() error("no entropy") end end
				if mode == "no head" then env.builder.build_injected_html = function() return "<html></html>" end end
				if mode == "no geometry" then env.builder.get_app_geometry = function() return nil end end
				if mode == "no view" then factory(env, function(make, o) make(o); return nil end) end
				if mode == "another view" then factory(env, function(make, o) make(o); return {} end) end
				if mode == "no ready timer" then
					package.loaded["core.timing.engine.deferred_work"].after = function() return false end
				end
				local result = env.changelog.open()
				hs.host.uuid, hs.webview.usercontent.new = uuid, create
				assert_refused(env, result)
				if mode == "no nonce" or mode == "no uuid" then
					env.expect("error", "Cannot build changelog: CSP nonce generation failed.")
				end
				if mode == "no head" then env.expect("error", "Cannot build changelog: ", 1) end
			end)
		end)
	end

	helpers.it("names a raised construction whose cleanup is still pending", function()
		with_probe(function(env)
			factory(env, function(make, o) make(o); error("native fault") end)
			env.state.delete_throws = true
			helpers.assert_eq(env.changelog.open(), false)
			env.expect("error", FAILED .. "raised; cleanup=pending; error content withheld).")
		end)
	end)
end)

--- Opens while `arrange` retires the construction at one of its boundaries.
local function retired_at(arrange, check)
	with_probe(function(env)
		arrange(env, function() env.changelog.close() end)
		assert_refused(env, env.changelog.open())
		check(env)
	end)
end

helpers.describe("changelog construction retired under it", function()
	helpers.it("allocates no controller once retired at its first log line", function()
		retired_at(function(env, close)
			env.on_log = function(line)
				if line.level == "start" then env.on_log = nil; close() end
			end
		end, function(env) helpers.assert_eq(#env.state.controllers, 0) end)
	end)

	helpers.it("registers no handler on a controller allocated after retirement", function()
		local built = 0
		retired_at(function(env, close)
			local create = hs.webview.usercontent.new
			hs.webview.usercontent.new = function(name) local c = create(name); close(); return c end
			env.builder.build_injected_html = function() built = built + 1; return "<head></head>" end
		end, function(env)
			helpers.assert_eq(#env.state.bridges, 0)
			helpers.assert_eq(built, 0)
		end)
	end)

	helpers.it("reads no geometry once retired while building the document", function()
		local asked = 0
		retired_at(function(env, close)
			env.builder.build_injected_html = function() close(); return "<head></head>" end
			env.builder.get_app_geometry = function() asked = asked + 1; return { width = 1, height = 1 } end
		end, function() helpers.assert_eq(asked, 0) end)
	end)

	for _, boundary in ipairs({ "geometry", "title" }) do
		helpers.it("creates no view once retired while reading the " .. boundary, function()
			retired_at(function(env, close)
				if boundary == "geometry" then
					env.builder.get_app_geometry = function() close(); return { width = 1, height = 1 } end
				else
					package.loaded["core.i18n.engine.i18n"].get = function(key) close(); return key end
				end
			end, function(env) helpers.assert_eq(env.state.creates, 0) end)
		end)
	end

	helpers.it("follows no page once retired while the view is shown", function()
		retired_at(function(env, close)
			factory(env, function(make, o) local view = make(o); close(); return view end)
		end, function(env) helpers.assert_eq(#env.state.timers, 0) end)
	end)

	for _, case in ipairs({ "closed", "replaced" }) do
		helpers.it("is not reported open when " .. case .. " as it is logged created", function()
			with_probe(function(env)
				env.on_log = function(line)
					if line.level ~= "success" then return end
					env.on_log = nil
					env.changelog.close()
					if case == "replaced" then env.changelog.open() end
				end
				helpers.assert_eq(env.changelog.open(), false)
			end)
		end)
	end
end)
