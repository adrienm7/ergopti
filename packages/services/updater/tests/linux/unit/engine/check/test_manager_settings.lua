--- tests/unit/updater/engine/check/test_manager_settings.lua

--- ==============================================================================
--- MODULE: Updater Settings (Linux)
--- DESCRIPTION:
--- The shared defaults the updater refuses to run with, and what a person's
--- config.toml may set: a value it cannot use is named and replaced by the
--- default, a value it cannot save changes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")
local Json = require("core.text.engine.json")

local function shared_defaults()
	local path = require("core.fs.engine.paths").shared("updater/data/defaults.json")
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return Json.decode(text)
end

--- Loads a manager over changed defaults and returns why it refused, if it did.
local function load(change)
	local defaults = shared_defaults()
	change(defaults)
	return Transport.boot({ defaults = Json.encode(defaults), may_fail = true })
end

local function refuses(change, text)
	local h = load(change)
	helpers.assert_true(h.load_error ~= nil, "loaded although " .. text)
	helpers.assert_contains(h.load_error, text)
end

helpers.describe("shared updater defaults", function()
	helpers.it("(defaults-list) refuses a release list that is not the API of the repository", function()
		for _, url in ipairs({ 7, "https://api.github.com/repos/o/r/releases",
			"https://example.com/repos/{owner}/{repo}/releases", "http://api.github.com/{owner}/{repo}" }) do
			refuses(function(d) d.update_check.releases_url = url end,
				"updater defaults do not declare update_check.releases_url")
		end
		refuses(function(d) d.update_check = nil end, "update_check.releases_url")
	end)

	helpers.it("(defaults-state) refuses missing or shared storage keys and a bad timing", function()
		for _, key in ipairs({ "", 7 }) do
			refuses(function(d) d.check_state.storage_key = key end, "check_state.storage_key")
			refuses(function(d) d.check_state.list_storage_key = key end, "check_state.list_storage_key")
		end
		refuses(function(d) d.check_state.list_storage_key = d.check_state.storage_key end,
			"distinct check_state.list_storage_key")
		refuses(function(d) d.check_state = nil end, "check_state")
		refuses(function(d) d.timing.check_interval_presets = {} end, "updater defaults declare an invalid timing: ")
	end)

	helpers.it("(defaults-assets) refuses an asset name that is not one safe file", function()
		for _, case in ipairs({ { "linux_bundle", "x.zip" }, { "linux_bundle", "a/b.tar.gz" }, { "linux_bundle", 7 },
			{ "linux_bundle", "a b.tar.gz" }, { "linux_appimage", "x.zip" }, { "linux_appimage", "a/b.AppImage" },
			{ "linux_appimage", 7 }, { "linux_appimage", "x.AppImage.old" } }) do
			refuses(function(d) d.release_assets[case[1]] = case[2] end, "safe release_assets." .. case[1])
		end
		refuses(function(d) d.release_assets = nil end, "safe release_assets.linux_bundle")
	end)

	helpers.it("(defaults-values) takes the repository and intervals the file declares", function()
		local h = load(function(d)
			d.github = { owner = "o", repo = "r" }
			d.timing.default_check_interval_sec = d.timing.check_interval_presets[2].seconds
			d.timing.boot_check_delay_sec = 17
		end)
		local m = h.manager
		helpers.assert_nil(h.load_error)
		helpers.assert_eq({ m.GH_OWNER, m.GH_REPO, m.BOOT_CHECK_DELAY_SEC }, { "o", "r", 17 })
		helpers.assert_eq(m.DEFAULT_INTERVAL_SEC, m.TIMING.check_interval_presets[2].seconds)
		helpers.assert_contains(m.release_api_url(), "/repos/o/r/")
		helpers.assert_eq(m.repo_info(), { owner = "o", repo = "r" })
	end)
end)

--- Runs a body over a manager whose config.toml holds text.
local function configured(text, body, setup)
	local path = os.tmpname()
	if text then
		local handle = assert(io.open(path, "w"))
		handle:write(text)
		handle:close()
	else
		os.remove(path)
	end
	local h = Transport.boot(setup)
	h.manager.installed_channel = function() return "main" end
	h.manager.current_version = function() return "v1.0.0" end
	local ok, err = pcall(function()
		h.manager.init({ config_path = path })
		h.manager.stop_background_checks()
		body(h, h.manager, path)
	end)
	os.remove(path)
	if not ok then error(err, 0) end
end

local function read(path)
	local handle = assert(io.open(path, "r"))
	local text = handle:read("*a")
	handle:close()
	return require("core.text.engine.toml_codec").decode(text)
end

helpers.describe("updater config.toml", function()
	helpers.it("(config-channel) follows the named channel, else the installed build's", function()
		configured('[updater]\nchannel = "dev"\n', function(_, m) helpers.assert_eq(m.get_channel(), "dev") end)
		for _, text in ipairs({ "[updater]\n", "updater = 7\n", "" }) do
			configured(text, function(h, m)
				helpers.assert_eq(m.get_channel(), "main", text)
				helpers.assert_true(not h.said("unknown update channel"))
			end)
		end
		configured('[updater]\nchannel = "nightly-x"\n', function(h, m)
			helpers.assert_eq(m.get_channel(), "main")
			helpers.assert_true(h.said("warn config.toml names an unknown update channel 'nightly-x'; following the installed build."))
		end)
		configured("[updater\n", function(h, m)
			helpers.assert_eq(m.get_channel(), "main")
			helpers.assert_true(h.said("error config.toml could not be parsed"))
			helpers.assert_eq(m.get_check_interval(), m.DEFAULT_INTERVAL_SEC)
		end)
		configured(nil, function(_, m)
			helpers.assert_eq({ m.get_channel(), m.get_check_interval() }, { "main", m.DEFAULT_INTERVAL_SEC })
		end)
	end)

	helpers.it("(config-interval) snaps to a preset and refuses anything else", function()
		local presets
		configured("", function(_, m)
			presets = {}
			for index, preset in ipairs(m.INTERVAL_PRESETS) do presets[index] = preset.seconds end
		end)
		configured("[updater]\ncheck_interval_seconds = " .. (presets[1] + 1) .. "\n", function(h, m)
			helpers.assert_eq(m.get_check_interval(), presets[1])
			helpers.assert_true(h.said("is not a frequency preset — using the nearest one, " .. presets[1] .. "s"))
		end)
		configured("[updater]\ncheck_interval_seconds = " .. presets[2] .. "\n", function(h, m)
			helpers.assert_eq(m.get_check_interval(), presets[2])
			helpers.assert_true(not h.said("frequency preset"))
		end)
		for _, bad in ipairs({ '"often"', "1.5", "-1" }) do
			configured("[updater]\ncheck_interval_seconds = " .. bad .. "\n", function(h, m)
				helpers.assert_eq(m.get_check_interval(), m.DEFAULT_INTERVAL_SEC, bad)
				helpers.assert_true(h.said("warn config.toml check_interval_seconds '"), bad)
			end)
		end
	end)

	helpers.it("(config-marks) marks the two keys it takes, and only those", function()
		local h = Transport.boot()
		local function marked(config)
			local marks = {}
			h.manager.mark_config_reads(config, function(a, b) marks[#marks + 1] = a .. "." .. b end)
			return marks
		end
		helpers.assert_eq(marked({ updater = { channel = "dev", check_interval_seconds = 1 } }),
			{ "updater.channel", "updater.check_interval_seconds" })
		helpers.assert_eq(marked({ updater = { channel = "nightly-x" } }), {})
		helpers.assert_eq(marked({ updater = 7 }), {})
		helpers.assert_eq(marked({}), {})
		for _, args in ipairs({ { {}, nil }, { "x", print } }) do
			local ok, reason = pcall(h.manager.mark_config_reads, args[1], args[2])
			helpers.assert_eq(ok, false)
			helpers.assert_contains(reason, "needs a decoded config and a mark function")
		end
	end)

end)

helpers.describe("updater settings writes", function()
	helpers.it("(config-save) writes a new channel and interval, keeping the old one when it cannot", function()
		configured("", function(h, m, path)
			helpers.assert_eq(m.set_channel("dev"), true)
			helpers.assert_eq(read(path).updater.channel, "dev")
			helpers.assert_true(h.said("info Update channel set to 'dev' (persisted)."))
			local wanted = m.INTERVAL_PRESETS[2].seconds
			helpers.assert_eq(m.set_check_interval(wanted), true)
			helpers.assert_eq({ read(path).updater.check_interval_seconds, m.get_check_interval() }, { wanted, wanted })
			helpers.assert_eq(m.set_check_interval(wanted), true)
			assert(os.remove(path))
			assert(require("luv").fs_mkdir(path, 448))
			helpers.assert_eq(m.set_channel("main"), false)
			helpers.assert_eq(m.set_check_interval(m.INTERVAL_PRESETS[1].seconds), false)
			helpers.assert_eq({ m.get_channel(), m.get_check_interval() }, { "dev", wanted })
			helpers.assert_true(h.said("error Update channel 'main' could not be written to config.toml: "))
			helpers.assert_true(h.said("could not be written to config.toml — keeping " .. wanted .. "s: "))
			require("luv").fs_rmdir(path)
		end)
	end)

	helpers.it("(config-refused) refuses a value no channel or schedule has", function()
		configured("", function(h, m)
			for _, bad in ipairs({ "nightly-x", 7 }) do
				helpers.assert_eq(m.set_channel(bad), false)
			end
			helpers.assert_true(h.said("warn Unknown channel 'nightly-x' — keeping 'main'."))
			for _, bad in ipairs({ "1", 1.5, -1, 0 / 0 }) do
				helpers.assert_eq(m.set_check_interval(bad), false, tostring(bad))
			end
			helpers.assert_true(h.said("error Check interval '1.5' refused ("))
			helpers.assert_eq(m.get_check_interval(), m.DEFAULT_INTERVAL_SEC)
		end)
		local h = Transport.boot()
		helpers.assert_eq(h.manager.set_channel("dev"), false)
		helpers.assert_true(h.said("error Update channel 'dev' cannot be saved: the updater has no config path (init not run)."))
		helpers.assert_eq(h.manager.set_check_interval(h.manager.INTERVAL_PRESETS[2].seconds), false)
		helpers.assert_true(h.said("cannot be saved: the updater has no config path (init not run)."))
	end)

	helpers.it("(config-init) refuses a pause test that is not a function and takes the given values", function()
		local h = Transport.boot()
		local ok, reason = pcall(h.manager.init, { is_paused = true })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(reason, "updater.init: is_paused must be a function")
		local path = os.tmpname()
		h.manager.init({ config_path = path, channel = "dev", interval_sec = h.manager.INTERVAL_PRESETS[2].seconds })
		h.manager.stop_background_checks()
		helpers.assert_eq({ h.manager.get_channel(), h.manager.get_check_interval() },
			{ "dev", h.manager.INTERVAL_PRESETS[2].seconds })
		helpers.assert_true(h.said("info Updater initialised (channel=dev, interval=" .. h.manager.INTERVAL_PRESETS[2].seconds .. "s, version="))
		os.remove(path)
	end)
end)
