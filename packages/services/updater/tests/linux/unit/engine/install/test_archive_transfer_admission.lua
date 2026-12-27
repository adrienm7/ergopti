--- tests/unit/updater/engine/install/test_archive_transfer_admission.lua

--- ==============================================================================
--- MODULE: Archive Transfer Admission
--- DESCRIPTION:
--- What the download transaction requires before it exists or starts, and what
--- each of its requests asks: the address, the bounds, the headers and HTTPS.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transfer = require("updater.engine.archive_transfer")
local World = require("tests.support.updater.transfer_world")

local function built(change)
	return World.new({ ports = change }).factory
end

helpers.describe("archive transfer ports", function()
	helpers.it("(transfer-ports) builds only with every port it calls", function()
		helpers.assert_not_nil(built())
		helpers.assert_nil(Transfer.new(nil))
		helpers.assert_nil(Transfer.new("ports"))
		for _, name in ipairs({ "clock", "parse_checksum", "current", "defaults", "headers", "http", "artifact" }) do
			helpers.assert_nil(built(function(ports) ports[name] = nil end), name)
			helpers.assert_nil(built(function(ports) ports[name] = "no" end), name)
		end
		for owner, names in pairs({ http = { "get_owned", "download_output_owned" },
			artifact = { "reserve_transfer", "bind_checksum", "seal_and_adopt", "cancel_transfer",
				"transfer_settled", "on_transfer_settled" } }) do
			for _, name in ipairs(names) do
				helpers.assert_nil(built(function(ports) ports[owner][name] = nil end), name)
				helpers.assert_nil(built(function(ports)
					ports[owner] = setmetatable({}, { __index = ports[owner] })
				end), "an inherited " .. owner .. " port is not a captured one")
			end
		end
	end)

	helpers.it("(transfer-ports) needs a whole signature gate and a progress function", function()
		local function gate(fields)
			return function(ports) ports.signature = fields end
		end
		helpers.assert_not_nil(built(gate("not a gate")))
		helpers.assert_not_nil(built(gate({ decide = print, max_body_bytes = 64 })))
		helpers.assert_nil(built(gate({ max_body_bytes = 64 })))
		helpers.assert_nil(built(gate({ decide = print })))
		helpers.assert_nil(built(function(ports)
			ports.signature = { decide = print, max_body_bytes = 64 }
			ports.artifact.sealed_size = nil
		end))
		helpers.assert_not_nil(built(function(ports) ports.artifact.sealed_size = nil end))
		helpers.assert_not_nil(built(function(ports) ports.on_progress = print end))
		helpers.assert_nil(built(function(ports) ports.on_progress = true end))
	end)

	helpers.it("(transfer-release) starts only a complete release with a callback", function()
		local h = World.new()
		for _, name in ipairs({ "tag", "download_url", "checksum_url" }) do
			for _, bad in ipairs({ false, 7, "", "a\0b", "\0ab" }) do
				helpers.assert_nil(h.factory:start(World.release({ [name] = bad }), print), name)
			end
		end
		for _, bad in ipairs({ 7, "", "a\0b", "\0ab" }) do
			helpers.assert_nil(h.factory:start(World.release({ signature_url = bad }), print), "signature url")
		end
		helpers.assert_nil(h.factory:start(nil, print))
		helpers.assert_nil(h.factory:start(World.release(), nil))
		helpers.assert_nil(h.factory:start(World.release({ signature_required = false }), print))
		helpers.assert_nil(h.factory:start(World.release({ signature_required = "yes" }), print))
		helpers.assert_eq({ h.reservation, next(h.requests) }, {}, "nothing is reserved or requested")
	end)

	helpers.it("(transfer-release) never starts a must-be-signed release it cannot check", function()
		local signed = World.release({ signature_required = true, signature_url = World.SIGNATURE_URL })
		local unchecked = World.new()
		helpers.assert_nil(unchecked.factory:start(signed, print), "no gate")
		local gated = World.new({ ports = function(ports) ports.signature = { decide = print, max_body_bytes = 64 } end })
		helpers.assert_nil(gated.factory:start(World.release({ signature_required = true }), print), "no address")
		helpers.assert_eq(next(gated.requests), nil)
		helpers.assert_not_nil(gated.factory:start(signed, print))
	end)
end)

helpers.describe("archive transfer requests", function()
	helpers.it("(transfer-reserve) reserves the artifact with the release and the total deadline", function()
		local h = World.start()
		helpers.assert_eq(h.operation.started, true)
		helpers.assert_eq(h.reservation.meta,
			{ tag = World.TAG, download_url = World.ARCHIVE_URL, checksum_url = World.CHECKSUM_URL })
		local total = World.CHECKSUM_MS + World.ARCHIVE_MS + World.HASH_MS
		helpers.assert_eq(h.reservation.deadline, 1000 + total)
		helpers.assert_true(h.reservation.token == h.asked, "the source is asked about this transaction")
		helpers.assert_eq({ h.reservation.lineage(), h.reservation.current() }, { true, true })
		h.active = false
		helpers.assert_eq({ h.reservation.lineage(), h.reservation.current() }, { false, false })
	end)

	helpers.it("(transfer-checksum-request) asks for the checksum within its phase, over HTTPS", function()
		local h = World.start()
		local request = h.requests.checksum
		helpers.assert_eq(request.url, World.CHECKSUM_URL)
		helpers.assert_eq(request.headers, { ["User-Agent"] = "fixture" })
		local options = request.options
		helpers.assert_eq({ options.owner, options.absolute_deadline_ms, options.timeout_ms, options.max_body_bytes,
			options.follow_redirects, options.https_only },
			{ "fixture-owner", 1000 + World.CHECKSUM_MS, World.CHECKSUM_MS, 90, true, true })
		helpers.assert_eq(options.authorized(), true)
		h.operation:request_cancel()
		helpers.assert_eq(options.authorized(), false)
	end)

	helpers.it("(transfer-headers) keeps its own copy of the headers", function()
		local h = World.new()
		h.ports.headers["User-Agent"] = "changed after the factory was built"
		h.factory:start(World.release(), print)
		helpers.assert_eq(h.requests.checksum.headers, { ["User-Agent"] = "fixture" })
	end)

	helpers.it("(transfer-timeout) gives a request the whole milliseconds left, at least one", function()
		for _, case in ipairs({ { 5000.5, 10999 }, { 1000 + World.CHECKSUM_MS - 0.5, 1 } }) do
			local h = World.start({ hooks = { reserve = function(world)
				world.now = case[1]
				return world.artifact, world.target
			end } })
			helpers.assert_eq(h.requests.checksum.options.timeout_ms, case[2])
			helpers.assert_eq(h.requests.checksum.options.absolute_deadline_ms, 1000 + World.CHECKSUM_MS)
		end
	end)

end)

helpers.describe("archive transfer download and success", function()
	helpers.it("(transfer-archive-request) downloads into the reserved target within the archive bounds", function()
		local progress = function() end
		local h = World.start({ ports = function(ports) ports.on_progress = progress end })
		h.now = 3000.5
		World.checksum(h)
		local request = h.requests.archive
		helpers.assert_eq(request.url, World.ARCHIVE_URL)
		helpers.assert_eq(request.headers, { ["User-Agent"] = "fixture" })
		helpers.assert_true(request.output == h.target, "the download writes to the reserved target")
		local options = request.options
		helpers.assert_eq({ options.owner, options.absolute_deadline_ms, options.timeout_ms,
			options.receive_idle_timeout_ms, options.max_download_bytes, options.follow_redirects, options.https_only },
			{ "fixture-owner", 3000.5 + World.ARCHIVE_MS, World.ARCHIVE_MS, World.IDLE_MS, 9000, true, true })
		helpers.assert_true(options.on_progress == progress)
		helpers.assert_eq(options.authorized(), true)
		h.now = 3000.5 + World.ARCHIVE_MS
		helpers.assert_eq(options.authorized(), false, "the phase ceiling ends the consent")
	end)

	helpers.it("(transfer-archive-timeout) never gives the download less than one millisecond", function()
		local h = World.start()
		local nows = 0
		h.hooks.bind = function(world)
			nows = nows + 1
			-- The last reading is the one the request's own timeout takes.
			world.ticks = { 2000, 2000, 2000, 2000 + World.ARCHIVE_MS - 0.25 }
			return true
		end
		World.checksum(h)
		helpers.assert_eq(nows, 1)
		helpers.assert_eq(h.requests.archive.options.timeout_ms, 1)
	end)

	helpers.it("(transfer-single) runs one transfer at a time", function()
		local h = World.start()
		helpers.assert_nil(h.factory:start(World.release(), print))
		World.complete(h)
		helpers.assert_eq(#h.callbacks, 1)
		helpers.assert_not_nil(h.factory:start(World.release(), print), "the finished one is let go")
	end)

	helpers.it("(transfer-success) hands the adopted artifact over once and keeps it", function()
		local h = World.complete(World.start())
		helpers.assert_eq(#h.callbacks, 1)
		local answer = h.callbacks[1]
		helpers.assert_eq({ answer.n, answer[1], answer[2], answer[3], answer[4] }, { 5, "/fixture/archive" })
		helpers.assert_true(answer[5] == h.artifact)
		helpers.assert_eq({ h.bound.expected, h.adoption.expected, h.adoption.deadline },
			{ World.DIGEST, World.DIGEST, 1000 + World.HASH_MS })
		helpers.assert_true(h.bound.brand == h.artifact and h.adoption.brand == h.artifact)
		helpers.assert_true(h.adoption.completion == h.completion)
		helpers.assert_eq({ h.operation:is_settled(), #h.retired }, { true, 0 })
		helpers.assert_eq(h.operation:request_cancel(), true)
		helpers.assert_eq(#h.retired, 0, "canceling a finished transfer does not retire its artifact")
		helpers.assert_eq({ h.reservation.lineage(), h.reservation.current() }, { false, false })
	end)
end)
