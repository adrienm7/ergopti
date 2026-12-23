--- tests/unit/keyboard/engine/runtime_owner/test_outdated_runtime.lua

--- ==============================================================================
--- MODULE: Owned Runtime Behind The Pinned One
--- DESCRIPTION:
--- Proves that keyboard/adapters/runtime/owner.lua names the reinstall when an
--- installed runtime other than the pinned one ends the capture before its
--- first stream, and leaves an older runtime that works alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.runtime_owner_fixture")
local admitted, start_peers, admit_stream = Fixture.admitted, Fixture.start_peers, Fixture.admit_stream

-- The app updates by itself while the installed runtime waits for an administrator
-- install. A Core that does not know the app's engine folder ends the capture before
-- its first stream: that read « capture lost », whose only fix was a reload that met
-- the same refusal at every start.
helpers.describe("owned runtime owner: an installed runtime other than the pinned one", function()
	local PAYLOAD = "/home/user/RemapRuntime/2/payload"

	--- Builds an admitted owner whose comparison answers as given.
	--- @param matches boolean|nil The comparison's answer; "pending" never answers.
	--- @return table owner
	--- @return table world Carries `answer_comparison` for a pending comparison.
	local function compared(matches)
		return admitted(function(w)
			w.ports.artifact.fetch = function(callback) callback(true, PAYLOAD) end
			w.ports.artifact.installed_matches = function(payload, callback)
				helpers.assert_eq(payload, PAYLOAD)
				if matches == "pending" then w.answer_comparison = callback else callback(matches) end
			end
		end)
	end

	helpers.it("names the reinstall when it ends the capture before the first stream", function()
		local ends = {
			function(world) world.lost_callback("bridge exited") end,
			function(world) world.capture_state = "stopped"; world.tick() end,
			function(world) for _ = 1, 120 do world.tick() end end,
		}
		for index, finish in ipairs(ends) do
			local owner, world = compared(false)
			local record = start_peers(owner)
			finish(world)
			helpers.assert_eq(record.calls, { { false, "capture_identity_refused" } }, "ending " .. index)
			helpers.assert_eq(owner.status().state, "failed")
			helpers.assert_eq(owner.status().reason, "capture_identity_refused")
			helpers.assert_eq(owner.USER_BLOCKS[owner.status().reason], true)
			helpers.assert_eq(require("keyboard.engine").OWNED_INSTALL_REASONS[owner.status().reason], true,
				"the reason must be one the install resolves")
		end
	end)

	helpers.it("keeps the capture's own reason for the pinned runtime or an unreadable one", function()
		for _, matches in ipairs({ true, "pending" }) do
			local owner, world = compared(matches)
			local record = start_peers(owner)
			world.lost_callback("bridge exited")
			helpers.assert_eq(record.calls, { { false, "capture_lost" } }, tostring(matches))
		end
		local owner, world = compared(nil)
		start_peers(owner)
		world.lost_callback("bridge exited")
		helpers.assert_eq(owner.status().reason, "capture_lost")
	end)

	helpers.it("leaves an older runtime that works alone, and keeps a later loss a loss", function()
		local owner, world = compared(false)
		local record = start_peers(owner)
		admit_stream(world)
		helpers.assert_eq(record.calls, { { true, "ready" } })
		world.lost_callback("stream ended")
		helpers.assert_eq(owner.status().reason, "capture_lost", "it had admitted a stream: the reinstall is no answer")
	end)

	helpers.it("reads an answer that arrives after admission, but never one of an earlier start", function()
		local owner, world = compared("pending")
		local stale = world.answer_comparison
		start_peers(owner)
		world.answer_comparison(false)
		world.lost_callback("bridge exited")
		helpers.assert_eq(owner.status().reason, "capture_identity_refused")
		owner.stop()
		owner.start({ close_other_instances = true })
		helpers.assert_eq(owner.status().state, "admitted")
		stale(false)
		start_peers(owner)
		world.lost_callback("bridge exited")
		helpers.assert_eq(owner.status().reason, "capture_lost")
	end)
end)
