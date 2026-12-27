--- tests/unit/updater/engine/check/test_manager_b_publish.lua

--- ==============================================================================
--- MODULE: Download Publication (Linux)
--- DESCRIPTION:
--- What the updater keeps, says and remembers after a download ends, which
--- releases it can pin, and what remains once a staged AppImage is retired.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.manager_b_world")

local function forget_lines(h)
	for index = #h.lines, 1, -1 do h.lines[index] = nil end
end

--- How the path installer answers for a tag: it names why it refused.
local function path_refusal(h, m, path, tag)
	forget_lines(h)
	m.install_release_archive(path, tag)
	if h.said("its archive was not verified for that release") then return "unverified" end
	if h.said("Refusing an archive not authenticated") then return "unauthenticated" end
	if h.said("Automatic replacement refused for appimage installation") then return "kind" end
end

helpers.describe("publication of a finished download", function()
	helpers.it("(publish-success) remembers the verified file and its release without an error", function()
		local h, m = World.boot()
		helpers.assert_eq(h.download(), true)
		helpers.assert_eq({ h.answers[1][1], m.get_state() }, { World.STAGED.path, "available" })
		helpers.assert_nil(h.answers[1][2])
		helpers.assert_nil(h.answers[1][3])
		helpers.assert_true(not h.said("Update download failed"))
		helpers.assert_true(not h.said("Update download callback raised"))
		helpers.assert_eq(path_refusal(h, m, World.STAGED.path, "v2.0.0"), "kind")
	end)

	helpers.it("(publish-failure) says why and remembers neither file nor release", function()
		local h, m = World.boot({ held = true })
		h.download()
		h.done(nil, "checksum mismatch", "verify")
		helpers.assert_eq({ h.answers[1][2], h.answers[1][3] }, { "checksum mismatch", "verify" })
		helpers.assert_true(h.said("error Update download failed (verify): checksum mismatch."))
		helpers.assert_eq(path_refusal(h, m, World.STAGED.path, "v2.0.0"), "unverified")
	end)

	helpers.it("(publish-silent) asks nothing of a caller that gave no callback", function()
		local h, m = World.boot()
		helpers.assert_eq(m.download_release(World.RELEASE), true)
		helpers.assert_true(not h.said("Update download callback raised"))
		helpers.assert_eq(m.get_state(), "available")
	end)

	helpers.it("(publish-raising) reports a callback that raises", function()
		local h, m = World.boot()
		m.download_release(World.RELEASE, function() error("broken page", 0) end)
		helpers.assert_true(h.said("error Update download callback raised: broken page."))
	end)

	helpers.it("(publish-withdrawn) ends idle when the offer was cleared during the download", function()
		local h, m = World.boot({ held = true })
		m._test_set_cached_release(World.RELEASE)
		helpers.assert_eq(m.download_update(nil, h.callback), true)
		helpers.assert_eq(m.clear_cached_release(), true)
		h.done(nil, "cancelled", "download")
		helpers.assert_eq(m.get_state(), "idle")
	end)

	helpers.it("(publish-offer) keeps the offer that is still cached", function()
		local h, m = World.boot({ held = true })
		m._test_set_cached_release(World.RELEASE)
		m.download_update(nil, h.callback)
		h.done(nil, "offline", "download")
		helpers.assert_eq(m.get_state(), "available")
	end)
end)

helpers.describe("releases the updater can pin", function()
	helpers.it("(pin-offer) starts nothing for a cached offer without a usable tag", function()
		for index, tag in ipairs({ false, "", 5 }) do
			local h, m = World.boot()
			m._test_set_cached_release(World.release_with("tag", tag or nil))
			helpers.assert_eq(m.download_update(nil, h.callback), false, "case " .. index)
			helpers.assert_eq(h.count("stage"), 0)
		end
	end)

	helpers.it("(pin-nul) refuses a zero byte at the start of any pinned field", function()
		for _, key in ipairs({ "tag", "download_url", "checksum_url" }) do
			local h = World.boot()
			helpers.assert_eq(h.download(World.release_with(key, "\0x")), false, key)
			helpers.assert_eq(h.count("stage"), 0)
		end
	end)

	helpers.it("(pin-signature) drops a signature address opening with a zero byte", function()
		local h = World.boot()
		h.download(World.release_with("signature_url", "\0x"))
		helpers.assert_nil(h.selected.signature_url)
		h.download(World.release_with("signature_url", "https://release/sig"))
		helpers.assert_eq(h.selected.signature_url, "https://release/sig")
	end)
end)

helpers.describe("retiring a staged AppImage", function()
	helpers.it("(retire-once) discards the staged file a single time", function()
		local h, m = World.boot()
		h.download()
		helpers.assert_eq(m.clear_cached_release(), true)
		helpers.assert_eq(m.clear_cached_release(), true)
		helpers.assert_eq(h.count("discard"), 1)
	end)

	helpers.it("(retire-forgets) forgets the release of a discarded file", function()
		local outcome = { held = true }
		local h, m = World.boot(outcome)
		h.download()
		h.done(World.STAGED)
		helpers.assert_eq(h.download(), true, "a new download retires the staged file")
		helpers.assert_eq(h.count("discard"), 1)
		helpers.assert_eq(path_refusal(h, m, World.STAGED.path, "v2.0.0"), "unverified")
	end)

	helpers.it("(retire-other) keeps another verified file", function()
		local h, m = World.boot({ held = true })
		h.download()
		h.done(World.STAGED)
		m._test_set_verified_archive("/other/archive")
		h.download()
		forget_lines(h)
		m.install_update("/other/archive")
		helpers.assert_true(h.said("Automatic replacement refused for appimage installation"))
	end)
end)
