--- tests/unit/diagnostics/ui/test_program_provider_origin.lua

--- ==============================================================================
--- MODULE: Official Runtime Origin Refusal Controls
--- DESCRIPTION:
--- The full program provider fixture only trusts the file system wrapper of the
--- official packaged runtime. Any other file, identity, wrapper shape or answer
--- must fail its runtime case, and the observed function kinds are reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.program_provider_world")
local Run = require("tests.support.diagnostics.program_provider_runs")
local outcome, fails, input, nth = Run.outcome, Run.fails, Run.input, Run.nth

--- Changes the official wrapper shape before it is loaded.
local function shaped(change) return { wrapper = function(_, spec) change(spec) end } end

local ORIGIN_FAULTS = {
	["a second body statement"] = shaped(function(s)
		s.body = s.body:gsub("local args = table.pack%(%.%.%.%)", "local args = table.pack(...) args.n = args.n") end),
	["a wrapper on another line"] = shaped(function(s) s.head = s.head .. "\n" end),
	["a wrapper ending on another line"] = shaped(function(s) s.body = s.body:gsub("end$", "\nend") end),
	["a foreign wrapper file"] = shaped(function(s) s.source = "@/other/fs.lua" end),
	["another module table"] = shaped(function(s) s.module = { pathToAbsolute = s.module.pathToAbsolute } end),
	["another table library"] = shaped(function(s) s.environment.table = { pack = table.pack, unpack = table.unpack } end),
	["another type function"] = shaped(function(s) s.environment.type = function(v) return type(v) end end),
	["a wrapper over Lua code"] = shaped(function(s)
		local inner = s.raw; s.raw = function(...) return inner(...) end end),
	["an extra upvalue"] = shaped(function(s)
		s.head = s.head:gsub("%.%.%.\n", "...\nlocal extra = 1\n", 1):gsub("\n\n", "\n", 1)
		s.body = s.body:gsub("local args", "local args = extra local args") end),
	["a script pin without a path"] = input(function(i) i.runtime_origin.script.path = 7 end),
	["a script pin without a device"] = input(function(i) i.runtime_origin.script.dev = "1" end),
	["a script pin without a file number"] = input(function(i) i.runtime_origin.script.ino = "2" end),
	["a script pin with another digest"] = input(function(i) i.runtime_origin.script.sha256 = "0" end),
	["a library pin with another digest"] = input(function(i) i.runtime_origin.native.sha256 = "0" end),
	["no script pin"] = input(function(i) i.runtime_origin.script = nil end),
	["no origin"] = input(function(i) i.runtime_origin = nil end),
	["no link witness"] = input(function(i) i.runtime_link_witness = nil end),
	["no witness link"] = input(function(i) i.runtime_link_witness.link = nil end),
	["no witness target"] = input(function(i) i.runtime_link_witness.target = nil end),
	["another witness target"] = input(function(i) i.runtime_link_witness.target = "/witness/other" end),
	["another link device"] = input(function(i) i.runtime_link_witness.link_identity.dev = 9 end),
	["another link number"] = input(function(i) i.runtime_link_witness.link_identity.ino = 9 end),
	["another target device"] = input(function(i) i.runtime_link_witness.target_identity.dev = 9 end),
	["another target number"] = input(function(i) i.runtime_link_witness.target_identity.ino = 9 end),
	["no link identity"] = input(function(i) i.runtime_link_witness.link_identity = nil end),
	["a script that cannot be opened"] = { open = function(_, path) return path == "/runtime/fs.lua" end },
	["a script that cannot be read"] = { read = function(_, path) return path == "/runtime/fs.lua" end },
	["a script that cannot be closed"] = { close = function(_, path) return path == "/runtime/fs.lua" end },
	["another library on the search path"] = { search = function() return "/other/libfs.so" end },
	["another loaded hs.fs"] = { environment = function(world) world.env.package.loaded["hs.fs"] = {} end },
	["another loaded hs.libfs"] = { environment = function(world) world.env.package.loaded["hs.libfs"] = {} end },
	["a failing link read"] = { raw = function(_, path)
		if path == "/witness/link" then return { { mode = "link", dev = 1, ino = 4 }, "denied" } end end },
	["a link that is a file"] = { raw = function(_, path)
		if path == "/witness/link" then return { { mode = "file", dev = 1, ino = 4 } } end end },
	["a digest context that drops bytes"] = { context = function(_, context)
		context.append = function() return {} end end },
	["a digest context that cannot finish"] = { context = function(_, context)
		context.finish = function() return nil end end },
	["a digest of another kind"] = { context = function(_, context) context.value = function() return 7 end end },
}

for label, spec in pairs({
	["a script that changes kind while read"] = { 2, "/runtime/fs.lua", { mode = "link", dev = 1, ino = 2 } },
	["a script replaced while read"] = { 2, "/runtime/fs.lua", { mode = "file", dev = 1, ino = 8 } },
	["a script moved to another device"] = { 2, "/runtime/fs.lua", { mode = "file", dev = 8, ino = 2 } },
	["a script removed while read"] = { 2, "/runtime/fs.lua", false },
	["a script replaced after the witness"] = { 3, "/runtime/fs.lua", { mode = "file", dev = 1, ino = 8 } },
	["a library replaced after the witness"] = { 3, "/runtime/libfs.so", { mode = "file", dev = 1, ino = 8 } },
	["a script that is a folder"] = { 1, "/runtime/fs.lua", { mode = "directory", dev = 1, ino = 2 } },
	["a script with another number"] = { 1, "/runtime/fs.lua", { mode = "file", dev = 1, ino = 8 } },
	["a script on another device"] = { 1, "/runtime/fs.lua", { mode = "file", dev = 8, ino = 2 } },
	["a witness target that is a folder"] = { 1, "/witness/link", { mode = "directory", dev = 1, ino = 5 } },
}) do
	ORIGIN_FAULTS[label] = { attributes = function(world, path)
		world.counter = world.counter or nth(spec[1], spec[2], spec[3])
		return world.counter(world, path)
	end }
end


--- Replaces the captured wrapper on one request and can put it back on another.
local function swapped(replace_at, restore_at)
	return { environment = function(world)
		local fs, captured = world.env.hs.fs, nil
		world.env.debug = { getupvalue = debug.getupvalue, getinfo = function(value, what)
			if replace_at == "dir" and value == fs.dir then
				captured = captured or fs.symlinkAttributes
				fs.symlinkAttributes = function() end
			end
			return debug.getinfo(value, what)
		end }
		local attributes = fs.attributes
		world.restore = function(path)
			if path ~= "/runtime/fs.lua" then return end
			if replace_at == "attributes" then fs.symlinkAttributes = function() end end
			if restore_at == "attributes" and captured then fs.symlinkAttributes = captured end
		end
		fs.attributes = attributes
	end, attributes = function(world, path) world.restore(path) end }
end

--- A table's fields behind a userdata, which no JSON decoder produces.
local function proxy(fields)
	local value = assert(io.tmpfile()); assert(value:close())
	debug.setmetatable(value, { __index = fields })
	return value
end

--- Gives a pin and the file system the same value of one field.
local function matched(pin, field, value, path)
	return { input = function(_, i) i.runtime_origin[pin][field] = value end,
		attributes = function(_, asked)
			if asked ~= path then return nil end
			local answer = { mode = "file", dev = 1, ino = pin == "script" and 2 or 3 }
			answer[field] = value
			return answer
		end }
end

local ONE_MIB = 1024 * 1024
local function sized(length)
	return { content = function(_, path)
		if path == "/runtime/fs.lua" then return "wrapper bytes" .. string.rep("x", length - 13) end
	end }
end

local renamed = shaped(function(s)
	s.head = s.head:gsub("hs_fs_symlinkAttributes", "renamed_owner")
	s.body = s.body:gsub("hs_fs_symlinkAttributes", "renamed_owner")
end)

local LINK = { mode = "link", dev = 1, ino = 4 }
ORIGIN_FAULTS["renamed upvalues over identical code"] = renamed
ORIGIN_FAULTS["a script of more than 1 MiB"] = sized(ONE_MIB + 1)
ORIGIN_FAULTS["a wrapper swapped before the check and restored during it"] = swapped("dir", "attributes")
ORIGIN_FAULTS["a wrapper swapped during the check"] = swapped("attributes")
ORIGIN_FAULTS["pins behind a userdata"] = input(function(i) i.runtime_origin = proxy(i.runtime_origin) end)
ORIGIN_FAULTS["a pin behind a userdata"] = input(function(i)
	i.runtime_origin.script = proxy(i.runtime_origin.script) end)
ORIGIN_FAULTS["a witness behind a userdata"] = input(function(i)
	i.runtime_link_witness = proxy(i.runtime_link_witness) end)
ORIGIN_FAULTS["a textual device both sides agree on"] = matched("script", "dev", "1", "/runtime/fs.lua")
ORIGIN_FAULTS["a textual file number both sides agree on"] = matched("script", "ino", "2", "/runtime/fs.lua")
ORIGIN_FAULTS["a library path that is no text"] = {
	input = function(_, i) i.runtime_origin.native.path = 7 end,
	attributes = function(_, path) if path == 7 then return { mode = "file", dev = 1, ino = 3 } end end,
	content = function(_, path) if path == 7 then return "library bytes" end end,
	search = function() return 7 end }
ORIGIN_FAULTS["a witness target that is no text"] = {
	input = function(_, i) i.runtime_link_witness.target = 7 end,
	environment = function(world)
		-- The wrapper resolves through this same table.
		world.env.hs.fs.pathToAbsolute = World.native(function() return 7 end)
	end }
ORIGIN_FAULTS["a witness link that is no text"] = {
	input = function(_, i) i.runtime_link_witness.link = 7 end,
	attributes = function(_, path) if path == 7 then return { mode = "file", dev = 1, ino = 5 } end end,
	raw = function(_, path) if path == 7 then return { LINK } end end }
ORIGIN_FAULTS["a first link read that fails once"] = { raw = nth(1, "/witness/link", { LINK, "denied" }) }
ORIGIN_FAULTS["a wrapped link read that turns into a file"] =
	{ raw = nth(2, "/witness/link", { { mode = "file", dev = 1, ino = 4 } }) }
for index, label in ipairs({ "the wrapped target differs", "the requested target differs" }) do
	ORIGIN_FAULTS[label] = { environment = function(world)
		local calls = 0
		world.env.hs.fs.pathToAbsolute = World.native(function()
			calls = calls + 1
			return calls == index and "/witness/other" or "/witness/target"
		end)
	end }
end
for _, field in ipairs({ "dev", "ino" }) do
	ORIGIN_FAULTS["a negative " .. field .. " both sides agree on"] = {
		input = function(_, i) i.runtime_link_witness.link_identity[field] = -1 end,
		raw = function(_, path)
			if path ~= "/witness/link" then return nil end
			local answer = { mode = "link", dev = 1, ino = 4 }
			answer[field] = -1
			return { answer }
		end }
end

local ACCEPTED = {
	["a script of exactly 1 MiB"] = sized(ONE_MIB),
}
for _, field in ipairs({ "dev", "ino" }) do
	ACCEPTED["a link identity whose " .. field .. " is zero"] = {
		input = function(_, i) i.runtime_link_witness.link_identity[field] = 0 end,
		raw = function(_, path)
			if path ~= "/witness/link" then return nil end
			local answer = { mode = "link", dev = 1, ino = 4 }
			answer[field] = 0
			return { answer }
		end }
end

helpers.describe("program provider fixture official runtime origin", function()
	for label, faults in pairs(ORIGIN_FAULTS) do
		helpers.it("refuses " .. label, function() fails("fixture", "actual_native_runtime", 4, faults) end)
	end

	helpers.it("refuses a runtime, screen or process that is not the native one", function()
		fails("fixture", "actual_native_runtime", 1, { environment = function(w) w.env._VERSION = "Lua 5.3" end })
		fails("fixture", "actual_native_runtime", 2, { environment = function(w)
			local inner = w.env.hs.fs.dir; w.env.hs.fs.dir = function(path) return inner(path) end end })
		fails("fixture", "actual_native_runtime", 3, { environment = function(w)
			local inner = w.env.hs.fs.attributes; w.env.hs.fs.attributes = function(path) return inner(path) end end })
		fails("fixture", "actual_native_runtime", 5, { environment = function(w)
			local calls, inner = 0, w.env.hs.fs.pathToAbsolute
			w.env.hs.fs.pathToAbsolute = function(path) calls = calls + 1; return inner(path) end end })
		fails("fixture", "actual_native_runtime", 6, { environment = function(w)
			local inner = w.env.io.open; w.env.io.open = function(p, m) return inner(p, m) end end })
		fails("fixture", "actual_native_runtime", 7, { screen = function() return true end })
		for _, pid in ipairs({ 0, "77" }) do
			fails("fixture", "actual_native_runtime", 8, { environment = function(w) w.env.hs.processInfo.processID = pid end })
		end
		local receipt = outcome("fixture", { environment = function(w) w.env.hs.processInfo.processID = 1 end })
		helpers.assert_eq(receipt.counts.failed, 0)
	end)

	for label, faults in pairs(ACCEPTED) do
		helpers.it("accepts " .. label, function()
			helpers.assert_eq(outcome("fixture", faults).counts.failed, 0)
		end)
	end
end)

helpers.describe("program provider fixtures diagnostic facts", function()
	for _, script in ipairs({ "fixture", "fixture_shim" }) do
		helpers.it(script .. " reports the runtime kinds it observed", function()
			local _, facts = outcome(script)
			helpers.assert_eq(facts.runtime, { lua_version = "Lua 5.4", dir = "C", attributes = "C",
				symlink_attributes = "Lua", path_to_absolute = "C", file_open = "C" })
			for _, version in ipairs({ "Lua 5.1", "Lua 5.2", "Lua 5.3", "Lua 5.5" }) do
				local _, seen = outcome(script, { environment = function(w) w.env._VERSION = version end })
				helpers.assert_eq(seen.runtime.lua_version, version)
			end
			local _, strange = outcome(script, { environment = function(w)
				w.env._VERSION = "LuaJIT 2.1"
				w.env.hs.fs.pathToAbsolute = nil
				w.env.hs.fs.dir = load("return function() return nil end")
			end })
			helpers.assert_eq(strange.runtime.lua_version, "other")
			helpers.assert_eq(strange.runtime.path_to_absolute, "missing")
			helpers.assert_eq(strange.runtime.dir, "main")
			for _, answer in ipairs({ function() return { what = "tail" } end, function() return "C" end,
				function() error("denied") end }) do
				local _, odd = outcome(script, { environment = function(w) w.env.debug = { getinfo = answer,
					getupvalue = debug.getupvalue } end })
				helpers.assert_eq(odd.runtime.attributes, "unknown")
			end
		end)
	end
end)
