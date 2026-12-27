--- tests/unit/updater/engine/install/test_archive_transfer_gate.lua

--- ==============================================================================
--- MODULE: Archive Transfer Signature Gate
--- DESCRIPTION:
--- What the transaction asks of the detached signature and of the gate, and
--- that no archive is handed over unless the gate says exactly true.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.transfer_world")

--- A transfer whose gate answers through decide, carried past the checksum.
local function gated(decide, hooks, fields)
	local calls = {}
	local h = World.start({ hooks = hooks, ports = function(ports)
		ports.signature = { max_body_bytes = 640, decide = function(asset, text, failure, required)
			calls[#calls + 1] = { asset = asset, text = text, failure = failure, required = required }
			return decide()
		end }
	end }, fields or { signature_url = World.SIGNATURE_URL })
	h.calls = calls
	World.checksum(h)
	return h
end

--- From the archive request to the end.
local function finish(h)
	h.children.archive.finish({ ok = true }, {})
	h.children.adoption.finish({ path = "/fixture/archive" })
	return h
end

local function accepts() return true end

helpers.describe("archive transfer signature", function()
	helpers.it("(transfer-signature-request) fetches the signature within the checksum phase", function()
		local h = gated(accepts)
		local request = h.requests.signature
		helpers.assert_eq(request.url, World.SIGNATURE_URL)
		helpers.assert_eq(request.headers, { ["User-Agent"] = "fixture" })
		local options = request.options
		helpers.assert_eq({ options.owner, options.absolute_deadline_ms, options.timeout_ms, options.max_body_bytes,
			options.follow_redirects, options.https_only },
			{ "fixture-owner", 1000 + World.CHECKSUM_MS, World.CHECKSUM_MS, 640, true, true })
		helpers.assert_eq(options.authorized(), true)
		helpers.assert_nil(h.requests.archive, "the download waits for the signature")
	end)

	helpers.it("(transfer-signature-timeout) gives the fetch at least one millisecond", function()
		local h = World.start({ ports = function(ports) ports.signature = { decide = accepts, max_body_bytes = 640 } end },
			{ signature_url = World.SIGNATURE_URL })
		h.hooks.bind = function(world)
			world.ticks = { 1000, 1000 + World.CHECKSUM_MS - 0.25 }
			return true
		end
		World.checksum(h)
		helpers.assert_eq(h.requests.signature.options.timeout_ms, 1)
	end)

	helpers.it("(transfer-signature-verdict) gives the gate the size, digest and fetched text", function()
		local h = gated(accepts, nil, { signature_url = World.SIGNATURE_URL, signature_required = true })
		h.children.signature.finish({ ok = true, body = "signature text" })
		finish(h)
		helpers.assert_eq(h.calls, { { asset = { size = 4096, sha256 = World.DIGEST }, text = "signature text",
			required = true } })
		helpers.assert_eq({ h.callbacks[1][1], #h.retired }, { "/fixture/archive", 0 })
	end)

	helpers.it("(transfer-signature-verdict) says why no signature text reached the gate", function()
		for _, case in ipairs({
			{ { ok = false, error = "http 404" }, "http 404" },
			{ { ok = false, body = "page" }, "signature request failed" },
			{ { ok = true, body = 7 }, "signature request failed" },
			{ false, "signature request failed" },
		}) do
			local h = gated(accepts)
			h.children.signature.finish(case[1])
			finish(h)
			helpers.assert_eq({ h.calls[1].text, h.calls[1].failure, h.calls[1].required }, { nil, case[2], false })
		end
		local unsigned = gated(accepts, nil, {})
		finish(unsigned)
		helpers.assert_eq(unsigned.requests.signature, nil)
		helpers.assert_eq({ #unsigned.calls, unsigned.calls[1].text, unsigned.calls[1].failure }, { 1 })
	end)

end)

helpers.describe("archive transfer signature verdicts", function()
	helpers.it("(transfer-signature-size) lets the gate see that the size is unknown", function()
		local h = gated(accepts, { size = function() error("sealed size unavailable") end })
		h.children.signature.finish({ ok = true, body = "signature text" })
		finish(h)
		helpers.assert_eq(h.calls[1].asset, { sha256 = World.DIGEST })
	end)

	helpers.it("(transfer-signature-refused) retires the archive the gate did not accept", function()
		for _, case in ipairs({
			{ { false, "signature does not match" }, "signature does not match" },
			{ { false }, "update signature refused" },
			{ { "yes" }, "update signature refused" },
		}) do
			local h = gated(function() return case[1][1], case[1][2] end)
			h.children.signature.finish({ ok = true, body = "signature text" })
			finish(h)
			local answer = h.callbacks[1]
			helpers.assert_eq({ #h.callbacks, answer.n, answer[1], answer[2], answer[3] },
				{ 1, 4, nil, case[2], "signature" })
			helpers.assert_eq({ #h.retired, h.operation:is_settled() }, { 1, true })
		end
	end)

	helpers.it("(transfer-signature-crash) hands nothing over when the gate itself fails", function()
		local h = gated(function() error("verifier crashed") end)
		h.children.signature.finish({ ok = true, body = "signature text" })
		finish(h)
		local answer = h.callbacks[1]
		helpers.assert_eq({ #h.callbacks, answer[1], answer[2], answer[3] },
			{ 1, nil, "owned update callback failed", "download" })
		helpers.assert_eq({ #h.retired, h.operation:is_settled() }, { 1, true })
	end)

	helpers.it("(transfer-no-gate) fetches no signature without a gate", function()
		local h = World.start(nil, { signature_url = World.SIGNATURE_URL })
		World.complete(h)
		helpers.assert_eq({ h.requests.signature, h.callbacks[1][1] }, { nil, "/fixture/archive" })
	end)
end)
