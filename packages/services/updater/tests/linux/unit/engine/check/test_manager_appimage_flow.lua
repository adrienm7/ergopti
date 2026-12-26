--- tests/unit/updater/engine/check/test_manager_appimage_flow.lua

--- ==============================================================================
--- MODULE: AppImage Replacement Admission and File Ports (Linux)
--- DESCRIPTION:
--- The swap happens only for the staged file the user still asked for, on the
--- next loop turn; the replacement reads and writes real files.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")

local IMAGE = "/home/user/Apps/App.AppImage"
local STAGED = { path = "/home/user/Apps/.stage.part", tag = "v2.0.0", target = { path = IMAGE } }
local RELEASE = { tag = "v2.0.0", download_url = "u", checksum_url = "c" }

--- An AppImage installation whose replacement the test answers.
local function boot(outcome, setup)
	outcome = outcome or {}
	local h = Transport.boot(setup)
	local m = h.manager
	h.context = { kind = "appimage", launcher = IMAGE, appimage = IMAGE }
	m._resolve_installation = function() return h.context end
	h.calls, h.installed = {}, {}
	m._appimage_flow = {
		refusal = function() return nil, outcome.refusal end,
		stage = function(release, image, done, progress)
			h.calls[#h.calls + 1] = { "stage", image }
			h.done, h.progress, h.selected = done, progress, release
			if outcome.held then return outcome.started ~= false end
			done(outcome.staged ~= false and STAGED or nil, outcome.err, outcome.stage)
			return true
		end,
		commit = function() h.calls[#h.calls + 1] = { "commit" }; return outcome.installed ~= false, outcome.detail end,
		discard = function() h.calls[#h.calls + 1] = { "discard" } end,
		cancel = function() h.calls[#h.calls + 1] = { "cancel" } end,
	}
	function h.download(progress) return m.download_release(RELEASE, function() end, nil, progress) end
	function h.install(path, admission)
		return m.install_update_async(path or STAGED.path, function(...) h.installed[#h.installed + 1] = { ... } end,
			admission or function() return true end)
	end
	return h, m
end

local function committed(h)
	for _, call in ipairs(h.calls) do if call[1] == "commit" then return true end end
	return false
end

helpers.describe("AppImage download", function()
	helpers.it("(appimage-download) stages the pinned release and reports progress", function()
		local h, m = boot({ held = true })
		local progress = function() end
		helpers.assert_eq(h.download(progress), true)
		helpers.assert_eq({ h.calls[1][2], h.progress == progress, h.selected.tag, m.get_state() },
			{ IMAGE, true, "v2.0.0", "downloading" })
		helpers.assert_eq(h.download(), false, "one at a time")
		h.done(STAGED)
		helpers.assert_eq(m.get_state(), "available")
		helpers.assert_eq(h.download(), true)
		helpers.assert_eq(h.calls[2][1], "discard", "the earlier staged file is removed")
	end)

	helpers.it("(appimage-download) refuses a release or route it cannot pin", function()
		local h, m = boot()
		helpers.assert_eq(m.download_release({ tag = "v\0", download_url = "u", checksum_url = "c" }), false)
		helpers.assert_eq(#h.calls, 0)
		local idle, idle_m = boot({ held = true, started = false })
		helpers.assert_eq(idle.download(), false)
		helpers.assert_eq(#idle.calls, 1)
		local other = boot()
		other.context = { kind = "appimage" }
		other.download()
		helpers.assert_nil(other.calls[1][2])
		helpers.assert_true(idle_m.get_state() ~= nil)
	end)

	helpers.it("(appimage-cancel) does nothing to a download that is not running", function()
		local h, m = boot({ held = true })
		h.download()
		helpers.assert_eq(m.cancel_update(), true)
		helpers.assert_eq({ h.calls[#h.calls][1], m.get_state() }, { "cancel", "idle" })
		helpers.assert_eq(h.download(), true)
	end)
end)

helpers.describe("AppImage replacement", function()
	helpers.it("(appimage-admission) swaps only the staged file that is still wanted", function()
		local h, m = boot()
		h.download()
		helpers.assert_eq(h.install("/other"), false)
		helpers.assert_eq(m.install_release_archive_async(STAGED.path, "v9", function() end, function() return true end), false)
		helpers.assert_eq(m.install_release_archive_async(STAGED.path, "v2.0.0", nil, function() return true end), false)
		helpers.assert_eq(m.install_release_archive_async(STAGED.path, "v2.0.0", function() end), false)
		for _, admission in ipairs({ function() return false end, function() return 1 end, function() error("x") end }) do
			helpers.assert_eq(h.install(nil, admission), false)
		end
		for _, context in ipairs({ { kind = "standalone", launcher = IMAGE }, { kind = "appimage" } }) do
			h.context = context
			helpers.assert_eq(h.install(), false)
		end
		m._resolve_installation = function() error("gone") end
		helpers.assert_eq(h.install(), false)
		helpers.assert_true(not committed(h))
		helpers.assert_eq(m.get_state(), "available")
	end)

	helpers.it("(appimage-swap) remembers the user's file and tells the outcome", function()
		local h, m = boot({ detail = "kept" })
		m._appimage_defer = false
		h.download()
		helpers.assert_eq(h.install(), true)
		helpers.assert_eq(h.installed, { { true, "kept" } })
		helpers.assert_eq({ m.installed_launcher(), m.installed_root(), m.get_state() }, { IMAGE, IMAGE, "idle" })
		helpers.assert_eq(h.install(), false)
		local failed, failed_m = boot({ installed = false, detail = "read only" })
		failed_m._appimage_defer = false
		failed.download()
		failed_m._test_set_cached_release(RELEASE)
		failed.install()
		helpers.assert_eq(failed.installed, { { false, "read only" } })
		helpers.assert_eq(failed_m.get_state(), "available")
		helpers.assert_true(failed.said("error AppImage replacement failed: read only."))
		helpers.assert_nil(failed_m.installed_launcher())
	end)

	helpers.it("(appimage-deferred) swaps on the next loop turn, or not at all", function()
		local timer = { HAS_ASYNC = true, armed = true }
		function timer.after(delay, fn) timer.delay, timer.fn = delay, fn; return { armed = timer.armed } end
		function timer.cancel() return true end
		local h, m = boot({}, { timer = timer })
		h.download()
		helpers.assert_eq(h.install(), true)
		helpers.assert_eq({ timer.delay, committed(h), m.get_state() }, { 0, false, "installing" })
		timer.fn()
		helpers.assert_true(committed(h))
		timer.armed = false
		local refused, refused_m = boot({}, { timer = timer })
		refused.download()
		helpers.assert_eq(refused.install(), false)
		helpers.assert_eq({ refused_m.get_state(), committed(refused) }, { "idle", false })
	end)

	helpers.it("(appimage-refusal) names why it cannot replace itself", function()
		local h, m = boot({ refusal = "folder_not_writable" })
		helpers.assert_eq(m.installation_refusal(), "folder_not_writable")
		local plain, plain_m = boot()
		helpers.assert_nil(plain_m.installation_refusal())
		plain_m._test_set_cached_release({ tag = "v2", check_only = true })
		helpers.assert_eq(plain_m.installation_refusal(), "no_release_asset")
		plain.context = { kind = "standalone" }
		helpers.assert_nil(plain_m.installation_refusal())
		plain_m._resolve_installation = function() return nil end
		helpers.assert_nil(plain_m.installation_refusal())
		helpers.assert_eq(plain_m.installation_kind(), "unmanaged")
		helpers.assert_true(h ~= plain)
	end)
end)

helpers.describe("AppImage updater ports", function()
	--- The ports the manager hands the real replacement module.
	local function ports()
		local Update = require("updater.engine.appimage_update")
		local real, given = Update.new, nil
		Update.new = function(value) given = value; return { refusal = function() return {} end } end
		local h, m = boot()
		m._appimage_flow = nil
		local ok, err = pcall(m.installation_refusal)
		Update.new = real
		assert(ok, err)
		return given, h, m
	end

	helpers.it("(appimage-ports) reads, renames and removes real files", function()
		local given, _, m = ports()
		local path = os.tmpname()
		local handle = assert(io.open(path, "wb"))
		handle:write("image")
		handle:close()
		local fs = given.fs
		helpers.assert_eq({ fs.stat(path).size, fs.lstat(path).type, type(fs.realpath(path)) }, { 5, "file", "string" })
		helpers.assert_eq(fs.chmod(path, 320), true)
		helpers.assert_eq({ fs.access(path, "R"), fs.access(path .. ".none", "R") }, { true, false })
		local fd = fs.open(path, "r", 384)
		helpers.assert_eq(fs.read(fd, 5, 0), "image")
		helpers.assert_eq(fs.close(fd), true)
		fd = fs.open(path, "r", 384)
		helpers.assert_eq(fs.fsync(fd), true)
		fs.close(fd)
		helpers.assert_eq(fs.link(path, path .. ".link"), true)
		helpers.assert_eq(fs.rename(path, path .. ".new"), true)
		helpers.assert_nil(fs.stat(path))
		helpers.assert_eq(fs.unlink(path .. ".new"), true)
		helpers.assert_eq(fs.unlink(path .. ".link"), true)
		helpers.assert_eq({ given.asset_name, given.owner }, { m.LINUX_APPIMAGE_NAME, "updater.appimage" })
		helpers.assert_true(given.timeouts.checksum_ms > 0 and given.timeouts.download_ms > 0 and given.timeouts.hash_ms > 0)
		helpers.assert_true(given.max_download_bytes > given.max_checksum_bytes and given.pid >= 0)
	end)

	helpers.it("(appimage-checksum) binds the digest to the AppImage alone", function()
		local given, _, m = ports()
		local digest = string.rep("Ab", 32)
		for _, line in ipairs({ digest .. "  " .. m.LINUX_APPIMAGE_NAME .. "\n", digest .. " *" .. m.LINUX_APPIMAGE_NAME }) do
			helpers.assert_eq(given.parse_checksum(line), digest:lower())
		end
		for _, line in ipairs({ digest .. "  other.AppImage", "ab  " .. m.LINUX_APPIMAGE_NAME, "no digest" }) do
			helpers.assert_eq({ given.parse_checksum(line) }, { nil, "checksum record does not bind the canonical AppImage" })
		end
		helpers.assert_eq({ given.parse_checksum(nil) }, { nil, "checksum response is not text" })
		helpers.assert_eq({ m._parse_checksum(digest .. "  " .. m.LINUX_ASSET_NAME) }, { digest:lower() })
		for _, line in ipairs({ digest .. "  x.tar.gz", "ab  " .. m.LINUX_ASSET_NAME, "none",
			digest .. "0  " .. m.LINUX_ASSET_NAME }) do
			helpers.assert_eq({ m._parse_checksum(line) },
				{ nil, "checksum record does not bind the canonical Linux bundle" })
		end
		helpers.assert_eq({ m._parse_checksum(7) }, { nil, "checksum response is not text" })
	end)
end)
