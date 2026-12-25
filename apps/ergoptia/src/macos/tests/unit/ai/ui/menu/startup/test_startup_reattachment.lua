--- tests/unit/ai/ui/menu/startup/test_startup_reattachment.lua

--- ==============================================================================
--- MODULE: Startup Download Reattachment
--- DESCRIPTION:
--- Follows the MLX download a Hammerspoon reload interrupted: the session file
--- the real startup controller reads, the manager dispatch, and who owns the
--- work after an ambiguous answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

local with_startup, boot = Fixture.with_startup, Fixture.boot_reattachment
local FOUND = "info Active download session found after reload — reattaching."
local SESSION_READ = { "session.open r", "session.close" }





-- =======================================
-- =======================================
-- ======= 1/ Session And Dispatch =======
-- =======================================
-- =======================================

helpers.describe("startup reattachment: the session file (1 of 2)", function()
	helpers.it("hands the exact session to the manager and refreshes the menu", function()
		with_startup(function(f)
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_calls(), {
				"timer.cancel 0.5", "session.open r", "session.close", "reattach", "has_reattached", "deps.menu",
			})
			helpers.assert_eq(f.arguments.reattach[1], { log_path = "/tmp/fixture.log" })
			helpers.assert_eq(f.take_lines(), { FOUND })
			helpers.assert_eq(f.idle(), false, "the manager owns a live download")
			helpers.assert_eq(f.arguments.reattach[2].is_current(), true)
			helpers.assert_eq(f.arguments.reattach[2].on_terminal(), true)
			helpers.assert_eq(f.idle(), true, "its end releases the startup scope")
		end)
	end)

	helpers.it("does nothing without a usable session", function()
		for _, session in ipairs({ "{broken", "3", '{"log_path":4}', "{}", "null" }) do
			with_startup(function(f)
				f.session = session
				boot(f)
				f.fire(0.5)
				helpers.assert_eq(f.take_calls(), { "timer.cancel 0.5", table.unpack(SESSION_READ) }, session)
				for _, line in ipairs(f.take_lines()) do helpers.assert_true(line ~= FOUND, session) end
				helpers.assert_eq(f.idle(), true, session)
			end)
		end
		with_startup(function(f)
			f.session = false
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 0.5", "session.open r" })
			helpers.assert_eq(f.take_lines(), {})
		end)
	end)

	helpers.it("only reports a session the manager cannot reattach", function()
		with_startup(function(f)
			f.models.reattach_download = nil
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 0.5", table.unpack(SESSION_READ) })
			helpers.assert_eq(f.take_lines(), { FOUND })
			helpers.assert_eq(f.idle(), true)
		end)
	end)

	helpers.it("reports a session file that raises, then lets the boot go on", function()
		with_startup(function(f)
			f.session = Fixture.raises("disk gone")
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_lines(), { "error MLX reattachment callback failed: disk gone." })
			helpers.assert_eq(f.idle(), true)
			helpers.assert_eq(f.owner.pause(), true, "no callback stays on the stack")
		end)
	end)
end)

helpers.describe("startup reattachment: the session file (2 of 2)", function()
	helpers.it("drops a session read under another epoch or an unreadable gate", function()
		for _, change in ipairs({
			function(f) f.epoch = 7 end,
			function(f) f.paused = true end,
			function(f) f.paused = Fixture.raises("gate lost") end,
		}) do
			with_startup(function(f)
				boot(f)
				f.session = function()
					change(f)
					return '{"log_path":"/tmp/fixture.log"}'
				end
				f.fire(0.5)
				helpers.assert_eq(f.take_calls(), { "timer.cancel 0.5", table.unpack(SESSION_READ) })
				helpers.assert_eq(f.take_lines(), {})
				helpers.assert_eq(f.idle(), true)
			end)
		end
	end)

	helpers.it("leaves the menu alone when nothing can refresh it", function()
		with_startup(function(f)
			f.ctx.deps.update_menu = nil
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_lines(), { FOUND })
			helpers.assert_eq(f.idle(), false)
		end)
	end)

	helpers.it("reports a menu refresh that raises and keeps the download", function()
		with_startup(function(f)
			f.answers["deps.menu"] = Fixture.raises("no menu")
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_lines("error"),
				{ "error Callback 'MLX reattachment menu refresh' raised: no menu." })
			helpers.assert_eq(f.idle(), false)
		end)
	end)

	helpers.it("reattaches without script control and without menu dependencies", function()
		with_startup(function(f)
			f.ctx.deps = nil
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_calls(), {
				"timer.cancel 0.5", "session.open r", "session.close", "reattach", "has_reattached",
			})
			helpers.assert_eq(f.arguments.reattach[2].is_current(), true)
		end)
	end)

	helpers.it("reattaches under a script control without epoch or pause state", function()
		with_startup(function(f)
			f.script_control.get_pause_epoch = nil
			f.script_control.is_paused = nil
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_lines(), { FOUND })
			helpers.assert_eq(f.arguments.reattach[2].is_current(), true)
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 2/ Ambiguous Ownership =======
-- ======================================
-- ======================================

helpers.describe("startup reattachment: an ambiguous dispatch (1 of 3)", function()
	helpers.it("compensates a refused dispatch that may own work", function()
		for _, case in ipairs({
			{ answer = false, shown = "false" },
			{ answer = Fixture.silent, shown = "nil" },
			{ answer = "started", shown = "started" },
			{ answer = Fixture.raises("spawn failed"), shown = "spawn failed" },
			{ answer = function() error(true, 0) end, shown = "true" },
		}) do
			with_startup(function(f)
				f.answers.reattach = case.answer
				boot(f)
				f.fire(0.5)
				helpers.assert_eq(f.take_calls(), {
					"timer.cancel 0.5", "session.open r", "session.close", "reattach", "has_reattached", "pause_reattached",
				}, case.shown)
				local errors = f.take_lines("error")
				helpers.assert_eq(errors[#errors],
					"error MLX download reattachment was refused or superseded: " .. case.shown .. ".")
				helpers.assert_eq(f.arguments.reattach[2].is_current(), false, "refused work never continues")
				helpers.assert_eq(f.idle(), false, "the compensated owner stays until its terminal")
			end)
		end
	end)

	helpers.it("names the dispatch that raised", function()
		with_startup(function(f)
			f.answers.reattach = Fixture.raises("spawn failed")
			f.answers.has_reattached = Fixture.raises("probe failed")
			f.answers.pause_reattached = Fixture.raises("stop failed")
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_lines("error"), {
				"error Callback 'MLX download reattachment dispatch' raised: spawn failed.",
				"error Callback 'MLX reattachment ownership probe' raised: probe failed.",
				"error Callback 'MLX reattachment refusal compensation' raised: stop failed.",
				"error MLX download reattachment was refused or superseded: spawn failed.",
			})
		end)
	end)

	helpers.it("owns nothing once the manager proves it kept nothing", function()
		with_startup(function(f)
			f.answers.reattach = false
			f.answers.has_reattached = false
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_calls(), {
				"timer.cancel 0.5", "session.open r", "session.close", "reattach", "has_reattached",
			})
			helpers.assert_eq(f.idle(), true)
		end)
	end)

	helpers.it("keeps the owner when the probe proves nothing", function()
		for _, probe in ipairs({ Fixture.silent, "no", Fixture.raises("probe failed"), function() error(false, 0) end }) do
			with_startup(function(f)
				f.answers.has_reattached = probe
				boot(f)
				f.fire(0.5)
				helpers.assert_eq(f.idle(), false)
			end)
		end
		with_startup(function(f)
			f.models.has_reattached_download = nil
			f.models.pause_reattached_download = nil
			f.answers.reattach = false
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 0.5", "session.open r", "session.close", "reattach" })
			helpers.assert_eq(f.idle(), false)
		end)
	end)
end)

helpers.describe("startup reattachment: an ambiguous dispatch (2 of 3)", function()
	helpers.it("owns nothing when the download ended during its own dispatch", function()
		for _, probe in ipairs({ true, "none" }) do
			with_startup(function(f)
				if probe == "none" then f.models.has_reattached_download = nil end
				f.answers.reattach = function(_, opts) return opts.on_terminal() end
				boot(f)
				f.fire(0.5)
				helpers.assert_eq(f.idle(), true)
				helpers.assert_eq(f.take_lines("error"), {})
			end)
		end
	end)

	helpers.it("never takes an unreadable epoch for a real one", function()
		with_startup(function(f)
			f.epoch = 1
			boot(f)
			f.fire(0.5)
			local opts = f.arguments.reattach[2]
			helpers.assert_eq(opts.is_current(), true)
			f.epoch = Fixture.raises("no epoch")
			helpers.assert_eq(opts.is_current(), false)
		end)
	end)

	helpers.it("stops currency when the epoch or the public gate moves on", function()
		with_startup(function(f)
			boot(f)
			f.fire(0.5)
			local opts = f.arguments.reattach[2]
			f.epoch = 1
			helpers.assert_eq(opts.is_current(), false)
			f.epoch = 0
			f.paused = true
			helpers.assert_eq(opts.is_current(), false)
			f.paused = false
			f.epoch = Fixture.raises("no epoch")
			helpers.assert_eq(opts.is_current(), false, "an unreadable epoch matches none")
			f.epoch = 0
			f.paused = true
			f.paused = false
			helpers.assert_eq(opts.is_current(), true)
			f.owner.pause()
			helpers.assert_eq(opts.is_current(), false, "the owner's own fence, before the public bit")
		end)
	end)

	helpers.it("adopts the epoch of a pause rolled back during the dispatch", function()
		with_startup(function(f)
			f.answers.reattach = function()
				f.epoch = f.epoch + 1
				return true
			end
			boot(f)
			f.fire(0.5)
			helpers.assert_eq(f.arguments.reattach[2].is_current(), true)
			helpers.assert_eq(f.take_lines(), { FOUND })
		end)
	end)
end)

helpers.describe("startup reattachment: an ambiguous dispatch (3 of 3)", function()
	helpers.it("supersedes a dispatch that ended under a committed pause", function()
		with_startup(function(f)
			f.answers.reattach = function()
				f.epoch = f.epoch + 1
				f.paused = true
				return true
			end
			boot(f)
			f.fire(0.5)
			f.paused = false
			helpers.assert_eq(f.arguments.reattach[2].is_current(), false)
			helpers.assert_eq(f.take_lines("error"),
				{ "error MLX download reattachment was refused or superseded: true." })
		end)
	end)
end)
