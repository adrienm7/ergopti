--- tests/unit/ai/engine/prediction/selection/test_selection_publication_guards.lua

--- ==============================================================================
--- MODULE: Selection Publication Guards
--- DESCRIPTION:
--- A deferred translation may only land in the field its selection was read from.
--- Each identity the receipt carries is changed alone, so a guard that forgets
--- one of them lets the text reach another field.
--- ==============================================================================

local helpers = require("tests.helpers")

local PUBLICATION = "ai.engine.prediction.selection_publication"
local UTILS = "hotstrings.engine.expander.utils"
local WINDOW_INFO = "platform.focus.window_info"
local FOCUS = "4242:7"

--- Loads the guard over a mutable native destination.
--- @param callback function Receives the module and the mutable native state.
local function with_publication(callback)
	helpers.with_fresh_modules({ PUBLICATION, UTILS, WINDOW_INFO }, function()
		local native = {
			destination = { generation = 3, pid = 4242, window_id = 7, element = "field" },
			owned = true, focus = FOCUS, alive = true, owned_receipts = {}, focus_reads = 0,
		}
		package.loaded[UTILS] = {
			capture_text_destination = function() return native.destination end,
			owns_text_destination = function(receipt)
				native.owned_receipts[#native.owned_receipts + 1] = receipt
				return native.owned
			end,
		}
		package.loaded[WINDOW_INFO] = {
			focused_identity = function()
				native.focus_reads = native.focus_reads + 1
				-- The identity is read first: what follows happens while native code still runs
				local seen = native.focus
				if native.cancelled then native.alive = false end
				return seen
			end,
		}
		callback(require(PUBLICATION), native)
	end)
end

helpers.describe("selection publication guards", function()
	helpers.it("has nothing to publish to without a classified destination", function()
		with_publication(function(Publication, native)
			native.destination = nil
			helpers.assert_nil(Publication.capture(FOCUS, function() return true end))
		end)
	end)

	helpers.it("admits the unchanged destination through both guards", function()
		with_publication(function(Publication, native)
			local receipt = native.destination
			local guard = Publication.capture(FOCUS, function() return native.alive end)
			helpers.assert_eq(guard.cached(), true)
			helpers.assert_eq(native.focus_reads, 0, "the cached guard runs at the final handoff: no native read")
			helpers.assert_eq(#native.owned_receipts, 0)
			helpers.assert_eq(guard.current(), true)
			helpers.assert_eq(native.owned_receipts[1], receipt, "Accessibility rechecks the captured receipt")
		end)
	end)

	for _, field in ipairs({ "generation", "pid", "window_id", "element" }) do
		helpers.it("refuses a destination whose " .. field .. " changed", function()
			with_publication(function(Publication, native)
				local guard = Publication.capture(FOCUS, function() return true end)
				local moved = {}
				for key, value in pairs(native.destination) do moved[key] = value end
				moved[field] = "other"
				native.destination = moved
				helpers.assert_eq(guard.cached(), false)
				helpers.assert_eq(guard.current(), false)
				helpers.assert_eq(#native.owned_receipts, 0, "a stale receipt needs no Accessibility read")
			end)
		end)
	end
end)

helpers.describe("selection publication answers from the request and the system", function()
	helpers.it("refuses once the destination is no longer classified", function()
		with_publication(function(Publication, native)
			local guard = Publication.capture(FOCUS, function() return true end)
			native.destination = nil
			helpers.assert_eq(guard.cached(), false)
			helpers.assert_eq(guard.current(), false)
		end)
	end)

	helpers.it("requires the request to answer exactly true", function()
		with_publication(function(Publication, native)
			local guard = Publication.capture(FOCUS, function() return native.alive end)
			for _, answer in ipairs({ false, "yes" }) do
				native.alive = answer
				helpers.assert_eq(guard.cached(), false)
				helpers.assert_eq(guard.current(), false)
			end
		end)
	end)

	helpers.it("requires Accessibility to confirm the field", function()
		with_publication(function(Publication, native)
			local guard = Publication.capture(FOCUS, function() return true end)
			native.owned = false
			helpers.assert_eq(guard.current(), false)
			helpers.assert_eq(native.focus_reads, 0)
			helpers.assert_eq(guard.cached(), true, "the cached guard never asks Accessibility")
		end)
	end)

	helpers.it("requires the focused window the selection was read from", function()
		with_publication(function(Publication, native)
			local guard = Publication.capture(FOCUS, function() return true end)
			native.focus = "4242:8"
			helpers.assert_eq(guard.current(), false)
			native.focus = nil
			helpers.assert_eq(guard.current(), false)
			native.focus = FOCUS
			helpers.assert_eq(guard.current(), true)
		end)
	end)

	helpers.it("rechecks the request after the focus read", function()
		-- Reading the focus runs native code: a request cancelled meanwhile is over.
		with_publication(function(Publication, native)
			local guard = Publication.capture(FOCUS, function() return native.alive end)
			native.cancelled = true
			helpers.assert_eq(guard.current(), false)
			helpers.assert_eq(native.focus_reads, 1)
		end)
	end)
end)
