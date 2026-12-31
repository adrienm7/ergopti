--- tests/unit/hotstrings/engine/common/publication/test_publication_retry.lua

--- A retry after a failed invocation: it releases the native work, then puts the
--- previous bytes back only when the new ones are really on disk.
local helpers = require("tests.helpers")
local Fakes = require("tests.unit.hotstrings.engine.common.publication.publication_fakes")

--- A world whose publication left a receipt behind and was not accepted.
local function failed(published, expected)
	local world = Fakes.world()
	local native = Fakes.native(published)
	world.owner.begin()
	world.outcome = { false, "refused", native }
	world.publish(expected)
	world.owner.finish(false)
	return world, native
end

helpers.describe("common publication retry: receipts", function()
	helpers.it("accepts a receipted publication that is matched and settled", function()
		local world = Fakes.world()
		local native = Fakes.native(true)
		world.owner.begin()
		world.outcome = { true, nil, native }
		local ok, detail, returned = world.publish()
		helpers.assert_eq({ ok, detail }, { true, nil })
		helpers.assert_true(returned == native)
		native.matched = false
		helpers.assert_eq(world.owner.finish(true), false)
		helpers.assert_eq(world.owner.has_pending(), true)
	end)

	helpers.it("releases the debt once the receipt is verified at finish", function()
		local world = Fakes.world()
		world.owner.begin()
		world.outcome = { true, nil, Fakes.native(true) }
		world.publish()
		helpers.assert_eq(world.owner.finish(true), true)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	helpers.it("reports an unsettled or unacknowledged receipt as a failure", function()
		for _, case in ipairs({ { true, "settled" }, { true, "matched" }, { false } }) do
			local world = Fakes.world()
			local native = Fakes.native(true)
			if case[2] then native[case[2]] = false end
			world.owner.begin()
			world.outcome = { case[1], "why", native }
			local ok, detail, returned = world.publish()
			helpers.assert_eq({ ok, detail }, { false, "why" })
			helpers.assert_true(returned == native)
		end
	end)

	helpers.it("only releases a publication that never reached the disk", function()
		local world = failed(false)
		helpers.assert_eq(world.owner.retry(), true)
		helpers.assert_eq({ world.owner.has_pending(), #world.published }, { false, 1 })
	end)

	helpers.it("puts the previous bytes back over the published ones", function()
		local world = failed(true)
		world.outcome = { true }
		helpers.assert_eq(world.owner.retry(), true)
		helpers.assert_eq(world.published[2], { path = "p", candidate = "old",
			expected = { status = "ok", content = "new" } })
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	helpers.it("keeps the debt while the inverse is not proven", function()
		for _, change in ipairs({ function(w) w.outcome = { false } end, function(w) w.disk = "other" end,
			function(w) w.outcome = { raise = true } end }) do
			local world = failed(true)
			world.outcome = { true }
			change(world)
			helpers.assert_eq(world.owner.retry(), false)
			helpers.assert_eq(world.owner.has_pending(), true)
		end
		local absent = failed(true, { status = "absent" })
		helpers.assert_eq(absent.owner.retry(), false)
		helpers.assert_eq({ absent.owner.has_pending(), #absent.published }, { true, 1 })
	end)

	helpers.it("does nothing while the forward receipt cannot settle or admission is gone", function()
		for _, change in ipairs({ function(_, n) n.matched = false end, function(_, n) n.receipt = 1 end,
			function(w) w.admitted = false end }) do
			local world, native = failed(true)
			change(world, native)
			helpers.assert_eq(world.owner.retry(), false)
			helpers.assert_eq(#world.published, 1)
		end
	end)
end)

helpers.describe("common publication retry: a receipted inverse", function()
	helpers.it("ends when the inverse is published and released", function()
		local world = failed(true)
		world.outcome = { true, nil, Fakes.native(true) }
		helpers.assert_eq(world.owner.retry(), true)
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	helpers.it("waits for an unsettled inverse, then finishes without a second write", function()
		local world = failed(true)
		local inverse = Fakes.native(true)
		inverse.matched = false
		world.outcome = { true, nil, inverse }
		helpers.assert_eq(world.owner.retry(), false)
		helpers.assert_eq(world.owner.retry(), false)
		inverse.matched = true
		helpers.assert_eq(world.owner.retry(), true)
		helpers.assert_eq({ world.owner.has_pending(), #world.published }, { false, 2 })
	end)

	helpers.it("writes the inverse again after a released one that changed nothing", function()
		local world = failed(true)
		world.outcome = { true, nil, Fakes.native(false) }
		helpers.assert_eq(world.owner.retry(), false)
		helpers.assert_eq({ world.owner.has_pending(), #world.published }, { true, 2 })
		world.outcome = { true }
		helpers.assert_eq(world.owner.retry(), true)
		helpers.assert_eq(#world.published, 3)
	end)
end)
