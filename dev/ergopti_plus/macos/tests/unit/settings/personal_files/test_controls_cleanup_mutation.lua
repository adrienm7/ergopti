--- tests/unit/settings/personal_files/test_controls_cleanup_mutation.lua

--- ==============================================================================
--- MODULE: Personal Metadata Controller, Retained Cleanup
--- DESCRIPTION:
--- The inverse debt a failed change keeps, the order it is settled in and what each
--- retry may touch.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.personal_controls_mutation_fixture")
local with_controller = Fixture.with_controller
local ID = Fixture.ID
local ROOT = Fixture.ROOT
local SOURCE = Fixture.SOURCE
local OVERRIDES = Fixture.OVERRIDES
local WRITE_SOURCE = Fixture.WRITE_SOURCE
local WRITE_OVERRIDES = Fixture.WRITE_OVERRIDES
local RELEASE = Fixture.RELEASE
local OPEN = Fixture.OPEN
local ORIGINAL = Fixture.ORIGINAL
local PUBLISHED = Fixture.PUBLISHED
local calls = Fixture.calls
local refuse = Fixture.refuse

--- Commits both files, then fails the adoption so that both are reverted.
local function reverting(f)
	f.answers["adopt new source"] = "adopted"
	return f.apply(nil)
end
local REVERTED = calls(OPEN, WRITE_OVERRIDES, WRITE_SOURCE, "adopt new source", "native inverse",
	WRITE_SOURCE, "adopt old source", WRITE_OVERRIDES, RELEASE)

local function inverse_order_cases()
	helpers.it("restores the source before the overrides and adopts the restored bytes", function()
		with_controller(nil, function(f)
			helpers.assert_eq(reverting(f), false)
			helpers.assert_eq({ f.log, f.files, f.owed() }, { REVERTED, ORIGINAL, false })
			helpers.assert_eq(f.writes[3], { path = SOURCE, content = "old source", expected = { status = "ok", content = "new source" } })
			f.answers = {}
			f.binding = assert(f.controller.capture(ID))
			helpers.assert_eq(f.apply(nil), true, "a settled inverse admits the next change")
		end)
	end)

	helpers.it("waits for the native inverse before any file inverse", function()
		with_controller(nil, function(f)
			f.answers["native inverse"] = "inverted"
			helpers.assert_eq(reverting(f), false)
			helpers.assert_eq({ f.files, f.owed() }, { PUBLISHED, true })
			helpers.assert_eq({ f.retry(), f.log }, { false, { "native inverse" } })
			f.answers["native inverse"] = nil
			for _, lost in ipairs({ { "scope", false, true }, { "native_live", false, true }, { "root", 7, ROOT } }) do
				f[lost[1]] = lost[2]
				helpers.assert_eq({ f.retry(), f.log }, { false, { "native inverse" } })
				f[lost[1]] = lost[3]
			end
			helpers.assert_eq(f.retry(), true)
			helpers.assert_eq(f.log, calls("native inverse", WRITE_SOURCE, "adopt old source", WRITE_OVERRIDES, RELEASE))
			helpers.assert_eq({ f.files, f.owed() }, { ORIGINAL, false })
		end)
	end)

	helpers.it("retries a refused source inverse and touches no override before it", function()
		with_controller(nil, function(f)
			local function lands(path, content) f.files[path] = content; return true end
			f.script = { lands, lands, refuse, refuse }
			helpers.assert_eq(reverting(f), false)
			helpers.assert_eq({ f.files, f.owed(), #f.writes }, { PUBLISHED, true, 3 })
			helpers.assert_eq({ f.retry(), f.log }, { false, { "native inverse", WRITE_SOURCE } })
			helpers.assert_eq(f.retry(), true)
			helpers.assert_eq({ f.files, f.owed() }, { ORIGINAL, false })
		end)
	end)

	helpers.it("restores the overrides even when the restored source is not adopted yet", function()
		with_controller(nil, function(f)
			f.answers["adopt old source"] = "adopted"
			helpers.assert_eq(reverting(f), false)
			helpers.assert_eq({ f.files, f.owed() }, { ORIGINAL, true })
			helpers.assert_eq(f.log[#f.log], WRITE_OVERRIDES, "no owner is released yet")
			f.answers["adopt old source"] = nil
			helpers.assert_eq(f.retry(), true)
			helpers.assert_eq(f.log, calls("native inverse", "adopt old source", RELEASE), "no file is written twice")
			helpers.assert_eq(f.owed(), false)
		end)
	end)
end

local function adoption_proof_cases()
	helpers.it("proves the restored adoption before it forgets the source", function()
		for _, lose in ipairs({
			function(f) f.stale_publication = function() return true end end,
			function(f) f.hooks["adopt old source"] = function() f.scope = false end end,
			function(f) f.hooks["adopt old source"] = function() f.stale_adoption = function() return "current" end end end,
			function(f) f.hooks["adopt old source"] = function()
				f.on_adoption_current = function() f.native_live = false end
			end end,
		}) do
			with_controller(nil, function(f)
				lose(f)
				helpers.assert_eq(reverting(f), false)
				helpers.assert_eq({ f.files[SOURCE], f.owed() }, { "old source", true })
				f.stale_publication, f.stale_adoption, f.adoption_gone, f.on_adoption_current = nil, nil, nil, nil
				f.scope, f.native_live = true, true
				helpers.assert_eq(f.retry(), true)
				helpers.assert_eq({ f.files, f.owed() }, { ORIGINAL, false })
			end)
		end
	end)

	helpers.it("keeps the debt of a source the registry no longer knows", function()
		for _, content in ipairs({ "new source", "old source" }) do
			with_controller(nil, function(f)
				if content == "old source" then f.answers["adopt new source"] = false end
				f.hooks["adopt " .. content] = function() f.adoption_gone = true end
				helpers.assert_eq(f.apply(nil), false)
				helpers.assert_eq(f.files, ORIGINAL, "both files are still restored")
				helpers.assert_eq({ f.owed(), f.retry(), f.log }, { true, false, { "native inverse" } })
			end)
		end
	end)

	helpers.it("releases each owner once, after both inverses", function()
		with_controller(nil, function(f)
			f.answers["native release"] = "released"
			helpers.assert_eq(reverting(f), false)
			helpers.assert_eq({ f.files, f.owed() }, { ORIGINAL, true })
			helpers.assert_eq({ f.retry(), f.log }, { false, { "native release" } }, "only the release is left")
			f.answers["native release"], f.answers["config release"] = nil, "released"
			helpers.assert_eq({ f.retry(), f.log }, { false, RELEASE })
			f.scope = "scope"
			helpers.assert_eq({ f.retry(), f.log }, { false, {} })
			f.scope, f.answers["config release"] = true, nil
			helpers.assert_eq({ f.retry(), f.log }, { true, { "config release" } })
			helpers.assert_eq(f.owed(), false)
		end)
	end)

	helpers.it("reports a release refused right after the inverses", function()
		with_controller(nil, function(f)
			f.answers["native inverse"] = false
			reverting(f)
			f.answers["native inverse"], f.answers["native release"] = nil, false
			helpers.assert_eq({ f.retry(), f.files, f.owed() }, { false, ORIGINAL, true })
			f.answers["native release"] = nil
			helpers.assert_eq({ f.retry(), f.log }, { true, RELEASE })
		end)
	end)
end

local function owner_loss_cases()
	helpers.it("keeps the overrides owed when the owner is lost after the source inverse", function()
		with_controller(nil, function(f)
			f.hooks["adopt old source"] = function()
				f.on_adoption_current = function()
					f.on_adoption_current = nil
					local proofs = 0
					f.on_held = function()
						proofs = proofs + 1
						f.native_live = proofs == 1
					end
				end
			end
			helpers.assert_eq(reverting(f), false)
			helpers.assert_eq({ f.files[SOURCE], f.files[OVERRIDES] }, { "old source", "new overrides" })
			f.on_held, f.native_live = nil, true
			helpers.assert_eq(f.owed(), true)
			helpers.assert_eq({ f.retry(), f.log }, { true, calls("native inverse", WRITE_OVERRIDES, RELEASE) })
			helpers.assert_eq(f.files, ORIGINAL)
		end)
	end)

	helpers.it("owes the release of a committed change", function()
		with_controller(nil, function(f)
			f.answers["config release"] = "released"
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq({ f.files, f.owed() }, { PUBLISHED, true }, "a committed change is not reverted")
			f.answers["config release"] = nil
			helpers.assert_eq({ f.retry(), f.log }, { true, { "config release" } })
			helpers.assert_eq({ f.files, f.owed() }, { PUBLISHED, false })
		end)
		with_controller(nil, function(f)
			f.hooks["adopt new source"] = function() f.answers["scope capture"] = "none" end
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq({ f.files, f.owed(), f.log[#f.log] }, { PUBLISHED, true, "scope capture" })
			helpers.assert_eq({ f.retry(), f.log }, { false, {} }, "no owner is released without its scope")
		end)
	end)

	helpers.it("reverts when the adoption of the new source is lost", function()
		for _, lose in ipairs({
			function(f) f.hooks["adopt new source"] = function() f.scope = false end end,
			function(f) f.hooks["adopt new source"] = function() f.stale_adoption = function() return "current" end end end,
			function(f) f.hooks["adopt new source"] = function()
				f.on_adoption_current = function() f.native_live = false end
			end end,
		}) do
			with_controller(nil, function(f)
				lose(f)
				helpers.assert_eq(f.apply(nil), false)
				f.stale_adoption, f.adoption_gone, f.on_adoption_current, f.scope, f.native_live = nil, nil, nil, true, true
				f.controller.retry_cleanup()
				helpers.assert_eq({ f.files, f.owed() }, { ORIGINAL, false })
			end)
		end
	end)
end

helpers.describe("personal metadata retained cleanup", function()
	inverse_order_cases()
	adoption_proof_cases()
	owner_loss_cases()
end)
