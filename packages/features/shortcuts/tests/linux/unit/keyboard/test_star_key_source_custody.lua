--- tests/unit/shortcuts/keyboard/test_star_key_source_custody.lua

--- ==============================================================================
--- MODULE: The ★ Key Source Keeps One Coherent Proof (Linux)
--- DESCRIPTION:
--- Which keys the native capture is asked about, how the evidence is withdrawn
--- when its owner changes while it is gathered, and what a broken registry or a
--- wrong wiring answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Json = require("core.text.engine.json")
local FileSystem = require("core.fs.adapters.file_system")

local THIS_FILE = "test_star_key_source_custody.lua"
local CAPTURE = "layouts.adapters.xkb_capture"
local SOURCE = "shortcuts.engine.star_key_source"

--- Runs a body over a fresh source and a scripted native capture.
--- @param body function Receives (Source, native).
local function with_source(body)
	local restore = helpers.keep_loaded({ CAPTURE, SOURCE })
	local native = { generation = 4, rows = { { code = 46, text = "★", direct = true, dead = false } } }
	native.capture = {
		source_generation = function() return native.generation, native.why, native.observed end,
		direct_sources = function(codes)
			native.asked = codes
			if native.during then native.during() end
			return native.rows
		end,
	}
	package.loaded[CAPTURE] = native.capture
	package.loaded[SOURCE] = nil
	local ok, err = pcall(function() body(require(SOURCE), native) end)
	restore()
	if not ok then error(err, 0) end
end

--- Asserts a withdrawn proof: no candidate survives the change.
local function changed(source, why)
	helpers.assert_eq(source.status, "unavailable", why)
	helpers.assert_eq(source.reason, "direct-source-changed", why)
	helpers.assert_eq(source.candidates, {}, why)
end

--- The shipped registry, read independently of the module.
local function registry_keys()
	local path = helpers.driver_root() .. "/../_shared/layouts/data/keycodes/physical_keys.json"
	return Json.decode(Sandbox.read_bytes(path)).keys
end

helpers.describe("★ key source: what is asked and answered", function()
	helpers.it("star-source-custody: every registry key is asked once, in evdev order", function()
		with_source(function(Source, native)
			Source.source()
			local expected, seen = {}, {}
			for _, record in pairs(registry_keys()) do
				if type(record.evdev) == "number" and not seen[record.evdev] then
					seen[record.evdev] = true
					expected[#expected + 1] = record.evdev
				end
			end
			table.sort(expected)
			helpers.assert_true(#expected > 40, "the registry lists a whole keyboard")
			helpers.assert_eq(native.asked, expected)
		end)
	end)

	helpers.it("star-source-custody: a candidate carries its registry name and native identity", function()
		with_source(function(Source, native)
			native.rows = { { code = 46, text = "★", direct = true, dead = false },
				{ code = 26, text = "^", direct = false, dead = true } }
			local source = Source.source()
			helpers.assert_eq(source.candidates, {
				{ code = "KeyC", native_code = 46, identity = "evdev:46", text = "★", native_text = "★",
					direct = true, dead = false },
				{ code = "BracketLeft", native_code = 26, identity = "evdev:26", text = "^", native_text = "^",
					direct = false, dead = true },
			})
			helpers.assert_eq(Source.known_codes().KeyC, true)
		end)
	end)

	helpers.it("star-source-custody: an owner that vouches for the proof keeps it", function()
		with_source(function(Source, native)
			native.observed = function() return true end
			helpers.assert_eq(Source.source().status, "ready")
			native.observed = function() return false end
			changed(Source.source(), "the observation was revoked")
			native.observed = function() error("observer gone") end
			changed(Source.source(), "an observer that fails vouches for nothing")
		end)
	end)
end)

helpers.describe("★ key source: a withdrawn proof", function()
	helpers.it("star-source-custody: a capture replaced or regrouped while reading withdraws the proof", function()
		with_source(function(Source, native)
			native.during = function() native.generation = native.generation + 1 end
			changed(Source.source(), "the XKB group switched")
		end)
		for _, field in ipairs({ "source_generation", "direct_sources" }) do
			with_source(function(Source, native)
				native.during = function()
					local previous = native.capture[field]
					native.capture[field] = function(...) return previous(...) end
				end
				changed(Source.source(), field .. " was replaced")
			end)
		end
		with_source(function(Source, native)
			native.during = function() package.loaded[CAPTURE] = {} end
			changed(Source.source(), "the capture owner was replaced")
		end)
	end)

	helpers.it("star-source-custody: a keyboard origin that moves while reading withdraws the proof", function()
		local cases = {
			{ "stable", function() end, "ready" },
			{ "new generation", function(origin) origin.generation = 2 end },
			{ "no longer ready", function(origin) origin.ready = false end },
			{ "gone", function(origin) origin.gone = true end },
			{ "failing", function(origin) origin.fails = true end },
		}
		for _, case in ipairs(cases) do
			with_source(function(Source, native)
				local origin = { generation = 1, ready = true }
				Source.init({ input_source_receipt = function()
					if origin.fails then error("receipt owner gone") end
					if origin.gone then return nil end
					return { generation = origin.generation, ready = origin.ready }
				end })
				native.during = function() case[2](origin) end
				local source = Source.source()
				if case[3] then
					helpers.assert_eq(source.status, case[3], case[1])
					helpers.assert_eq(#source.candidates, 1)
				else
					changed(source, case[1])
				end
			end)
		end
	end)

	helpers.it("star-source-custody: the generation moves only when the evidence does", function()
		with_source(function(Source, native)
			local first = Source.source().generation
			helpers.assert_eq(first, 1)
			helpers.assert_eq(Source.source().generation, 1)
			native.rows = { { code = 40, text = "ù", direct = true, dead = false } }
			helpers.assert_eq(Source.source().generation, 2)
			Source._reset_for_test()
			helpers.assert_eq(Source.source().generation, 1, "the reset forgets the evidence")
		end)
	end)
end)

helpers.describe("★ key source: registry and wiring", function()
	helpers.it("star-source-custody: a key with several registry names is asked once, under the first", function()
		local names = { "Zulu", "Mike", "Alpha", "Tango", "Bravo", "Kilo", "Echo", "Delta" }
		local keys = {}
		for _, name in ipairs(names) do keys[name] = { evdev = 46 } end
		with_source(function(Source, native)
			local real = FileSystem.read
			FileSystem.read = function() return Json.encode({ keys = keys }) end
			local ran, source = pcall(Source.source)
			FileSystem.read = real
			helpers.assert_true(ran, tostring(source))
			helpers.assert_eq(native.asked, { 46 })
			helpers.assert_eq(source.candidates[1].code, "Alpha")
		end)
	end)

	helpers.it("star-source-custody: the registry is read from disk once", function()
		with_source(function(Source)
			local real, reads = FileSystem.read, 0
			FileSystem.read = function(path) reads = reads + 1 return real(path) end
			local ran, err = pcall(function()
				Source.known_codes()
				Source.source()
				Source.known_codes()
			end)
			FileSystem.read = real
			helpers.assert_true(ran, tostring(err))
			helpers.assert_eq(reads, 1)
		end)
	end)

	helpers.it("star-source-custody: an origin rewritten in place cannot rewrite the proof", function()
		with_source(function(Source, native)
			local receipt = { generation = 1, ready = true }
			Source.init({ input_source_receipt = function() return receipt end })
			native.during = function() receipt.generation = 2 end
			changed(Source.source(), "the same receipt table moved on")
		end)
	end)

	helpers.it("star-source-custody: an unreadable or malformed registry raises and says which", function()
		for _, case in ipairs({ { nil, "unreadable" }, { "[]", "malformed" }, { '{"keys":3}', "malformed" },
			{ "3", "malformed" } }) do
			with_source(function(Source)
				local real = FileSystem.read
				FileSystem.read = function() return case[1] end
				local ran, err = pcall(Source.known_codes)
				FileSystem.read = real
				helpers.assert_eq(ran, false)
				helpers.assert_true(tostring(err):find(case[2], 1, true) ~= nil, tostring(err))
			end)
		end
	end)
end)

helpers.describe("★ key source: wiring refusals", function()
	helpers.it("star-source-custody: a second wiring is refused at the caller's line", function()
		with_source(function(Source)
			Source.init({})
			local line
			local ok, err = pcall(function()
				line = debug.getinfo(1, "l").currentline + 1
				Source.init({})
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find(THIS_FILE .. ":" .. line .. ":", 1, true) ~= nil, tostring(err))
			helpers.assert_true(tostring(err):find("already initialized", 1, true) ~= nil, tostring(err))
		end)
	end)

	helpers.it("star-source-custody: a wiring that is not a table of functions is refused", function()
		for _, case in ipairs({ { 7, "needs its collaborators" },
			{ { input_source_receipt = 1 }, "needs a callable input_source_receipt" },
			{ { direct_source_admitted = "yes" }, "needs a callable direct_source_admitted" } }) do
			with_source(function(Source)
				local line
				local ok, err = pcall(function()
					line = debug.getinfo(1, "l").currentline + 1
					Source.init(case[1])
				end)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find(THIS_FILE .. ":" .. line .. ":", 1, true) ~= nil, tostring(err))
				helpers.assert_true(tostring(err):find(case[2], 1, true) ~= nil, tostring(err))
			end)
		end
	end)
end)
