--- tests/unit/updater/engine/check/test_manager_withheld.lua

--- ==============================================================================
--- MODULE: Releases Left Aside (Linux)
--- DESCRIPTION:
--- A release this computer cannot run, an asset served from elsewhere or a
--- release without a readable tag is never offered, and the log says why.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")

local function boot()
	local h = Transport.boot()
	local m = h.manager
	m.current_version = function() return "v1.0.0" end
	m.installed_channel = function() return "main" end
	m._resolve_installation = function() return { kind = "standalone" } end
	m._signature_gate = { signature_name = function() return nil end, has_key = function() return false end }
	return h, m
end

local function release(m, tag, root)
	local function asset(name)
		return string.format('{"name":"%s","browser_download_url":"%s/download/%s/%s"}', name,
			root or m.releases_page_url(), tag, name)
	end
	return string.format('{"tag_name":"%s","assets":[%s,%s]}', tag, asset(m.LINUX_ASSET_NAME),
		asset(m.LINUX_CHECKSUM_ASSET_NAME))
end

helpers.describe("releases left aside", function()
	helpers.it("(aside-system) offers the newest release this system can run and names the other", function()
		local h, m = boot()
		m.system_refusal = function(chunk)
			if chunk:find('"v3.0.0"', 1, true) then return { name = "WebKit", minimum = "9.0", current = "1.0" } end
		end
		local list = "[" .. release(m, "v3.0.0") .. "," .. release(m, "v2.0.0") .. "]"
		helpers.assert_eq({ m._process_release_response(list, "main") }, { true })
		helpers.assert_eq(m.get_cached_release().tag, "v2.0.0")
		helpers.assert_true(h.said("info Release v3.0.0 needs WebKit 9.0 and this computer has 1.0: it is not offered."))
	end)

	helpers.it("(aside-origin) never downloads an asset served from another place", function()
		local h, m = boot()
		local list = "[" .. release(m, "v2.0.0", "https://evil.invalid/releases") .. "]"
		helpers.assert_eq({ m._process_release_response(list, "main") }, { false, "no_asset" })
		helpers.assert_nil(m.get_cached_release())
		helpers.assert_true(h.said("warn Release asset '" .. m.LINUX_ASSET_NAME
			.. "' refused: it is not served from this repository's release path."))
	end)

	helpers.it("(aside-log) says nothing of a system refusal when there is none", function()
		local h, m = boot()
		m._process_release_response("[" .. release(m, "v2.0.0") .. "]", "main")
		helpers.assert_true(not h.said("it is not offered."))
		helpers.assert_true(not h.said("refused: it is not served"))
	end)
end)
