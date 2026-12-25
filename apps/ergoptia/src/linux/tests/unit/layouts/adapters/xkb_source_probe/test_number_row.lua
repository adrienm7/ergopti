--- tests/unit/layouts/adapters/xkb_source_probe/test_number_row.lua

--- ==============================================================================
--- MODULE: Installed Number Row Source Of The X11 Source Probe
--- DESCRIPTION:
--- An installed layout owns the number row only when the server names it for the
--- active group and its map, compiled from the installed tree, is the server's.
--- The proof ends with the first change of either, and nothing it borrowed from
--- X11 or libxkbcommon outlives the call.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.adapters.xkb_source_probe_fixture")

local MAP, OTHER = Fixture.keymap("us"), Fixture.keymap("fr")
local TREE = "/opt/sample/xkb"
local HELD = "context,display"

--- Runs a body on a server whose groups are us then sample, the second active.
local function installed(body)
	Fixture.with({}, function(probe, x)
		x.publish_names("evdev", "pc105", "us,sample", ",", "grp:alt_shift_toggle")
		x.state.group = 1
		body(probe, x)
	end)
end

--- The refusal of a proof, which must hold nothing but the connection.
local function refusal(probe, x, id, tree)
	local proof, reason = probe.installed_number_row_source(id or "sample", tree or TREE)
	helpers.assert_nil(proof)
	helpers.assert_eq(x:leaks(), #x.opened > 0 and HELD or "")
	return reason
end

local function proof_cases()
	helpers.it("proves the active layout from the installed tree first", function()
		installed(function(probe, x)
			local proof = probe.installed_number_row_source("sample", TREE)
			helpers.assert_eq(probe.number_row_source_current(proof), true)
			helpers.assert_eq(x.compiled, { paths = { TREE, "default" }, log_level = 10, names = { rules = "evdev",
				model = "pc105", layout = "us,sample", variant = ",", options = "grp:alt_shift_toggle" } })
			helpers.assert_eq(x.property_request, { root = 469, offset = 0, length = 1024, delete = 0, kind = 31 })
			helpers.assert_eq(x:leaks(), HELD)
		end)
	end)

	helpers.it("proves the layout of the active group only", function()
		installed(function(probe, x)
			helpers.assert_eq(refusal(probe, x, "us"), "number-row-desired-layout-inactive")
			x.change_state({ group = 0 }, 0x10)
			helpers.assert_eq(refusal(probe, x, "sample"), "number-row-desired-layout-inactive")
			helpers.assert_eq(probe.number_row_source_current(probe.installed_number_row_source("us", TREE)), true)
		end)
	end)

	helpers.it("hands out an opaque proof", function()
		installed(function(probe)
			local proof = probe.installed_number_row_source("sample", TREE)
			helpers.assert_nil(next(proof))
			helpers.assert_eq(getmetatable(proof), false)
			local written, failure = pcall(function() proof.group = 0 end)
			helpers.assert_eq(written, false)
			helpers.assert_contains(failure, "test_number_row.lua", "the writer is blamed")
			helpers.assert_eq(probe.number_row_source_current({}), false)
		end)
	end)

	helpers.it("rejects an id or a tree that is not an installed source", function()
		installed(function(probe, x)
			local cases = { { 5, TREE }, { "", TREE }, { "Sample", TREE }, { "1st", TREE }, { "sam-ple", TREE },
				{ "sample", 5 }, { "sample", "opt/xkb" }, { "sample", "" }, { "sample", "/opt\0/xkb" } }
			for index, case in ipairs(cases) do
				helpers.assert_eq(refusal(probe, x, case[1], case[2]), "number-row-invalid-installed-source", index)
			end
			helpers.assert_eq(#x.loaded, 0)
		end)
	end)
end

local function unavailable_cases()
	helpers.it("names an X11 server it cannot reach", function()
		local cases = {
			{ function(x) x.on.load = function() error("absent") end end, "native-x11-libraries-unavailable" },
			{ function(x) x.display_name = "" end, "number-row-native-source-unavailable" },
			{ function(x) x.display_name = false end, "number-row-native-source-unavailable" },
			{ function(x) x.wayland = true end, "number-row-native-source-unavailable" },
			{ function(x) x.on.XOpenDisplay = function() return nil end end, "native-display-unavailable" },
		}
		for index, case in ipairs(cases) do
			installed(function(probe, x)
				case[1](x)
				local proof, reason = probe.installed_number_row_source("sample", TREE)
				helpers.assert_nil(proof)
				helpers.assert_eq(reason, case[2], index)
				helpers.assert_eq(#x.opened, 0)
			end)
		end
	end)

	helpers.it("refuses a names property it cannot read whole", function()
		local long = ("a"):rep(1025)
		local cases = {
			no_atom = function(x) x.atoms = {} end, no_property = function(x) x.properties = {} end,
			failed = function(x) x.properties[40].status = 1 end, other_type = function(x) x.properties[40].type = 4 end,
			wide = function(x) x.properties[40].format = 16 end, partial = function(x) x.properties[40].remaining = 1 end,
			no_end = function(x) x.properties[40].data = "evdev\0pc105\0us,sample\0,\0grp" end,
			empty = function(x) x.properties[40].data = "" end,
			four_fields = function(x) x.publish_names("evdev", "pc105", "us,sample", ",") end,
			six_fields = function(x) x.publish_names("evdev", "pc105", "us,sample", ",", "", "") end,
			no_rules = function(x) x.publish_names("", "pc105", "us,sample", ",", "") end,
			no_layout = function(x) x.publish_names("evdev", "pc105", "", ",", "") end,
			long = function(x) x.publish_names("evdev", long, "us,sample", ",", "") end,
			unsafe = function(x) x.publish_names("evdev", "pc105", "us,sample", ",", "a b") end,
			too_many = function(x)
				x.publish_names(("r"):rep(1024), ("m"):rep(1024), "us,sample", ("v"):rep(1024), ("o"):rep(1011))
				helpers.assert_eq(#x.properties[40].data, 4097)
			end,
			unreadable = function(x) x.on.string = function() error("unmapped memory") end end,
		}
		for name, prepare in pairs(cases) do
			installed(function(probe, x)
				prepare(x)
				helpers.assert_eq(refusal(probe, x), "number-row-native-layout-names-unavailable", name)
				helpers.assert_nil(x.compiled, name)
				if name == "no_atom" then helpers.assert_nil(x.property_request, "nothing is read under no name") end
			end)
		end
	end)

	helpers.it("refuses a property whose answer has no bytes", function()
		installed(function(probe, x)
			x.on.XGetWindowProperty = function(_, _, _, _, _, _, _, _, actual, format, count)
				actual[0], format[0], count[0] = 31, 8, 5
				return 0
			end
			helpers.assert_eq(refusal(probe, x), "number-row-native-layout-names-unavailable")
		end)
	end)
end

local function compilation_cases()
	helpers.it("accepts names up to their bounds and empty optional ones", function()
		installed(function(probe, x)
			x.publish_names("evdev", ("a"):rep(1024), "us,sample", "", "")
			helpers.assert_eq(probe.number_row_source_current(probe.installed_number_row_source("sample", TREE)), true)
			local fields = { ("r"):rep(1024), ("m"):rep(1024), "us,sample,", ("v"):rep(1024), "" }
			fields[5] = ("o"):rep(4096 - #table.concat(fields) - 5)
			x.publish_names(unpack(fields))
			helpers.assert_eq(#x.properties[40].data, 4096)
			helpers.assert_eq(probe.number_row_source_current(probe.installed_number_row_source("sample", TREE)), true)
		end)
	end)

	helpers.it("releases a compilation that failed anywhere", function()
		local cases = { { "xkb_context_new", nil, 2 }, { "xkb_context_include_path_append", 0 },
			{ "xkb_context_include_path_append_default", 0 }, { "xkb_keymap_new_from_names", nil },
			{ "xkb_keymap_get_as_string", nil }, { "xkb_keymap_num_layouts", nil } }
		for _, case in ipairs(cases) do
			local name, answer, rank = case[1], case[2], case[3] or 1
			for _, throws in ipairs({ false, true }) do
				installed(function(probe, x)
					x.on[name] = function(default, ...)
						if x.count[name] ~= rank then return default(...) end
						if throws then error("native failure") end
						return answer
					end
					helpers.assert_eq(refusal(probe, x), "number-row-installed-map-unavailable", name)
					helpers.assert_eq(x.count.XkbGetState, nil, "no state is read for it")
				end)
			end
		end
	end)
end

--- Acts after the names property was read for the given time.
local function after_names(x, rank, action)
	x.on.XGetWindowProperty = function(default, ...)
		local status = default(...)
		if x.count.XGetWindowProperty == rank then action() end
		return status
	end
end

local function race_cases()
	helpers.it("refuses a source that moved while it was proved", function()
		local cases = {
			other_map = function(x) x.compiled_map = OTHER end,
			renamed = function(x) after_names(x, 1, function() x.publish_names("evdev", "pc104", "us,sample", ",", "") end) end,
			reconnected = function(x, probe)
				x.on.xkb_keymap_new_from_names = function(default, ...) probe.close() return default(...) end
			end,
			closed = function(x, probe) after_names(x, 2, function() probe.close() probe.read(MAP, 2) end) end,
			moved = function(x, probe)
				after_names(x, 2, function() x.send({ kind = 2, changed = 0x10 }) probe.read(MAP, 2) end)
			end,
		}
		for name, prepare in pairs(cases) do
			installed(function(probe, x)
				prepare(x, probe)
				helpers.assert_eq(refusal(probe, x), "number-row-installed-source-raced", name)
			end)
		end
	end)
end

local CHANGES = {
	group = function(x) x.state.group = 0 end,
	group_away_and_back = function(x) x.send({ kind = 2, changed = 0x10 }) end,
	map = function(x) x.replace_keymap(OTHER) end,
	reconnected = function(_, probe) probe.close() end,
}

local function currency_cases()
	helpers.it("ends a proof with the source it was made for", function()
		for name, change in pairs(CHANGES) do
			installed(function(probe, x)
				local proof = probe.installed_number_row_source("sample", TREE)
				change(x, probe)
				helpers.assert_eq(probe.number_row_source_current(proof), false, name)
				helpers.assert_eq(probe.bind_number_row_capture(proof, MAP), false, name)
			end)
		end
	end)

	helpers.it("ends a proof when the server names other layouts", function()
		installed(function(probe, x)
			local proof = probe.installed_number_row_source("sample", TREE)
			x.publish_names("evdev", "pc105", "us,sample", ",intl", "")
			helpers.assert_eq(probe.number_row_source_current(proof), false)
		end)
	end)

	helpers.it("binds the capture's own text of the same map, parsed once", function()
		installed(function(probe, x)
			local proof = probe.installed_number_row_source("sample", TREE)
			local captured = Fixture.keymap("us", Fixture.UNREFERENCED)
			helpers.assert_eq(probe.bind_number_row_capture(proof, captured), true)
			local parsed = x.count.xkb_keymap_new_from_string
			helpers.assert_eq(probe.number_row_source_current(proof), true)
			helpers.assert_eq(probe.read(captured, 2).group, 1)
			helpers.assert_eq(x.count.xkb_keymap_new_from_string, parsed)
		end)
	end)

	helpers.it("binds neither a foreign proof nor another map", function()
		installed(function(probe)
			local proof = probe.installed_number_row_source("sample", TREE)
			helpers.assert_eq(probe.bind_number_row_capture({}, MAP), false)
			helpers.assert_eq(probe.bind_number_row_capture(proof, nil), false)
			helpers.assert_eq(probe.bind_number_row_capture(proof, OTHER), false)
			helpers.assert_eq(probe.number_row_source_current(proof), true)
		end)
	end)
end

helpers.describe("xkb source probe: installed proof", proof_cases)
helpers.describe("xkb source probe: installed proof refusals", unavailable_cases)
helpers.describe("xkb source probe: installed names and compilation", compilation_cases)
helpers.describe("xkb source probe: installed proof races", race_cases)
helpers.describe("xkb source probe: installed proof currency", currency_cases)
