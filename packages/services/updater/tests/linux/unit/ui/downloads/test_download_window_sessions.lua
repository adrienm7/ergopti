--- tests/unit/updater/ui/downloads/test_download_window_sessions.lua

--- ==============================================================================
--- MODULE: Download Window Session Tests
--- DESCRIPTION:
--- Who owns the Linux progress window: which openings are refused and why, how
--- a finished session is replaced, and what a session keeps until then.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.downloads.download_window_world")

local TAG = "bridge.download_window"

helpers.describe("download window opening", function()
	helpers.it("declares the bridge name the shared page posts to", function()
		World.with(function(world)
			helpers.assert_eq(world.bridge.bridge_name, "dl_bridge")
			helpers.assert_nil(world.bridge.session_id())
		end)
	end)

	helpers.it("refuses options without a text label", function()
		World.with(function(world)
			for _, opts in ipairs({ { kind = "app_update" }, { kind = "app_update", label = "" },
				{ kind = "app_update", label = 4 } }) do
				helpers.assert_nil(world.bridge.show(opts))
			end
			helpers.assert_nil(world.bridge.show(nil))
			helpers.assert_nil(world.bridge.show("app_update"))
			helpers.assert_eq(#world.logs, 5)
			helpers.assert_eq(world.logs[1].level, "error")
			helpers.assert_eq(world.logs[1].tag, TAG)
			helpers.assert_eq(world.logs[1].text, "Download window requires a model label.")
			helpers.assert_eq(#world.calls, 0)
		end)
	end)

	helpers.it("refuses a kind the shared page does not draw", function()
		World.with(function(world)
			helpers.assert_nil(world.open({ kind = "firmware" }))
			helpers.assert_true(world.logged("error", "unknown kind 'firmware'") ~= nil)
			helpers.assert_eq(#world.calls, 0)
		end)
	end)

	helpers.it("refuses a host that cannot both show and hide", function()
		for _, missing in ipairs({ "show", "hide" }) do
			World.with(function(world)
				world.host[missing] = nil
				helpers.assert_nil(world.open())
				helpers.assert_true(world.logged("error", "webview manager is unavailable") ~= nil)
				helpers.assert_nil(world.bridge.session_id())
			end)
		end
	end)

	helpers.it("refuses when the webview manager is not a module", function()
		World.with(function(world)
			package.loaded["core.ui.ui.webview_manager"] = "not a module"
			helpers.assert_nil(world.open())
			helpers.assert_true(world.logged("error", "webview manager is unavailable") ~= nil)
		end)
	end)

	helpers.it("numbers the sessions from one and opens the window of its app", function()
		World.with(function(world)
			helpers.assert_eq(world.open(), 1)
			helpers.assert_eq(world.bridge.session_id(), 1)
			helpers.assert_eq(world.called("show download_window"), 1)
			helpers.assert_eq(world.called("epoch download_window"), 1)
			helpers.assert_eq(#world.logs, 0)
		end)
	end)

	helpers.it("keeps no session when the native window stays shut", function()
		for _, answer in ipairs({ false, "yes" }) do
			World.with(function(world)
				world.on_show = function() return answer end
				helpers.assert_nil(world.open())
				helpers.assert_nil(world.bridge.session_id())
				helpers.assert_true(world.logged("error", "native window could not be opened") ~= nil)
			end)
		end
	end)
end)

helpers.describe("download window opening, part 2", function()
	helpers.it("a window refused after a reentrant opening keeps the successor", function()
		for _, outcome in ipairs({ false, true }) do
			World.with(function(world)
				world.on_show = function()
					world.on_show = nil
					world.bridge._reset()
					world.successor = world.open({ label = "Successor" })
					return outcome
				end
				helpers.assert_nil(world.open())
				helpers.assert_eq(world.successor, 1)
				helpers.assert_eq(world.bridge.session_id(), 1)
				helpers.assert_eq(world.called("epoch download_window"), 1)
			end)
		end
	end)

	helpers.it("opens on a host that cannot name its page epoch", function()
		World.with(function(world)
			world.host.current_epoch = nil
			helpers.assert_eq(world.open(), 1)
			helpers.assert_true(world.bridge.complete(1, true, "done"))
			helpers.assert_eq(world.open(), 2)
			helpers.assert_eq(world.called("hide download_window nil"), 0)
			for _, call in ipairs(world.calls) do
				helpers.assert_true(call:sub(1, 4) ~= "hide", "a page without an epoch is not hidden")
			end
		end)
	end)

	helpers.it("refuses to open over a running session and raises its window", function()
		World.with(function(world)
			helpers.assert_eq(world.open(), 1)
			helpers.assert_nil(world.open())
			helpers.assert_eq(world.called("front download_window"), 1)
			helpers.assert_eq(world.logged("warn", "already owns").text,
				"A download session already owns the progress window.")
			helpers.assert_eq(world.bridge.session_id(), 1)
			world.host.bring_to_front = nil
			helpers.assert_nil(world.open())
			helpers.assert_eq(world.bridge.session_id(), 1)
		end)
	end)
end)

helpers.describe("download window replacement", function()
	helpers.it("closes the finished page by its epoch and retires its failure", function()
		World.with(function(world)
			world.open()
			world.ready()
			helpers.assert_true(world.bridge.complete(1, false, "no"))
			local before = #world.codes
			helpers.assert_eq(world.open(), 2)
			helpers.assert_eq(world.called("hide download_window 41"), 1)
			helpers.assert_eq(world.codes[before + 1], "if(window.clearNetworkFailure)window.clearNetworkFailure();")
		end)
	end)

	helpers.it("keeps the finished session while its page refuses to close", function()
		World.with(function(world)
			world.open()
			helpers.assert_true(world.bridge.complete(1, true, "done"))
			world.on_hide = function() return false end
			helpers.assert_nil(world.open())
			helpers.assert_eq(world.bridge.session_id(), 1)
			helpers.assert_eq(world.logged("warn", "could not close").text,
				"The previous download window could not close; its session is retained.")
			helpers.assert_eq(world.called("show download_window"), 1)
		end)
	end)

	helpers.it("the replaced session accepts nothing more", function()
		World.with(function(world)
			world.open()
			helpers.assert_true(world.bridge.complete(1, true, "done"))
			helpers.assert_eq(world.open(), 2)
			helpers.assert_eq(world.bridge.update(1, 5), false)
			helpers.assert_eq(world.bridge.complete(1, true), false)
			helpers.assert_eq(world.bridge.focus(1), false)
		end)
	end)

	helpers.it("reset numbers the next session from one again", function()
		World.with(function(world)
			world.open()
			world.bridge._reset()
			helpers.assert_nil(world.bridge.session_id())
			helpers.assert_eq(world.open(), 1)
		end)
	end)

	helpers.it("a refused network policy read opens nothing", function()
		World.with(function(world)
			local name = "core.text.engine.toml_codec.writer"
			local restore = helpers.keep_loaded({ name })
			local paths = {}
			package.loaded[name] = { read_classified = function(path)
				paths[#paths + 1] = path
				return "{}", "close refused"
			end }
			local ok, err = pcall(world.open)
			restore()
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("managed network policy read or close refused", 1, true) ~= nil,
				tostring(err))
			helpers.assert_true(paths[1]:find("core/network/data/managed_network.json", 1, true) ~= nil, paths[1])
			helpers.assert_eq(world.called("show download_window"), 0)
		end)
	end)
end)

helpers.describe("download window replacement, part 2", function()
	helpers.it("reads the network policy once", function()
		World.with(function(world)
			local name = "core.text.engine.toml_codec.writer"
			local real, reads = require(name), 0
			local restore = helpers.keep_loaded({ name })
			package.loaded[name] = { read_classified = function(path)
				reads = reads + 1
				return real.read_classified(path)
			end }
			local ok, err = pcall(function()
				world.open()
				world.bridge.complete(1, false, "no")
				world.open()
			end)
			restore()
			helpers.assert_true(ok, tostring(err))
			helpers.assert_eq(reads, 1)
		end)
	end)
end)
