--- tests/unit/hotstrings/engine/common/guards/test_publication_guards.lua

--- ==============================================================================
--- MODULE: Publication Recovery Guards
--- DESCRIPTION:
--- Once a receipt stops verifying or admission is refused, the native work is
--- left alone and the publication stays owed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recovery = require("hotstrings.engine.publication_recovery")
local Fakes = require("tests.unit.hotstrings.engine.common.publication.publication_fakes")

--- A lease over `native`, counting the receipt views asked of the files.
local function lease_over(native, current)
	local files, asked = Fakes.files(), { 0 }
	local view = files.publication_receipt_view
	files.publication_receipt_view = function(...)
		asked[1] = asked[1] + 1
		return view(...)
	end
	return Recovery.lease({ files = files, native = native, path = "p", candidate = "new",
		expected = { status = "ok", content = "old" }, current = current or function() return true end }), asked
end

--- Counts the calls of one native method.
local function counted(native, name)
	local calls, method = { 0 }, native[name]
	native[name] = function(...)
		calls[1] = calls[1] + 1
		return method(...)
	end
	return calls
end

helpers.describe("common publication guards: a lease", function()
	helpers.it("asks the files nothing once admission is gone", function()
		local admitted = true
		local lease, asked = lease_over(Fakes.native(true), function() return admitted end)
		admitted = false
		local before = asked[1]
		helpers.assert_nil(lease.view())
		helpers.assert_eq(asked[1], before)
	end)

	helpers.it("refuses a receipt whose outcome is not a boolean", function()
		local native = Fakes.native(true)
		native.receipt = { published = "yes", source = { status = "ok", content = "new" } }
		helpers.assert_nil((lease_over(native)))
	end)

	helpers.it("leaves the native alone once the receipt stops verifying", function()
		for _, name in ipairs({ "matches_source", "is_settled" }) do
			local native = Fakes.native(true)
			local calls = counted(native, name)
			local lease = lease_over(native)
			native.receipt = 1
			helpers.assert_eq({ lease[name](), calls[1] }, { false, 0 }, name)
		end
	end)

	helpers.it("releases nothing when the receipt is lost while asking whether it settled", function()
		local native = Fakes.native(true)
		native.is_settled = function()
			native.receipt = 1
			return false
		end
		helpers.assert_eq({ lease_over(native).settle(), native.retries }, { false, 0 })
	end)

	helpers.it("does not settle on a release that reports failure", function()
		local native = Fakes.native(true)
		native.settled = false
		native.retry = function()
			native.settled = true
			return false
		end
		helpers.assert_eq(lease_over(native).settle(), false)
	end)
end)

helpers.describe("common publication guards: an owner", function()
	helpers.it("says what it lacks", function()
		local f = function() return true end
		local ok, err = pcall(Recovery.new, { files = {}, capture = f })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "publication recovery requires its native files and consumer guards")
		ok, err = pcall(Recovery.new, { files = {}, capture = f, current = f, writer = 1 })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "publication writer must be a module")
		ok, err = pcall(Recovery.new, { files = {}, capture = f, current = f, writer = {} })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "publication recovery requires the conditional writer")
	end)

	helpers.it("keeps the debt when the disk changes between its two reads", function()
		local world = Fakes.world({})
		local reads = { "outside", "old" }
		world.writer.read_classified = function() return table.remove(reads, 1), "ok" end
		world.outcome = { false }
		world.owner.begin()
		world.publish()
		helpers.assert_eq(world.owner.has_pending(), true)
	end)
end)
