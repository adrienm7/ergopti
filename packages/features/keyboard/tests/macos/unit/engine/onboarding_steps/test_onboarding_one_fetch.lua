--- tests/unit/keyboard/engine/onboarding_steps/test_onboarding_one_fetch.lua

--- ==============================================================================
--- MODULE: Karabiner Install, One Fetch at a Time
--- DESCRIPTION:
--- An install owns one partial download and one volume. A second fetch asked for
--- the same install while the first runs used to take the partial's place, and
--- the first file, about 46 MB, stayed in the cache for good.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.onboarding_steps.karabiner_onboarding_world")

local PARTIAL = World.CACHE_PATH .. ".ID-1.part"
local MANIFEST = { sha256 = World.TEST_SHA, source_url = "https://example.invalid/x.dmg", bytes = 1 }
local BUSY = { false, "The installer is already fetching or installing." }

helpers.describe("karabiner install: a second fetch for a running install", function()
	helpers.it("(one-fetch) is refused at every stage, and the install goes on", function()
		for _, stage in ipairs({ "download", "checksum", "mount", "install" }) do
			World.run({}, function(world)
				World.advance(world, stage)
				local tasks, answer = #world.calls.tasks, nil
				helpers.assert_eq(world.onboarding.ensure_dmg_cached(MANIFEST, "/cache/other.dmg", function(...)
					answer = { ... }
				end), false, stage)
				helpers.assert_eq(answer, BUSY, stage)
				helpers.assert_eq({ #world.calls.tasks, world.uuids }, { tasks, 1 }, stage)
				world.onboarding.stop()
				World.task(world, stage):complete(15, "", "")
				helpers.assert_eq(world.files[PARTIAL], nil, "no partial stays in the cache")
				helpers.assert_nil(world.onboarding._install_owner, "and another install can start")
			end)
		end
	end)

	helpers.it("(one-fetch) is refused while a partial that would not go is still owed", function()
		World.run({ remove_results = { false } }, function(world)
			world.onboarding.open_download_progress = function()
				return { downloaded = function() end, finished = function()
					world.answered = world.onboarding.ensure_dmg_cached(MANIFEST, "/cache/other.dmg", function() end)
				end }
			end
			World.advance(world, "download"):complete(22, "", "")
			helpers.assert_eq({ world.answered, world.uuids }, { false, 1 })
			world.calls.fire_next_timer()
			helpers.assert_eq(world.files[PARTIAL], nil)
			helpers.assert_nil(world.onboarding._install_owner)
		end)
	end)
end)
