--- tests/unit/hotstrings/engine/common/publication/test_publication_owner.lua

--- One publication owner: what stays pending after a failure, and what a retry
--- puts back on disk.
local helpers = require("tests.helpers")
local Recovery = require("hotstrings.engine.publication_recovery")
local Fakes = require("tests.unit.hotstrings.engine.common.publication.publication_fakes")

--- A world that has begun one invocation.
local function begun(files)
	local world = Fakes.world(files)
	helpers.assert_eq(world.owner.begin(), true)
	return world
end

helpers.describe("common publication owner: admission", function()
	helpers.it("requires files, guards and a conditional writer", function()
		local f = function() return true end
		for _, value in ipairs({ false, { capture = f, current = f }, { files = {}, current = f },
			{ files = {}, capture = f }, { files = {}, capture = f, current = f, writer = 1 },
			{ files = {}, capture = f, current = f, writer = { publish_if_unchanged = f } },
			{ files = {}, capture = f, current = f, writer = { read_classified = f } } }) do
			helpers.assert_throws(function() Recovery.new(value or nil) end)
		end
		helpers.assert_eq(Recovery.new({ files = {}, capture = f, current = f }).has_pending(), false)
	end)

	helpers.it("begins only with a capture that is current", function()
		local world = begun()
		helpers.assert_eq(world.owner.begin(), false)
		for _, capture in ipairs({ function() return nil end, function() error("x") end }) do
			local owner = Recovery.new({ files = {}, writer = world.writer, capture = capture,
				current = function() return true end })
			helpers.assert_eq(owner.begin(), false)
		end
		world = Fakes.world()
		world.admitted = false
		helpers.assert_eq(world.owner.begin(), false)
		world.admitted = true
		helpers.assert_eq(world.owner.begin(), true)
	end)

	helpers.it("refuses a publication it cannot account for", function()
		local function refused(world, ...)
			helpers.assert_eq({ world.owner.publish(...) }, { false, "publication-admission-refused" })
			helpers.assert_eq(#world.published, 0)
		end
		local expected = { status = "ok", content = "old" }
		local idle = Fakes.world()
		refused(idle, "p", "n", idle.files, expected)
		local world = begun()
		refused(world, "p", "n", {}, expected)
		refused(world, 1, "n", world.files, expected)
		refused(world, "", "n", world.files, expected)
		refused(world, "p", 1, world.files, expected)
		refused(world, "p", "n", world.files, { status = "ok" })
		refused(world, "p", "n", world.files, expected, 1)
		refused(world, "p", "n", world.files, expected, nil, 1)
		world.admitted = false
		refused(world, "p", "n", world.files, expected)
	end)

	helpers.it("uses the publisher it is handed", function()
		local world = begun()
		local seen
		helpers.assert_eq(world.owner.publish("p", "n", world.files, { status = "absent" }, print,
			function(path, content) seen = path .. content; return true end), true)
		helpers.assert_eq({ seen, #world.published }, { "pn", 0 })
	end)
end)

helpers.describe("common publication owner: without a native receipt", function()
	helpers.it("holds an accepted publication until the invocation is accepted", function()
		local world = begun()
		helpers.assert_eq(world.publish(), true)
		helpers.assert_eq({ world.owner.has_pending(), world.owner.retry() }, { true, false })
		helpers.assert_eq({ world.publish() }, { false, "publication-admission-refused" })
		helpers.assert_eq(world.owner.finish(true), true)
		helpers.assert_eq({ world.owner.has_pending(), world.owner.retry(), world.owner.begin() },
			{ false, true, true })
	end)

	helpers.it("keeps the debt of a refused or revoked invocation", function()
		for _, revoke in ipairs({ false, true }) do
			local world = begun()
			world.publish()
			world.admitted = not revoke
			helpers.assert_eq(world.owner.finish(revoke), false)
			helpers.assert_eq(world.owner.has_pending(), true)
			world.admitted = true
			helpers.assert_eq(world.owner.begin(), false)
		end
		helpers.assert_eq(Fakes.world().owner.finish(true), false)
		local world = begun()
		helpers.assert_eq(world.owner.finish("yes"), false)
		helpers.assert_eq(world.owner.begin(), true)
		helpers.assert_eq(world.owner.finish(true), true)
	end)

	helpers.it("forgets a failure that left the source as it was, or changed by another", function()
		for _, disk in ipairs({ "old", "someone else" }) do
			local world = begun({})
			world.outcome, world.disk = { false, "refused" }, disk
			helpers.assert_eq({ world.publish() }, { false, "refused" })
			helpers.assert_eq(world.owner.has_pending(), false, disk)
		end
		local world = begun({})
		world.outcome, world.disk = { false }, "outside"
		world.publish({ status = "absent" })
		helpers.assert_eq(world.owner.has_pending(), false)
	end)

	helpers.it("stays closed when the failed image may be on disk", function()
		local cases = {
			{ disk = "new" }, { disk = "?", status = "error" }, { disk = 3 },
		}
		for index, case in ipairs(cases) do
			local world = begun({})
			world.outcome, world.disk, world.status = { false }, case.disk, case.status or "ok"
			world.publish()
			helpers.assert_eq(world.owner.has_pending(), true, tostring(index))
		end
		local world = begun()
		world.outcome = { raise = true }
		world.disk = "new"
		helpers.assert_eq({ world.publish() }, { false, "native-publication-raised" })
		helpers.assert_eq(world.owner.has_pending(), true)
		local receipted = begun()
		receipted.outcome, receipted.disk = { false }, "outside"
				receipted.publish()
		helpers.assert_eq(receipted.owner.has_pending(), true, "an adapter with receipts does not guess")
	end)
end)
