--- tests/unit/updater/ui/downloads/test_review_download_window.lua

--- ==============================================================================
--- MODULE: Download Window Reentry Tests
--- DESCRIPTION:
--- A session retired, replaced or re-presented by one of its own ports asks the
--- host and the producer nothing more, and runs no stale action.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.downloads.download_window_world")

local PROXY = { backend = "curl", stage = "proxy_resolve", curl_exit = 5, failure_provenance = "verified" }

--- Counts host probes of `owner`, or of every document.
local function count_probes(world, owner)
	world.probes = 0
	world.on_current = function(asked)
		if owner == nil or asked == owner then world.probes = world.probes + 1 end
		return asked ~= nil and asked.current
	end
end

--- Calls `hook` once while the key is translated.
local function at_translation(key, hook)
	local i18n = package.loaded["core.i18n.engine.i18n"]
	local get = i18n.get
	i18n.get = function(asked)
		if asked == key then
			i18n.get = get
			hook()
		end
		return get(asked)
	end
end

--- Fails a ready session whose current predicate retires it during one check.
local function retired_during_check(body)
	World.with(function(world)
		local armed, pauses = false, 0
		world.open({ is_current = function()
			if armed then
				armed = false
				world.bridge.retire(1)
				count_probes(world)
				pauses = 0
			end
			return true
		end })
		world.ready()
		world.on_paused = function() pauses = pauses + 1; return false end
		armed = true
		world.bridge.complete(1, false, "no", PROXY)
		body(world, pauses)
	end)
end

helpers.describe("download window retired by its own predicate", function()
	helpers.it("probes neither the host nor the pause owner again", function()
		retired_during_check(function(world, pauses)
			helpers.assert_eq(world.probes, 0)
			helpers.assert_eq(pauses, 0)
		end)
	end)

	helpers.it("asks no host about a session no page ever owned", function()
		World.with(function(world)
			world.open()
			count_probes(world)
			world.bridge.complete(1, false, "no", PROXY)
			world.bridge.retire(1)
			helpers.assert_eq(world.probes, 0)
		end)
	end)

	helpers.it("asks no capability of a session its classifier retired", function()
		World.with(function(world)
			local asked = 0
			world.open({ classify_failure = function() world.bridge.retire(1); return true end,
				on_proxy_settings = function() return true end,
				can_open_proxy_settings = function() asked = asked + 1; return true end })
			world.ready()
			helpers.assert_eq(world.bridge.complete(1, false, "no", PROXY), false)
			helpers.assert_eq(asked, 0)
		end)
	end)

	helpers.it("classifies nothing when the producer's predicate is not a function", function()
		World.with(function(world)
			world.open({ classify_failure = setmetatable({}, { __call = function() return true end }) })
			world.ready()
			world.bridge.complete(1, false, "no", PROXY)
			helpers.assert_nil(world.last():find("showNetworkFailure", 1, true))
		end)
	end)
end)

helpers.describe("download window presentation checks", function()
	helpers.it("probes nothing after the page call retired the session", function()
		World.with(function(world)
			world.open()
			world.ready()
			world.on_eval = function()
				world.on_eval = nil
				world.bridge.retire(1)
				count_probes(world)
				return true
			end
			helpers.assert_eq(world.bridge.update(1, 10, "half"), false)
			helpers.assert_eq(world.probes, 0)
		end)
	end)

	helpers.it("probes no document that a newer one replaced during the page call", function()
		World.with(function(world)
			world.open()
			world.ready()
			local newer = world.document()
			world.on_eval = function()
				world.on_eval = nil
				world.owner.current = false
				world.ready(newer)
				count_probes(world, world.owner)
				return true
			end
			helpers.assert_eq(world.bridge.update(1, 10, "half"), false)
			helpers.assert_eq(world.probes, 0)
		end)
	end)

	helpers.it("asks the former document nothing when the new one's probe retired", function()
		World.with(function(world)
			world.open()
			world.ready()
			local newer, probes = world.document(), 0
			world.on_current = function(asked)
				if asked == newer then
					world.bridge.retire(1)
					world.on_current = function() probes = probes + 1; return false end
				end
				return true
			end
			helpers.assert_nil(world.ready(newer))
			helpers.assert_eq(probes, 0)
		end)
	end)
end)

--- Sends a cancel while the host probe lets the page present itself again.
--- `represent` changes the pause state the returning document reports.
local function represented_cancel(represent)
	World.with(function(world)
		local cancels, pauses, newer = 0, 0, world.document()
		local probe = world.state.is_paused
		world.open({ on_cancel = function() cancels = cancels + 1; return true end })
		world.ready()
		world.on_current = function(asked)
			world.on_current = nil
			asked.current = false
			world.ready(newer)
			newer.current, asked.current = false, true
			local restore = represent(world, asked)
			world.on_paused = function() pauses = pauses + 1; return false end
			if restore then restore() end
			return true
		end
		local answer = world.send({ action = "cancel", session = 1 })
		helpers.assert_eq(answer.cancelled, false)
		helpers.assert_eq(cancels, 0)
		helpers.assert_eq(pauses, 0)
		helpers.assert_eq(world.state.is_paused, probe)
	end)
end

helpers.describe("download window cancel over a changed presentation", function()
	helpers.it("refuses another pause owner before probing it", function()
		represented_cancel(function(world, document)
			world.ready(document, { is_paused = world.state.is_paused })
		end)
	end)

	helpers.it("refuses another pause probe before asking the captured one", function()
		represented_cancel(function(world, document)
			local original = world.state.is_paused
			world.state.is_paused = function() return false end
			world.ready(document)
			return function() world.state.is_paused = original end
		end)
	end)

	helpers.it("never signals a canceled operation again after its words failed", function()
		World.with(function(world)
			local cancels = 0
			world.open({ on_cancel = function() cancels = cancels + 1; return true end })
			world.ready()
			at_translation("ollama.download_cancelled", function() error("no translation") end)
			helpers.assert_eq(world.send({ action = "cancel", session = 1 }).cancelled, false)
			local pauses = 0
			world.on_paused = function() pauses = pauses + 1; return false end
			helpers.assert_eq(world.send({ action = "cancel", session = 1 }).cancelled, false)
			helpers.assert_eq(cancels, 1)
			helpers.assert_eq(pauses, 0)
		end)
	end)
end)

helpers.describe("download window reentry from a translation or a capability", function()
	local function drawn(world, needle)
		for _, code in ipairs(world.codes) do
			if code:find(needle, 1, true) then return true end
		end
		return false
	end

	helpers.it("draws a settled page whose words are not ready yet", function()
		World.with(function(world)
			world.open()
			world.ready()
			at_translation("download_window.done_success", function() world.ready() end)
			world.bridge.complete(1, true)
			helpers.assert_true(drawn(world, "done(false,null,null);"))
		end)
	end)

	helpers.it("draws no earlier outcome after a retry", function()
		World.with(function(world)
			world.open({ on_retry = function() return true end })
			world.ready()
			world.bridge.complete(1, false, "first failure", PROXY)
			local epoch = world.ready().failure_epoch
			helpers.assert_true(world.send({ action = "failure_action", session = 1, epoch = epoch,
				id = "retry" }).retried)
			world.codes = {}
			at_translation("download_window.done_success", function() world.ready() end)
			world.bridge.complete(1, true)
			helpers.assert_true(drawn(world, "done(false,null,null);"))
		end)
	end)

	helpers.it("runs no action of a report a nested retry withdrew", function()
		World.with(function(world)
			local armed, settings, epoch = false, 0, nil
			world.open({ on_retry = function() return true end,
				on_proxy_settings = function() settings = settings + 1; return true end,
				can_open_proxy_settings = function()
					if armed then
						armed = false
						world.send({ action = "failure_action", session = 1, epoch = epoch, id = "retry" })
					end
					return true
				end })
			world.ready()
			world.bridge.complete(1, false, "no", PROXY)
			epoch = world.ready().failure_epoch
			armed = true
			local answer = world.send({ action = "failure_action", session = 1, epoch = epoch,
				id = "proxy_settings" })
			helpers.assert_eq(answer.accepted, false)
			helpers.assert_eq(settings, 0)
		end)
	end)

	helpers.it("cannot be focused once a new session is being built over it", function()
		World.with(function(world)
			world.open()
			world.bridge.complete(1, true, "done")
			local focused
			at_translation("download_window.starting", function() focused = world.bridge.focus(1) end)
			helpers.assert_eq(world.open(), 2)
			helpers.assert_eq(focused, false)
		end)
	end)
end)

helpers.describe("install progress window percentage", function()
	helpers.it("hands the download window the received share of the total", function()
		World.with(function(world)
			local frames = {}
			package.loaded["updater.ui.download_window.bridge"] = {
				show = function() return 1 end,
				update = function(_, percent) frames[#frames + 1] = { percent = percent } end,
			}
			package.loaded["core.logger.engine.monotonic"] = { now_ms = function() return 1000 end }
			package.loaded["core.timing.engine.timings"] = { ms = function() return 250 end }
			package.loaded["updater.ui.download_window.install_progress"] = nil
			local port = require("updater.ui.download_window.install_progress")
				.open("python_install", "Runtime", "step.fetch")
			port.transfer(2, 2)
			helpers.assert_eq(frames[#frames].percent, 100)
			helpers.assert_eq(#world.codes, 0)
		end)
	end)
end)
