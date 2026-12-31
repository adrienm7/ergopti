--- tests/unit/core/fs/test_network_volume.lua

--- ==============================================================================
--- MODULE: Network Volume Classifier And Configuration Folder Warning
--- DESCRIPTION:
--- A configuration folder on a network share made every file access of the
--- daemon's one thread wait for the network, and nothing told the user. The
--- classifier reads the statfs magic, and for FUSE the longest mount-point
--- prefix of /proc/self/mountinfo, from injected values; the warning logs and
--- posts one notice naming the folder and the menu row that moves it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Volume = require("core.fs.engine.network_volume")
local APP_FOLDER = require("core.fs._generated.app_dirs").linux.folder_name

local MOUNTINFO = table.concat({
	"22 1 8:2 / / rw,relatime shared:1 - ext4 /dev/sda2 rw",
	"40 22 0:35 / /mnt/remote rw,nosuid shared:20 - fuse.sshfs user@host:/home rw,user_id=1000",
	"41 22 0:36 / /mnt/remote2 rw shared:21 - fuse.ntfs-3g /dev/sdb1 rw",
	"42 22 0:37 / /mnt/with\\040space rw shared:22 - fuse.rclone gdrive: rw",
	"43 40 0:38 / /mnt/remote/inner rw shared:23 - fuse.ntfs-3g /dev/sdc1 rw",
}, "\n")

helpers.describe("network volume classifier", function()
	helpers.it("network-volume: every remote magic is a network filesystem", function()
		for name, magic in pairs(Volume.REMOTE_MAGIC) do
			local verdict = Volume.classify({ type = magic }, nil, "/srv/x")
			helpers.assert_eq(verdict.network, true, name)
			helpers.assert_eq(verdict.kind, name)
		end
	end)

	helpers.it("network-volume: a magic above 0x7FFFFFFF arriving signed is still recognised", function()
		local verdict = Volume.classify({ type = Volume.REMOTE_MAGIC.cifs - 4294967296 }, nil, "/srv/x")
		helpers.assert_eq(verdict.network, true)
		helpers.assert_eq(verdict.kind, "cifs")
	end)

	helpers.it("network-volume: ext4 and tmpfs are local", function()
		helpers.assert_eq(Volume.classify({ type = 0xEF53 }, nil, "/home/u").network, false)
		helpers.assert_eq(Volume.classify({ type = 0x01021994 }, nil, "/tmp").network, false)
	end)

	helpers.it("network-volume: FUSE is remote only for a network FUSE type, by longest mount prefix", function()
		local fuse = { type = Volume.FUSE_MAGIC }
		helpers.assert_eq(Volume.classify(fuse, MOUNTINFO, "/mnt/remote/cfg").kind, "fuse.sshfs")
		helpers.assert_eq(Volume.classify(fuse, MOUNTINFO, "/mnt/remote/cfg").network, true)
		helpers.assert_eq(Volume.classify(fuse, MOUNTINFO, "/mnt/remote2/cfg").network, false, "ntfs-3g is local")
		helpers.assert_eq(Volume.classify(fuse, MOUNTINFO, "/mnt/remote/inner/cfg").network, false, "the inner mount wins")
		helpers.assert_eq(Volume.classify(fuse, MOUNTINFO, "/mnt/with space/cfg").network, true, "escaped mount points")
		helpers.assert_eq(Volume.mount_fstype(MOUNTINFO, "/mnt/remoteX"), "ext4", "a prefix is matched per component")
	end)

	helpers.it("network-volume: FUSE without a mount entry stays undecided", function()
		local verdict, reason = Volume.classify({ type = Volume.FUSE_MAGIC }, nil, "/mnt/x")
		helpers.assert_nil(verdict)
		helpers.assert_contains(reason, "mount entry")
	end)

	helpers.it("network-volume: inspect reads mountinfo only for FUSE and reports a refused statfs", function()
		local reads = 0
		local ports = {
			statfs = function() return { type = 0xEF53 } end,
			realpath = function(path) return path end,
			read_mountinfo = function() reads = reads + 1; return MOUNTINFO end,
		}
		helpers.assert_eq(Volume.inspect("/home/u", ports).network, false)
		helpers.assert_eq(reads, 0)
		ports.statfs = function() return { type = Volume.FUSE_MAGIC } end
		helpers.assert_eq(Volume.inspect("/mnt/remote/cfg", ports).network, true)
		helpers.assert_eq(reads, 1)
		ports.statfs = function() return nil, "ENOENT: no such file" end
		local verdict, reason = Volume.inspect("/missing", ports)
		helpers.assert_nil(verdict)
		helpers.assert_contains(reason, "ENOENT")
	end)

	helpers.it("network-volume: inspect classifies a real local folder", function()
		local verdict = Volume.inspect(os.getenv("TMPDIR") or "/tmp")
		helpers.assert_true(verdict ~= nil, "statfs answers for the temporary folder")
	end)
end)

helpers.describe("configuration folder network warning", function()
	local Check = require("settings.engine.folder_volume")
	local i18n = { get = function(key)
		local texts = {
			["menu.global.config_folder"] = "Paths (configuration & logs)…",
			["notify.config_folder_network.title"] = "Network folder",
			["notify.config_folder_network.body"] = "{1} is on a network share; move it with « {2} ». 100%",
		}
		return assert(texts[key], key)
	end }

	helpers.it("config-folder-network: a remote folder posts one notice naming the folder and the menu row", function()
		local sent = {}
		local notifier = { send = function(body, opts) sent[#sent + 1] = { body = body, opts = opts } end }
		local network = Check.check("/mnt/share/%1/ergopti", { i18n = i18n, notifier = notifier,
			inspect = function() return { network = true, kind = "cifs" } end })
		helpers.assert_eq(network, true)
		helpers.assert_eq(#sent, 1)
		helpers.assert_eq(sent[1].body, "/mnt/share/%1/ergopti is on a network share; move it with « Paths (configuration & logs) ». 100%")
		helpers.assert_eq(sent[1].opts.title, "Network folder")
		helpers.assert_eq(sent[1].opts.level, "warning")
	end)

	helpers.it("config-folder-network: a local or undecided folder posts nothing", function()
		local sent = 0
		local notifier = { send = function() sent = sent + 1 end }
		helpers.assert_eq(Check.check("/home/u/.config/" .. APP_FOLDER, { i18n = i18n, notifier = notifier,
			inspect = function() return { network = false } end }), false)
		helpers.assert_nil(Check.check("/home/u/.config/" .. APP_FOLDER, { i18n = i18n, notifier = notifier,
			inspect = function() return nil, "statfs refused" end }))
		helpers.assert_eq(sent, 0)
	end)
end)
