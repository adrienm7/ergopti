--- tests/unit/shortcuts/engine/script_control/pause_ledger/test_resume_reentry.lua

--- ==============================================================================
--- MODULE: Script Control Resume Reentry
--- DESCRIPTION:
--- A resume during which another transition or registration happens is not
--- published as complete: the change is named, a surface is re-paused once, and
--- an optional refresh that cannot run never blocks the activation.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")





-- ===================================
-- ===================================
-- ======= 1/ Scenario Helpers =======
-- ===================================
-- ===================================

--- A paused driver without a remapper.
local function paused(scenario)
	Desk.run(function(desk)
		desk.enabled = false
		desk.start()
		desk.sc.pause_all()
		desk.clear()
		desk.forget_logs()
		scenario(desk)
	end)
end

--- Runs an action the first time the named operation is called.
local function once(desk, name, action)
	desk.hooks[name] = function()
		desk.hooks[name] = nil
		action()
	end
end

local function warned(desk)
	for _, record in ipairs(desk.logs) do
		if record.level == "warn" then return record.text end
	end
	return nil
end

local PHASES = {
	{ at = "keymap.resume", reason = "pause-owner ledger changed during resume activation" },
	{ at = "keystats.resync", reason = "pause-owner ledger changed during optional resume finalization" },
}





-- ====================================
-- ====================================
-- ======= 2/ Changes Under Way =======
-- ====================================
-- ====================================

helpers.describe("script control: a resume that changes under itself", function()
	for _, phase in ipairs(PHASES) do
		helpers.it("refuses when an owner came and went during " .. phase.at, function()
			paused(function(desk)
				once(desk, phase.at, function()
					desk.sc.register_pause_owner("llm_startup", {
						pause = function() return false end,
						resume = function() return true end,
					})
				end)
				desk.sc.resume_all()
				helpers.assert_eq(desk.sc.is_paused(), true)
				helpers.assert_true(desk.logged("error", phase.reason))
			end)
		end)

		helpers.it("names a second resume that ran during " .. phase.at, function()
			paused(function(desk)
				once(desk, phase.at, function() desk.sc.resume_all() end)
				desk.sc.resume_all()
				helpers.assert_true(desk.logged("error", phase.reason))
			end)
		end)
	end

	helpers.it("stays paused when a second resume left a surface to pause again", function()
		paused(function(desk)
			once(desk, "keymap.resume", function()
				desk.fail = { ["gestures.resume"] = "false", ["keymap.pause"] = "false" }
				desk.sc.resume_all()
				desk.fail = {}
			end)
			desk.sc.resume_all()
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_true(desk.logged("error", "resume acquired while a late re-pause debt remained"))
		end)
	end)

	helpers.it("pauses a late owner again only once when input does not reopen", function()
		paused(function(desk)
			local pauses = 0
			local input = package.loaded["platform.input.synthetic_input"]
			input.release_admission_fence = function()
				desk.sc.register_pause_owner("llm_startup", {
					pause = function() pauses = pauses + 1; return pauses > 1 end,
					resume = function() return false end,
				})
				return false
			end
			desk.sc.resume_all()
			helpers.assert_eq(pauses, 2, "once when it joined, once when the resume was refused")
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Optional Refresh =======
-- ===================================
-- ===================================

helpers.describe("script control: the optional refresh of a resume", function()
	helpers.it("says nothing when it succeeds", function()
		paused(function(desk)
			desk.sc.resume_all()
			helpers.assert_eq(desk.sc.is_paused(), false)
			helpers.assert_nil(warned(desk))
		end)
	end)

	helpers.it("says nothing when keystats offers none", function()
		paused(function(desk)
			package.loaded["metrics.engine"].resync_context = nil
			desk.sc.resume_all()
			helpers.assert_eq(desk.sc.is_paused(), false)
			helpers.assert_nil(warned(desk))
		end)
	end)

	helpers.it("warns and resumes when keystats cannot be loaded", function()
		paused(function(desk)
			local preload = package.preload["metrics.engine"]
			package.loaded["metrics.engine"] = nil
			package.preload["metrics.engine"] = function() error("keystats broken", 0) end
			local ok, err = pcall(desk.sc.resume_all)
			package.preload["metrics.engine"] = preload
			helpers.assert_true(ok, tostring(err))
			helpers.assert_eq(desk.sc.is_paused(), false)
			helpers.assert_true((warned(desk) or ""):find(
				"require(metrics.engine) raised: keystats broken", 1, true) ~= nil, tostring(warned(desk)))
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 4/ Fence And Ears =======
-- =================================
-- =================================

helpers.describe("script control: the edges of a settled state", function()
	helpers.it("resumes after a stop already reopened synthetic input", function()
		paused(function(desk)
			local input = package.loaded["platform.input.synthetic_input"]
			local release = input.release_admission_fence
			-- The real fence refuses a release that names no token.
			input.release_admission_fence = function(token)
				if token == nil then return false end
				return release(token)
			end
			helpers.assert_eq(desk.sc.stop(), true)
			desk.sc.resume_all()
			helpers.assert_eq(desk.sc.is_paused(), false)
		end)
	end)

	helpers.it("pauses without a listener", function()
		Desk.run(function(desk)
			-- A fresh module: the menu never registered its listener on this one.
			desk.sc = helpers.load_with_stubs(Desk.MODULE)
			desk.enabled = false
			desk.start()
			desk.forget_logs()
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), true)
			for _, record in ipairs(desk.logs) do
				helpers.assert_true(record.level ~= "callback", record.text)
			end
		end)
	end)

	helpers.it("commits once a pause asked again while the remapper state is read", function()
		Desk.run(function(desk)
			desk.start()
			local asked = false
			desk.karabiner.get_enabled = function()
				if not asked then
					asked = true
					desk.sc.pause_all()
				end
				return false
			end
			desk.clear()
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(desk.count("keymap.pause"), 1)
			helpers.assert_eq(desk.shown(), "script_control.paused/warning")
		end)
	end)
end)
