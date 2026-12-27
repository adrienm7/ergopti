--- tests/unit/updater/ui/downloads/test_download_window_guards.lua

--- ==============================================================================
--- MODULE: Download Window Guard Tests
--- DESCRIPTION:
--- What a gone, paused or replaced page must never do: consult a producer or a
--- pause owner, bind the operation to itself, or draw a stale failure over a
--- newer state.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local World = require("tests.unit.updater.ui.downloads.download_window_world")

local function report_of(code)
	local text, epoch = code:match("showNetworkFailure%((%b{}),%d+,(%d+)%)")
	assert(text, code)
	return Json.decode(text), tonumber(epoch)
end

local function action(id, epoch) return { action = "failure_action", session = 1, epoch = epoch, id = id } end

--- Options whose producer counts consultations and consents by default.
local function producer(world)
	world.consulted = 0
	return {
		is_current = function()
			world.consulted = world.consulted + 1
			if world.during then world.during() end
			return true
		end,
		on_retry = function()
			if world.on_retry then return world.on_retry() end
			return true
		end,
		on_diagnostics = function() return true end,
		can_open_diagnostics = function() return world.diagnostics ~= false end,
	}
end

local function open_ready(world, extra)
	local opts = producer(world)
	for key, value in pairs(extra or {}) do opts[key] = value end
	world.open(opts)
	world.ready()
end

helpers.describe("download window producer consultation", function()
	helpers.it("does not consult the producer of a page that cannot act", function()
		local setups = {
			function(world) world.paused = true end,
			function(world) world.on_paused = function() error("gone") end end,
			function(world) world.state.is_paused = function() return false end end,
			function(world) world.owner.current = false end,
			function(world)
				package.loaded["core.ui.ui.webview_manager"] = {
					document_owner_current = function() return true end }
			end,
		}
		for index, setup in ipairs(setups) do
			World.with(function(world)
				open_ready(world)
				setup(world)
				world.bridge.complete(1, false, "no")
				helpers.assert_eq(world.consulted, 0, "setup " .. index)
			end)
		end
	end)

	helpers.it("a click with an old epoch consults nobody", function()
		World.with(function(world)
			open_ready(world)
			world.bridge.complete(1, false, "no")
			local _, epoch = report_of(world.last())
			world.consulted = 0
			helpers.assert_eq(world.send(action("diagnostics", epoch + 1)).accepted, false)
			helpers.assert_eq(world.consulted, 0)
		end)
	end)

	helpers.it("a session replaced or retired by its own producer is not completed", function()
		for _, change in ipairs({ function(world) world.bridge.retire(1) end,
			function(world) world.bridge._reset() end }) do
			World.with(function(world)
				world.open(producer(world))
				world.ready()
				world.bridge.on_window_closed(41)
				world.during = function() world.during = nil; change(world) end
				helpers.assert_eq(world.bridge.complete(1, false, "no"), false)
			end)
		end
	end)

	helpers.it("does not consult the pause owner of a download that cannot be canceled", function()
		local setups = {
			function(world) world.bridge.complete(1, true) end,
			function(world) world.send({ action = "cancel", session = 1 }) end,
			function(world) world.state.is_paused = function() return false end end,
		}
		for index, setup in ipairs(setups) do
			World.with(function(world)
				local probes = 0
				world.on_paused = function() probes = probes + 1; return false end
				open_ready(world, { on_cancel = function() return true end })
				setup(world)
				probes = 0
				helpers.assert_eq(world.send({ action = "cancel", session = 1 }).cancelled, false)
				helpers.assert_eq(probes, 0, "setup " .. index)
			end)
		end
		World.with(function(world)
			local probes = 0
			world.on_paused = function() probes = probes + 1; return false end
			open_ready(world)
			probes = 0
			helpers.assert_eq(world.send({ action = "cancel", session = 1 }).cancelled, false)
			helpers.assert_eq(probes, 0, "no cancel callback")
		end)
	end)
end)

helpers.describe("download window producer consultation, part 2", function()
	helpers.it("probes no more once the page left during the cancel callback", function()
		World.with(function(world)
			local probes = 0
			world.on_paused = function() probes = probes + 1; return false end
			open_ready(world, { on_cancel = function() world.owner.current = false; return true end })
			probes = 0
			helpers.assert_eq(world.send({ action = "cancel", session = 1 }).cancelled, false)
			helpers.assert_eq(probes, 2)
		end)
	end)
end)

helpers.describe("download window operation binding", function()
	--- The fresh page must own the operation: nothing before it was admitted.
	local function assert_binds(world, fresh)
		helpers.assert_true(world.ready(fresh).pushed)
		world.bridge.complete(1, false, "no")
		local _, epoch = report_of(world.last())
		helpers.assert_eq(world.send(action("diagnostics", epoch), fresh).accepted, true)
	end

	helpers.it("a page the host refuses binds nothing", function()
		World.with(function(world)
			world.open(producer(world))
			world.owner.current = false
			helpers.assert_nil(world.ready())
			assert_binds(world, world.document())
		end)
	end)

	helpers.it("a page under another webview manager binds nothing", function()
		World.with(function(world)
			world.open(producer(world))
			local host = package.loaded["core.ui.ui.webview_manager"]
			package.loaded["core.ui.ui.webview_manager"] = { document_owner_current = function() return true end }
			helpers.assert_nil(world.ready())
			package.loaded["core.ui.ui.webview_manager"] = host
			assert_binds(world, world.document())
		end)
	end)

	helpers.it("answers nothing when the page leaves while it is admitted", function()
		World.with(function(world)
			world.open()
			local probes = 0
			world.on_current = function() probes = probes + 1; return probes == 1 end
			helpers.assert_nil(world.ready())
			helpers.assert_eq(#world.codes, 0)
		end)
	end)

	helpers.it("a window shown again waits for its page before a retry is drawn", function()
		World.with(function(world)
			open_ready(world)
			world.bridge.complete(1, false, "no")
			world.bridge.focus(1)
			local drawn = #world.codes
			helpers.assert_eq(world.send(action("retry", 1)).retried, true)
			for index = drawn + 1, #world.codes do
				helpers.assert_true(world.codes[index]:find("resetUI", 1, true) == nil, world.codes[index])
			end
		end)
	end)
end)

helpers.describe("download window stale failures", function()
	helpers.it("an epoch used before a retry never runs an action again", function()
		World.with(function(world)
			open_ready(world)
			world.bridge.complete(1, false, "no")
			local _, first = report_of(world.last())
			helpers.assert_eq(world.send(action("retry", first)).retried, true)
			world.bridge.complete(1, false, "again")
			local _, second = report_of(world.last())
			helpers.assert_true(second ~= first)
			helpers.assert_eq(world.send(action("diagnostics", first)).accepted, false)
			helpers.assert_eq(world.send(action("diagnostics", second)).accepted, true)
		end)
	end)

	helpers.it("a reset bridge numbers its first failure like a new one", function()
		World.with(function(world)
			open_ready(world)
			world.bridge.complete(1, false, "no")
			local _, first = report_of(world.last())
			world.bridge._reset()
			open_ready(world)
			world.bridge.complete(1, false, "no")
			local _, again = report_of(world.last())
			helpers.assert_eq(again, first)
		end)
	end)

	helpers.it("refuses an action on a failure the producer words itself", function()
		World.with(function(world)
			open_ready(world, { classify_failure = function() return false end })
			world.bridge.complete(1, false, "no")
			local answer = world.send(action("diagnostics", 0))
			helpers.assert_eq(answer.accepted, false)
			helpers.assert_eq(answer.retried, false)
		end)
	end)

	helpers.it("a replay offers what the producer allows now", function()
		World.with(function(world)
			open_ready(world)
			world.bridge.complete(1, false, "no")
			world.diagnostics = false
			world.ready()
			local report = report_of(world.last())
			helpers.assert_eq(#report.actions, 1)
			helpers.assert_eq(report.actions[1].id, "retry")
		end)
	end)
end)

helpers.describe("download window stale failures, part 2", function()
	helpers.it("a replay overtaken while it classifies draws nothing", function()
		local overtaken = {
			function(world, epoch) world.send(action("retry", epoch)) end,
			function(world, epoch)
				world.send(action("retry", epoch))
				world.bridge.complete(1, true, "done")
			end,
			function(world, epoch)
				world.send(action("retry", epoch))
				world.bridge.complete(1, false, "newer")
			end,
		}
		for index, overtake in ipairs(overtaken) do
			World.with(function(world)
				open_ready(world)
				world.bridge.complete(1, false, "older")
				local _, epoch = report_of(world.last())
				world.during = function()
					world.during = nil
					-- The page asked for the replay; its retry uses the epoch it still shows.
					overtake(world, epoch)
					world.overtaken_at = #world.codes
				end
				local answer = world.ready()
				helpers.assert_eq(answer.pushed, false, "overtaking " .. index)
				helpers.assert_eq(#world.codes, world.overtaken_at, "overtaking " .. index)
			end)
		end
	end)
end)
