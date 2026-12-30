--- tests/unit/settings/personal_files/test_controls_receipts_mutation.lua

--- ==============================================================================
--- MODULE: Personal Metadata Controller, Native Receipts
--- DESCRIPTION:
--- The real publication-recovery lease judges the receipts a native write answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.personal_controls_mutation_fixture")
local with_controller = Fixture.with_controller
local SOURCE = Fixture.SOURCE
local OVERRIDES = Fixture.OVERRIDES
local WRITE_OVERRIDES = Fixture.WRITE_OVERRIDES
local RELEASE = Fixture.RELEASE
local ORIGINAL = Fixture.ORIGINAL
local PUBLISHED = Fixture.PUBLISHED
local calls = Fixture.calls
local refuse = Fixture.refuse

local RECEIPTS = { receipts = true }

local function receipt_commit_cases()
	helpers.it("commits on settled receipts", function()
		with_controller(RECEIPTS, function(f)
			f.script = { f.lands(f.receipt(true, true)), f.lands(f.receipt(true, true)) }
			helpers.assert_eq(f.apply(nil), true)
			helpers.assert_eq({ f.files, f.owed() }, { PUBLISHED, false })
		end)
	end)

	helpers.it("reverts a published write whose receipt is not settled, once it settles", function()
		for _, broken in ipairs({ { settled = false }, { mismatched = true }, { blind = true } }) do
			with_controller(RECEIPTS, function(f)
				local first = f.receipt(true, true, broken)
				first.releases = false
				f.script = { f.lands(first), f.lands(f.receipt(true, true)) }
				helpers.assert_eq(f.apply(nil), false)
				helpers.assert_eq({ f.files[OVERRIDES], f.owed(), #f.writes }, { "new overrides", true, 1 })
				first.releases, first.settled, first.mismatched, first.blind = true, first.settled, nil, nil
				helpers.assert_eq(f.retry(), true)
				helpers.assert_eq({ f.files, f.owed() }, { ORIGINAL, false })
				helpers.assert_eq(f.writes, { { path = OVERRIDES, content = "old overrides",
					expected = { status = "ok", content = "new overrides" } } })
			end)
		end
	end)

	helpers.it("refuses a settled but unacknowledged receipt and reverts it", function()
		with_controller(RECEIPTS, function(f)
			f.script = { f.lands(f.receipt(true, true), false), f.lands(f.receipt(true, true)) }
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq({ f.files, f.owed(), #f.writes }, { ORIGINAL, false, 2 })
		end)
	end)

	helpers.it("only releases a receipt that published nothing", function()
		with_controller(RECEIPTS, function(f)
			local native = f.receipt(false, false)
			f.script = { function() return false, nil, native end }
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq({ f.files, f.owed(), #f.writes, native.settled }, { ORIGINAL, false, 1, true })
		end)
	end)

	helpers.it("proves the source publication on each side of its receipt", function()
		-- 1: after the source write, 2: before its inverse, 3: after it, 4: over the restored bytes.
		for check, owed in ipairs({ false, true, false, true }) do
			with_controller(RECEIPTS, function(f)
				f.answers["adopt new source"] = false
				f.stale_publication = function(index) return index == check end
				f.script = {}
				for index = 1, 4 do f.script[index] = f.lands(f.receipt(true, true)) end
				helpers.assert_eq(f.apply(nil), false)
				helpers.assert_eq(f.owed(), owed, "check " .. check)
				helpers.assert_eq(f.files[SOURCE], check == 2 and "new source" or "old source")
				local adopted = false
				for _, call in ipairs(f.log) do adopted = adopted or call == "adopt new source" end
				helpers.assert_eq(adopted, check > 1, "an unproved source is never adopted")
				helpers.assert_eq(f.controller.retry_cleanup(), true)
				helpers.assert_eq({ f.files, f.owed() }, { ORIGINAL, false })
			end)
		end
	end)
end

local function receipt_inverse_cases()
	helpers.it("reverts both files through their own receipts", function()
		with_controller(RECEIPTS, function(f)
			f.answers["adopt new source"] = false
			local inverse = f.receipt(true, false)
			inverse.releases = false
			f.script = { f.lands(f.receipt(true, true)), f.lands(f.receipt(true, true)), f.lands(inverse), f.lands(f.receipt(true, false)) }
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq({ f.files[SOURCE], f.files[OVERRIDES], f.owed() }, { "old source", "new overrides", true },
				"an unsettled source inverse keeps the overrides")
			inverse.releases = true
			helpers.assert_eq(f.retry(), true)
			helpers.assert_eq(f.log, calls("native inverse", "adopt old source", WRITE_OVERRIDES, RELEASE))
			helpers.assert_eq({ f.files, f.owed() }, { ORIGINAL, false })
		end)
	end)

	helpers.it("publishes an inverse again after a receipt that only released", function()
		with_controller(RECEIPTS, function(f)
			f.script = { f.lands(f.receipt(true, false)), function() return false, nil, f.receipt(false, true) end,
				f.lands(f.receipt(true, true)) }
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq({ f.files[OVERRIDES], f.owed(), #f.writes }, { "new overrides", true, 2 })
			helpers.assert_eq(f.retry(), true)
			helpers.assert_eq({ f.files, f.owed(), #f.writes }, { ORIGINAL, false, 1 })
		end)
	end)

	helpers.it("keeps an inverse whose receipt cannot be viewed", function()
		with_controller(RECEIPTS, function(f)
			local inverse = f.receipt(true, true)
			f.script = { f.lands(f.receipt(true, false)), function(path, content)
				f.files[path] = content
				inverse.blind = true
				return true, nil, inverse
			end }
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq({ f.files[OVERRIDES], f.owed() }, { "old overrides", true })
			inverse.blind = nil
			helpers.assert_eq({ f.retry(), #f.writes }, { true, 0 })
			helpers.assert_eq(f.owed(), false)
		end)
	end)

	helpers.it("survives a view lost at any single moment of the cleanup", function()
		local views
		for moment = 1, 200 do
			with_controller(RECEIPTS, function(f)
				f.script = { f.lands(f.receipt(true, false)), f.lands(f.receipt(true, false)) }
				local count = 0
				f.hooks["native inverse"] = function()
					f.on_view = function(native)
						count = count + 1
						native.blind = count == moment
					end
				end
				helpers.assert_eq(f.apply(nil), false)
				local owed = f.owed()
				helpers.assert_eq(owed, f.files[OVERRIDES] ~= "old overrides" or f.log[#f.log] ~= "config release",
					"debt is owed until the bytes and both owners are settled")
				helpers.assert_eq(f.retry(), true, "moment " .. moment)
				helpers.assert_eq({ f.files, f.owed() }, { ORIGINAL, false })
				if owed then helpers.assert_true(#f.writes <= 1, "a landed inverse is never written again") end
				views = count
			end)
			if moment > views then break end
		end
		helpers.assert_true(views > 0, "the cleanup reads its receipts")
	end)
end

local function receipt_refusal_cases()
	helpers.it("keeps an inverse refused without a receipt", function()
		with_controller(RECEIPTS, function(f)
			f.script = { f.lands(f.receipt(true, false)), refuse }
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq({ #f.writes, f.owed() }, { 2, true })
			helpers.assert_eq({ f.retry(), #f.writes, f.owed() }, { false, 0, true })
		end)
	end)

	helpers.it("accepts a plain acknowledgement only with its exact bytes", function()
		with_controller(RECEIPTS, function(f)
			f.script = { function(path) f.files[path] = "foreign"; return true end }
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq({ f.files[OVERRIDES], f.owed(), #f.writes }, { "foreign", true, 1 }, "no inverse over foreign bytes")
			f.files[OVERRIDES] = "new overrides"
			f.script = { function(path) f.files[path] = "foreign again"; return true end }
			helpers.assert_eq({ f.retry(), #f.writes }, { false, 1 })
			helpers.assert_eq(f.owed(), true, "an acknowledged inverse needs its bytes too")
			f.files[OVERRIDES] = "old overrides"
			helpers.assert_eq({ f.retry(), #f.writes, f.owed() }, { true, 0, false }, "the restored bytes settle it")
		end)
		with_controller(RECEIPTS, function(f)
			f.answers["adopt new source"] = false
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq({ f.files, f.owed() }, { ORIGINAL, false }, "plain acknowledgements revert as well")
		end)
	end)

	helpers.it("keeps the debt of a refusal without a receipt", function()
		with_controller(RECEIPTS, function(f)
			f.script = { refuse }
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq({ f.files, f.owed(), #f.writes }, { ORIGINAL, true, 1 })
			helpers.assert_eq(f.retry(), false)
		end)
	end)
end

helpers.describe("personal metadata native receipts", function()
	receipt_commit_cases()
	receipt_inverse_cases()
	receipt_refusal_cases()
end)
