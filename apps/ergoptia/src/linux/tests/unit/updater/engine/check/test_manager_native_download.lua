--- tests/unit/updater/engine/check/test_manager_native_download.lua

--- ==============================================================================
--- MODULE: Owned Archive Download (Linux)
--- DESCRIPTION:
--- A verified archive is published once, only for the release still asked for,
--- and only when the transfer process has really ended.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.native_owner_world")

local function answer(h)
	helpers.assert_eq(#h.answers, 1, "exactly one answer")
	return h.answers[1]
end

--- A download that must be refused before any transfer starts.
local function refused(h, release, execution, message)
	helpers.assert_eq(h.download(release, execution), false)
	helpers.assert_eq(h.dispatches, 0)
	if message then helpers.assert_eq({ answer(h)[1], answer(h)[2], answer(h)[3] }, { nil, message, "download" }) end
	helpers.assert_eq(h.manager.get_state(), "idle")
end

helpers.describe("owned download admission", function()
	helpers.it("(native-release) refuses a release it cannot pin", function()
		for _, change in ipairs({ { "tag", "" }, { "tag", "v\0" }, { "download_url", "https://a\0b" },
			{ "checksum_url", "x\0" } }) do
			World.run({}, function(h)
				h.release[change[1]] = change[2]
				helpers.assert_eq(h.download(), false)
				helpers.assert_eq(h.dispatches, 0)
			end)
		end
		World.run({}, function(h)
			refused(h, nil, "yes")
			for _, broken in ipairs({ { tag = "v", download_url = "u" }, { tag = "", download_url = "u", checksum_url = "c" },
				{ tag = "v", checksum_url = "c" }, "v1" }) do
				h.answers = {}
				refused(h, broken, nil, "authenticated release unavailable")
			end
		end)
	end)

	helpers.it("(native-source) refuses a withdrawn or unreadable source", function()
		for _, execution in ipairs({ function() return false end, function() return "yes" end,
			function() error("gone") end }) do
			World.run({}, function(h) refused(h, nil, execution, "update transfer source refused") end)
		end
		World.run({}, function(h)
			h.paused = true
			refused(h, nil, nil, "update transfer source refused")
		end)
		World.run({}, function(h)
			refused(h, nil, function() h.manager._http_client = {}; return true end, "update transfer source refused")
		end)
		for _, key in ipairs({ "tag", "download_url", "checksum_url" }) do
			World.run({}, function(h)
				refused(h, nil, function() h.release[key] = "changed"; return true end, "update transfer source refused")
			end)
		end
	end)

	helpers.it("(native-component) never falls back when the component is missing", function()
		local cases = { { component = false }, { no_flow = true }, { start = function() return false end },
			{ clock = { has_hires = function() return false end, backend = function() return "luv.hrtime" end,
				now_ms = function() return 1 end } },
			{ clock = { has_hires = function() return true end, backend = function() return "os.clock" end,
				now_ms = function() return 1 end } },
			{ clock = { has_hires = function() return true end, backend = function() return "luv.hrtime" end } },
			{ clock = {} } }
		for _, name in ipairs(World.ARTIFACT_METHODS) do cases[#cases + 1] = { without = name } end
		for index, options in ipairs(cases) do
			World.run(options, function(h)
				helpers.assert_eq(h.download(), false, "case " .. index)
				helpers.assert_eq({ answer(h)[2], answer(h)[3], h.dispatches, h.manager.get_state() },
					{ "native archive component unavailable", "download", options.start and 1 or 0, "idle" })
			end)
		end
	end)

end)

helpers.describe("owned transfer construction", function()
	helpers.it("(native-unknown) keeps the debt of a transfer it cannot watch", function()
		local starts = {
			function() error("half started") end,
			function(_, held) held.object.on_settled = nil; return held.object end,
			function(_, held) held.object.is_settled = nil; return held.object end,
			function(_, held) held.object.cancel = nil; return held.object end,
			function(_, held) held.object.on_settled = function() return false end; return held.object end,
			function(_, held) held.object.on_settled = function() error("no") end; return held.object end,
		}
		for index, start in ipairs(starts) do
			World.run({ start = start }, function(h)
				local admitted = h.download()
				helpers.assert_eq({ admitted, #h.answers, h.manager.get_state() }, { false, 0, "downloading" },
					"case " .. index)
				helpers.assert_eq(h.download(), false)
				helpers.assert_eq(h.dispatches, 1)
				h.terminal("/verified/archive", nil, nil, nil, h.brand)
				h.transfer.ack()
				helpers.assert_eq(#h.answers, 1, "only the busy refusal answered")
			end)
		end
		World.run({ start = function(_, held) held.object.on_settled = function() return false end; return held.object end },
			function(h)
				h.download()
				helpers.assert_eq(h.transfer.cancels, 1, "an unwatchable transfer is signalled")
			end)
	end)

	helpers.it("(native-pinned) gives the transfer its limits and the pinned release", function()
		World.run({}, function(h)
			helpers.assert_eq(h.download(), true)
			helpers.assert_eq(h.ports.owner, "updater")
			helpers.assert_true(h.ports.headers["User-Agent"] ~= nil)
			helpers.assert_true(h.ports.max_download_bytes > h.ports.max_checksum_bytes)
			helpers.assert_true(h.ports.max_checksum_bytes > 0)
			helpers.assert_eq(type(h.ports.signature.has_key), "function")
			helpers.assert_eq(h.release_given, h.release)
			helpers.assert_eq(h.source(), true)
			helpers.assert_eq(h.source({}), false, "another transaction has no authority")
		end)
	end)
end)

helpers.describe("owned download publication", function()
	helpers.it("(native-publish) publishes the archive after the process ended, once", function()
		World.run({}, function(h)
			h.download()
			h.terminal("/verified/archive", nil, nil, nil, h.brand)
			helpers.assert_eq({ #h.answers, h.manager.get_state() }, { 0, "downloading" })
			h.terminal(nil, "late", "download")
			h.transfer.ack()
			h.transfer.ack()
			helpers.assert_eq({ answer(h)[1], answer(h)[2], h.manager.get_state() },
				{ "/verified/archive", nil, "available" })
		end)
		World.run({ start = function(h, held)
			held.settled = true
			h.terminal("/verified/archive", nil, nil, nil, h.brand)
			return held.object
		end }, function(h)
			helpers.assert_eq(h.download(), true)
			helpers.assert_eq(answer(h)[1], "/verified/archive")
		end)
	end)

	helpers.it("(native-failure) passes the failure, its stage and its receipt on", function()
		World.run({}, function(h)
			local receipt = { kind = "curl" }
			h.download()
			h.terminal(nil, "checksum mismatch", "verify", receipt)
			h.transfer.ack()
			local got = answer(h)
			helpers.assert_eq({ got[1], got[2], got[3], got[4] }, { nil, "checksum mismatch", "verify", receipt })
			helpers.assert_eq(h.manager.get_state(), "idle")
			helpers.assert_true(h.said("error Update download failed (verify): checksum mismatch."))
		end)
		World.run({}, function(h)
			h.download()
			h.transfer.ack()
			helpers.assert_eq({ answer(h)[2], answer(h)[3] }, { "update transaction cancelled", "download" })
		end)
	end)

	helpers.it("(native-revoked) drops an archive whose source was withdrawn meanwhile", function()
		World.run({}, function(h)
			h.download()
			h.terminal("/verified/archive", nil, nil, nil, h.brand)
			h.paused, h.closed = true, true
			h.transfer.ack()
			helpers.assert_eq({ answer(h)[1], answer(h)[2], h.retired },
				{ nil, "update source revoked before archive publication", 1 })
			helpers.assert_eq(h.install(), false)
		end)
	end)

end)

helpers.describe("owned download cancellation", function()
	helpers.it("(native-cancel) waits for the process and the file it committed", function()
		World.run({}, function(h)
			h.download()
			h.terminal("/verified/archive", nil, nil, nil, h.brand)
			helpers.assert_eq(h.manager.cancel_update(), true)
			helpers.assert_eq(h.transfer.cancels, 1)
			helpers.assert_eq(h.manager.cancel_update(), true)
			helpers.assert_eq(h.transfer.cancels, 1, "the process is signalled once")
			h.transfer.ack()
			helpers.assert_eq({ #h.answers, h.manager.get_state() }, { 0, "downloading" })
			h.transfer.ack()
			helpers.assert_eq(#h.artifact_listeners, 1, "the file is watched once")
			h.closed = true
			h.artifact_listeners[1]()
			helpers.assert_eq({ answer(h)[1], h.manager.get_state() }, { nil, "idle" })
		end)
	end)

	helpers.it("(native-retry) retries a conflicting cleanup on a later cancel", function()
		World.run({ start = function(_, held)
			held.object.retry_cleanup = function() held.retries = held.retries + 1 end
			return held.object
		end }, function(h)
			h.download()
			h.manager.cancel_update()
			h.manager.cancel_update()
			h.manager.cancel_update()
			helpers.assert_eq({ h.transfer.cancels, h.transfer.retries }, { 1, 2 })
		end)
		World.run({ start = function(_, held) held.object.request_cancel = held.object.cancel; return held.object end },
			function(h)
				h.download()
				h.manager.cancel_update()
				helpers.assert_eq(h.transfer.cancels, 1)
			end)
	end)

	helpers.it("(native-debt) stays busy when the file cannot be proven gone", function()
		World.run({ artifact_watch = function() return false end }, function(h)
			h.download()
			h.terminal("/verified/archive", nil, nil, nil, h.brand)
			h.manager.cancel_update()
			h.transfer.ack()
			h.closed = true
			h.transfer.ack()
			helpers.assert_eq({ #h.answers, h.manager.get_state() }, { 0, "downloading" })
		end)
	end)

	helpers.it("(native-predecessor) removes the previous archive before a new download", function()
		World.run({}, function(h)
			h.verify()
			helpers.assert_eq(h.download(), false)
			helpers.assert_eq({ h.dispatches, h.retired, h.answers[2][2] },
				{ 1, 1, "previous native archive retirement refused" })
			helpers.assert_eq(h.install(), false, "a refused removal revokes the old archive")
			h.closed = true
			helpers.assert_eq(h.download(), true)
			helpers.assert_eq(h.dispatches, 2)
		end)
	end)
end)
