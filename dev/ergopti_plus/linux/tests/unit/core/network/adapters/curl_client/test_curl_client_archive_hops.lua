--- tests/unit/core/network/adapters/curl_client/test_curl_client_archive_hops.lua

--- ==============================================================================
--- MODULE: Curl Client Archive Hops and Ends
--- DESCRIPTION:
--- An archive can move to another address, be taken up from its middle, or end
--- while its file still waits: what curl is asked for each hop, and what the
--- file's owner is told once the transfer is over.
--- ==============================================================================

package.loaded["tests.support.core.network.http_client_curl_fixture"] = nil
package.loaded["tests.support.core.network.curl_client_ports"] = nil
package.loaded["tests.support.core.network.archive_lease"] = nil
local helpers = require("tests.helpers")
local Ports = require("tests.support.core.network.curl_client_ports")
local EventLoop = require("core.events.loop")
local Lease = require("tests.support.core.network.archive_lease")

local URL, start, finish = Lease.URL, Lease.start, Lease.finish

helpers.describe("curl client: archive hops and ends", function()
	local NEXT = "https://files.example/archive"

	--- Starts an archive that observes one hop at a time, and answers it 302.
	--- @param base number The bytes the file already holds.
	--- @param code number curl's exit code.
	--- @return table h
	local function hop(base, code)
		local h = start({ base = base, options = { single_hop_redirect = true, single_hop_receipt_bytes = 500, single_hop_url_bytes = 100,
			max_download_bytes = 100, proxy_selection = { mode = "direct" } } })
		h.state.stdout(nil)
		h.state.stderr("\nRESUMED_HOP_LOCATION:" .. NEXT .. "\nERGOPTI_GET_REDIRECT_JSON:\n" .. URL .. "\n\n"
			.. '{"http_code":302,"exitcode":' .. code .. ',"num_redirects":0,"url_effective":"' .. URL .. '","redirect_url":""}\n'
			.. "\nERGOPTI_HTTP_STATUS:302\n")
		h.state.stderr(nil); h.state.exit(code)
		return h
	end

	helpers.it("curl-archive-hop: only a file taken up again asks where it moved, from its first byte on", function()
		for base, asks in pairs({ [0] = false, [1] = true, [7] = true }) do
			local line = table.concat(hop(base, 0).state.options.args, " ")
			helpers.assert_eq(line:find("RESUMED_HOP_LOCATION", 1, true) ~= nil, asks, "from byte " .. base)
		end
	end)

	helpers.it("curl-archive-hop: a range refused by a redirect is that redirect, and by nothing else", function()
		-- curl exits 33 when the answer to a resumed request names no range.
		local moved = hop(7, 33)
		helpers.assert_eq(moved.notices[1].redirect_receipt.redirect_url, NEXT)
		helpers.assert_eq(moved.notices[1].status, 302)
		helpers.assert_eq(hop(0, 33).notices[1].redirect_receipt, nil, "a whole file asked for no range")
	end)
end)

helpers.describe("curl client: archive reader and file at the end", function()
	helpers.it("curl-archive-reader: is not touched once the transfer ended", function()
		local h = start()
		helpers.assert_eq({ h.input:resume(), Ports.count(h.state, "read_start", h.state.handles[2]) }, { false, 1 }, "it was not paused")
		finish(h)
		local calls = #h.state.calls
		helpers.assert_eq({ h.input:live(), h.input:pause(), h.input:resume(), #h.state.calls }, { false, false, false, calls })
	end)

	helpers.it("curl-archive-reader: a refused restart wakes nothing", function()
		local wakes, wake = 0, EventLoop.wake
		EventLoop.wake = function() wakes = wakes + 1 end
		local ok, err = pcall(function()
			local h = start({ native = { hook = Ports.refuse("read_start", "nil", 3) } })
			helpers.assert_true(h.input:pause())
			helpers.assert_eq({ h.input:resume(), wakes }, { false, 0 })
		end)
		EventLoop.wake = wake
		if not ok then error(err, 0) end
	end)

	helpers.it("curl-archive-reader: a source withdrawn during the pause is not read again", function()
		for _, when in ipairs({ "before", "while the lease answers" }) do
			local allowed, h = true, nil
			h = start({ options = { authorized = function() return allowed end }, admit = function(current)
				if current.paused then allowed = false end
			end })
			helpers.assert_true(h.input:pause())
			if when == "before" then allowed = false else h.paused = true end
			helpers.assert_eq({ h.input:resume(), Ports.count(h.state, "read_start", h.state.handles[2]) }, { false, 1 }, when)
		end
	end)

	helpers.it("curl-archive: a cancellation while the last handles close gives the file up", function()
		local h = start({ native = { defer_close = true } })
		finish(h)
		helpers.assert_eq({ h.cancels, h.operation:is_settled() }, { 0, false })
		helpers.assert_true(h.operation:request_cancel())
		helpers.assert_true(h.cancels > 0)
		h.state.ack_closes()
		helpers.assert_eq({ #h.results, h.operation:is_settled() }, { 0, true })
	end)

	helpers.it("curl-archive: a transfer that goes well reports no error, whether or not its progress is told", function()
		for _, progress in ipairs({ "<absent>", function() end }) do
			local h = start({ options = { on_progress = progress } })
			h.state.stdout("ab"); h.writes[1].ack(true); finish(h)
			helpers.assert_eq({ h.results[1].ok, h.state.levels.error }, { true, 0 }, type(progress))
		end
	end)
end)

return helpers
