--- tests/unit/updater/engine/check/test_manager_native_owners.lua

--- ==============================================================================
--- MODULE: Owned Archive Owners Under Reentry (Linux)
--- DESCRIPTION:
--- A receipt, a withdrawal or a failure that arrives while the updater is still
--- asking its owners never publishes, installs or answers more than it should.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.native_owner_world")

local ARCHIVE = "/verified/archive"

local function finish(h)
	h.terminal(ARCHIVE, nil, nil, nil, h.brand)
	h.transfer.ack()
end

helpers.describe("owned transfer authority", function()
	helpers.it("(native-authority) ends with a cancel, a result or another transport", function()
		for index, revoke in ipairs({ function(h) h.manager.cancel_update() end, function(h) finish(h) end,
			function(h) h.manager._http_client = {} end }) do
			World.run({}, function(h)
				h.download()
				helpers.assert_eq(h.source(), true)
				revoke(h)
				helpers.assert_eq(h.source(), false, "case " .. index)
			end)
		end
	end)

	helpers.it("(native-execution) follows the chosen release's own caller, not the pause", function()
		World.run({}, function(h)
			local current = true
			helpers.assert_eq(h.download(nil, function() return current end), true)
			h.paused = true
			helpers.assert_eq(h.source(), true)
			current = false
			helpers.assert_eq(h.source(), false)
		end)
	end)

	helpers.it("(native-pause) a download the user asked for starts and lives through a pause", function()
		World.run({}, function(h)
			h.paused = true
			helpers.assert_eq(h.download(), true)
			helpers.assert_eq(h.dispatches, 1)
			helpers.assert_eq(h.source(), true)
			finish(h)
			helpers.assert_eq(h.answers[1][1], ARCHIVE)
		end)
	end)
end)

helpers.describe("owned download receipts under reentry", function()
	helpers.it("(native-late-receipt) publishes the receipt that arrives during the settlement probe", function()
		World.run({}, function(h)
			h.download()
			h.transfer.probe = function()
				h.transfer.probe = nil
				h.terminal(ARCHIVE, nil, nil, nil, h.brand)
			end
			h.transfer.ack()
			helpers.assert_eq(#h.answers, 1)
			helpers.assert_eq({ h.answers[1][1], h.answers[1][2] }, { ARCHIVE, nil })
		end)
	end)

	helpers.it("(native-early-listener) waits for the watch to be acknowledged", function()
		World.run({ start = function(h, held)
			held.settled = true
			h.terminal(ARCHIVE, nil, nil, nil, h.brand)
			held.object.on_settled = function(_, listener) listener(); return false end
			return held.object
		end }, function(h)
			helpers.assert_eq(h.download(), false)
			helpers.assert_eq({ #h.answers, h.transfer.cancels, h.manager.get_state() }, { 0, 1, "downloading" })
		end)
	end)

	helpers.it("(native-raising-log) signals the owner once when publication raises", function()
		World.run({}, function(h)
			h.download()
			local say = h.lines
			setmetatable(say, { __newindex = function() error("the log is gone") end })
			h.terminal(nil, "checksum mismatch", "verify")
			h.transfer.ack()
			setmetatable(say, nil)
			helpers.assert_eq({ #h.answers, h.transfer.cancels }, { 0, 1 })
		end)
	end)

	helpers.it("(native-allocation) keeps the offer when nothing could be allocated", function()
		World.run({ start = function(h, held)
			held.settled = true
			held.object.started, held.object.closed_allocation_refusal = false, true
			h.terminal(nil, "no room", "download")
			return held.object
		end }, function(h)
			helpers.assert_eq(h.download(), false)
			helpers.assert_eq({ h.answers[1][2], h.manager.get_state() }, { "no room", "idle" })
		end)
	end)
end)

helpers.describe("owned install under reentry", function()
	helpers.it("(install-moved) refuses when the installer is replaced during admission", function()
		for _, replace in ipairs({
			function(h) h.manager._resolve_installation = function() return { kind = "standalone" } end end,
			function() require("updater.engine.installer").install_owned = function() end end,
		}) do
			World.run({}, function(h)
				h.verify()
				helpers.assert_eq(h.install(nil, nil, function() replace(h); return true end), false)
				helpers.assert_eq({ h.reservations, h.installs }, { 0, 0 })
			end)
		end
	end)

	helpers.it("(install-unasked) asks no admission once the resolver was replaced", function()
		World.run({}, function(h)
			h.verify()
			local resolve, asked = h.manager._resolve_installation, 0
			h.manager._resolve_installation = function()
				local context = resolve()
				h.manager._resolve_installation = resolve
				return context
			end
			helpers.assert_eq(h.install(nil, nil, function() asked = asked + 1; return true end), false)
			helpers.assert_eq(asked, 0)
		end)
	end)

	helpers.it("(install-context) hands over the installation as it was resolved", function()
		World.run({}, function(h)
			h.verify()
			local resolved = { kind = "standalone", reason = "said", install_root = "/r", parent = "/p", wrapper = "/w" }
			h.manager._resolve_installation = function() return resolved end
			helpers.assert_eq(h.manager.install_update_async(ARCHIVE, function() end, function() return true end), true)
			helpers.assert_eq(h.install_request.context, resolved)
		end)
	end)

	helpers.it("(install-early-end) answers when the installer ended before it reported", function()
		World.run({}, function(h)
			h.verify()
			h.install()
			h.installer.ack()
			helpers.assert_eq(#h.installed, 0)
			h.install_done(true)
			helpers.assert_eq({ #h.installed, h.installed[1][1] }, { 1, true })
		end)
	end)

	helpers.it("(install-unwatched) answers nothing for an installer it cannot watch", function()
		for index, shape in ipairs({
			function(held) held.object.on_settled = function(_, listener) listener(); return false end end,
			function(held) held.object.is_settled = nil end,
		}) do
			World.run({ install = function(_, held, done)
				held.settled = true
				shape(held)
				done(true)
				return held.object
			end }, function(h)
				h.verify()
				helpers.assert_eq(h.install(), false, "case " .. index)
				helpers.assert_eq({ #h.installed, h.manager.get_state() }, { 0, "installing" })
			end)
		end
	end)
end)
