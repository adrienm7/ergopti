--- tests/unit/updater/engine/install/test_archive_transfer_refusals.lua

--- ==============================================================================
--- MODULE: Archive Transfer Refusals
--- DESCRIPTION:
--- Every way the download transaction refuses a release: what the caller is
--- told, that the archive is retired, and that no path is ever handed over.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.transfer_world")

local RECEIPT = { stage = "probe" }

--- One refusal answered once: no path, the message, the stage and the receipt.
local function refused(h, message, stage, receipt, label)
	helpers.assert_eq(#h.callbacks, 1, label or message)
	local answer = h.callbacks[1]
	helpers.assert_eq({ answer.n, answer[1], answer[2], answer[3] }, { 4, nil, message, stage }, label or message)
	helpers.assert_true(answer[4] == receipt, "the producer's receipt: " .. (label or message))
	helpers.assert_eq(h.operation:is_settled(), true, label or message)
	return h
end

local function retired(h, label)
	helpers.assert_eq(#h.retired, 1, label)
	helpers.assert_true(h.retired[1] == h.artifact, label)
end

local function throws() error("port failed") end

helpers.describe("archive transfer refused before any request", function()
	helpers.it("(transfer-admission) refuses bad defaults, a dead clock or a withdrawn source", function()
		local cases = {
			{ ports = function(ports) ports.defaults.archive_transfer.schema_version = 2 end },
			{ ports = function(ports) ports.defaults.archive_transfer.archive_idle_timeout_ms = nil end },
			{ ports = function(ports) ports.clock = throws end },
			{ hooks = { current = function() return false end } },
			{ hooks = { current = function() return "yes" end } },
			{ hooks = { current = throws } },
		}
		for index, setup in ipairs(cases) do
			local h = World.start(setup)
			refused(h, "update transfer admission refused", "download", nil, "case " .. index)
			helpers.assert_eq({ h.operation.started, h.reservation, next(h.requests) }, { false }, "case " .. index)
		end
	end)

	helpers.it("(transfer-allocation) refuses a reservation that answered nothing", function()
		for _, case in ipairs({ throws, function() return nil end, function() return "brand", {} end }) do
			local h = World.start({ hooks = { reserve = case } })
			helpers.assert_eq({ h.operation.started, next(h.requests), #h.callbacks }, { false, nil, 0 })
			helpers.assert_eq(h.operation:is_settled(), false, "an unknown allocation is never called retired")
			helpers.assert_nil(h.factory:start(World.release(), print), "its owner stays the only one")
		end
	end)

	helpers.it("(transfer-allocation) names a temporary file it could not make, once it is gone", function()
		local h = World.start({ hooks = { reserve = function(world) return world.artifact, nil end } })
		refused(h, "temporary path unavailable", "download", nil)
		helpers.assert_eq({ h.operation.started, h.operation.closed_allocation_refusal }, { false, true })
		retired(h)
		helpers.assert_eq(next(h.requests), nil)
	end)

	helpers.it("(transfer-allocation) gives only the general reason without that proof", function()
		local no_target = function(world) return world.artifact, nil end
		local cases = {
			{ artifact_settled = function() return "closing" end },
			{ artifact_settled = throws },
			{ current = function(world) return world.reservation == nil end },
		}
		for index, hooks in ipairs(cases) do
			hooks.reserve = no_target
			local h = World.start({ hooks = hooks })
			helpers.assert_nil(h.operation.closed_allocation_refusal, "case " .. index)
			local answer = h.callbacks[1]
			if answer then helpers.assert_eq(answer[2], "owned archive allocation unavailable", "case " .. index) end
			helpers.assert_eq(next(h.requests), nil, "case " .. index)
		end
		local gone = World.start({ hooks = { current = function(world) return world.reservation == nil end } })
		refused(gone, "owned archive allocation unavailable", "download", nil)
		retired(gone)
	end)

	helpers.it("(transfer-allocation) refuses an artifact whose retirement it cannot follow", function()
		for index, hook in ipairs({ throws, function() return "yes" end }) do
			local h = World.start({ hooks = { artifact_observe = hook } })
			helpers.assert_eq({ h.operation.started, next(h.requests), #h.callbacks }, { false, nil, 0 }, index)
			helpers.assert_eq(h.operation:is_settled(), false, index)
			retired(h, index)
		end
	end)
end)

helpers.describe("archive transfer checksum", function()
	helpers.it("(transfer-checksum) passes on why the checksum did not arrive", function()
		for _, case in ipairs({
			{ { ok = false, error = "http 404", failure_receipt = RECEIPT }, "http 404", RECEIPT },
			{ { ok = false }, "checksum request failed" },
			{ { ok = "yes", body = World.BODY }, "checksum request failed" },
			{ false, "checksum request failed" },
		}) do
			local h = World.start()
			h.children.checksum.finish(case[1])
			refused(h, case[2], "download", case[3])
			helpers.assert_eq({ h.requests.archive, h.bound }, {})
			retired(h)
		end
	end)

	helpers.it("(transfer-checksum) refuses a record it cannot read or may no longer use", function()
		local cases = {
			{ { parse = throws }, "checksum record refused" },
			{ { parse = function() return nil end }, "checksum record refused" },
			{ { parse = function() return nil, "no line for this asset" end }, "no line for this asset" },
			{ { parse = function() return World.DIGEST end, current = function(world)
				return world.children.checksum == nil or world.parsed ~= true
			end }, "checksum record refused" },
		}
		for index, case in ipairs(cases) do
			local h = World.start({ hooks = case[1] })
			if index == 4 then
				h.hooks.parse = function() h.parsed = true; return World.DIGEST end
			end
			World.checksum(h)
			refused(h, case[2], "verify", nil, "case " .. index)
			helpers.assert_eq({ h.requests.archive, h.bound }, {}, "case " .. index)
			retired(h, "case " .. index)
		end
	end)

	helpers.it("(transfer-bind) downloads nothing before the artifact holds the checksum", function()
		for index, hook in ipairs({ throws, function() return false end, function() return "yes" end,
			function(world) world.active = false; return true end }) do
			local h = World.start({ hooks = { bind = hook } })
			World.checksum(h)
			refused(h, "authenticated checksum binding refused", "verify", nil, "case " .. index)
			helpers.assert_nil(h.requests.archive)
			retired(h, "case " .. index)
		end
	end)

	helpers.it("(transfer-deadline) starts no download once the checksum phase is over", function()
		local h = World.start()
		h.hooks.bind = function(world)
			world.ticks = { 1000, 1000 + World.CHECKSUM_MS }
			return true
		end
		World.checksum(h)
		refused(h, "archive deadline expired", "download", nil)
		helpers.assert_nil(h.requests.archive)
		retired(h)
	end)
end)

helpers.describe("archive transfer download and verification", function()
	helpers.it("(transfer-download) passes on why the archive did not arrive", function()
		for _, case in ipairs({
			{ { ok = false, error = "no space left", failure_receipt = RECEIPT }, {}, "no space left", RECEIPT },
			{ { ok = false }, {}, "archive request failed" },
			{ { ok = true }, nil, "archive request failed" },
			{ { ok = true }, "done", "archive request failed" },
			{ false, {}, "archive request failed" },
		}) do
			local h = World.checksum(World.start())
			h.children.archive.finish(case[1], case[2])
			refused(h, case[3], "download", case[4])
			helpers.assert_nil(h.adoption)
			retired(h)
		end
	end)

	helpers.it("(transfer-hash-deadline) verifies nothing once the download outlived its phase", function()
		local h = World.checksum(World.start())
		h.children.archive.reply({ ok = true }, {})
		-- After the source question that admits the answer, the next one is the
		-- hash phase's own.
		h.children.archive.probe = function() h.asks = h.asks or 0 end
		h.hooks.current = function(world)
			if world.asks then
				world.asks = world.asks + 1
				if world.asks == 2 then world.ticks = { 1000 + World.CHECKSUM_MS + World.ARCHIVE_MS + World.HASH_MS } end
			end
			return true
		end
		h.children.archive.ack()
		refused(h, "archive hash deadline expired", "verify", nil)
		helpers.assert_nil(h.adoption)
		retired(h)
	end)

end)

helpers.describe("archive transfer adoption", function()
	helpers.it("(transfer-adopt) refuses an adoption that names no usable file", function()
		for _, case in ipairs({
			{ { path = "" } }, { { path = 7 } }, { { path = "/a\0b" } }, { { path = "\0ab" } }, { {} },
			{ { path = "/fixture/archive", error = "digest mismatch" }, "digest mismatch" },
			{ { path = "/fixture/archive", receipt = RECEIPT }, nil, RECEIPT },
			{ { error = "digest mismatch", receipt = RECEIPT }, "digest mismatch", RECEIPT },
		}) do
			local h = World.archive(World.start())
			h.children.adoption.finish(case[1])
			refused(h, case[2] or "verified archive adoption refused", "verify", case[3])
			retired(h)
		end
	end)

	helpers.it("(transfer-adopt) hands nothing over while an owner is still open", function()
		local h = World.archive(World.start())
		h.artifact_physical = false
		h.children.adoption.finish({ path = "/fixture/archive" })
		helpers.assert_eq({ #h.callbacks, h.operation:is_settled() }, { 0, false })
		h.artifact_physical = true
		h.artifact_listener()
		refused(h, "verified archive adoption refused", "verify", nil)
	end)

	helpers.it("(transfer-adopt) drops an archive verified after its deadline or for another source", function()
		local cases = {
			function(h) h.now = 1000 + World.HASH_MS end,
			function(h) h.active = false end,
			function(h) h.hooks.current = throws end,
		}
		for index, spoil in ipairs(cases) do
			local h = World.archive(World.start())
			spoil(h)
			h.children.adoption.finish({ path = "/fixture/archive" })
			helpers.assert_eq({ #h.callbacks, h.operation:is_settled() }, { 0, true }, "case " .. index)
			retired(h, "case " .. index)
		end
	end)

	helpers.it("(transfer-adopt) keeps the archive verified just inside the hash phase", function()
		local h = World.archive(World.start())
		h.now = 1000 + World.HASH_MS - 0.5
		h.children.adoption.finish({ path = "/fixture/archive" })
		helpers.assert_eq({ h.callbacks[1][1], #h.retired }, { "/fixture/archive", 0 })
	end)
end)
