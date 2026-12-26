--- tests/unit/updater/engine/check/test_manager_release_offer.lua

--- ==============================================================================
--- MODULE: Offered Release (Linux)
--- DESCRIPTION:
--- Which release of a list is offered and what may be downloaded for it: only
--- files of this repository's release path, and for a feed only announced.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")

local function gate(name, key)
	return { signature_name = function() return name end, has_key = function() return key ~= false end }
end

--- A manager of one installation kind running one version.
local function boot(kind, current, channel)
	local h = Transport.boot()
	local m = h.manager
	m.current_version = function() return current or "v1.0.0" end
	m.installed_channel = function() return channel or "main" end
	m._resolve_installation = function() return { kind = kind or "standalone" } end
	m._signature_gate = gate("bundle.sig")
	m._appimage_signature_gate = gate("image.sig")
	return h, m
end

local function url(m, tag, name) return m.releases_page_url() .. "/download/" .. tag .. "/" .. name end

--- One release object publishing the named assets.
local function release(m, tag, names, extra)
	local assets = {}
	for index, name in ipairs(names) do
		assets[index] = string.format('{"name":"%s","size":%d,"browser_download_url":"%s"}', name, 100 + index,
			url(m, tag, name))
	end
	return string.format('{"tag_name":"%s","published_at":"2026-01-01T00:00:00Z","prerelease":true,"body":"Notes",'
		.. '"assets":[%s]%s}', tag, table.concat(assets, ","), extra or "")
end

local function bundle(m) return { m.LINUX_ASSET_NAME, m.LINUX_CHECKSUM_ASSET_NAME, "bundle.sig" } end
local function image(m) return { m.LINUX_APPIMAGE_NAME, m.LINUX_APPIMAGE_CHECKSUM_NAME, "image.sig" } end

helpers.describe("installable release record", function()
	helpers.it("(record-bundle) binds the three bundle files of the release's own tag", function()
		local _, m = boot()
		helpers.assert_eq(m.release_record(release(m, "v2.0.0", bundle(m))), {
			tag = "v2.0.0", notes = "Notes", download_url = url(m, "v2.0.0", m.LINUX_ASSET_NAME),
			checksum_url = url(m, "v2.0.0", m.LINUX_CHECKSUM_ASSET_NAME),
			signature_url = url(m, "v2.0.0", "bundle.sig"), published_at = "2026-01-01T00:00:00Z", prerelease = true })
		helpers.assert_nil(m.release_record(release(m, "v2.0.0", { m.LINUX_ASSET_NAME, m.LINUX_CHECKSUM_ASSET_NAME })).signature_url)
		m._signature_gate = gate(nil)
		helpers.assert_nil(m.release_record(release(m, "v2.0.0", bundle(m))).signature_url)
	end)

	helpers.it("(record-appimage) takes the AppImage's own files", function()
		local _, m = boot("appimage")
		local record = m.release_record(release(m, "v2.0.0", image(m)))
		helpers.assert_eq({ record.download_url, record.checksum_url, record.signature_url },
			{ url(m, "v2.0.0", m.LINUX_APPIMAGE_NAME), url(m, "v2.0.0", m.LINUX_APPIMAGE_CHECKSUM_NAME),
				url(m, "v2.0.0", "image.sig") })
		helpers.assert_nil(m.release_record(release(m, "v2.0.0", bundle(m))))
	end)

	helpers.it("(record-refused) refuses a release without its tag or either file", function()
		local h, m = boot()
		for _, body in ipairs({ "", 7, release(m, "v2.0.0", { m.LINUX_ASSET_NAME }),
			release(m, "v2.0.0", { m.LINUX_CHECKSUM_ASSET_NAME }), release(m, "", bundle(m)) }) do
			helpers.assert_nil(m.release_record(body), tostring(body))
		end
		local elsewhere = release(m, "v2.0.0", bundle(m)):gsub("/download/v2%.0%.0/", "/download/v1.9.9/")
		helpers.assert_nil(m.release_record(elsewhere))
		helpers.assert_true(h.said("refused: it is not served from this repository's release path."))
	end)

	helpers.it("(record-feed) builds a feed release only with a key, requiring the signature", function()
		local _, m = boot()
		local record = m.feed_release_record("v2.0.0")
		helpers.assert_eq(record, { tag = "v2.0.0", notes = "", download_url = url(m, "v2.0.0", m.LINUX_ASSET_NAME),
			checksum_url = url(m, "v2.0.0", m.LINUX_CHECKSUM_ASSET_NAME), signature_url = url(m, "v2.0.0", "bundle.sig"),
			signature_required = true, published_at = "", prerelease = false })
		for _, tag in ipairs({ "", "v2/../x", "a b", 7 }) do
			helpers.assert_nil(m.feed_release_record(tag), tostring(tag))
		end
		helpers.assert_eq(m.feed_install_available(), true)
		for _, refusing in ipairs({ gate(nil), gate("bundle.sig", false),
			{ signature_name = function() return "bundle.sig" end, has_key = function() return "yes" end } }) do
			m._signature_gate = refusing
			helpers.assert_nil(m.feed_release_record("v2.0.0"))
		end
		helpers.assert_eq(m.feed_install_available(), false)
		local _, app = boot("appimage")
		helpers.assert_eq(app.feed_release_record("v2.0.0").download_url, url(app, "v2.0.0", app.LINUX_APPIMAGE_NAME))
	end)
end)

helpers.describe("offered release", function()
	local function offer(m, body, check_only)
		return { m._process_release_response(body, "main", check_only) }
	end

	helpers.it("(offer-new) keeps the newest installable release with its files", function()
		local h, m = boot()
		local list = "[" .. release(m, "v2.0.0", bundle(m)) .. "]"
		helpers.assert_eq(offer(m, list), { true })
		local cached = m.get_cached_release()
		helpers.assert_eq({ cached.tag, cached.notes, cached.download_url, cached.checksum_url, cached.signature_url,
			cached.published_at, cached.prerelease, cached.size },
			{ "v2.0.0", "Notes", url(m, "v2.0.0", m.LINUX_ASSET_NAME), url(m, "v2.0.0", m.LINUX_CHECKSUM_ASSET_NAME),
				url(m, "v2.0.0", "bundle.sig"), "2026-01-01T00:00:00Z", true, 101 })
		helpers.assert_eq(m.get_state(), "available")
		helpers.assert_true(h.said("info New release available: v2.0.0 (current: v1.0.0)."))
	end)

	helpers.it("(offer-none) says up to date and forgets what was offered", function()
		local h, m = boot("standalone", "v2.0.0")
		m._test_set_cached_release({ tag = "v9" })
		helpers.assert_eq(offer(m, "[" .. release(m, "v2.0.0", bundle(m)) .. "]"), { false })
		helpers.assert_eq({ m.get_cached_release(), m.get_state() }, { nil, "idle" })
		helpers.assert_true(h.said("info Update check result: up to date (current v2.0.0, latest v2.0.0)."))
		for _, body in ipairs({ "[]", "{}", "portal", "[" .. release(m, "v3.0.0", { "setup.exe" }) .. "]" }) do
			m._test_set_cached_release({ tag = "v9" })
			helpers.assert_eq(offer(m, body), { false }, body)
			helpers.assert_eq({ m.get_cached_release(), m.get_state() }, { nil, "idle" })
		end
		helpers.assert_true(h.said("info Update check result: no release with a Linux artifact on channel 'main' yet."))
	end)

	helpers.it("(offer-local) offers the latest release to a source checkout", function()
		local _, m = boot("standalone", "local")
		helpers.assert_eq(offer(m, "[" .. release(m, "v0.0.1", bundle(m)) .. "]"), { true })
	end)

	helpers.it("(offer-broken) refuses a release lacking the bundle or its checksum", function()
		for _, names in ipairs({ 1, 2 }) do
			local h, m = boot()
			local published = { ({ m.LINUX_ASSET_NAME, m.LINUX_CHECKSUM_ASSET_NAME })[names] }
			if names == 2 then published[2] = m.LINUX_APPIMAGE_NAME end
			m._test_set_cached_release({ tag = "v9" })
			helpers.assert_eq(offer(m, "[" .. release(m, "v2.0.0", published) .. "]"), { false, "no_asset" })
			helpers.assert_eq({ m.get_cached_release(), m.get_state() }, { nil, "idle" })
			helpers.assert_true(h.said("error Release v2.0.0 lacks the canonical Linux bundle or checksum"))
		end
	end)

	helpers.it("(offer-appimage) only announces a release an AppImage cannot take", function()
		local h, m = boot("appimage")
		helpers.assert_eq(offer(m, "[" .. release(m, "v2.0.0", bundle(m)) .. "]"), { true })
		helpers.assert_eq(m.get_cached_release(), { tag = "v2.0.0", notes = "Notes", download_url = "",
			checksum_url = "", published_at = "2026-01-01T00:00:00Z", prerelease = true, check_only = true })
		helpers.assert_eq(m.get_state(), "available")
		helpers.assert_true(h.said("warn Release v2.0.0 publishes no " .. m.LINUX_APPIMAGE_NAME))
		local _, full = boot("appimage")
		offer(full, "[" .. release(full, "v2.0.0", image(full)) .. "]")
		helpers.assert_eq(full.get_cached_release().size, 101)
		helpers.assert_eq(full.get_cached_release().download_url, url(full, "v2.0.0", full.LINUX_APPIMAGE_NAME))
	end)

	helpers.it("(offer-feed) announces a feed release without anything to download", function()
		local h, m = boot()
		helpers.assert_eq(offer(m, "[" .. release(m, "v2.0.0", bundle(m)) .. "]", true), { true })
		helpers.assert_eq(m.get_cached_release(), { tag = "v2.0.0", notes = "", download_url = "", checksum_url = "",
			published_at = "2026-01-01T00:00:00Z", prerelease = false, check_only = true })
		helpers.assert_eq(m.get_state(), "available")
		helpers.assert_true(h.said("info New release available (public feed, check only): v2.0.0 (current: v1.0.0)."))
	end)
end)
