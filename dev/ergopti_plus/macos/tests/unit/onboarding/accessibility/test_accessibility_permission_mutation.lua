--- tests/unit/onboarding/accessibility/test_accessibility_permission_mutation.lua

--- ==============================================================================
--- MODULE: Accessibility Permission Adapter, Exact Behaviour
--- DESCRIPTION:
--- Pins the messaging bound, the unanswering-application cooldown with both
--- sides of every boundary, the native trust reads and the delegations to the
--- copy probe, tccutil and the Settings pane.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "onboarding.adapters.accessibility_permission", "core.timing.engine.timings",
	"onboarding.adapters.tcc_grant", "onboarding.adapters.accessibility_copies",
	"core.process.adapters.shell_runner", "onboarding.adapters.privacy_settings" }

--- Runs a case against a fresh adapter over a fully owned native table.
--- @param native table Replacement global hs.
--- @param fn function Receives the adapter and the native table.
local function with_adapter(native, fn)
	helpers.with_fresh_modules(MODULES, function()
		local saved = rawget(_G, "hs")
		_G.hs = native
		package.loaded["core.timing.engine.timings"] = {
			sec = function(category, key)
				assert(category == "adapters" and key == "unresponsive_ax_backoff_ms",
					"unexpected timing " .. tostring(category) .. "." .. tostring(key))
				return 30
			end,
		}
		local ok, err = xpcall(function()
			fn(require("onboarding.adapters.accessibility_permission"), native)
		end, debug.traceback)
		_G.hs = saved
		if not ok then error(err, 0) end
	end)
end

--- A native table with a settable clock and this process's pid.
local function clocked()
	local native = { processInfo = { processID = 7 }, clock = 100 }
	native.timer = { secondsSinceEpoch = function() return native.clock end }
	return native
end





-- ======================================
-- ======================================
-- ======= 1/ The messaging bound =======
-- ======================================
-- ======================================

helpers.describe("accessibility adapter: messaging bound", function()
	helpers.it("asks for half a second and reports only a true acceptance", function()
		local asked = {}
		local answer = true
		with_adapter({ window = { timeout = function(s) asked[#asked + 1] = s; return answer end } }, function(A)
			helpers.assert_eq(A.MESSAGING_TIMEOUT_SEC, 0.5)
			helpers.assert_eq(table.pack(A.bound_messaging_timeout()), { n = 1, true })
			helpers.assert_eq(asked, { 0.5 })
			answer = "yes"
			helpers.assert_eq({ A.bound_messaging_timeout() }, { false, "macOS refused the messaging timeout" })
		end)
	end)

	helpers.it("names a missing window API and a raise", function()
		for _, native in ipairs({ {}, { window = 1 }, { window = {} } }) do
			with_adapter(native, function(A)
				helpers.assert_eq({ A.bound_messaging_timeout() }, { false, "hs.window.timeout is unavailable" })
			end)
		end
		with_adapter({ window = { timeout = function() error("ax down", 0) end } }, function(A)
			helpers.assert_eq({ A.bound_messaging_timeout() }, { false, "ax down" })
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Unanswered reads =======
-- ===================================
-- ===================================

local function register_cooldown_cases()
	helpers.it("takes the cooldown from the timings registry", function()
		with_adapter(clocked(), function(A)
			helpers.assert_eq(A.unanswered_cooldown_sec(), 30)
			helpers.assert_eq(A.UNANSWERED_ERROR, "Messaging failed")
		end)
	end)

	helpers.it("skips a marked application until the exact end of its cooldown", function()
		with_adapter(clocked(), function(A, native)
			A.mark_unanswered(11)
			helpers.assert_nil(rawget(_G, "_unanswered"), "the mark stays private to the adapter")
			native.clock = 129.9
			helpers.assert_eq(A.is_unanswering(11), true)
			native.clock = 130
			helpers.assert_eq(A.is_unanswering(11), false)
			native.clock = 101
			helpers.assert_eq(A.is_unanswering(11), false, "an ended cooldown is forgotten")
		end)
	end)

	helpers.it("uses the caller's time over the clock", function()
		with_adapter(clocked(), function(A, native)
			A.mark_unanswered(11, 1000)
			native.clock = 5000
			helpers.assert_eq(A.is_unanswering(11, 1029), true)
			helpers.assert_eq(A.is_unanswering(11, 1030), false)
		end)
	end)

	helpers.it("ends the cooldown when another application is asked about", function()
		with_adapter(clocked(), function(A)
			A.mark_unanswered(11)
			helpers.assert_eq(A.is_unanswering(nil), false)
			helpers.assert_eq(A.is_unanswering(11), true, "an unknown pid ends nothing")
			helpers.assert_eq(A.is_unanswering(12), false)
			helpers.assert_eq(A.is_unanswering(11), false)
		end)
	end)

	helpers.it("ignores a pid that is no number", function()
		with_adapter(clocked(), function(A)
			A.mark_unanswered(11)
			A.mark_unanswered("12")
			A.mark_unanswered(nil)
			helpers.assert_eq(A.is_unanswering(11), true)
		end)
	end)

	helpers.it("forgets the mark on a test reset", function()
		with_adapter(clocked(), function(A)
			A.mark_unanswered(11)
			A.reset_unanswered_for_tests()
			helpers.assert_eq(A.is_unanswering(11), false)
		end)
	end)

	helpers.it("asks an unknown or answering application, never itself or a marked one", function()
		with_adapter(clocked(), function(A)
			helpers.assert_eq(A.is_askable(nil), true)
			helpers.assert_eq(A.is_askable(7), false)
			helpers.assert_eq(A.is_askable(8), true)
			A.mark_unanswered(8)
			helpers.assert_eq(A.is_askable(8), false)
			helpers.assert_eq(A.is_askable(9), true)
		end)
	end)
end

local function register_read_cases()
	helpers.it("still asks when this process's pid is unreadable", function()
		for _, info in ipairs({ false, {} }) do
			local native = clocked()
			native.processInfo = info
			with_adapter(native, function(A) helpers.assert_eq(A.is_askable(7), true) end)
		end
	end)

	helpers.it("takes a read of nine tenths of the bound or more as unanswered", function()
		with_adapter(clocked(), function(A)
			helpers.assert_eq(A.note_read(11, 0.449), false)
			helpers.assert_eq(A.note_read(11, "1"), false)
			helpers.assert_eq(A.is_unanswering(11), false)
			helpers.assert_eq(A.note_read(11, 0.45), true)
			helpers.assert_eq(A.is_unanswering(11), true)
		end)
		with_adapter(clocked(), function(A)
			helpers.assert_eq(A.note_read(11, 2, 500), true)
			helpers.assert_eq(A.is_unanswering(11, 529), true)
			helpers.assert_eq(A.is_unanswering(11, 530), false)
		end)
	end)

	helpers.it("reads the frontmost pid without trusting the workspace", function()
		local app
		local native = { application = { frontmostApplication = function()
			if app == "raise" then error("workspace down") end
			return app
		end } }
		with_adapter(native, function(A)
			app = { pid = function(self) return self.number end, number = 42 }
			helpers.assert_eq(A.frontmost_pid(), 42)
			app.number = "42"
			helpers.assert_nil(A.frontmost_pid())
			app = { pid = 42 }
			helpers.assert_nil(A.frontmost_pid())
			app = nil
			helpers.assert_nil(A.frontmost_pid())
			app = "raise"
			helpers.assert_nil(A.frontmost_pid())
		end)
	end)
end

helpers.describe("accessibility adapter: unanswering applications", function()
	register_cooldown_cases()
	register_read_cases()
end)





-- ==================================
-- ==================================
-- ======= 3/ Trust and paths =======
-- ==================================
-- ==================================

local function register_trust_cases()
	helpers.it("reads trust without prompting and only true as trusted", function()
		local answer, prompts = "yes", {}
		with_adapter({ accessibilityState = function(p) prompts[#prompts + 1] = p; return answer end }, function(A)
			helpers.assert_eq(table.pack(A.is_trusted()), { n = 1, false })
			answer = true
			helpers.assert_eq(A.is_trusted(), true)
			helpers.assert_eq(table.pack(A.request_prompt()), { n = 1, true })
			helpers.assert_eq(prompts, { false, false, true })
		end)
	end)

	helpers.it("names a missing or raising trust API", function()
		with_adapter({}, function(A)
			helpers.assert_eq({ A.is_trusted() }, { nil, "hs.accessibilityState is unavailable" })
			helpers.assert_eq({ A.request_prompt() }, { false, "hs.accessibilityState is unavailable" })
		end)
		with_adapter({ accessibilityState = function() error("tcc down", 0) end }, function(A)
			helpers.assert_eq({ A.is_trusted() }, { nil, "tcc down" })
			helpers.assert_eq({ A.request_prompt() }, { false, "tcc down" })
		end)
	end)

	helpers.it("requires a non-empty bundle path", function()
		for _, info in ipairs({ false, {}, { bundlePath = "" }, { bundlePath = 3 } }) do
			with_adapter({ processInfo = info }, function(A)
				local refusal = { nil, "hs.processInfo.bundlePath is unavailable" }
				helpers.assert_eq({ A.bundle_path() }, refusal)
				helpers.assert_eq({ A.grant_app_path() }, refusal)
			end)
		end
		with_adapter({ processInfo = { bundlePath = "/R.app" } }, function(A)
			helpers.assert_eq(A.bundle_path(), "/R.app")
		end)
	end)

	helpers.it("names the launcher that embeds the runtime as the app to turn on", function()
		with_adapter({ processInfo = { bundlePath = "/Applications/E.app/Contents/Frameworks/H.app" } }, function(A)
			helpers.assert_eq(A.grant_app_path(), "/Applications/E.app")
		end)
	end)

	helpers.it("returns the Finder icon of exactly the given app", function()
		with_adapter({ image = { iconForFile = function(path) return "icon:" .. path end } }, function(A)
			helpers.assert_eq(A.app_icon("/A.app"), "icon:/A.app")
			for _, path in ipairs({ "", 3 }) do
				local ok, err = pcall(A.app_icon, path)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, ": accessibility_permission: app_icon needs a path")
			end
		end)
	end)
end

local function register_delegation_cases()
	helpers.it("takes the bundle identifier from the TCC adapter", function()
		with_adapter({}, function(A)
			package.loaded["onboarding.adapters.tcc_grant"] = { bundle_id = function() return nil, "none" end }
			helpers.assert_eq({ A.bundle_id() }, { nil, "none" })
		end)
	end)

	helpers.it("probes the other copies with the identifier, the path and the callback", function()
		with_adapter({ processInfo = { bundlePath = "/R.app" } }, function(A)
			local found, finds = true, {}
			package.loaded["onboarding.adapters.tcc_grant"] = { bundle_id = function() return "org.example" end }
			package.loaded["onboarding.adapters.accessibility_copies"] = {
				find = function(...) finds[#finds + 1] = { ... }; return found end,
			}
			local done = function() end
			helpers.assert_eq(table.pack(A.other_copies(done)), { n = 1, true })
			helpers.assert_eq(finds, { { "org.example", "/R.app", done } })
			found = "yes"
			helpers.assert_eq({ A.other_copies(done) }, { false, "the copy probe could not be started" })
		end)
	end)

	helpers.it("probes nothing without an identifier or a path", function()
		local function no_probe()
			package.loaded["onboarding.adapters.accessibility_copies"] = { find = function() error("probed") end }
		end
		with_adapter({ processInfo = { bundlePath = "/R.app" } }, function(A)
			no_probe()
			package.loaded["onboarding.adapters.tcc_grant"] = { bundle_id = function() return nil, "no id" end }
			helpers.assert_eq({ A.other_copies(function() end) }, { false, "no id" })
		end)
		with_adapter({}, function(A)
			no_probe()
			package.loaded["onboarding.adapters.tcc_grant"] = { bundle_id = function() return "org.example" end }
			helpers.assert_eq({ A.other_copies(function() end) },
				{ false, "hs.processInfo.bundlePath is unavailable" })
		end)
	end)

	helpers.it("resets the Accessibility service through the TCC adapter", function()
		with_adapter({}, function(A)
			local resets = {}
			package.loaded["onboarding.adapters.tcc_grant"] = {
				reset = function(...) resets[#resets + 1] = { ... }; return "handed" end,
			}
			local done = function() end
			helpers.assert_eq(A.reset_grant("org.example", done), "handed")
			helpers.assert_eq(resets, { { "Accessibility", "org.example", done } })
		end)
	end)

	helpers.it("opens the Accessibility pane and reports only a true start", function()
		with_adapter({}, function(A)
			local opened, answer = {}, true
			package.loaded["onboarding.adapters.privacy_settings"] = { url = function(pane) return "url:" .. pane end }
			package.loaded["core.process.adapters.shell_runner"] = {
				open = function(target) opened[#opened + 1] = target; return answer end,
			}
			helpers.assert_eq(A.open_settings(), true)
			answer = "yes"
			helpers.assert_eq(A.open_settings(), false)
			helpers.assert_eq(opened, { "url:accessibility", "url:accessibility" })
		end)
	end)
end

helpers.describe("accessibility adapter: trust, identity and delegations", function()
	register_trust_cases()
	register_delegation_cases()
end)
