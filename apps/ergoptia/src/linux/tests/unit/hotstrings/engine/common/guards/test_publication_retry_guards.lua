--- tests/unit/hotstrings/engine/common/guards/test_publication_retry_guards.lua

--- ==============================================================================
--- MODULE: Publication Retry Guards
--- DESCRIPTION:
--- A retry concludes nothing while a receipt, the source or the admission is
--- refused, and it cannot be entered twice.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = require("tests.unit.hotstrings.engine.common.publication.publication_fakes")

--- How many receipt reads or source checks are swept: more than a retry makes.
local SWEEP = 40

--- A world owing the recovery of a publication that reached the disk.
local function failed(files)
	local world = Fakes.world(files)
	local native = Fakes.native(true)
	world.owner.begin()
	world.outcome = { false, "refused", native }
	world.publish()
	world.owner.finish(false)
	return world, native
end

--- The inverse receipts a retry can meet: none, a published one, an untouched one.
local function inverses()
	return { function() return nil end, function() return Fakes.native(true) end,
		function() return Fakes.native(false) end }
end

helpers.describe("common publication retry guards: refusals", function()
	--- One retry whose receipt reads are refused from the `failing`-th on.
	--- `resumed` first leaves an inverse waiting for its own release.
	local function swept(inverse, resumed, failing, label)
		local files = Fakes.files()
		local view, reads, armed, refused = files.publication_receipt_view, 0, false, false
		files.publication_receipt_view = function(...)
			if armed then reads = reads + 1 end
			if reads >= failing then refused = true; return nil end
			return view(...)
		end
		local world = failed(files)
		world.outcome = { true, nil, inverse }
		if resumed then
			inverse.matched = false
			helpers.assert_eq(world.owner.retry(), false)
			inverse.matched = true
		end
		armed = true
		local settled = world.owner.retry()
		if refused then
			helpers.assert_eq({ settled, world.owner.has_pending() }, { false, true }, label .. ", read " .. failing)
		end
		return refused
	end

	helpers.it("concludes nothing once a receipt read has been refused", function()
		local refusals = 0
		for failing = 1, SWEEP do
			for shape, inverse in ipairs(inverses()) do
				if swept(inverse(), false, failing, "shape " .. shape) then refusals = refusals + 1 end
			end
			if swept(Fakes.native(true), true, failing, "resumed inverse") then refusals = refusals + 1 end
		end
		helpers.assert_true(refusals > 0, "no read was ever refused")
	end)

	helpers.it("concludes nothing once the source has stopped matching", function()
		local refusals = 0
		for failing = 1, SWEEP do
			local world, native = failed()
			local asked, refused = 0, false
			native.published = false
			native.matches_source = function()
				asked = asked + 1
				if asked < failing then return true end
				refused = true
				return false
			end
			local settled = world.owner.retry()
			if refused then
				refusals = refusals + 1
				helpers.assert_eq(settled, false, "check " .. failing)
			end
		end
		helpers.assert_true(refusals > 0, "no check was ever refused")
	end)

end)

--- A world whose failed publication used its own publisher: the first call
--- publishes and refuses, the next ones answer `world.inverse()`.
local function handed()
	local world = Fakes.world()
	local forward = Fakes.native(true)
	world.writes = 0
	world.inverse = function() return true end
	world.owner.begin()
	world.owner.publish("p", "new", world.files, { status = "ok", content = "old" }, nil, function()
		world.writes = world.writes + 1
		if world.writes == 1 then return false, "refused", forward end
		return world.inverse()
	end)
	world.owner.finish(false)
	return world, forward
end

helpers.describe("common publication retry guards: the inverse", function()
	helpers.it("is not concluded when admission ends while it is written", function()
		for shape, inverse in ipairs(inverses()) do
			local world = handed()
			world.inverse = function()
				world.admitted = false
				return true, nil, inverse()
			end
			helpers.assert_eq({ world.owner.retry(), world.owner.has_pending() }, { false, true }, "shape " .. shape)
		end
	end)

	helpers.it("is written once when the writer asks for another retry", function()
		local world = handed()
		local nested
		world.inverse = function()
			if nested == nil then
				nested = "entered"
				nested = world.owner.retry()
			end
			return true
		end
		helpers.assert_eq(world.owner.retry(), true)
		helpers.assert_eq({ nested, world.writes }, { false, 2 })
	end)

	helpers.it("is not written again over a source that no longer matches", function()
		local world, forward = handed()
		world.inverse = function() return false end
		helpers.assert_eq(world.owner.retry(), false)
		helpers.assert_eq(world.writes, 2)
		forward.matched = false
		helpers.assert_eq({ world.owner.retry(), world.writes, world.owner.has_pending() }, { false, 2, true })
	end)

	helpers.it("forgets a released inverse that changed nothing before writing again", function()
		local world, forward = handed()
		local released = Fakes.native(false)
		released.matched = false
		world.inverse = function() return true, nil, released end
		helpers.assert_eq(world.owner.retry(), false)
		released.matched, forward.matched = true, true
		-- The source moves away just as the released inverse has settled.
		released.is_settled = function()
			forward.matched = false
			return true
		end
		helpers.assert_eq(world.owner.retry(), false)
		released.matched, forward.matched = false, true
		world.inverse = function() return true end
		helpers.assert_eq({ world.owner.retry(), world.writes }, { true, 3 })
	end)
end)
