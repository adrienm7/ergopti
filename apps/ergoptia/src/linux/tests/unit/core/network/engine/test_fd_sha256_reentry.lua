--- tests/unit/core/network/engine/test_fd_sha256_reentry.lua

--- ==============================================================================
--- MODULE: Descriptor Digest Revocation And Evidence
--- DESCRIPTION:
--- Revokes the source at each admission in turn, from inside the admission too,
--- and checks what a finished digest still holds: its first failure, and no
--- pointer to a context it freed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.fd_digest_fixture")

local eq = helpers.assert_eq
local world_of, failed = Fixture.world_of, Fixture.failed
local EIO = { stage = "file_read", backend = "native_fs", native_errno_domain = "posix", native_errno = "EIO",
	failure_provenance = "verified" }

--- Runs a whole digest of "abc" whose source is refused at one admission.
--- @param refused number Which call of `current` answers false.
--- @return table world
--- @return number asked How many admissions ran.
local function refused_at(refused)
	local world, asked = world_of(), 0
	world.current = function() asked = asked + 1; return asked ~= refused end
	world.start()
	for _, chunk in ipairs({ "abc", "" }) do
		if #world.delivered == 0 then world.answer(chunk) end
	end
	return world, asked
end

helpers.describe("descriptor digest revocation", function()
	helpers.it("asks nothing more of a source that was refused once", function()
		local _, admissions = refused_at(0)
		assert(admissions >= 7, "every native step has its own admission")
		local before_reading = 0
		for refused = 1, admissions do
			local world, asked = refused_at(refused)
			eq(asked, refused, "no admission follows a refusal")
			failed(world, "admission " .. refused)
			if #world.reads == 0 then before_reading = before_reading + 1 end
		end
		eq(before_reading, 3, "on entry, once the deadline is armed, and right before the first read")
	end)
	helpers.it("touches no native context once an admission cancelled the operation", function()
		local world = world_of()
		world.start()
		world.current = function() world.operation:cancel(); return true end
		world.answer("abc")
		eq(world.chunks, {})
		failed(world, "cancelled inside the admission")
	end)
	helpers.it("retires its timer once when the free itself cancels", function()
		local world = world_of({ ports = { digest_free = function(world) world.frees = world.frees + 1; world.operation:cancel(); return true end } })
		world.start()
		world.answer("abc")
		world.answer("")
		eq(world.timer.cancels, 1)
	end)
end)

helpers.describe("descriptor digest evidence", function()
	helpers.it("keeps the first native error, whatever happens before its delivery", function()
		for _, later in ipairs({ function(world) world.live = false end, function(world) world.operation:cancel() end,
			function(world) world.expire() end }) do
			local world = world_of()
			world.hold_timer = true
			world.start()
			world.answer(nil, { errno = "EIO" })
			later(world)
			world.close_timer()
			failed(world, "first error", EIO)
		end
	end)
	helpers.it("drops the pointer of a freed context and keeps that of an unknown free", function()
		for _, case in ipairs({ { true, false }, { false, true } }) do
			local held = setmetatable({}, { __mode = "k" })
			local world = world_of({ ports = { digest_free = function() return case[1] end } })
			world.start()
			held[world.context] = true
			world.answer("abc")
			world.answer("")
			world.context = nil
			collectgarbage(); collectgarbage()
			eq(next(held) ~= nil, case[2])
			eq(world.operation:is_settled(), case[1])
		end
	end)
end)
