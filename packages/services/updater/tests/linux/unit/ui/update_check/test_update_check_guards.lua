--- tests/unit/updater/ui/update_check/test_update_check_guards.lua

--- ==============================================================================
--- MODULE: Update Check Window Guard Tests
--- DESCRIPTION:
--- What a withdrawn offer, a finished attempt and a replaced window must never
--- do: ask the pause owner, restart the daemon, cancel another download, hide a
--- newer window or report a failure that did not happen.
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

local function errors(world)
	local lines = {}
	for _, line in ipairs(world.logs) do
		if line.level == "error" then lines[#lines + 1] = line.text end
	end
	return table.concat(lines, "\n")
end

helpers.describe("update offer refusals", function()
	helpers.it("downloads nothing for a paused script", function()
		World.with(function(world)
			world.ctx.is_paused = function() return true end
			helpers.assert_eq(world.offer(), false)
			helpers.assert_eq(#world.downloads, 0)
		end)
	end)

	helpers.it("accepts an offer made without any context", function()
		World.with(function(world)
			helpers.assert_eq(world.bridge.download_offered(world.updater, world.release, nil), true)
		end)
	end)

	helpers.it("asks no pause owner once the consent is gone", function()
		local changes = {
			function(world) world.release = {} end,
			function(world) world.release.tag = "v3" end,
			function(world) world.release.download_url = "u" end,
			function(world) world.release.checksum_url = "s" end,
			function(world) world.channel = "main" end,
			function(world) world.source_run = true end,
			function(world) world.bridge.open(world.ctx) end,
		}
		for index, change in ipairs(changes) do
			World.with(function(world)
				local asked = 0
				world.ctx.is_paused = function() asked = asked + 1; return false end
				world.offer()
				change(world)
				asked = 0
				helpers.assert_eq(world.window.is_current(), false, "change " .. index)
				helpers.assert_eq(asked, 0, "change " .. index)
			end)
		end
		World.with(function(world)
			local asked = 0
			world.ctx.is_paused = function() asked = asked + 1; return false end
			world.offer()
			world.deliver("/tmp/update.tar.gz")
			asked = 0
			helpers.assert_eq(world.window.is_current(), false)
			helpers.assert_eq(asked, 0, "an installed offer is over")
		end)
	end)

	helpers.it("a check opened between two offers never revives the first", function()
		offered(function(world)
			local first = world.window
			world.bridge.open(world.ctx)
			world.offer()
			helpers.assert_eq(first.is_current(), false)
			helpers.assert_eq(world.window.is_current(), true)
		end)
	end)
end)

helpers.describe("update attempt endings", function()
	helpers.it("logs no failure for an armed restart or a successful hook", function()
		offered(function(world)
			world.deliver("/tmp/update.tar.gz")
			helpers.assert_eq(errors(world), "")
		end)
		offered(function(world)
			world.deliver(nil, "lost")
			helpers.assert_eq(errors(world), "Update v2.0.0 failed at the download: lost.")
		end)
	end)

	helpers.it("logs no hook failure without a completion hook", function()
		offered(function(world)
			world.deliver("/tmp/update.tar.gz")
			helpers.assert_nil(world.logged("error", "The bound update-completion hook raised."))
		end, function(world) world.ctx.on_update_finished = nil end)
	end)

	helpers.it("can cancel the retry of a failed download", function()
		offered(function(world)
			world.deliver(nil, "lost")
			world.window.on_retry()
			helpers.assert_eq(world.window.on_cancel(), true)
		end)
	end)

	helpers.it("has nothing left to cancel after a withdrawn answer", function()
		offered(function(world)
			world.channel = "main"
			world.deliver("/tmp/update.tar.gz")
			world.channel = "dev"
			helpers.assert_eq(world.window.on_cancel(), false)
			helpers.assert_eq(world.cancels, 0)
		end)
	end)

	helpers.it("retires only a window that opened and can be retired", function()
		local calls = 0
		offered(function(world)
			package.loaded["updater.ui.download_window.bridge"].retire = function() calls = calls + 1 end
			world.channel = "main"
			world.deliver("/tmp/update.tar.gz")
			helpers.assert_eq(calls, 0)
		end, function(world) world.window_refused = true end)
		World.with(function(world)
			package.loaded["updater.ui.download_window.bridge"].retire = nil
			world.offer()
			world.channel = "main"
			world.deliver("/tmp/update.tar.gz")
			helpers.assert_eq(#world.completed + #world.installs, 0)
		end)
	end)

	helpers.it("ignores a native installation answering after a newer offer", function()
		World.with(function(world)
			local answer
			world.updater.install_update_async = function(_, done) answer = done; return true end
			world.offer()
			world.deliver("/tmp/update.tar.gz")
			world.offer()
			answer(true)
			helpers.assert_eq(#world.completed + #world.finished, 0)
		end)
	end)
end)

helpers.describe("update attempt endings, part 2", function()
	helpers.it("keeps the words of an answer given while the installation started", function()
		World.with(function(world)
			world.updater.install_update_async = function(_, done)
				done(false, "disk full", { stage = "file_write" })
				return true
			end
			world.offer()
			world.deliver("/tmp/update.tar.gz")
			helpers.assert_true(world.logged("error", "Update v2.0.0 failed at the install: disk full.") ~= nil)
		end)
	end)
end)

helpers.describe("update-check window replacement", function()
	helpers.it("names its log lines and reports no hook that is absent or sound", function()
		for _, sound in ipairs({ true, false }) do
			World.with(function(world)
				if not sound then world.ctx.on_menu_changed = nil end
				world.bridge.open(world.ctx)
				world.answer(World.available())
				helpers.assert_eq(errors(world), "")
				helpers.assert_eq(world.logs[1].tag, "bridge.update_check")
			end)
		end
	end)

	helpers.it("tells the session a message that was not written did not reach the page", function()
		World.with(function(world)
			world.bridge.open(world.ctx)
			local answer = World.available()
			answer.withheld = { run = function() end }
			world.answer(answer)
			helpers.assert_true(errors(world):find("The update-check window could not be updated: false.", 1, true) ~= nil,
				errors(world))
		end)
	end)

	helpers.it("starts no check for a window closed while it was published", function()
		World.with(function(world)
			world.on_push = function() world.on_push = nil; world.bridge.on_window_closed(); return true end
			helpers.assert_eq(world.bridge.open(world.ctx), false)
			helpers.assert_eq(#world.checks, 0)
		end)
	end)

	helpers.it("a window closed by its button drops the pending answer", function()
		World.with(function(world)
			world.bridge.open(world.ctx)
			world.bridge.on_message({ action = "close" })
			local sent = #world.pushed
			world.answer(World.available())
			helpers.assert_eq(#world.pushed, sent)
		end)
	end)

	helpers.it("a replaced window does not close its successor", function()
		World.with(function(world)
			world.bridge.open(world.ctx)
			world.answer(World.available())
			world.on_download = function()
				world.bridge.on_window_closed()
				world.bridge.open(world.ctx)
				return true
			end
			world.bridge.on_message({ action = "update" })
			helpers.assert_eq(#world.hidden, 0)
		end)
	end)

	helpers.it("yields when retiring the shown answer opens another window", function()
		World.with(function(world)
			package.loaded["diagnostics.ui.error_dialog"] = { report = function()
				return { cancel = function()
					package.loaded["diagnostics.ui.error_dialog"] = nil
					world.bridge.open(world.ctx)
				end }
			end }
			world.bridge.open(world.ctx)
			world.answer({ state = "error", channel = "dev", current = "1.0.0", others = {},
				reason_key = "update_check.reason_unexpected" })
			world.bridge.on_message({ action = "report" })
			helpers.assert_eq(world.bridge.open(world.ctx), false)
			helpers.assert_eq(#world.checks, 2)
		end)
	end)
end)

helpers.describe("update-check window replacement, part 2", function()
	helpers.it("starts no check on a window closed while it was shown", function()
		World.with(function(world)
			world.on_show = function() world.bridge.on_window_closed(); return true end
			helpers.assert_eq(world.bridge.open(world.ctx), false)
			for _, line in ipairs(world.logs) do helpers.assert_true(line.level ~= "warn", line.text) end
		end)
	end)

	helpers.it("a reset leaves no window to answer", function()
		World.with(function(world)
			world.bridge.open(world.ctx)
			world.bridge._reset()
			local sent = #world.pushed
			world.answer(World.available())
			world.bridge.on_message("ready")
			helpers.assert_eq(#world.pushed, sent)
		end)
	end)
end)

helpers.describe("update offer refused before any window", function()
	helpers.it("says nothing about a release that is no longer the cached one", function()
		for _, source_run in ipairs({ false, true }) do
			World.with(function(world)
				world.source_run = source_run
				local offered_release = world.release
				if not source_run then offered_release = { tag = "v2.0.0", check_only = true } end
				helpers.assert_eq(world.bridge.download_offered(world.updater, offered_release, world.ctx), false)
				helpers.assert_eq(#world.logs, 0)
			end)
		end
		World.with(function(world)
			world.release = nil
			helpers.assert_eq(world.offer(), false)
			helpers.assert_eq(#world.logs, 0)
		end)
	end)

	helpers.it("says why a paused offer is refused", function()
		World.with(function(world)
			world.ctx.paused = true
			world.offer()
			helpers.assert_true(world.logged("info", "Update refused: the script is paused or the offer changed.") ~= nil)
		end)
	end)

	helpers.it("downloads nothing when the consent goes while the window opens", function()
		World.with(function(world)
			local window = package.loaded["updater.ui.download_window.bridge"]
			local show = window.show
			window.show = function(opts) world.channel = "main"; return show(opts) end
			helpers.assert_eq(world.offer(), false)
			helpers.assert_eq(#world.downloads, 0)
		end)
	end)
end)
