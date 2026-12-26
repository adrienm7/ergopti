--- tests/unit/settings/personal_files/test_controls_scope_loss_mutation.lua

--- ==============================================================================
--- MODULE: Personal Metadata Controller, Lost Scope And Lost Receipts
--- DESCRIPTION:
--- Once the captured scope is lost nothing is read or settled for it, a receipt
--- that cannot be viewed commits nothing, and a forward write that published
--- nothing is settled once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.personal_controls_mutation_fixture")
local with_controller = Fixture.with_controller
local ORIGINAL = Fixture.ORIGINAL

local RECEIPTS = { receipts = true }

helpers.describe("personal metadata lost scope", function()
	helpers.it("reads nothing once the scope is lost during a write", function()
		with_controller(nil, function(f)
			f.script = { function(path, content)
				f.files[path] = content
				f.scope, f.reads = false, 0
				return true
			end }
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq(f.reads, 0)
			helpers.assert_eq(f.owed(), true)
		end)
	end)

	helpers.it("starts no override inverse once the scope is lost after the source one", function()
		with_controller(RECEIPTS, function(f)
			f.answers["adopt new source"] = false
			local restored, asked = false, 0
			f.hooks["adopt old source"] = function() restored = true end
			f.on_held = function()
				if not restored then return end
				asked = asked + 1
				-- The first answer closes the source inverse, the next opens the other.
				if asked == 2 then f.native_live, f.reads = false, 0 end
			end
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq(f.native_live, false, "the scope was lost between the two inverses")
			helpers.assert_eq(f.reads, 0, "no override byte is read for a lost scope")
			helpers.assert_eq(f.files[Fixture.OVERRIDES], "new overrides")
			f.native_live = true
			helpers.assert_eq(f.retry(), true)
			helpers.assert_eq(f.files, ORIGINAL)
		end)
	end)
end)

helpers.describe("personal metadata lost receipts", function()
	helpers.it("commits nothing on a receipt whose view vanishes before its source is matched", function()
		with_controller(RECEIPTS, function(f)
			f.script = { f.lands(f.receipt(true, true)), f.lands(f.receipt(true, true)) }
			local views = 0
			f.on_view = function(native)
				views = views + 1
				-- The first view admits the receipt, the second is the publisher's own.
				native.blind = views == 2
			end
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq({ f.files, f.owed() }, { ORIGINAL, false })
		end)
	end)

	helpers.it("settles a forward receipt that published nothing only once", function()
		with_controller(RECEIPTS, function(f)
			local unpublished = f.receipt(false, true)
			local matches = 0
			local original = unpublished.matches_source
			unpublished.matches_source = function()
				matches = matches + 1
				return original()
			end
			f.script = { f.lands(f.receipt(true, true)), function() return false, nil, unpublished end,
				Fixture.refuse }
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq(f.owed(), true, "the override inverse was refused")
			local seen = matches
			helpers.assert_true(seen > 0, "the source receipt was settled")
			f.retry()
			helpers.assert_eq(matches, seen)
		end)
	end)
end)
