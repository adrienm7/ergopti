--- tests/unit/ai/engine/ollama/managed/test_runtime_seal_behaviour.lua

--- ==============================================================================
--- MODULE: Managed Ollama Runtime Seal Behaviour
--- DESCRIPTION:
--- Covers each refusal of the hash receipt, the exact bytes of a seal, each way
--- a seal differs from its tree, and the native seal file: its size bound, its
--- missing/unreadable answers and its write-then-rename over a fake luv.
--- ==============================================================================

local helpers = require("tests.helpers")
local MODULE = "ai.engine.ollama.runtime_seal"
local Seal = helpers.load_module(MODULE)

local ROOT = "/data/ollama"
local FILES = { ROOT .. "/bin/ollama", ROOT .. "/lib/a.so" }
local ONE, TWO, SHA = string.rep("1", 64), string.rep("2", 64), string.rep("c", 64)
local STDOUT = ONE .. "  " .. FILES[1] .. "\0" .. TWO .. "  " .. FILES[2] .. "\0"
-- [limits] ollama_runtime_seal_bytes.
local MAX_BYTES = 131072

--- Asserts a refusal: no digests, and the one closed reason.
local function refused_receipt(result, label)
	local digests, reason = Seal.digests(result, FILES)
	helpers.assert_nil(digests, label)
	helpers.assert_eq(reason, "runtime_seal_hash_failed", label)
end

--- Asserts a mismatching seal answers exactly false and its reason.
local function refused_seal(text, digests, expected, label)
	local matches, reason = Seal.matches(text, ROOT, digests, SHA)
	helpers.assert_eq(matches, false, label)
	helpers.assert_eq(reason, expected, label)
end

helpers.describe("Runtime seal hash receipt", function()
	helpers.it("admits the digests of a clean receipt", function()
		helpers.assert_eq(Seal.digests({ ok = true, exit_code = 0, stdout = STDOUT }, FILES),
			{ [FILES[1]] = ONE, [FILES[2]] = TWO })
	end)

	helpers.it("refuses a receipt with any one unsettled field, even beside a complete output", function()
		refused_receipt(nil, "no receipt")
		refused_receipt({ ok = false, exit_code = 0, stdout = STDOUT }, "a failed child")
		refused_receipt({ ok = true, exit_code = 1, stdout = STDOUT }, "a nonzero exit")
		refused_receipt({ ok = true, exit_code = 0 }, "no output")
	end)

	helpers.it("refuses an output that is not exactly one full digest per file", function()
		local second = TWO .. "  " .. FILES[2] .. "\0"
		for label, stdout in pairs({
			["a short digest"] = ONE:sub(2) .. "  " .. FILES[1] .. "\0" .. second,
			["a long digest"] = ONE .. "1  " .. FILES[1] .. "\0" .. second,
			["an unrequested file"] = ONE .. "  " .. ROOT .. "/other\0" .. second,
			["a file named twice"] = second .. second,
			["a missing file"] = second,
			["trailing bytes"] = STDOUT .. "sha256sum: warning",
			["leading bytes"] = "\\" .. STDOUT,
			["an unterminated last row"] = STDOUT:sub(1, -2),
		}) do
			refused_receipt({ ok = true, exit_code = 0, stdout = stdout }, label)
		end
	end)
end)

helpers.describe("Runtime seal contents", function()
	local DIGESTS = { [FILES[1]] = ONE, [FILES[2]] = TWO }

	helpers.it("renders the schema, the archive and the files in name order", function()
		helpers.assert_eq(Seal.NAME, "ollama.sha256.json")
		local digests, expected = {}, {}
		for index = 10, 40 do
			digests[ROOT .. "/lib/" .. index] = ONE
			expected[#expected + 1] = '"lib/' .. index .. '":"' .. ONE .. '"'
		end
		helpers.assert_eq(Seal.encode(ROOT, digests, SHA),
			'{"schema":1,"archive_sha256":"' .. SHA .. '","files":{' .. table.concat(expected, ",") .. "}}\n")
	end)

	helpers.it("seals no file outside the tree, a sibling sharing its prefix included", function()
		helpers.assert_nil(Seal.encode(ROOT, { ["/etc/passwd"] = ONE }, SHA))
		helpers.assert_nil(Seal.encode(ROOT, { [ROOT .. "-old/bin/ollama"] = ONE }, SHA))
	end)

	helpers.it("refuses each kind of unreadable or foreign seal", function()
		local text = Seal.encode(ROOT, DIGESTS, SHA)
		helpers.assert_eq(Seal.matches(text, ROOT, DIGESTS, SHA), true)
		refused_seal(nil, DIGESTS, "runtime_seal_unreadable", "no text")
		refused_seal("7", DIGESTS, "runtime_seal_unreadable", "not an object")
		refused_seal((text:gsub('"schema":1', '"schema":2')), DIGESTS, "runtime_seal_unreadable", "another schema")
		refused_seal('{"schema":1,"archive_sha256":"' .. SHA .. '"}', DIGESTS, "runtime_seal_unreadable", "no files")
		refused_seal((text:gsub(SHA, string.rep("d", 64))), DIGESTS, "runtime_seal_foreign", "another archive")
	end)

	helpers.it("refuses a tree with one file more, one file less, or one outside the root", function()
		local text = Seal.encode(ROOT, DIGESTS, SHA)
		refused_seal(text, { [FILES[1]] = ONE }, "runtime_seal_mismatch", "a file less")
		refused_seal(text, { [FILES[1]] = ONE, [FILES[2]] = TWO, [ROOT .. "/new"] = ONE }, "runtime_seal_mismatch", "a file more")
		refused_seal(text, { [FILES[1]] = ONE, ["/x/lib/a.so"] = TWO }, "runtime_seal_mismatch", "a file elsewhere")
	end)
end)

--- Loads the module over a fake luv holding files in memory.
--- @param faults table Overrides of the fake's functions.
--- @return table module, table calls In order.
--- @return table files Path -> bytes.
local function native_seal(faults)
	local calls, files, open = {}, {}, nil
	local fake = {
		fs_open = function(path, flags, mode)
			calls[#calls + 1] = { "open", path, flags, mode }
			open = path; files[path] = ""
			return 9
		end,
		fs_write = function(fd, text, offset)
			calls[#calls + 1] = { "write", fd, offset }
			files[open] = string.rep("\0", offset) .. text
			return #text
		end,
		fs_fsync = function(fd) calls[#calls + 1] = { "fsync", fd }; return true end,
		fs_close = function(fd) calls[#calls + 1] = { "close", fd }; return true end,
		fs_unlink = function(path) calls[#calls + 1] = { "unlink", path }; files[path] = nil; return true end,
		fs_rename = function(from, to)
			calls[#calls + 1] = { "rename", from, to }
			files[to], files[from] = files[from], nil
			return true
		end,
	}
	for name, fault in pairs(faults or {}) do fake[name] = fault end
	return helpers.load_module_with_dependency(MODULE, "luv", fake), calls, files
end

--- Whether a call of that name was made.
local function called(calls, name)
	for _, call in ipairs(calls) do if call[1] == name then return true end end
	return false
end

helpers.describe("Runtime seal file", function()
	helpers.it("writes a private partial file, flushes it, then renames it into place", function()
		local native, calls, files = native_seal()
		helpers.assert_eq(native.write("/r/seal", "bytes"), true)
		helpers.assert_eq(calls, {
			{ "open", "/r/seal.partial", "w", tonumber("600", 8) }, { "write", 9, 0 }, { "fsync", 9 }, { "close", 9 },
			{ "rename", "/r/seal.partial", "/r/seal" },
		})
		helpers.assert_eq(files, { ["/r/seal"] = "bytes" })
	end)

	helpers.it("reports a seal that could not be opened, without touching a descriptor", function()
		for label, open in pairs({
			refused = function() return nil, "EACCES" end,
			raised = function() error("EACCES") end,
			-- A numeric error is no descriptor.
			["raised a number"] = function() error(13, 0) end,
		}) do
			local native, calls = native_seal({ fs_open = open })
			helpers.assert_eq(native.write("/r/seal", "bytes"), false, label)
			helpers.assert_eq(calls, {}, label)
		end
	end)

	helpers.it("removes the partial file and keeps the old seal when any write step fails", function()
		for name, fault in pairs({
			fs_write = function() return 4 end,
			fs_fsync = function() return nil, "EIO" end,
			fs_close = function() return nil, "EIO" end,
		}) do
			local native, calls = native_seal({ [name] = fault })
			helpers.assert_eq(native.write("/r/seal", "bytes"), false, name)
			helpers.assert_eq(calls[#calls], { "unlink", "/r/seal.partial" }, name)
			helpers.assert_eq(called(calls, "rename"), false, name)
		end
	end)

	helpers.it("reports a refused rename, a failing removal, and a host without luv", function()
		helpers.assert_eq(native_seal({ fs_rename = function() return nil, "EIO" end }).write("/r/seal", "bytes"), false)
		-- The default port answers false itself, it does not raise into the caller.
		helpers.assert_eq(native_seal({ fs_write = function() return 0 end, fs_unlink = function() error("EIO") end })
			.write("/r/seal", "bytes"), false)
		local missing = helpers.load_module_with_dependency(MODULE, "luv", false)
		helpers.assert_eq(missing.write("/r/seal", "bytes"), false)
	end)

	helpers.it("admits only a write its port acknowledges with true", function()
		helpers.assert_eq(Seal.write("/r/seal", "bytes", { write = function() return "queued" end }), false)
		helpers.assert_eq(Seal.write("/r/seal", "bytes", { write = function() error(true, 0) end }), false)
	end)
end)

helpers.describe("Runtime seal file: bounded reads", function()
	helpers.it("reads a seal up to its byte bound and closes it", function()
		local real, content, closed, requested = io.open, nil, 0, nil
		io.open = function(path, mode)
			if path ~= "/r/seal" then return real(path, mode) end
			if type(content) == "number" then return nil, "refused", content end
			return {
				read = function(_, count)
					requested = count
					return content and content:sub(1, count)
				end,
				close = function() closed = closed + 1; return true end,
			}
		end
		local ok, failure = pcall(function()
			content = string.rep("x", MAX_BYTES)
			helpers.assert_eq(#Seal.read("/r/seal"), MAX_BYTES)
			helpers.assert_eq(closed, 1)
			helpers.assert_eq(requested, MAX_BYTES + 1, "one byte past the bound proves an oversized file")
			content = content .. "x"
			local text, reason = Seal.read("/r/seal")
			helpers.assert_nil(text)
			helpers.assert_eq(reason, "runtime_seal_unreadable")
			helpers.assert_eq(closed, 2)
			-- An empty file reads as nil.
			content = false
			text, reason = Seal.read("/r/seal")
			helpers.assert_nil(text)
			helpers.assert_eq(reason, "runtime_seal_unreadable")
			for code, expected in pairs({ [2] = "runtime_seal_missing", [1] = "runtime_seal_unreadable",
				[3] = "runtime_seal_unreadable", [13] = "runtime_seal_unreadable" }) do
				content = code
				text, reason = Seal.read("/r/seal")
				helpers.assert_nil(text)
				helpers.assert_eq(reason, expected, "errno " .. code)
			end
		end)
		io.open = real
		assert(ok, failure)
	end)
end)

return true
