--- tests/unit/updater/ui/update_check/test_update_offer_download.lua

--- ==============================================================================
--- MODULE: Update Offer Download Tests
--- DESCRIPTION:
--- One offered release from its download to its outcome: the progress frames,
--- the sentence of each ending, the restart hook, the receipt of a failed
--- transfer and which late answers are ignored.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.update_check.update_check_world")

local function offered(body, setup)
	World.with(function(world)
		if setup then setup(world) end
		world.offer()
		body(world)
	end)
end

local function completed(world) return world.completed[#world.completed] end

helpers.describe("update download progress", function()
	local function frame(world, bytes)
		world.downloads[1].progress(bytes)
		return world.frames[#world.frames]
	end

	helpers.it("sends the received bytes with their share of the declared size", function()
		offered(function(world)
			local sent = frame(world, 250)
			helpers.assert_eq(sent.id, 7)
			helpers.assert_eq(sent.percent, 25)
			helpers.assert_eq(sent.detail, "menu.about.update_downloading {1} {tag}")
			helpers.assert_nil(sent.line)
			helpers.assert_eq(sent.transfer.done, 250)
			helpers.assert_eq(sent.transfer.total, 1000)
			helpers.assert_eq(world.timing_asked[1], "ui.download_progress_frame_ms")
		end)
	end)

	helpers.it("floors the share, caps it at 100 and reads a textual size", function()
		for _, case in ipairs({ { 1000, 0, 0 }, { 1000, 999, 99 }, { 3, 1, 33 }, { "200", 100, 50 },
			{ 1, 5, 100 } }) do
			offered(function(world)
				helpers.assert_eq(frame(world, case[2]).percent, case[3])
			end, function(world) world.release.size = case[1] end)
		end
	end)

	helpers.it("counts up without a share when no whole positive size is declared", function()
		for _, size in ipairs({ false, "big", 0, -4, 10.5 }) do
			offered(function(world)
				local sent = frame(world, 5)
				helpers.assert_nil(sent.percent)
				helpers.assert_nil(sent.transfer.total)
				helpers.assert_eq(sent.transfer.done, 5)
			end, function(world) world.release.size = size or nil end)
		end
	end)

	helpers.it("sends at most one frame per interval", function()
		offered(function(world)
			frame(world, 1)
			world.now = 1249
			frame(world, 2)
			helpers.assert_eq(#world.frames, 1)
			world.now = 1250
			frame(world, 3)
			helpers.assert_eq(#world.frames, 2)
			world.now = 1499
			frame(world, 4)
			helpers.assert_eq(#world.frames, 2)
		end)
	end)

	helpers.it("ignores counts that are no whole number of bytes", function()
		offered(function(world)
			for _, bytes in ipairs({ -1, 1.5, "10" }) do world.downloads[1].progress(bytes) end
			world.downloads[1].progress(nil)
			helpers.assert_eq(#world.frames, 0)
		end)
	end)
end)

helpers.describe("update download progress, part 2", function()
	helpers.it("shows nothing without a window, after the end or from a replaced attempt", function()
		offered(function(world)
			world.downloads[1].progress(5)
			helpers.assert_eq(#world.frames, 0)
		end, function(world) world.window_refused = true end)
		offered(function(world)
			world.deliver(nil, "lost")
			world.downloads[1].progress(5)
			helpers.assert_eq(#world.frames, 0)
		end)
		offered(function(world)
			world.deliver(nil, "lost")
			helpers.assert_eq(world.window.on_retry(), true)
			world.downloads[1].progress(5)
			helpers.assert_eq(#world.frames, 0)
			world.redownloads[1].progress(5)
			helpers.assert_eq(#world.frames, 1)
		end)
	end)
end)

helpers.describe("update outcome", function()
	helpers.it("installs the archive and says the restart it armed", function()
		offered(function(world)
			world.deliver("/tmp/update.tar.gz")
			helpers.assert_eq(world.installs[1], "/tmp/update.tar.gz")
			helpers.assert_eq(completed(world).id, 7)
			helpers.assert_eq(completed(world).ok, true)
			helpers.assert_eq(completed(world).message, "updater.installed_restarting v2.0.0 {tag}")
			helpers.assert_nil(completed(world).receipt)
			helpers.assert_eq(world.finished[1][1], true)
			helpers.assert_eq(world.finished[1][2], "v2.0.0")
			helpers.assert_eq(world.finished[1][3], "install")
			helpers.assert_true(world.logged("success", "Update v2.0.0 installed.") ~= nil)
			helpers.assert_eq(world.window.is_current(), false)
		end)
	end)

	helpers.it("says a refused restart and keeps the old daemon", function()
		for _, hook in ipairs({ function() return false end, function() return 1 end, false,
			function() error("hook gone") end }) do
			offered(function(world)
				world.deliver("/tmp/update.tar.gz")
				helpers.assert_eq(completed(world).message, "updater.installed_restart_refused v2.0.0 {tag}")
				helpers.assert_true(world.logged("error",
					"Update v2.0.0 is installed but the restart on it was refused; the old daemon keeps running.") ~= nil)
			end, function(world)
				if hook then world.on_finished = hook else world.ctx.on_update_finished = nil end
			end)
		end
		offered(function(world)
			world.deliver("/tmp/update.tar.gz")
			helpers.assert_true(world.logged("error", "The bound update-completion hook raised.") ~= nil)
		end, function(world) world.on_finished = function() error("hook gone") end end)
	end)

	helpers.it("accepts only true as an installation", function()
		offered(function(world)
			world.deliver("/tmp/update.tar.gz")
			helpers.assert_eq(completed(world).ok, false)
			helpers.assert_eq(completed(world).message, "updater.install_error {1} {tag}")
			helpers.assert_eq(world.finished[1][1], false)
			helpers.assert_true(world.logged("error", "Update v2.0.0 failed at the install: nil.") ~= nil)
		end, function(world) world.on_install = function() return 1 end end)
	end)

	helpers.it("names each failed stage and keeps the receipt of a failed transfer only", function()
		local receipt = { stage = "connect" }
		for _, case in ipairs({
			{ nil, "updater.install_error_download {1} {tag}", "download", true },
			{ "extract", "updater.install_error_download {1} {tag}", "extract", true },
			{ "verify", "changelog_window.install_error_verify {1} v2.0.0", "verify", false },
			{ "signature", "changelog_window.install_error_signature {1} v2.0.0", "signature", false },
		}) do
			offered(function(world)
				world.deliver(nil, "boom", case[1], receipt)
				helpers.assert_eq(completed(world).ok, false)
				helpers.assert_eq(completed(world).message, case[2])
				helpers.assert_eq(completed(world).receipt, case[4] and receipt or nil)
				helpers.assert_eq(world.finished[1][3], case[3])
				helpers.assert_eq(world.window.classify_failure(), case[4])
				helpers.assert_true(world.logged("error", "Update v2.0.0 failed at the " .. case[3] .. ": boom.") ~= nil)
				helpers.assert_eq(#world.installs, 0)
			end)
		end
	end)

	helpers.it("finishes without a window when none opened", function()
		offered(function(world)
			helpers.assert_true(world.logged("warn",
				"The download window could not open; the update downloads and installs without it.") ~= nil)
			world.deliver("/tmp/update.tar.gz")
			helpers.assert_eq(#world.completed, 0)
			helpers.assert_eq(#world.finished, 1)
		end, function(world) world.window_refused = true end)
	end)
end)

helpers.describe("update outcome, part 2", function()
	helpers.it("reports a download the updater did not start", function()
		for _, answer in ipairs({ false, "yes" }) do
			World.with(function(world)
				world.on_download = function() return answer end
				helpers.assert_eq(world.offer(), false)
				helpers.assert_true(world.logged("error",
					"Update v2.0.0 failed at the download: update dispatch refused.") ~= nil)
				helpers.assert_eq(#world.completed, 1)
			end)
		end
		World.with(function(world)
			world.on_download = function(done) done(nil, "offline", "download"); return false end
			helpers.assert_eq(world.offer(), false)
			helpers.assert_eq(#world.completed, 1)
			helpers.assert_true(world.logged("error", "Update v2.0.0 failed at the download: offline.") ~= nil)
		end)
	end)

	helpers.it("ignores a second answer and the answer of a replaced offer", function()
		offered(function(world)
			world.deliver(nil, "lost")
			world.deliver("/tmp/update.tar.gz")
			helpers.assert_eq(#world.completed, 1)
			helpers.assert_eq(#world.installs, 0)
		end)
		offered(function(world)
			local first = world.downloads[1]
			world.offer()
			first.done("/tmp/update.tar.gz")
			helpers.assert_eq(#world.completed + #world.installs + #world.retired, 0)
		end)
	end)

	helpers.it("retires its window when the consent was withdrawn before the answer", function()
		offered(function(world)
			world.channel = "main"
			world.deliver("/tmp/update.tar.gz")
			helpers.assert_eq(world.retired[1], 7)
			helpers.assert_eq(#world.installs + #world.completed, 0)
			world.channel = "dev"
			world.deliver("/tmp/update.tar.gz")
			helpers.assert_eq(#world.installs, 0, "the attempt is over")
			helpers.assert_eq(world.window.can_retry(), false)
		end)
		offered(function(world)
			world.channel = "main"
			world.deliver("/tmp/update.tar.gz")
			helpers.assert_eq(#world.retired, 0)
		end, function(world) world.window_refused = true end)
	end)
end)
