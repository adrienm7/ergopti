--- tests/unit/updater/ui/update_check/test_update_offer_actions.lua

--- ==============================================================================
--- MODULE: Update Offer Actions Tests
--- DESCRIPTION:
--- The download window's buttons for an offered release: cancel, retry and
--- today's log, and the native installation that keeps the offer's consent
--- until it answers.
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

helpers.describe("update cancellation", function()
	helpers.it("cancels the running download once and ignores its late answer", function()
		offered(function(world)
			helpers.assert_eq(world.window.on_cancel(), true)
			helpers.assert_eq(world.cancels, 1)
			helpers.assert_eq(world.window.is_current(), false)
			world.deliver("/tmp/update.tar.gz")
			world.downloads[1].progress(5)
			helpers.assert_eq(#world.installs + #world.completed + #world.frames + #world.retired, 0)
			helpers.assert_eq(world.window.on_cancel(), false)
			helpers.assert_eq(world.cancels, 1)
		end)
	end)

	helpers.it("stays running when the updater does not cancel", function()
		for _, answer in ipairs({ false, "yes" }) do
			offered(function(world)
				world.on_cancel_update = function() return answer end
				helpers.assert_eq(world.window.on_cancel(), false)
				helpers.assert_eq(world.window.is_current(), true)
				world.deliver("/tmp/update.tar.gz")
				helpers.assert_eq(#world.installs, 1)
			end)
		end
	end)

	helpers.it("asks the updater nothing without consent or a running download", function()
		offered(function(world)
			world.channel = "main"
			helpers.assert_eq(world.window.on_cancel(), false)
			helpers.assert_eq(world.cancels, 0)
		end)
		offered(function(world)
			world.deliver(nil, "lost")
			helpers.assert_eq(world.window.on_cancel(), false)
			helpers.assert_eq(world.cancels, 0)
		end)
	end)

	helpers.it("cannot cancel once the installation started", function()
		offered(function(world)
			world.deliver("/tmp/update.tar.gz")
			helpers.assert_eq(world.window.on_cancel(), false)
			helpers.assert_eq(world.cancels, 0)
		end, function(world) world.updater.install_update_async = function() return true end end)
	end)
end)

local function failed(body, setup)
	offered(function(world)
		world.deliver(nil, "lost")
		body(world)
	end, setup)
end

helpers.describe("update retry", function()
	helpers.it("downloads the same release again after a failed transfer", function()
		for _, state in ipairs({ "idle", "available" }) do
			failed(function(world)
				world.state = state
				helpers.assert_eq(world.window.can_retry(), true)
				helpers.assert_eq(world.window.on_retry(), true)
				helpers.assert_eq(world.redownloads[1].release, world.release)
				helpers.assert_nil(world.redownloads[1].reserved)
				helpers.assert_eq(world.window.can_retry(), false, "it is running again")
				helpers.assert_eq(world.window.classify_failure(), false)
				world.redownloads[1].done("/tmp/update.tar.gz")
				helpers.assert_eq(#world.installs, 1)
			end)
		end
	end)

	helpers.it("offers none for a busy updater or one that cannot redownload", function()
		for _, state in ipairs({ "checking", "downloading", "installing" }) do
			failed(function(world)
				world.state = state
				helpers.assert_eq(world.window.can_retry(), false)
				helpers.assert_eq(world.window.on_retry(), false)
				helpers.assert_eq(#world.redownloads, 0)
			end)
		end
		failed(function(world)
			world.updater.download_release = nil
			helpers.assert_eq(world.window.can_retry(), false)
		end)
	end)

	helpers.it("offers none without a failed transfer or consent", function()
		offered(function(world)
			helpers.assert_eq(world.window.can_retry(), false)
			helpers.assert_eq(world.window.on_retry(), false)
			world.deliver(nil, "bad", "verify")
			helpers.assert_eq(world.window.can_retry(), false)
		end)
		failed(function(world)
			world.channel = "main"
			helpers.assert_eq(world.window.can_retry(), false)
			helpers.assert_eq(world.window.on_retry(), false)
			helpers.assert_eq(#world.redownloads, 0)
		end)
	end)

	helpers.it("reports a retry the updater did not start", function()
		failed(function(world)
			world.on_redownload = function() return false end
			helpers.assert_eq(world.window.on_retry(), false)
			helpers.assert_eq(#world.completed, 2)
			helpers.assert_eq(world.window.can_retry(), true)
		end)
	end)

	helpers.it("ignores the first attempt's answer while the second one runs", function()
		failed(function(world)
			world.window.on_retry()
			world.deliver("/tmp/update.tar.gz")
			helpers.assert_eq(#world.installs, 0)
			helpers.assert_eq(#world.completed, 1)
		end)
	end)
end)

helpers.describe("update diagnostics", function()
	helpers.it("offers today's log only when it can be opened", function()
		offered(function(world)
			helpers.assert_eq(world.window.can_open_diagnostics(), true)
			helpers.assert_eq(world.opened_files[1], "/tmp/today.log")
		end)
		local refusals = {
			function(world) world.channel = "main" end,
			function(world) world.ctx.on_open_today_log = "open" end,
			function(world) world.xdg = false end,
			function(world) world.xdg = "yes" end,
			function(world) world.on_open_file = function() return nil end end,
			function(world) world.on_open_file = function() return { close = function() return false end } end end,
			function(world) world.on_open_file = function() return { close = function() error("x") end } end end,
			function(world) world.on_open_file = function()
				return { close = function() world.channel = "main"; return true end }
			end end,
		}
		for index, refuse in ipairs(refusals) do
			offered(function(world)
				refuse(world)
				helpers.assert_eq(world.window.can_open_diagnostics(), false, "refusal " .. index)
			end)
		end
	end)
end)

--- Offers over an updater whose native installation world.install drives.
local function native(body)
	offered(body, function(world)
		world.updater.install_update_async = function(archive, done, admit)
			world.native = { archive = archive, done = done, admit = admit }
			if world.install then return world.install(done, admit) end
			return true
		end
	end)
end

helpers.describe("update native installation", function()
	helpers.it("admits the installation with the offer's consent and finishes on its answer", function()
		native(function(world)
			world.deliver("/tmp/update.tar.gz")
			helpers.assert_eq(world.native.archive, "/tmp/update.tar.gz")
			helpers.assert_eq(#world.installs, 0, "the synchronous port is not used")
			helpers.assert_eq(world.native.admit(), true)
			helpers.assert_eq(#world.completed, 0)
			world.native.done(true)
			helpers.assert_eq(world.completed[1].ok, true)
			helpers.assert_eq(world.native.admit(), false)
			world.native.done(false, "again")
			helpers.assert_eq(#world.completed, 1)
		end)
	end)

	helpers.it("withdraws the admission with the consent", function()
		native(function(world)
			world.deliver("/tmp/update.tar.gz")
			world.channel = "main"
			helpers.assert_eq(world.native.admit(), false)
		end)
		native(function(world)
			world.deliver("/tmp/update.tar.gz")
			local admit = world.native.admit
			world.offer()
			helpers.assert_eq(admit(), false)
		end)
	end)

	helpers.it("keeps a failed installation's receipt out of the window", function()
		native(function(world)
			world.deliver("/tmp/update.tar.gz")
			world.native.done(false, "unwritable", { stage = "file_write" })
			helpers.assert_eq(world.completed[1].message, "updater.install_error {1} {tag}")
			helpers.assert_nil(world.completed[1].receipt)
			helpers.assert_true(world.logged("error", "Update v2.0.0 failed at the install: unwritable.") ~= nil)
		end)
	end)

	helpers.it("takes an answer given while the installation was starting", function()
		for _, installed in ipairs({ true, false }) do
			native(function(world)
				world.install = function(done)
					done(installed, "early")
					helpers.assert_eq(#world.completed, 0, "the dispatch is not confirmed yet")
					return true
				end
				world.deliver("/tmp/update.tar.gz")
				helpers.assert_eq(world.completed[1].ok, installed)
				helpers.assert_eq(#world.completed, 1)
			end)
		end
	end)
end)

helpers.describe("update native installation, part 2", function()
	helpers.it("reports an installation that did not start, ignoring its answer", function()
		for _, case in ipairs({
			{ function(done) done(true); return false end, "native install refused" },
			{ function() return "yes" end, "native install refused" },
			{ function() error("no thread", 0) end, "no thread" },
		}) do
			native(function(world)
				world.install = case[1]
				world.deliver("/tmp/update.tar.gz")
				helpers.assert_eq(#world.completed, 1)
				helpers.assert_eq(world.completed[1].ok, false)
				helpers.assert_true(world.logged("error", "Update v2.0.0 failed at the install: " .. case[2] .. ".") ~= nil)
				world.native.done(true)
				helpers.assert_eq(#world.completed, 1)
			end)
		end
	end)
end)
