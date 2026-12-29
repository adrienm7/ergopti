--- _shared/tests/lua/shortcuts/sequence_release_owner_contract.lua

--- ==============================================================================
--- MODULE: Release Chord And Listing Owner Contract
--- DESCRIPTION:
--- What the release recognizer and the listing refuse when they are built, and
--- what the listing shows for a binding that is only warned about. The corpora
--- decide the behavior; macOS and Linux register these edges.
--- ==============================================================================

--- The message of a call that must raise.
local function failure(helpers, fn, ...)
	local ok, message = pcall(fn, ...)
	helpers.assert_eq(ok, false)
	return message
end

--- @param helpers table Actual driver assertion helpers.
--- @param modules table { ReleaseChord, Listing }.
--- @param driver string "macos" or "linux".
return function(helpers, modules, driver)
	local ReleaseChord, Listing = modules.ReleaseChord, modules.Listing

	helpers.describe("release chord and sequence listing: what they refuse", function()
		helpers.it("(sequence-release) a recognizer needs its pairs and a press window", function()
			helpers.assert_contains(failure(helpers, ReleaseChord.new, nil, 200),
				"release chord: the bound pairs are required")
			for _, window in ipairs({ 0, -5, "200" }) do
				helpers.assert_contains(failure(helpers, ReleaseChord.new, {}, window),
					"release chord: press_max_ms must be positive")
			end
		end)

		helpers.it("(sequence-release) the shortest window still recognizes the pair", function()
			local pair = { "left_ctrl", "left_shift" }
			local chord = ReleaseChord.new({ pair }, 1)
			chord:down("left_ctrl", 0)
			chord:down("left_shift", 0)
			helpers.assert_nil(chord:up("left_ctrl", 1))
			helpers.assert_eq(chord:up("left_shift", 1), pair)
		end)

		helpers.it("(sequence-release) a listing needs the engine's options", function()
			for _, options in ipairs({ false, {}, { bindings = "none" } }) do
				helpers.assert_contains(failure(helpers, Listing.list, options or nil, true),
					"sequence listing: options required")
			end
		end)

		helpers.it("(sequence-release) a reserved chord is listed as running", function()
			local reserved = driver == "macos" and "double-primary_space" or "double-meta_l"
			local rows = Listing.list({ bindings = { { trigger = reserved, action = "a1" } }, driver = driver }, true)
			helpers.assert_eq(rows[1].refused, false)
			helpers.assert_eq(rows[1].enabled, true)
		end)
	end)
end
