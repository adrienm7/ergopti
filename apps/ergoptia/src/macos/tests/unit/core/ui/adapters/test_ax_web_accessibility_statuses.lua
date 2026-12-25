--- tests/unit/core/ui/adapters/test_ax_web_accessibility_statuses.lua

--- ==============================================================================
--- MODULE: Web Content Accessibility Switch Statuses
--- DESCRIPTION:
--- Every status ensure() can answer, the exact attributes written and to which
--- process, the browsers allowed VoiceOver's switch and the bound of the set of
--- applications already asked. A switch set on the wrong application slows its
--- window animations; an unanswered one reported as unsupported lets the caret
--- cascade freeze typing again.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.ui.adapters.ax_web_accessibility", "core.logger.engine.logger",
	"core.timing.engine.timings", "hs.axuielement", "hs" }

local UNANSWERED = "Messaging failed"
local MANUAL, ENHANCED = "AXManualAccessibility", "AXEnhancedUserInterface"

local function with_switch(body)
	helpers.with_fresh_modules(MODULES, function()
		local f = { writes = {}, pids = {}, answers = {}, bundle = "com.apple.TextEdit", infos = 0 }
		local logger = helpers.make_logger_stub()
		logger.info = function() f.infos = f.infos + 1 end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.timing.engine.timings"] = { count = function(section, key)
			assert(section == "tooltip" and key == "web_accessibility_max_asked_apps", "unexpected timing")
			return 3
		end }
		f.app = { setAttributeValue = function(self, attribute, value)
			assert(rawequal(self, f.app), "a method call passes the element")
			f.writes[#f.writes + 1] = { attribute, value }
			local answer = f.answers[attribute]
			if answer == "raise" then error("x: " .. UNANSWERED) end
			if answer == true then return self end
			return nil, answer or "unsupported"
		end }
		f.engine = { applicationElementForPID = function(pid)
			f.pids[#f.pids + 1] = pid
			if f.lookup then return f.lookup() end
			return f.app
		end }
		package.loaded["hs.axuielement"] = f.engine
		local previous = rawget(_G, "hs")
		_G.hs = { application = { applicationForPID = function(pid)
			f.bundle_pid = pid
			if f.bundle == "raise" then error("gone") end
			if f.bundle == nil then return nil end
			return { bundleID = function() return f.bundle end }
		end } }
		local ok, err = xpcall(function()
			f.switch = require("core.ui.adapters.ax_web_accessibility")
			body(f)
		end, debug.traceback)
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

helpers.describe("ax_web_accessibility: statuses", function()
	helpers.it("turns the manual switch on and asks once", function()
		with_switch(function(f)
			f.answers[MANUAL] = true
			helpers.assert_eq(f.switch.ensure(41, UNANSWERED), "manual")
			helpers.assert_eq(f.writes, { { MANUAL, true } })
			helpers.assert_eq(f.pids, { 41 })
			helpers.assert_eq(f.bundle_pid, 41)
			helpers.assert_eq(f.infos, 1)
			helpers.assert_eq(f.switch.ensure(41, UNANSWERED), "asked_before")
			helpers.assert_eq(#f.writes, 1)
		end)
	end)

	helpers.it("refuses a pid that is not a number without remembering it", function()
		with_switch(function(f)
			helpers.assert_eq(f.switch.ensure("41", UNANSWERED), "unsupported")
			helpers.assert_eq(f.switch.ensure("41", UNANSWERED), "unsupported")
			helpers.assert_eq(f.switch.ensure(nil, UNANSWERED), "unsupported")
			helpers.assert_eq(f.pids, {})
		end)
	end)

	local unusable = {
		{ "a raising lookup", function() error("x") end }, { "no element", function() return nil end },
		{ "a number", function() return 3 end }, { "no setter", function() return {} end },
	}
	for _, case in ipairs(unusable) do
		helpers.it("is unsupported with " .. case[1], function()
			with_switch(function(f)
				f.lookup = case[2]
				helpers.assert_eq(f.switch.ensure(1, UNANSWERED), "unsupported")
				helpers.assert_eq(f.writes, {})
			end)
		end)
	end

	helpers.it("is unsupported without the Accessibility engine's lookup", function()
		for _, engine in ipairs({ {}, true }) do
			with_switch(function(f)
				package.loaded["hs.axuielement"] = engine
				helpers.assert_eq(f.switch.ensure(1, UNANSWERED), "unsupported")
			end)
		end
	end)

	helpers.it("reports an unanswered manual switch and goes no further", function()
		for _, answer in ipairs({ "AX " .. UNANSWERED, "raise" }) do
			with_switch(function(f)
				f.bundle = "com.google.Chrome"
				f.answers[MANUAL] = answer
				helpers.assert_eq(f.switch.ensure(1, UNANSWERED), "unanswered")
				helpers.assert_eq(f.writes, { { MANUAL, true } })
			end)
		end
	end)
end)

helpers.describe("ax_web_accessibility: VoiceOver's switch", function()
	local browsers = { "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary",
		"org.chromium.Chromium", "com.microsoft.edgemac", "com.brave.Browser", "com.vivaldi.Vivaldi",
		"com.operasoftware.Opera", "company.thebrowser.Browser" }
	for _, bundle in ipairs(browsers) do
		helpers.it("falls back to VoiceOver's switch on " .. bundle, function()
			with_switch(function(f)
				f.bundle = bundle
				f.answers[ENHANCED] = true
				helpers.assert_eq(f.switch.ensure(1, UNANSWERED), "enhanced")
				helpers.assert_eq(f.writes, { { MANUAL, true }, { ENHANCED, true } })
				helpers.assert_eq(f.infos, 1)
			end)
		end)
	end

	helpers.it("never writes VoiceOver's switch elsewhere or without a readable bundle", function()
		for _, bundle in ipairs({ "com.apple.TextEdit", "raise", 12, false }) do
			with_switch(function(f)
				f.bundle = bundle or nil
				f.answers[ENHANCED] = true
				helpers.assert_eq(f.switch.ensure(1, UNANSWERED), "unsupported", tostring(bundle))
				helpers.assert_eq(#f.writes, 1)
			end)
		end
	end)

	helpers.it("tells a refused browser switch from an unanswered one", function()
		for answer, want in pairs({ unsupported = "unsupported", [UNANSWERED] = "unanswered" }) do
			with_switch(function(f)
				f.bundle = "com.google.Chrome"
				f.answers[ENHANCED] = answer
				helpers.assert_eq(f.switch.ensure(1, UNANSWERED), want)
				helpers.assert_eq(f.infos, 0)
			end)
		end
	end)
end)

helpers.describe("ax_web_accessibility: the applications already asked", function()
	helpers.it("starts again only once the bound is reached", function()
		with_switch(function(f)
			for pid = 1, 3 do f.switch.ensure(pid, UNANSWERED) end
			helpers.assert_eq(f.switch.ensure(1, UNANSWERED), "asked_before")
			f.switch.ensure(4, UNANSWERED)
			helpers.assert_eq(f.switch.ensure(1, UNANSWERED), "unsupported", "forgotten with the full set")
			helpers.assert_eq(f.switch.ensure(4, UNANSWERED), "asked_before")
		end)
	end)

	helpers.it("reset_for_tests forgets and recounts", function()
		with_switch(function(f)
			for pid = 1, 3 do f.switch.ensure(pid, UNANSWERED) end
			f.switch.reset_for_tests()
			for pid = 1, 3 do helpers.assert_eq(f.switch.ensure(pid, UNANSWERED), "unsupported") end
			helpers.assert_eq(f.switch.ensure(1, UNANSWERED), "asked_before")
		end)
	end)
end)

return true
