--- tests/unit/shortcuts/engine/text_actions/wrap/test_r2b_wrap_admission.lua

--- ==============================================================================
--- MODULE: Wrap Selection Admission Before The Paste
--- DESCRIPTION:
--- wrap_selection stops at the first stage that may no longer write into the
--- document: a pause, a lost destination, a changed clipboard or an unusable
--- snapshot reaches no later native port.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local PLAIN = World.PLAIN_UTI

local function wrap(world)
	return world.text.wrap_selection("word", "(", ")")
end

local function reported(world, fragment)
	world.run_deferred()
	helpers.assert_true(World.logged(world, "error", fragment), "missing: " .. fragment)
end

-- The port losing the destination, and the port that must not be reached then
local LOST = {
	{ name = "during the snapshot", port = "read",
		untouched = function(world) return world.calls.set end },
	{ name = "during the write", port = "set",
		untouched = function(world) return #world.timers end },
	{ name = "while the restore is armed", port = "observe",
		untouched = function(world) return #world.transactions end },
}

helpers.describe("wrap selection: a destination lost stops the next stage", function()
	for _, case in ipairs(LOST) do
		helpers.it(case.name, function()
			World.run(nil, function(world)
				world.plan[case.port] = { function()
					world.destination.revoke()
					if case.port == "read" then
						return { [PLAIN] = "ORIGINAL", ["public.html"] = "<b>ORIGINAL</b>" }
					end
					return true
				end }
				helpers.assert_eq(wrap(world), false)
				helpers.assert_eq(case.untouched(world), 0)
			end)
		end)
	end

	helpers.it("takes nothing when the destination is lost as soon as captured", function()
		World.run(nil, function(world)
			local capture = world.destination.capture_text_destination
			local first = true
			world.destination.capture_text_destination = function()
				if first then
					first = false
					return capture()
				end
			end
			helpers.assert_eq(wrap(world), false)
			helpers.assert_eq(#world.deferred, 0, "nothing was started, nothing to report")
		end)
	end)

	helpers.it("revokes the pending publication with the destination", function()
		World.run(nil, function(world)
			helpers.assert_eq(wrap(world), true)
			local publication = world.transactions[1].publication
			helpers.assert_eq(publication.cached(), true)
			world.destination.revoke()
			helpers.assert_eq(publication.cached(), false)
			helpers.assert_eq(publication.current(), false)
		end)
	end)
end)

helpers.describe("wrap selection: what stops it before the write", function()
	helpers.it("stays silent while paused", function()
		World.run(nil, function(world)
			world.text.pause_text_actions()
			helpers.assert_eq(world.text.wrap_selection("", "(", ")"), false)
			helpers.assert_eq(#world.deferred, 0)
		end)
	end)

	helpers.it("types no raw symbol while paused", function()
		World.run(nil, function(world)
			world.text.pause_text_actions()
			helpers.assert_eq(world.text.surround_selection_if_selected("(", "(", ")"), false)
			helpers.assert_eq(world.typed, {})
		end)
	end)

	helpers.it("refuses a snapshot that is not a data table", function()
		World.run(nil, function(world)
			package.loaded["clipboard.adapters.clipboard"].save = function()
				return "text", true, world.count
			end
			helpers.assert_eq(wrap(world), false)
			helpers.assert_eq(world.calls.set, 0)
			reported(world, "aborted at clipboard snapshot: readAllData returned string")
		end)
	end)

	helpers.it("leaves a clipboard that changed after its snapshot", function()
		World.run(nil, function(world)
			local snapshot_taken = false
			world.plan.read = { function()
				snapshot_taken = true
				return { [PLAIN] = "ORIGINAL", ["public.html"] = "<b>ORIGINAL</b>" }
			end }
			local capture = world.destination.capture_text_destination
			world.destination.capture_text_destination = function()
				if snapshot_taken then
					snapshot_taken = false
					world.count = world.count + 1
					world.clipboard = { [PLAIN] = "NEWER" }
				end
				return capture()
			end
			helpers.assert_eq(wrap(world), false)
			helpers.assert_eq(world.clipboard, { [PLAIN] = "NEWER" })
			helpers.assert_eq(world.calls.set, 0)
			reported(world, "clipboard changed before its first owned mutation")
		end)
	end)

	helpers.it("names a write it cannot verify without a source position", function()
		World.run(nil, function(world)
			world.plan.set = { function()
				world.plan.count = { "nil" }
				return true
			end }
			helpers.assert_eq(wrap(world), false)
			reported(world, "aborted at clipboard write: "
				.. "native clipboard generation unavailable after mutation.")
		end)
	end)
end)

--- Writes a catalogue holding one usable pair among unusable entries.
local function broken_catalogue()
	local path = os.tmpname()
	local handle = assert(io.open(path, "w"))
	handle:write('{"groups":[{"i18n":"g","default_enabled":true,"pairs":['
		.. '{"left":"(","right":")"},{"left":"","right":"]"},{"left":"<","right":""}]}]}')
	handle:close()
	return path
end

helpers.describe("wrap pairs: unusable catalogue entries", function()
	helpers.it("activates only the pairs with both delimiters", function()
		local path = broken_catalogue()
		local ok, failure = pcall(World.run, { shared_path = path }, function(world)
			local active = world.text.build_active_wrap_pairs(nil, nil)
			local keys = {}
			for key in pairs(active) do keys[#keys + 1] = key end
			table.sort(keys)
			helpers.assert_eq(keys, { "(", ")" })
		end)
		os.remove(path)
		assert(ok, failure)
	end)
end)
