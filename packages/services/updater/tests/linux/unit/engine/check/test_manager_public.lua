--- tests/unit/updater/engine/check/test_manager_public.lua

--- ==============================================================================
--- MODULE: Updater Start, Cancel and Menu Row (Linux)
--- DESCRIPTION:
--- What the daemon asks at start, what Cancel removes and what the check row
--- says while each step runs.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")

--- Runs body over a manager whose installation is or is not a source checkout.
local function started(source_run, body)
	local Installation = require("core.lifecycle.engine.installation")
	local real = Installation.is_source_run
	Installation.is_source_run = function() return source_run end
	local h = Transport.boot()
	local m = h.manager
	m.current_version = function() return "v1.0.0" end
	m.installed_channel = function() return "main" end
	h.starts = 0
	m.start_background_checks = function() h.starts = h.starts + 1 end
	local path = os.tmpname()
	local ok, err = pcall(body, h, m, path)
	Installation.is_source_run = real
	os.remove(path)
	if not ok then error(err, 0) end
end

helpers.describe("updater start", function()
	helpers.it("(init-schedule) starts the automatic checks of an installed build", function()
		started(false, function(h, m, path)
			m.init({ config_path = path })
			helpers.assert_eq(h.starts, 1)
			helpers.assert_true(not h.said("Local version run from source"))
		end)
		started(true, function(h, m, path)
			m.init({ config_path = path })
			helpers.assert_eq(h.starts, 0)
			helpers.assert_true(h.said("info Local version run from source: no automatic update check."))
		end)
	end)

	helpers.it("(init-options) applies and saves the channel and interval it is given", function()
		started(false, function(_, m, path)
			local presets = m.INTERVAL_PRESETS
			m.init({ config_path = path, channel = "dev", interval_sec = 0 })
			helpers.assert_eq({ m.get_channel(), m.get_check_interval() }, { "dev", 0 })
			m.init({ config_path = path, interval_sec = -1 })
			helpers.assert_eq(m.get_check_interval(), 0, "a negative interval is not applied")
			m.init({ config_path = path, channel = "main", interval_sec = presets[2].seconds })
			helpers.assert_eq({ m.get_channel(), m.get_check_interval() }, { "main", presets[2].seconds })
		end)
	end)

	helpers.it("(init-none) takes no options at all", function()
		started(false, function(h, m)
			m.init()
			helpers.assert_eq(h.starts, 1)
		end)
	end)
end)

helpers.describe("updater cancel and menu row", function()
	helpers.it("(cancel-archive) removes the verified archive it holds", function()
		local h = Transport.boot()
		local m = h.manager
		local Fs = require("core.fs.adapters.file_system")
		helpers.assert_true(Fs ~= nil)
		local path = os.tmpname()
		m._test_set_verified_archive(path)
		helpers.assert_eq(m.cancel_update(), true)
		helpers.assert_eq(m.get_state(), "idle")
		helpers.assert_nil(io.open(path, "rb"))
		helpers.assert_eq(m.install_update(path), false)
		helpers.assert_eq(h.cancelled, { "updater" })
	end)

	helpers.it("(cancel-refused) keeps everything when a transport cannot be canceled", function()
		for _, refusing in ipairs({ "http", "digest" }) do
			local h = Transport.boot()
			local m = h.manager
			local path = os.tmpname()
			m._test_set_verified_archive(path)
			if refusing == "http" then m._http_client.cancel = function() return false end
			else m._file_digest.cancel = function() return false end end
			helpers.assert_eq(m.cancel_update(), false, refusing)
			helpers.assert_eq(m.get_state(), "available")
			local handle = assert(io.open(path, "rb"), "the archive is kept")
			handle:close()
			os.remove(path)
		end
	end)

	helpers.it("(label-steps) names downloading and installing", function()
		local Update = { stage = function() return true end, cancel = function() end, discard = function() end,
			refusal = function() end }
		local h = Transport.boot({ timer = { HAS_ASYNC = true, after = function() return { armed = true } end,
			cancel = function() return true end } })
		local m = h.manager
		local i18n = require("core.i18n.engine.i18n")
		m._resolve_installation = function() return { kind = "appimage", launcher = "/a", appimage = "/a" } end
		local done
		Update.stage = function(_, _, callback) done = callback; return true end
		m._appimage_flow = Update
		m.download_release({ tag = "v2", download_url = "u", checksum_url = "c" })
		helpers.assert_eq(m.get_menu_label(), i18n.get("menu.about.update_downloading"))
		done({ path = "/p", tag = "v2", target = { path = "/a" } })
		m.install_update_async("/p", function() end, function() return true end)
		helpers.assert_eq(m.get_menu_label(), i18n.get("menu.about.update_installing"))
		helpers.assert_true(i18n.get("menu.about.update_installing") ~= i18n.get("menu.about.update_downloading"))
	end)
end)
