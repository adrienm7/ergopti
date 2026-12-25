--- tests/unit/core/ui/adapters/test_system_accessibility_edges.lua

--- ==============================================================================
--- MODULE: System Accessibility Edges
--- DESCRIPTION:
--- The settings lifetime and their strict booleans, the single report of each
--- refusal, what counts as a running VoiceOver and the exact script spoken.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.ui.adapters.system_accessibility", "core.logger.engine.logger",
	"core.process.adapters.shell_runner", "core.timing.engine.timings", "hs" }

local function with_adapter(body)
	helpers.with_fresh_modules(MODULES, function()
		local f = { reads = 0, warns = 0, scripts = {}, raw = {}, apps = { {} }, started = true, done = {} }
		local logger = helpers.make_logger_stub()
		logger.warn = function() f.warns = f.warns + 1 end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.timing.engine.timings"] = { sec = function(section, key)
			assert(section == "tooltip" and key == "accessibility_settings_ttl_ms", "unexpected timing")
			return 5
		end }
		package.loaded["core.process.adapters.shell_runner"] = { applescript = function(script, on_done)
			f.scripts[#f.scripts + 1] = script
			f.done[#f.done + 1] = on_done
			return f.started
		end }
		local previous = rawget(_G, "hs")
		_G.hs = {
			screen = { accessibilitySettings = function()
				f.reads = f.reads + 1
				return f.raw
			end },
			application = { applicationsForBundleID = function()
				if f.apps == "raise" then error("x") end
				return f.apps
			end },
		}
		local ok, err = xpcall(function()
			f.a = require("core.ui.adapters.system_accessibility")
			body(f)
		end, debug.traceback)
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

helpers.describe("system_accessibility: display settings", function()
	helpers.it("maps each setting to a strict boolean", function()
		for _, case in ipairs({
			{ { ReduceMotion = true }, { true, false, false }, false },
			{ { ReduceTransparency = true }, { false, true, false }, true },
			{ { IncreaseContrast = true }, { false, false, true }, true },
			{ { ReduceMotion = "yes", ReduceTransparency = 1, IncreaseContrast = "1" }, { false, false, false }, false },
		}) do
			with_adapter(function(f)
				f.raw = case[1]
				helpers.assert_eq(f.a.display_settings(1), { reduce_motion = case[2][1],
					reduce_transparency = case[2][2], increase_contrast = case[2][3] })
				helpers.assert_eq(f.a.wants_opaque(1), case[3])
			end)
		end
	end)

	helpers.it("reads again exactly when the lifetime has passed", function()
		with_adapter(function(f)
			f.a.display_settings(100)
			f.raw = { ReduceMotion = true }
			helpers.assert_eq(f.a.display_settings(104.999).reduce_motion, false)
			helpers.assert_eq(f.a.display_settings(105).reduce_motion, true)
			helpers.assert_eq(f.reads, 2)
			f.a.display_settings(109)
			helpers.assert_eq(f.reads, 2, "the lifetime restarts at each read")
		end)
	end)

	helpers.it("uses the wall clock when no time is given", function()
		with_adapter(function(f)
			local saved, now = os.time, 1000
			os.time = function() return now end
			local ok, err = pcall(function()
				f.a.wants_opaque()
				now = 1004
				f.a.wants_opaque()
				helpers.assert_eq(f.reads, 1)
				now = 1005
				f.a.wants_opaque()
				helpers.assert_eq(f.reads, 2)
			end)
			os.time = saved
			assert(ok, err)
		end)
	end)

	helpers.it("warns once about unreadable settings, raising or not a table", function()
		for _, raw in ipairs({ false, 3 }) do
			with_adapter(function(f)
				f.raw = raw
				helpers.assert_eq(f.a.display_settings(1), { reduce_motion = false,
					reduce_transparency = false, increase_contrast = false })
				f.a.display_settings(100)
				helpers.assert_eq(f.reads, 2)
				helpers.assert_eq(f.warns, 1)
			end)
		end
	end)
end)

helpers.describe("system_accessibility: announcements", function()
	helpers.it("needs a non-empty list of VoiceOver applications", function()
		with_adapter(function(f)
			helpers.assert_eq(f.a.screen_reader_running(), true)
			for _, apps in ipairs({ {}, "raise", "text", false }) do
				f.apps = apps or nil
				helpers.assert_eq(f.a.screen_reader_running(), false, tostring(apps))
			end
		end)
	end)

	helpers.it("collapses line breaks into one space", function()
		with_adapter(function(f)
			helpers.assert_eq(f.a.voiceover_script("a\r\n\nb\rc"), 'tell application "VoiceOver" to output "a b c"')
		end)
	end)

	helpers.it("says nothing for blank or non-string text, and forgets the last one", function()
		with_adapter(function(f)
			for _, text in ipairs({ "", "  \n\t", 5 }) do
				helpers.assert_eq(f.a.announce("a"), true)
				helpers.assert_eq(f.a.announce(text), false)
				helpers.assert_eq(f.a.announce_event(text), false)
			end
			helpers.assert_eq(f.a.announce_event(nil), false)
			helpers.assert_eq(#f.scripts, 3)
		end)
	end)

	helpers.it("does not remember a text it could not speak", function()
		with_adapter(function(f)
			f.apps = {}
			helpers.assert_eq(f.a.announce("a"), false)
			f.apps = { {} }
			helpers.assert_eq(f.a.announce("a"), true)
			helpers.assert_eq(f.a.announce("b"), true)
			helpers.assert_eq(f.a.announce("a"), true, "only the last text is held")
			helpers.assert_eq(#f.scripts, 3)
		end)
	end)

	helpers.it("answers false when the script did not start", function()
		with_adapter(function(f)
			f.started = nil
			helpers.assert_eq(f.a.announce("a"), false)
			helpers.assert_eq(f.a.announce_event("b"), false)
		end)
	end)

	helpers.it("warns once when VoiceOver refuses the script, never for a success", function()
		with_adapter(function(f)
			f.a.announce_event("a"); f.a.announce_event("b"); f.a.announce_event("c")
			f.done[1](true)
			helpers.assert_eq(f.warns, 0)
			f.done[2](false)
			f.done[3](false)
			helpers.assert_eq(f.warns, 1)
		end)
	end)
end)

return true
