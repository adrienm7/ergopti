--- tests/unit/core/fs/engine/test_network_volume_facts.lua

--- ==============================================================================
--- MODULE: Network Volume Facts
--- DESCRIPTION:
--- The user is told when the configuration folder sits on a network share. That
--- answer rests on the kernel's own filesystem numbers, on the mount table for
--- FUSE and on native calls that may refuse. The numbers below are the kernel's
--- (include/uapi/linux/magic.h), written again here on purpose: a wrong digit in
--- the driver's table would silence the warning for that share.
--- ==============================================================================

local helpers = require("tests.helpers")
local Volume = require("core.fs.engine.network_volume")

local FUSE = 0x65735546

--- Runs a body with a replaced luv, then puts the real one back.
--- @param value any What require("luv") answers, or nil to make it raise.
--- @param body function
local function with_luv(value, body)
	local loaded, preload = package.loaded.luv, package.preload.luv
	package.loaded.luv = value
	if value == nil then package.preload.luv = function() error("no luv in this fixture") end end
	local ok, err = pcall(body)
	package.loaded.luv, package.preload.luv = loaded, preload
	if not ok then error(err, 0) end
end

--- One mountinfo line.
--- @param point string Mount point field.
--- @param fstype string
--- @return string
local function mount(point, fstype)
	return "40 22 0:35 / " .. point .. " rw shared:20 - " .. fstype .. " source rw"
end

helpers.describe("network volume: the kernel's filesystem numbers", function()
	helpers.it("names every network filesystem by its kernel magic", function()
		for _, case in ipairs({
			{ 0x6969, "nfs" }, { 0x517B, "smb" }, { 0xFF534D42, "cifs" }, { 0xFE534D42, "smb2" },
			{ 0x01021997, "v9fs" }, { 0x5346414F, "afs" }, { 0xC36400, "ceph" }, { 0x73757245, "coda" },
			{ 0x564C, "ncp" },
			-- A 32-bit kernel hands the same word over signed.
			{ 0xFF534D42 - 2 ^ 32, "cifs" }, { 0xFE534D42 - 2 ^ 32, "smb2" },
		}) do
			helpers.assert_eq({ Volume.classify({ type = case[1] }, nil, "/srv/x") }, { { network = true, kind = case[2] } })
		end
	end)

	helpers.it("asks the mount table about each FUSE filesystem", function()
		for fstype, network in pairs({
			["fuse.sshfs"] = true, ["fuse.rclone"] = true, ["fuse.s3fs"] = true, ["fuse.gcsfuse"] = true,
			["fuse.curlftpfs"] = true, ["fuse.mergerfs"] = false, ["fuseblk"] = false,
		}) do
			helpers.assert_eq(Volume.classify({ type = FUSE }, mount("/mnt/x", fstype), "/mnt/x/cfg"),
				{ network = network, kind = fstype })
		end
	end)

	helpers.it("decides nothing without a filesystem type", function()
		for _, facts in ipairs({ false, "ext4", {}, { type = "26985" } }) do
			local verdict, reason = Volume.classify(facts, nil, "/srv/x")
			helpers.assert_nil(verdict)
			helpers.assert_contains(reason, "filesystem type")
		end
	end)
end)

helpers.describe("network volume: the mount that holds a folder", function()
	helpers.it("counts a folder that is itself the mount point", function()
		helpers.assert_eq(Volume.mount_fstype(mount("/", "ext4") .. "\n" .. mount("/mnt/x", "nfs4"), "/mnt/x"), "nfs4")
	end)

	helpers.it("takes the later of two mounts stacked on one folder", function()
		helpers.assert_eq(Volume.mount_fstype(mount("/mnt/x", "ext4") .. "\n" .. mount("/mnt/x", "fuse.sshfs"), "/mnt/x/a"), "fuse.sshfs")
	end)

	helpers.it("skips a line it cannot read instead of losing the mount already found", function()
		local good = mount("/mnt/x", "fuse.sshfs")
		for _, bad in ipairs({ "garbage", "x - nfs4 y", "40 22 0:35 / /mnt/x/a rw shared:20" }) do
			helpers.assert_eq(Volume.mount_fstype(good .. "\n" .. bad, "/mnt/x/a/b"), "fuse.sshfs", bad)
		end
	end)

	helpers.it("answers nothing without a mount table or a path", function()
		helpers.assert_nil(Volume.mount_fstype(nil, "/mnt/x"))
		helpers.assert_nil(Volume.mount_fstype(mount("/", "ext4"), nil))
	end)
end)

helpers.describe("network volume: the native facts", function()
	helpers.it("refuses a path that is not absolute before asking the kernel", function()
		local asked = 0
		local ports = { statfs = function() asked = asked + 1; return { type = 1 } end, realpath = function(path) return path end }
		for _, path in ipairs({ "relative/x", "", false, 12 }) do
			local verdict, reason = Volume.inspect(path, ports)
			helpers.assert_nil(verdict)
			helpers.assert_contains(reason, "absolute")
		end
		helpers.assert_eq(asked, 0)
	end)

	helpers.it("needs no luv when both native ports are given", function()
		with_luv(nil, function()
			helpers.assert_eq(Volume.inspect("/x", { statfs = function() return { type = 0x6969 } end,
				realpath = function(path) return path end }), { network = true, kind = "nfs" })
		end)
	end)

	helpers.it("takes from luv only the port that is missing", function()
		local asked = {}
		local uv = {
			fs_statfs = function(path) asked[#asked + 1] = "luv statfs " .. path; return { type = 0x6969 } end,
			fs_realpath = function(path) asked[#asked + 1] = "luv realpath " .. path; return "/resolved" .. path end,
		}
		with_luv(uv, function()
			Volume.inspect("/a", { statfs = function(path) asked[#asked + 1] = "own statfs " .. path; return { type = 1 } end })
			Volume.inspect("/b", { realpath = function(path) return "/own" .. path end })
			helpers.assert_eq(Volume.inspect("/c"), { network = true, kind = "nfs" })
		end)
		helpers.assert_eq(asked, { "luv realpath /a", "own statfs /resolved/a", "luv statfs /own/b",
			"luv realpath /c", "luv statfs /resolved/c" })
	end)

	helpers.it("says that statfs is unavailable on a runtime without it", function()
		for _, uv in ipairs({ { fs_realpath = function(path) return path end }, false }) do
			with_luv(uv or nil, function()
				local verdict, reason = Volume.inspect("/x")
				helpers.assert_nil(verdict)
				helpers.assert_contains(reason, "unavailable")
			end)
		end
	end)

	helpers.it("inspects the path as given when it cannot be resolved", function()
		for _, realpath in ipairs({ function() error("refused") end, function() return nil, "ENOENT" end, function() return 7 end }) do
			local asked
			Volume.inspect("/mnt/x", { realpath = realpath, statfs = function(path) asked = path; return { type = 1 } end })
			helpers.assert_eq(asked, "/mnt/x")
		end
	end)

	helpers.it("gives the native detail of a refused or raising statfs", function()
		for detail, statfs in pairs({
			["EACCES: denied"] = function() return nil, "EACCES: denied" end,
			["raised here"] = function() error("raised here") end,
		}) do
			local verdict, reason = Volume.inspect("/x", { statfs = statfs, realpath = function(path) return path end })
			helpers.assert_nil(verdict)
			helpers.assert_contains(reason, "statfs refused")
			helpers.assert_contains(reason, detail)
		end
	end)

	helpers.it("reads this process's own mount table for a FUSE folder and closes it", function()
		local table_file = assert(io.open("/proc/self/mountinfo", "rb"))
		local root_type
		for line in table_file:lines() do root_type = line:match("^%S+ %S+ %S+ %S+ / .- %- (%S+)") or root_type end
		table_file:close()
		local original, opened = io.open, {}
		io.open = function(...)
			local handle, detail, code = original(...)
			opened[#opened + 1] = handle
			return handle, detail, code
		end
		local ok, verdict = pcall(Volume.inspect, "/", { statfs = function() return { type = FUSE } end,
			realpath = function(path) return path end })
		io.open = original
		helpers.assert_true(ok, verdict)
		helpers.assert_eq(verdict.kind, root_type)
		helpers.assert_eq(#opened, 1)
		helpers.assert_eq(io.type(opened[1]), "closed file")
	end)

	helpers.it("stays undecided when the mount table cannot be read", function()
		for _, read in ipairs({ function() return nil end, function() error("refused") end }) do
			local verdict, reason = Volume.inspect("/mnt/x", { statfs = function() return { type = FUSE } end,
				realpath = function(path) return path end, read_mountinfo = read })
			helpers.assert_nil(verdict)
			helpers.assert_contains(reason, "mount entry")
		end
	end)
end)
