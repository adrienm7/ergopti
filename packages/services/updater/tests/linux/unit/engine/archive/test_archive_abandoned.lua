--- tests/unit/updater/engine/archive/test_archive_abandoned.lua

--- ==============================================================================
--- MODULE: Abandoned Archive Folder Tests
--- DESCRIPTION:
--- Real folders in a scratch temporary directory: the next start removes what a
--- given-up disposal marked, and nothing else. A folder without the mark may
--- belong to a running installation.
--- ==============================================================================

local helpers = require("tests.helpers")
local Abandoned = require("updater.engine.archive_abandoned")

local HEX = "0123456789abcdef0123456789abcdef"
local ARCHIVE = "ergopti-linux.tar.gz"

local function write(path, text)
	local file = assert(io.open(path, "w"))
	file:write(text)
	file:close()
end

local function exists(path) return require("luv").fs_lstat(path) ~= nil end

--- Runs `body` over a fresh temporary folder, then removes it.
local function scratch(body)
	local uv = require("luv")
	local root = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-abandoned-XXXXXX"))
	local ok, err = pcall(body, root, uv)
	os.execute("rm -rf '" .. root:gsub("'", "'\\''") .. "'")
	if not ok then error(err, 0) end
end

--- One private transfer folder holding its archive.
local function folder(root, uv, name)
	local path = root .. "/" .. (name or (".ergopti-transfer-" .. HEX))
	assert(uv.fs_mkdir(path, 448))
	write(path .. "/" .. ARCHIVE, "archive")
	return path
end

helpers.describe("Abandoned archive folders", function()
	helpers.it("removes a marked folder and its archive at the next start", function()
		scratch(function(root, uv)
			local path = folder(root, uv)
			helpers.assert_eq(Abandoned.mark(path .. "/" .. ARCHIVE, ARCHIVE), true)
			helpers.assert_eq(Abandoned.sweep(root), 1)
			helpers.assert_eq(exists(path), false)
			helpers.assert_eq(Abandoned.sweep(root), 0)
		end)
	end)

	helpers.it("never touches a folder without the mark", function()
		scratch(function(root, uv)
			local path = folder(root, uv)
			helpers.assert_eq(Abandoned.sweep(root), 0)
			helpers.assert_eq(exists(path .. "/" .. ARCHIVE), true)
		end)
	end)

	helpers.it("keeps a file the mark does not name, with its folder and mark", function()
		scratch(function(root, uv)
			local path = folder(root, uv)
			write(path .. "/foreign", "not ours")
			Abandoned.mark(path .. "/" .. ARCHIVE, ARCHIVE)
			helpers.assert_eq(Abandoned.sweep(root), 0)
			helpers.assert_eq(exists(path .. "/" .. ARCHIVE), false, "our archive is reclaimed")
			helpers.assert_eq(exists(path .. "/foreign"), true)
			assert(uv.fs_unlink(path .. "/foreign"))
			helpers.assert_eq(Abandoned.sweep(root), 1)
			helpers.assert_eq(exists(path), false)
		end)
	end)
end)

helpers.describe("Abandoned archive folders left alone", function()
	helpers.it("leaves other names, links and marks that name a path alone", function()
		scratch(function(root, uv)
			local other = folder(root, uv, ".ergopti-transfer-" .. HEX:sub(2))
			Abandoned.mark(other .. "/" .. ARCHIVE, ARCHIVE)
			local outside = folder(root, uv, "outside")
			Abandoned.mark(outside .. "/" .. ARCHIVE, ARCHIVE)
			assert(uv.fs_symlink(outside, root .. "/.ergopti-transfer-" .. HEX))
			local escaping = folder(root, uv, ".ergopti-transfer-" .. HEX:reverse())
			write(escaping .. "/" .. Abandoned.MARK, "../outside/" .. ARCHIVE)
			helpers.assert_eq(Abandoned.sweep(root), 0)
			for _, kept in ipairs({ other, outside, escaping }) do
				helpers.assert_eq(exists(kept .. "/" .. ARCHIVE), true)
			end
		end)
	end)

	helpers.it("marks nothing without a displayed path or a plain name", function()
		helpers.assert_eq(Abandoned.mark(nil, ARCHIVE), false)
		helpers.assert_eq(Abandoned.mark("/nowhere/at/all/" .. ARCHIVE, ARCHIVE), false)
		helpers.assert_eq(Abandoned.mark("/tmp/x", "a/b"), false)
		helpers.assert_eq(Abandoned.sweep("relative"), 0)
	end)

	helpers.it("sweeps the temporary folder when the updater starts, and survives its failure", function()
		local Transport = require("tests.support.updater.release_transport")
		for _, failing in ipairs({ false, true }) do
			local h = Transport.boot()
			local Live = require("updater.engine.archive_abandoned")
			local sweep, swept = Live.sweep, {}
			Live.sweep = function(parent)
				swept[#swept + 1] = parent
				assert(not failing, "unreadable temporary folder")
				return 0
			end
			local path = os.tmpname()
			local ok, err = pcall(function()
				h.manager.installed_channel = function() return "main" end
				h.manager.current_version = function() return "v1.0.0" end
				h.manager.init({ config_path = path })
				h.manager.stop_background_checks()
			end)
			Live.sweep = sweep
			os.remove(path)
			helpers.assert_eq(ok, true, tostring(err))
			helpers.assert_eq(swept, { Live.parent() })
		end
	end)
end)
