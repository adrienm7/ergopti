--- tests/unit/settings/personal_files/test_controls_refused_writes_mutation.lua

--- ==============================================================================
--- MODULE: Personal Metadata Controller, Refused Writes
--- DESCRIPTION:
--- Each write can be refused, raised or raced; the suite pins the final bytes, the
--- order of the calls and whether the inverse debt is retained.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.personal_controls_mutation_fixture")
local with_controller = Fixture.with_controller
local SOURCE = Fixture.SOURCE
local OVERRIDES = Fixture.OVERRIDES
local WRITE_SOURCE = Fixture.WRITE_SOURCE
local WRITE_OVERRIDES = Fixture.WRITE_OVERRIDES
local RELEASE = Fixture.RELEASE
local OPEN = Fixture.OPEN
local ORIGINAL = Fixture.ORIGINAL
local calls = Fixture.calls
local refuse = Fixture.refuse

local function refused_target_cases()
	helpers.it("restores the overrides when the source is refused", function()
		with_controller(nil, function(f)
			f.script = { function(path, content) f.files[path] = content; return true end, refuse }
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq({ f.files, f.owed() }, { ORIGINAL, false })
			helpers.assert_eq(f.log, calls(OPEN, WRITE_OVERRIDES, WRITE_SOURCE, "native inverse", WRITE_OVERRIDES, RELEASE))
			helpers.assert_eq(f.writes[3], { path = OVERRIDES, content = "old overrides", expected = { status = "ok", content = "new overrides" } })
		end)
	end)

	helpers.it("logs only the fixed category a native writer reports", function()
		with_controller(nil, function(f)
			f.script = { function(_, _, on_error) on_error("lock"); return false end }
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq(f.lines, { "personal.metadata Native publication refused: lock." })
			helpers.assert_eq({ f.files, f.owed(), #f.writes }, { ORIGINAL, false, 1 }, "the source is never tried")
		end)
	end)

	helpers.it("leaves foreign bytes that won the race and owes nothing for them", function()
		with_controller(nil, function(f)
			f.script = { function(path) f.files[path] = "foreign"; return false end }
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq({ f.files[OVERRIDES], f.owed() }, { "foreign", false })
		end)
	end)

	helpers.it("keeps the debt of an unacknowledged write whose bytes landed", function()
		for _, answer in ipairs({ function() return false end, function() return "written" end, function() error("flush raised") end }) do
			with_controller(nil, function(f)
				f.script = { function(path, content) f.files[path] = content; return answer() end }
				helpers.assert_eq(f.apply(nil), false)
				helpers.assert_eq(f.owed(), true)
				helpers.assert_eq(f.log, calls(OPEN, WRITE_OVERRIDES, "native inverse"))
				helpers.assert_eq(f.retry(), false)
				helpers.assert_eq(f.log, { "native inverse" }, "an unproved write is never reverted blindly")
				helpers.assert_eq(f.apply(nil), false)
				helpers.assert_eq(f.log, { "native inverse" }, "nor followed by another change")
			end)
		end
	end)

	helpers.it("keeps the debt while the refused target cannot be classified", function()
		for _, lose in ipairs({
			function(f, path) f.unreadable = path end, function(f, path) f.files[path] = nil end,
			function(f) f.on_read = function() f.scope = false end end,
		}) do
			with_controller(nil, function(f)
				f.script = { function(path) lose(f, path); return false end }
				helpers.assert_eq(f.apply(nil), false)
				f.scope = true
				helpers.assert_eq(f.owed(), true)
			end)
		end
	end)
end

local function contradicted_write_cases()
	helpers.it("does not trust an acknowledgement its bytes contradict", function()
		for _, raced in ipairs({ "foreign", false }) do
			with_controller(nil, function(f)
				f.script = { function(path) f.files[path] = raced or nil; return true end }
				helpers.assert_eq(f.apply(nil), false)
				helpers.assert_eq({ f.files[OVERRIDES], f.owed(), #f.writes }, { raced or nil, true, 2 }, "one refused inverse")
				f.files[OVERRIDES] = "new overrides"
				helpers.assert_eq(f.retry(), true, "the published bytes came back: the inverse applies")
				helpers.assert_eq({ f.files, f.owed() }, { ORIGINAL, false })
			end)
		end
	end)

	helpers.it("cannot restore an override file that did not exist", function()
		with_controller(nil, function(f)
			f.files[OVERRIDES] = nil
			f.plan.override_source = { status = "absent" }
			f.script = { function(path, content) f.files[path] = content; return true end, refuse }
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq({ f.files[OVERRIDES], f.owed(), #f.writes }, { "new overrides", true, 2 })
		end)
	end)

	helpers.it("stops between the two writes when the binding is lost", function()
		with_controller(nil, function(f)
			f.script = { function(path, content)
				f.files[path], f.files[SOURCE] = content, "edited meanwhile"
				return true
			end }
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq(f.files, { [SOURCE] = "edited meanwhile", [OVERRIDES] = "old overrides" })
			helpers.assert_eq(f.log, calls(OPEN, WRITE_OVERRIDES, "native inverse", WRITE_OVERRIDES, RELEASE))
		end)
	end)
end

helpers.describe("personal metadata refused writes", function()
	refused_target_cases()
	contradicted_write_cases()
end)
