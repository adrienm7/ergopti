--- tests/unit/layouts/adapters/xkb_source_probe/test_namespace.lua

--- ==============================================================================
--- MODULE: Number Row Namespace Snapshots Of The X11 Source Probe
--- DESCRIPTION:
--- A child process resolves an installed layout from a snapshot of the server's
--- RMLVO names. The snapshot stays readable only on the connection, keymap, group
--- and names it was taken from, and the child's answer is acknowledged only when
--- it is free of includes and is the server's own map.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.adapters.xkb_source_probe_fixture")

local MAP, OTHER = Fixture.keymap("us"), Fixture.keymap("fr")
local HELD = "context,display"
local LIMIT = 1048576

--- Runs a body on a server whose second group, sample, is active.
local function served(body)
	Fixture.with({}, function(probe, x)
		x.publish_names("evdev", "pc105", "us,sample", ",bepo", "caps:none")
		x.state.group = 1
		body(probe, x)
	end)
end

--- Runs a body with a snapshot already taken.
local function snapshot(body)
	served(function(probe, x)
		body(probe, x, probe.capture_number_row_namespace("sample", MAP, 2))
	end)
end

--- Acts after the names property was read for the given time from now.
local function after_names(x, rank, action)
	local first = x.count.XGetWindowProperty or 0
	x.on.XGetWindowProperty = function(default, ...)
		local status = default(...)
		if x.count.XGetWindowProperty == first + rank then action() end
		return status
	end
end

local function rename(x) x.publish_names("evdev", "pc104", "us,sample", ",bepo", "caps:none") end
local function flicker(x) x.send({ kind = 2, changed = 0x10 }) end

local function capture_cases()
	helpers.it("returns the names, generation and group it was taken from", function()
		snapshot(function(probe, x, taken)
			local generation = probe.read(MAP, 2).generation
			helpers.assert_eq(probe.number_row_namespace_view(taken), { rules = "evdev", model = "pc105",
				layout = "us,sample", variant = ",bepo", options = "caps:none", generation = generation, group = 1 })
			probe.number_row_namespace_view(taken).layout = "forged"
			helpers.assert_eq(probe.number_row_namespace_view(taken).layout, "us,sample")
			helpers.assert_eq(x:leaks(), HELD)
		end)
	end)

	helpers.it("hands out an opaque snapshot", function()
		snapshot(function(probe, _, taken)
			helpers.assert_nil(next(taken))
			helpers.assert_eq(getmetatable(taken), false)
			local written, failure = pcall(function() taken.group = 0 end)
			helpers.assert_eq(written, false)
			helpers.assert_contains(failure, "test_namespace.lua", "the writer is blamed")
			helpers.assert_nil(probe.number_row_namespace_view({}))
		end)
	end)

	helpers.it("takes none for a layout that is not the active one", function()
		served(function(probe, x)
			for _, id in ipairs({ "us", "bepo", "Sample", "", 5 }) do
				helpers.assert_nil(probe.capture_number_row_namespace(id, MAP, 2), tostring(id))
			end
			x.publish_names("evdev", "pc105", "us,Sample", ",bepo", "")
			helpers.assert_nil(probe.capture_number_row_namespace("Sample", MAP, 2), "never an installed id")
			x.state.group = 0
			helpers.assert_true(probe.capture_number_row_namespace("us", MAP, 2) ~= nil)
		end)
	end)

	helpers.it("takes none while anything it covers is refused or moving", function()
		local cases = {
			other_map = function(x) x.keymap = OTHER end,
			no_names = function(x) x.atoms = {} end,
			renamed = function(x) after_names(x, 1, function() rename(x) end) end,
			group_moved = function(x) after_names(x, 1, function() flicker(x) end) end,
			map_moved = function(x) after_names(x, 1, function() x.replace_keymap(OTHER) end) end,
			closed = function(x, probe) after_names(x, 1, probe.close) end,
			closed_late = function(x, probe) after_names(x, 2, function() probe.close() probe.read(MAP, 2) end) end,
			moved_late = function(x, probe) after_names(x, 2, function() flicker(x) probe.read(MAP, 2) end) end,
		}
		for name, prepare in pairs(cases) do
			served(function(probe, x)
				prepare(x, probe)
				helpers.assert_nil(probe.capture_number_row_namespace("sample", MAP, 2), name)
				helpers.assert_eq(x:leaks(), HELD, name)
			end)
		end
	end)
end

local function view_cases()
	helpers.it("ends with the source it was taken from", function()
		local cases = {
			renamed = rename, flicker = flicker,
			group = function(x) x.state.group = 0 end,
			map = function(x) x.replace_keymap(OTHER) end,
			renamed_after = function(x) after_names(x, 1, function() flicker(x) end) end,
		}
		for name, change in pairs(cases) do
			snapshot(function(probe, x, taken)
				change(x)
				helpers.assert_nil(probe.number_row_namespace_view(taken), name)
			end)
		end
	end)

	helpers.it("does not reopen a connection to answer for a closed one", function()
		snapshot(function(probe, x, taken)
			probe.close()
			helpers.assert_nil(probe.number_row_namespace_view(taken))
			helpers.assert_eq(#x.opened, 1)
			probe.read(MAP, 2)
			helpers.assert_nil(probe.number_row_namespace_view(taken), "the same map on a new connection")
		end)
		snapshot(function(probe, x, taken)
			after_names(x, 1, probe.close)
			helpers.assert_nil(probe.number_row_namespace_view(taken))
			helpers.assert_eq(#x.opened, 1)
		end)
	end)

	helpers.it("reads no names from a display DISPLAY no longer names", function()
		snapshot(function(probe, x, taken)
			local reads = x.count.XGetWindowProperty
			x.display_name = ":8"
			helpers.assert_nil(probe.number_row_namespace_view(taken))
			helpers.assert_eq(x.count.XGetWindowProperty, reads)
		end)
	end)
end

local function projection_cases()
	helpers.it("acknowledges the server's map in the codec's own text", function()
		snapshot(function(probe, x, taken)
			local projected = Fixture.keymap("us", Fixture.UNREFERENCED)
			helpers.assert_eq(probe.acknowledge_number_row_projection(taken, projected, 2), MAP)
			helpers.assert_eq(x:leaks(), HELD)
		end)
	end)

	helpers.it("parses it without logging what a user's file says", function()
		snapshot(function(probe, x, taken)
			local levels = {}
			x.on.xkb_keymap_new_from_string = function(default, context, ...)
				levels[#levels + 1] = context.log_level or "default"
				return default(context, ...)
			end
			probe.acknowledge_number_row_projection(taken, Fixture.keymap("us", Fixture.UNREFERENCED), 2)
			helpers.assert_eq(levels, { 10 })
		end)
	end)

	helpers.it("accepts a text of one mebibyte, and words that only contain include", function()
		snapshot(function(probe, _, taken)
			local padded = MAP .. "//" .. ("x"):rep(LIMIT - #MAP - 3) .. "\n"
			helpers.assert_eq(#padded, LIMIT)
			helpers.assert_eq(probe.acknowledge_number_row_projection(taken, padded, 2), MAP)
			local words = MAP .. "// xinclude include_all include2 _include\n"
			helpers.assert_eq(probe.acknowledge_number_row_projection(taken, words, 2), MAP)
		end)
	end)

	helpers.it("parses nothing it may not trust", function()
		snapshot(function(probe, x, taken)
			local parsed = x.count.xkb_keymap_new_from_string
			local cases = { { {}, MAP, 2 }, { taken, 5, 2 }, { taken, "", 2 }, { taken, MAP .. "\0", 2 }, { taken, MAP, 1 },
				{ taken, MAP .. '\ninclude "us"', 2 }, { taken, MAP .. ' INCLUDE "us"', 2 }, { taken, "include", 2 },
				{ taken, MAP .. "//" .. ("x"):rep(LIMIT - #MAP - 2) .. "\n", 2 } }
			for index, case in ipairs(cases) do
				helpers.assert_nil(probe.acknowledge_number_row_projection(case[1], case[2], case[3]), index)
			end
			rename(x)
			helpers.assert_nil(probe.acknowledge_number_row_projection(taken, MAP, 2))
			helpers.assert_eq(x.count.xkb_keymap_new_from_string, parsed)
		end)
	end)
end

local function failed_projection_cases()
	helpers.it("releases a parse that failed anywhere", function()
		for _, name in ipairs({ "xkb_context_new", "xkb_context_set_log_level", "xkb_keymap_new_from_string",
			"xkb_keymap_get_as_string", "string" }) do
			for _, throws in ipairs({ false, true }) do
				if throws or name ~= "xkb_context_set_log_level" then
					snapshot(function(probe, x, taken)
						-- The view before the parse reads the names property as a string too.
						local rank = (x.count[name] or 0) + (name == "string" and 2 or 1)
						x.on[name] = function(default, ...)
							if x.count[name] ~= rank then return default(...) end
							if throws then error("native failure") end
						end
						helpers.assert_nil(probe.acknowledge_number_row_projection(taken, MAP, 2), name)
						helpers.assert_eq(x:leaks(), HELD, name)
					end)
				end
			end
		end
	end)

	helpers.it("refuses another map, and a source that moved during the parse", function()
		local cases = {
			moved = flicker, renamed = rename, group = function(x) x.state.group = 0 end,
			map = function(x) x.replace_keymap(OTHER) end,
		}
		snapshot(function(probe, _, taken)
			helpers.assert_nil(probe.acknowledge_number_row_projection(taken, OTHER, 2))
		end)
		for name, change in pairs(cases) do
			snapshot(function(probe, x, taken)
				x.on.xkb_keymap_new_from_string = function(default, ...)
					x.on.xkb_keymap_new_from_string = nil
					change(x)
					return default(...)
				end
				helpers.assert_nil(probe.acknowledge_number_row_projection(taken, MAP, 2), name)
			end)
		end
	end)
end

helpers.describe("xkb source probe: namespace snapshot", capture_cases)
helpers.describe("xkb source probe: namespace view", view_cases)
helpers.describe("xkb source probe: namespace projection", projection_cases)
helpers.describe("xkb source probe: refused namespace projection", failed_projection_cases)
