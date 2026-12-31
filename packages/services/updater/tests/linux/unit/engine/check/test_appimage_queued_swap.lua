--- tests/unit/updater/engine/check/test_appimage_queued_swap.lua

--- ==============================================================================
--- MODULE: A Queued AppImage Swap Owns Its File
--- DESCRIPTION:
--- An accepted AppImage install waits one loop turn before it swaps the file in.
--- A cancellation, a channel change or a cache clear in between must leave the
--- staged file in place and the install under way.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.manager_b_world")

--- Accepts an install whose swap is still queued and hands it to fn.
local function with_queued_swap(fn)
	local queued
	local timer = { HAS_ASYNC = true }
	function timer.after(_, callback)
		queued = callback
		return { armed = true }
	end
	function timer.cancel() return true end
	local h, m = World.boot({}, { timer = timer })
	m._test_set_cached_release(World.RELEASE)
	h.download()
	helpers.assert_eq(m.install_release_archive_async(World.STAGED.path, World.STAGED.tag, function() end,
		function() return true end), true)
	fn(h, m, function() queued() end)
end

helpers.describe("a queued AppImage swap", function()
	for name, interrupt in pairs({
		["a cancellation"] = function(m) helpers.assert_eq(m.cancel_update(), true) end,
		["a channel change"] = function(m) helpers.assert_eq(m.set_channel("dev"), false) end,
		["a cache clear"] = function(m) helpers.assert_eq(m.clear_cached_release(), false) end,
	}) do
		helpers.it("keeps its staged file through " .. name, function()
			with_queued_swap(function(h, m, swap)
				interrupt(m)
				helpers.assert_eq(h.count("discard"), 0)
				helpers.assert_eq(m.get_state(), "installing")
				swap()
				helpers.assert_eq(h.count("commit"), 1)
				helpers.assert_eq(m.get_state(), "idle")
			end)
		end)
	end

	helpers.it("refuses a second install of the same file", function()
		with_queued_swap(function(h, m, swap)
			local answers = {}
			helpers.assert_eq(m.install_release_archive_async(World.STAGED.path, World.STAGED.tag,
				function(installed) answers[#answers + 1] = installed end, function() return true end), false)
			helpers.assert_eq(m.get_state(), "installing")
			swap()
			helpers.assert_eq(h.count("commit"), 1)
			helpers.assert_eq(m.get_state(), "idle")
			helpers.assert_eq(#answers, 0, "the refused request is told by its return value alone")
		end)
	end)
end)
