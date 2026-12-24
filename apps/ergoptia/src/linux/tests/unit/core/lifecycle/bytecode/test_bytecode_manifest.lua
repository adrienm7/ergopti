--- tests/unit/core/lifecycle/bytecode/test_bytecode_manifest.lua

--- ==============================================================================
--- MODULE: Bytecode Manifest Contract
--- DESCRIPTION:
--- The text half of the installed-tree bytecode package: how a compiled bundle
--- is described, and every single deviation that makes the daemon load from
--- source instead of trusting it. The boots over a real tree are covered by
--- test_bytecode_package.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Package = helpers.fresh_module("core.lifecycle.engine.bytecode_package")

local ROOT, HEX = "/opt/app", 4
local RUNTIME = { version = "LuaJIT 9.9", arch = "x64", gc64 = "true" }
local ENTRIES = {
	{ relative = "linux/a.lua", offset = 0, length = 1, digest = "00aF" },
	{ relative = "_shared/longer.lua", offset = 1, length = 20, digest = "beef" },
}

--- Renders a manifest, optionally of other entries.
--- @param entries table|nil
--- @return string
local function rendered(entries) return Package.render(ROOT, RUNTIME, entries or ENTRIES) end

--- Replaces one exact text once.
--- @param text string
--- @param old string
--- @param new string
--- @return string
local function changed(text, old, new)
	local first, last = text:find(old, 1, true)
	assert(first, "the manifest holds no " .. old)
	return text:sub(1, first - 1) .. new .. text:sub(last + 1)
end

--- A manifest whose only chunk has one relative path.
--- @param relative string
--- @return string
local function single(relative)
	return rendered({ { relative = relative, offset = 0, length = 5, digest = "0000" } })
end

helpers.describe("bytecode manifest: identity", function()
	helpers.it("names the running interpreter", function()
		local restore = helpers.keep_loaded({ "ffi" })
		local answers = {}
		for _, gc64 in ipairs({ true, false }) do
			package.loaded.ffi = { abi = function(name) return name == "gc64" and gc64 end }
			local runtime = Package.runtime()
			answers[#answers + 1] = { runtime.version, runtime.arch, runtime.gc64 }
		end
		restore()
		helpers.assert_eq(answers, { { jit.version, jit.arch, "true" }, { jit.version, jit.arch, "false" } })
	end)

	helpers.it("spells each source as the daemon finds it", function()
		local driver = helpers.driver_root()
		local root = driver:match("^(.*)/linux$")
		local prefix = Package.shared_lua_prefix(driver)
		helpers.assert_eq(prefix:sub(-1), "/")
		local handle = io.open(prefix .. "core/fs/engine/native_path.lua", "rb")
		helpers.assert_not_nil(handle, "the prefix names the shared tree")
		handle:close()
		helpers.assert_eq(Package.runtime_filename(root, "linux/core/x.lua"), root .. "/linux/core/x.lua")
		helpers.assert_eq(Package.runtime_filename(root, "_shared/core/x.lua"), prefix .. "core/x.lua")
		for _, relative in ipairs({ "linux/x.txt", "_shared/x.txt", "other/x.lua" }) do
			helpers.assert_nil(Package.runtime_filename(root, relative), relative)
		end
		helpers.assert_nil(Package.shared_lua_prefix("/nonexistent/linux"))
		helpers.assert_nil(Package.runtime_filename("/nonexistent", "_shared/core/x.lua"), "a tree without its shared half")
	end)
end)

helpers.describe("bytecode manifest: ownership schema", function()
	local SCHEMA = "#!/bin/sh\nOWNERSHIP_MANIFEST='.owned'\nOWNERSHIP_DERIVED_TREE='.derived'\nOWNERSHIP_HEX_LENGTH='64'\n"

	--- Reads the names of a tree whose schema holds one text.
	--- @param text string|nil nil for an absent schema.
	--- @return table|nil names
	--- @return number closes
	--- @return string|nil path
	local function names_of(text)
		local native, closes, opened = io.open, 0, nil
		io.open = function(path)
			opened = path
			if not text then return nil end
			return { read = function(_, format) return format == "*a" and text or nil end, close = function() closes = closes + 1 end }
		end
		local ok, names = pcall(Package.schema_names, "/tree")
		io.open = native
		if not ok then error(names, 0) end
		return names, closes, opened
	end

	helpers.it("answers the names the installer declares, and closes the file", function()
		local names, closes, opened = names_of(SCHEMA)
		helpers.assert_eq(names, { receipt = ".owned", directory = ".derived", hex_length = 64 })
		helpers.assert_eq({ closes, opened }, { 1, "/tree/linux/install/ownership_schema.sh" })
	end)

	helpers.it("answers nothing for an absent or incomplete schema", function()
		helpers.assert_nil((names_of(nil)))
		for _, line in ipairs({ "OWNERSHIP_MANIFEST='.owned'\n", "OWNERSHIP_DERIVED_TREE='.derived'\n", "OWNERSHIP_HEX_LENGTH='64'\n" }) do
			helpers.assert_nil((names_of(changed(SCHEMA, line, ""))), "without " .. line)
		end
	end)
end)

helpers.describe("bytecode manifest: rendering and parsing", function()
	helpers.it("describes a bundle that parses back to the same chunks", function()
		local text = rendered()
		helpers.assert_contains(text, "\nchunk 1 20 beef _shared/longer.lua\nbundle 21 2\n")
		local plan, reason = Package.parse(text, ROOT, RUNTIME, HEX)
		helpers.assert_nil(reason)
		helpers.assert_eq(plan, { size = 21, count = 2, offsets = { ["linux/a.lua"] = 0, ["_shared/longer.lua"] = 1 },
			lengths = { ["linux/a.lua"] = 1, ["_shared/longer.lua"] = 20 } })
	end)

	helpers.it("counts no byte in an empty bundle", function()
		helpers.assert_contains(rendered({}), "\nbundle 0 0\n")
	end)

	helpers.it("refuses a text that is not whole", function()
		local text = rendered()
		for label, partial in pairs({ ["no text"] = false, ["no last line end"] = text:sub(1, -2),
			["carriage return"] = changed(text, "\nchunk", "\r\nchunk"), ["leading carriage return"] = "\r" .. text, ["leading zero byte"] = "\0" .. text, ["zero byte"] = changed(text, "beef", "be\0ef"),
			["no end marker"] = text:gsub("\n[^\n]*\n$", "\n"), ["longer end marker"] = text:gsub("\n([^\n]*)\n$", "\nx%1\n") }) do
			helpers.assert_eq({ Package.parse(partial, ROOT, RUNTIME, HEX) }, { nil, "manifest is partial" }, label)
		end
		helpers.assert_eq({ Package.parse("x" .. text, ROOT, RUNTIME, HEX) }, { nil, "manifest format is unknown" })
	end)

	helpers.it("refuses another interpreter and says which", function()
		for field, line in pairs({ version = "runtime other", arch = "arch other", gc64 = "gc64 other" }) do
			local other = { version = RUNTIME.version, arch = RUNTIME.arch, gc64 = RUNTIME.gc64 }
			other[field] = "other"
			local plan, reason = Package.parse(Package.render(ROOT, other, ENTRIES), ROOT, RUNTIME, HEX)
			helpers.assert_eq({ plan, reason }, { nil, "manifest was compiled for another runtime (" .. other.version .. ")" }, line)
		end
	end)

	helpers.it("refuses another root, even a longer one", function()
		for _, root in ipairs({ "/opt/ap", "/opt/app2", "/elsewhere" }) do
			helpers.assert_eq({ Package.parse(rendered(), root, RUNTIME, HEX) },
				{ nil, "manifest was compiled for another root" }, root)
		end
	end)
end)

helpers.describe("bytecode manifest: malformed chunks", function()
	helpers.it("refuses a malformed chunk and names its position", function()
		local text = rendered()
		for label, case in pairs({
			["first offset"] = { changed(text, "chunk 0 1", "chunk 1 1"), 1 },
			["gap"] = { changed(text, "chunk 1 20", "chunk 2 20"), 2 },
			["overlap"] = { changed(text, "chunk 1 20", "chunk 0 20"), 2 },
			["empty chunk"] = { changed(text, "chunk 0 1 ", "chunk 0 0 "), 1 },
			["no number"] = { changed(text, "chunk 1 20", "chunk x 20"), 2 },
			["short digest"] = { changed(text, "beef", "bee"), 2 },
			["long digest"] = { changed(text, "beef", "beef0"), 2 },
			["duplicate"] = { changed(text, "_shared/longer.lua", "linux/a.lua"), 2 },
		}) do
			helpers.assert_eq({ Package.parse(case[1], ROOT, RUNTIME, HEX) },
				{ nil, "manifest chunk " .. case[2] .. " is malformed" }, label)
		end
	end)

	helpers.it("admits only Lua files below the two application trees", function()
		for _, relative in ipairs({ "linux/a.lua", "linux/a/b.lua", "linux/ab/c.lua", "_shared/a.lua", "_shared/init.lua", "linux/a..b.lua" }) do
			helpers.assert_eq((Package.parse(single(relative), ROOT, RUNTIME, HEX) or {}).count, 1, relative)
		end
		for _, relative in ipairs({ "linux/a b.lua", "linux/a\tb.lua", "linux/a\\b.lua", "linux/./a.lua", "linux/../a.lua",
			"linux//a.lua", "linux/a.luac", "linux/a.txt", "linux/.lua", "_shared/.lua", "other/abc.lua", "Linux/abcdefghijkl.lua",
			"shared/abcdefghijkl.lua" }) do
			helpers.assert_eq({ Package.parse(single(relative), ROOT, RUNTIME, HEX) },
				{ nil, "manifest chunk 1 is malformed" }, relative)
		end
	end)

	helpers.it("refuses totals that do not match the chunks", function()
		local text = rendered()
		for label, tampered in pairs({
			size = changed(text, "bundle 21 2", "bundle 20 2"), count = changed(text, "bundle 21 2", "bundle 21 1"),
			missing = changed(text, "bundle 21 2\n", ""), extra = changed(text, "bundle 21 2\n", "bundle 21 2\nbundle 21 2\n"),
			["text after the end"] = changed(text, "bundle 21 2\n", "bundle 21 2\nend\n"), empty = rendered({}),
		}) do
			helpers.assert_eq({ Package.parse(tampered, ROOT, RUNTIME, HEX) },
				{ nil, "manifest totals do not match its chunks" }, label)
		end
	end)
end)
