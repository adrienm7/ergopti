--- tests/unit/core/fs/engine/test_corrupt_aside.lua

--- ==============================================================================
--- MODULE: Corrupt Source Set-Aside
--- DESCRIPTION:
--- A settings file the driver cannot read is moved aside, never lost and never
--- written over an older set-aside. Real files prove the names and the bytes;
--- a replaced move proves which refusals end the search.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local Aside = require("core.fs.engine.corrupt_aside")
local Move = require("core.fs.engine.no_replace_move")

--- Writes a file whole.
--- @param path string
--- @param text string
local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(text))
	assert(handle:close())
end

--- Reads a file whole, nil when it does not exist.
--- @param path string
--- @return string|nil
local function read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Runs a body on a source path in its own folder, then removes the folder.
--- @param body function Receives the source path.
local function with_source(body)
	local dir = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-aside-XXXXXX"))
	local ok, err = pcall(body, dir .. "/store.json")
	assert(os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'"))
	if not ok then error(err, 0) end
end

--- Runs a body with a replaced move that records each candidate.
--- @param answer function(index) -> what move returns for the nth candidate.
--- @param body function Receives the candidate list.
local function with_move(answer, body)
	local original, candidates = Move.move, {}
	Move.move = function(_, candidate)
		candidates[#candidates + 1] = candidate
		return answer(#candidates)
	end
	local ok, err = pcall(body, candidates)
	Move.move = original
	if not ok then error(err, 0) end
end

helpers.describe("corrupt source set aside", function()
	helpers.it("keeps every unreadable version under its own name", function()
		with_source(function(path)
			for index, name in ipairs({ ".corrupt", ".corrupt.1", ".corrupt.2" }) do
				write(path, "broken " .. index)
				local aside, failure = Aside.preserve(path)
				helpers.assert_eq(aside, path .. name)
				helpers.assert_nil(failure)
				helpers.assert_nil(read(path), "the owner starts from an empty place")
			end
			helpers.assert_eq(read(path .. ".corrupt"), "broken 1")
			helpers.assert_eq(read(path .. ".corrupt.1"), "broken 2")
			helpers.assert_eq(read(path .. ".corrupt.2"), "broken 3")
		end)
	end)

	helpers.it("reports a refusal that another name would not solve", function()
		with_move(function(index) if index == 1 then return false, "EEXIST" end return false, 13 end, function(candidates)
			helpers.assert_eq({ Aside.preserve("/x/store") }, { nil, "13" })
			helpers.assert_eq(candidates, { "/x/store.corrupt", "/x/store.corrupt.1" })
		end)
	end)

	helpers.it("reports a move that raises", function()
		with_move(function() error("native failure", 0) end, function(candidates)
			helpers.assert_eq({ Aside.preserve("/x/store") }, { nil, "native failure" })
			helpers.assert_eq(#candidates, 1)
		end)
	end)

	helpers.it("needs a source path", function()
		with_move(function() return true end, function(candidates)
			for _, path in ipairs({ "", 12, false }) do
				local ok, err = pcall(Aside.preserve, path)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "source path")
			end
			helpers.assert_eq(candidates, {})
		end)
	end)
end)
