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

--- Runs `body` with every line the module logs collected as { level, tag, text }.
local function logged(body)
	local Logger = require("core.logger.engine.shim")
	local held, lines = {}, {}
	for _, level in ipairs({ "info", "warn" }) do
		held[level] = Logger[level]
		Logger[level] = function(tag, message, ...) lines[#lines + 1] = { level, tag, string.format(message, ...) } end
	end
	local ok, err = pcall(body, lines)
	for level, real in pairs(held) do Logger[level] = real end
	if not ok then error(err, 0) end
	return lines
end

local LOG = "updater.engine.archive_abandoned"

helpers.describe("Abandoned archive marks", function()
	helpers.it("marks with a hidden file and refuses a name that is no file of the folder", function()
		scratch(function(root, uv)
			local path = folder(root, uv)
			for _, name in ipairs({ "", ".", "..", Abandoned.MARK }) do
				helpers.assert_eq(Abandoned.mark(path .. "/" .. ARCHIVE, name), false, "name: " .. name)
			end
			helpers.assert_eq(exists(path .. "/" .. Abandoned.MARK), false)
			helpers.assert_eq(Abandoned.mark(path .. "/" .. ARCHIVE, ARCHIVE), true)
			helpers.assert_eq(Abandoned.MARK:sub(1, 1), ".")
		end)
	end)

	helpers.it("answers false for a mark the disk did not take", function()
		scratch(function(root, uv)
			local path = folder(root, uv)
			assert(uv.fs_symlink("/dev/full", path .. "/" .. Abandoned.MARK))
			helpers.assert_eq(Abandoned.mark(path .. "/" .. ARCHIVE, ARCHIVE), false)
		end)
	end)

	helpers.it("says when a folder cannot be marked", function()
		local lines = logged(function() Abandoned.mark("/nowhere/at/all/" .. ARCHIVE, ARCHIVE) end)
		helpers.assert_eq(lines, { { "warn", LOG, "Cannot mark the abandoned archive folder." } })
	end)
end)

helpers.describe("Abandoned archive sweep", function()
	helpers.it("says how many folders it removed, and nothing when there was none", function()
		scratch(function(root, uv)
			local path = folder(root, uv)
			Abandoned.mark(path .. "/" .. ARCHIVE, ARCHIVE)
			helpers.assert_eq(logged(function() Abandoned.sweep(root) end),
				{ { "info", LOG, "Removed 1 abandoned archive folder(s)." } })
			helpers.assert_eq(logged(function() Abandoned.sweep(root) end), {})
		end)
	end)

	helpers.it("leaves a marked folder whose name is not hexadecimal", function()
		scratch(function(root, uv)
			local path = folder(root, uv, ".ergopti-transfer-" .. ("z"):rep(#HEX))
			Abandoned.mark(path .. "/" .. ARCHIVE, ARCHIVE)
			helpers.assert_eq(Abandoned.sweep(root), 0)
			helpers.assert_eq(exists(path .. "/" .. ARCHIVE), true)
		end)
	end)

	helpers.it("sweeps nothing without an absolute folder it can read", function()
		scratch(function(root, uv)
			local path = folder(root, uv)
			Abandoned.mark(path .. "/" .. ARCHIVE, ARCHIVE)
			local relative = uv.cwd():gsub("/[^/]+", "../") .. root:sub(2)
			helpers.assert_eq(exists(relative), true)
			helpers.assert_eq(Abandoned.sweep(relative), 0)
			helpers.assert_eq(exists(path), true)
			helpers.assert_eq(Abandoned.sweep(nil), 0)
			helpers.assert_eq(Abandoned.sweep(root .. "/absent"), 0)
		end)
	end)

	helpers.it("keeps a folder whose files it cannot list, and goes on", function()
		scratch(function(root, uv)
			local path = folder(root, uv)
			Abandoned.mark(path .. "/" .. ARCHIVE, ARCHIVE)
			assert(uv.fs_chmod(path, 192))
			local ok, removed = pcall(Abandoned.sweep, root)
			assert(uv.fs_chmod(path, 448))
			helpers.assert_eq({ ok, removed }, { true, 0 })
			helpers.assert_eq(exists(path .. "/" .. Abandoned.MARK), true)
		end)
	end)

	helpers.it("holds no mark open once it was read", function()
		scratch(function(root, uv)
			local path = folder(root, uv)
			write(path .. "/foreign", "not ours")
			Abandoned.mark(path .. "/" .. ARCHIVE, ARCHIVE)
			collectgarbage("stop")
			Abandoned.sweep(root)
			local held = 0
			local scan = uv.fs_scandir("/proc/self/fd")
			for name in function() return uv.fs_scandir_next(scan) end do
				if (uv.fs_readlink("/proc/self/fd/" .. name) or ""):find(root, 1, true) then held = held + 1 end
			end
			collectgarbage("restart")
			helpers.assert_eq(held, 0)
		end)
	end)
end)
