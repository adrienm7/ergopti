--- tests/unit/gestures/engine/actions/test_window_switch_lifecycle.lua

--- ==============================================================================
--- MODULE: Window Switch Lifecycle
--- DESCRIPTION:
--- One switch at a time: what each child is told, how a switch ends once, and
--- what a failure, a pause, a stop or a changed source leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.unit.gestures.engine.actions.window_switch_parent_rig")
local Packets = require("tests.unit.gestures.engine.actions.window_switch_packets")
local Display = require("core.ui.engine.display_server")
local Timings = require("core.timing.engine.timings")

local RETRY_MS = Timings.ms("gestures", "aux_shell_cleanup_retry_ms")
local TIMEOUT_MS = Timings.ms("gestures", "aux_shell_timeout_ms")

--- One whole switch: snapshot, then focus.
local function complete(rig)
	helpers.assert_true(rig.run())
	rig.finish(1)
	rig.finish(2)
end

--- A switch ended once with `value`, with nothing left.
local function ended(rig, value)
	helpers.assert_eq(rig.results, { value })
	helpers.assert_eq(rig.owner.has_pending(), false)
	helpers.assert_true(rig.cleared(), "the transport folder is left behind")
end

helpers.describe("Window switch: what the children are told", function()
	helpers.it("switches in two children over one private folder, then removes it", function()
		Rig.with(nil, function(rig)
			complete(rig)
			ended(rig, true)
			helpers.assert_eq(rig.binding, "binding")
			helpers.assert_eq(#rig.children, 2)
		end)
	end)

	for _, case in ipairs({
		{ "the session's temporary folder", "/run/user/7/tmp", "/run/user/7/tmp" },
		{ "/tmp when the session names none", nil, "/tmp" },
	}) do
		helpers.it("makes its folder in " .. case[1], function()
			local getenv = os.getenv
			os.getenv = function(name)
				if name == "TMPDIR" then return case[2] end
				return getenv(name)
			end
			local ok, failure = pcall(Rig.with, nil, function(rig)
				rig.run()
				helpers.assert_eq(rig.templates, { case[3] .. "/ergopti-window-XXXXXX" })
			end)
			os.getenv = getenv
			if not ok then error(failure, 0) end
		end)
	end
end)

helpers.describe("Window switch: how the children run", function()
	helpers.it("creates its five files readable by their owner only, never over an existing one", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			local created = {}
			for _, opened in ipairs(rig.fs.opens) do
				if opened.flags == "wx" then
					created[#created + 1] = opened.path
					helpers.assert_eq(opened.mode, 384)
				end
			end
			helpers.assert_eq(created, { rig.path("initial"), rig.path("acknowledged"), rig.path("request"),
				rig.path("permit"), rig.path("digest") })
			helpers.assert_eq(rig.fs.held(), 0)
		end)
	end)

	helpers.it("names each stage its output, the shared files, the display and the folder identity", function()
		Rig.with(nil, function(rig)
			rig.config_path = "/home/u/config.toml"
			helpers.assert_true(rig.run())
			local directory = rig.fs.nodes[Rig.DIRECTORY]
			local records = { directory.dev .. ":" .. directory.ino }
			for _, name in ipairs({ "initial", "acknowledged", "request", "permit", "digest" }) do
				records[#records + 1] = rig.node(name).dev .. ":" .. rig.node(name).ino
			end
			rig.finish(1)
			for index, stage in ipairs({ { "snapshot", "initial" }, { "focus", "acknowledged" } }) do
				local child = rig.children[index]
				helpers.assert_eq(child.executable, "/fixture/luajit")
				local args = child.arguments
				helpers.assert_eq(args[1], "-e")
				helpers.assert_eq(args[2], "package.path = assert(table.remove(arg))")
				helpers.assert_true(args[3]:sub(-#"/shortcuts/adapters/window_switch_worker.lua")
					== "/shortcuts/adapters/window_switch_worker.lua", args[3])
				helpers.assert_eq({ args[4], args[5], args[6], args[7], args[8], args[9], args[10], args[11],
					args[12], args[13], args[14] }, { stage[1], rig.path(stage[2]), rig.path("initial"), Rig.SOURCE,
					rig.path("request"), rig.path("permit"), rig.path("digest"), "/home/u/config.toml",
					table.concat(records, ","), Rig.DIRECTORY, package.path })
				helpers.assert_eq(#args, 14)
			end
		end)
	end)

	helpers.it("passes an empty configuration path when the binding has none", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			helpers.assert_eq(rig.children[1].arguments[11], "")
		end)
	end)

	helpers.it("watches a child at the configured pace and stops it at its time limit", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			for _, timer in pairs(rig.timers) do
				helpers.assert_eq({ timer.first, timer.repeated }, { RETRY_MS, RETRY_MS })
			end
			rig.tick(TIMEOUT_MS / RETRY_MS - 1)
			helpers.assert_eq(rig.children[1].terminated, 0)
			rig.tick()
			helpers.assert_eq(rig.children[1].terminated, 1)
			rig.finish(1)
			ended(rig, false)
		end)
	end)
end)

helpers.describe("Window switch: a switch that cannot succeed", function()
	for _, case in ipairs({
		{ "the snapshot child fails", function(rig) rig.finish(1, 1) end, 1 },
		{ "the focus child fails", function(rig) rig.finish(1); rig.finish(2, 1) end, 2 },
		{ "the snapshot is unreadable", function(rig) rig.node("initial").bytes = "nonsense\n"; rig.finish(1) end, 1 },
		{ "the snapshot names no root window", function(rig)
			rig.node("initial").bytes = Packets.INITIAL:gsub("source\nROOT=100\n", "", 1)
				:gsub("focus\n101\n100\nend_focus\n", "", 1)
			rig.finish(1)
		end, 1 },
		{ "no window lies under the pointer", function(rig)
			rig.node("initial").bytes = Packets.INITIAL:gsub("X=1100", "X=100", 1)
			rig.finish(1)
		end, 1 },
		{ "the active window is on another screen", function(rig)
			rig.node("initial").bytes = Packets.INITIAL:gsub("SCREEN=0\nDESKTOP", "SCREEN=1\nDESKTOP", 1)
			rig.finish(1)
		end, 1 },
		{ "the active window could not be read", function(rig)
			rig.node("initial").bytes = Packets.INITIAL:gsub("window 101\n.-end_window\n",
				"window 101\nUNAVAILABLE=1\nend_window\n", 1)
			rig.finish(1)
		end, 1 },
		{ "the focus child cannot start", function(rig)
			rig.refuse_start = "focus"
			rig.finish(1)
			rig.finish(2)
		end, 2 },
		{ "the activation is not acknowledged", function(rig)
			rig.outputs.focus = Packets.INITIAL
			rig.finish(1)
			rig.finish(2)
		end, 2 },
		{ "the acknowledgment cannot be read", function(rig)
			rig.outputs.focus = "nonsense\n"
			rig.finish(1)
			rig.finish(2)
		end, 2 },
	}) do
		helpers.it("ends once with a failure when " .. case[1], function()
			Rig.with(nil, function(rig)
				helpers.assert_true(rig.run())
				case[2](rig)
				helpers.assert_eq(#rig.children, case[3])
				ended(rig, false)
			end)
		end)
	end

	helpers.it("answers false when the first child cannot start", function()
		Rig.with(nil, function(rig)
			rig.refuse_start = "snapshot"
			helpers.assert_eq(rig.run(), false)
			rig.tick()
			if rig.owner.has_pending() then rig.finish(1) end
			ended(rig, false)
		end)
	end)
end)

helpers.describe("Window switch: what stops it before anything is made", function()
	-- What the binding, the display and the session answer before anything is made.
	local function refused(change, capture)
		Rig.with({ capture = capture }, function(rig)
			change(rig)
			helpers.assert_eq(rig.run(), false)
			helpers.assert_eq(#rig.children, 0)
			helpers.assert_eq(rig.templates, {})
			helpers.assert_eq(rig.results, { false })
			helpers.assert_eq(rig.owner.has_pending(), false)
		end)
	end
	local held = function() return function() return true end end
	for _, case in ipairs({
		{ "no display is named", function(rig) rig.source = nil end },
		{ "the display name is empty", function(rig) rig.source = "" end },
		{ "the display name holds a NUL byte", function(rig) rig.source = ":1\0" end },
		{ "the display name is not text", function(rig) rig.source = 111 end },
		{ "the binding refuses", function(rig) rig.allowed = false end },
		{ "the binding answers something else than true", function(rig) rig.allowed = "yes" end },
	}) do
		helpers.it("makes nothing when " .. case[1], function() refused(case[2]) end)
	end
	for _, case in ipairs({
		{ "the capture raises", function() error("controlled capture refusal") end },
		{ "the capture admits nothing", function() return true end },
		{ "the configuration path is not text", function() return held(), 7 end },
		{ "the configuration path holds a NUL byte", function() return held(), "/a\0b" end },
		{ "the admission raises", function() return function() error("controlled admission refusal") end end },
	}) do
		helpers.it("makes nothing when " .. case[1], function() refused(function() end, case[2]) end)
	end

	helpers.it("tells the caller once when the binding refuses", function()
		Rig.with(nil, function(rig)
			rig.allowed = false
			rig.run()
			helpers.assert_eq(rig.results, { false })
		end)
	end)
end)

helpers.describe("Window switch: what stops it as it is set up", function()
	helpers.it("refuses a session that is not X11", function()
		Rig.with(nil, function(rig)
			Display._set_for_test(Display.WAYLAND, "fixture")
			helpers.assert_eq(rig.run(), false)
			helpers.assert_eq(rig.results, {})
			helpers.assert_eq(#rig.children, 0)
		end)
	end)

	for _, case in ipairs({
		{ "the folder cannot be made", "fs_mkdtemp", function() return nil end, false },
		{ "the folder cannot be inspected", "fs_lstat", function() return nil end, true },
		{ "a file cannot be created", "fs_open", function() return nil end, false },
		{ "a created file cannot be inspected", "fs_fstat", function() return nil end, true },
	}) do
		helpers.it("answers false and starts no child when " .. case[1], function()
			Rig.with(nil, function(rig)
				rig.fs.hooks[case[2]] = case[3]
				helpers.assert_eq(rig.run(), false)
				helpers.assert_eq(#rig.children, 0)
				-- What cannot be inspected is not removed: it stays owned.
				helpers.assert_eq(rig.owner.has_pending(), case[4])
				helpers.assert_eq(rig.results, case[4] and {} or { false })
			end)
		end)
	end

	helpers.it("leaves nothing of a folder whose third file cannot be created", function()
		Rig.with(nil, function(rig)
			rig.fs.hooks.fs_open = function(call, path, flags, mode)
				if path == rig.path("request") then return nil end
				return call(path, flags, mode)
			end
			helpers.assert_eq(rig.run(), false)
			ended(rig, false)
		end)
	end)

	helpers.it("accepts a switch without a completion callback", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.owner.run("binding"))
			rig.finish(1)
			rig.finish(2)
			helpers.assert_eq(rig.owner.has_pending(), false)
		end)
	end)
end)

helpers.describe("Window switch: stopping and pausing", function()
	helpers.it("takes a second switch only once the first has ended", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			helpers.assert_eq(rig.run(), false)
			rig.finish(1)
			helpers.assert_eq(rig.run(), false)
			rig.finish(2)
			helpers.assert_true(rig.run())
		end)
	end)

	helpers.it("is idle and stops at once when nothing runs", function()
		Rig.with(nil, function(rig)
			helpers.assert_eq(rig.owner.has_pending(), false)
			helpers.assert_eq(rig.owner.stop(), true)
			helpers.assert_eq(rig.run(), false)
			helpers.assert_eq(#rig.children, 0)
		end)
	end)

	helpers.it("withdraws the permit, stops the child and reports a failure on stop", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			rig.finish(1)
			local permit = rig.node("permit")
			helpers.assert_eq(rig.owner.stop(), false)
			helpers.assert_eq(permit.bytes, "REVOKED\n")
			helpers.assert_eq(rig.children[2].terminated, 1)
			rig.finish(2)
			ended(rig, false)
		end)
	end)

	helpers.it("is paused after a stop until it is resumed", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			rig.owner.stop()
			rig.finish(1)
			helpers.assert_eq(rig.run(), false)
			helpers.assert_eq(rig.owner.set_paused(false), true)
			helpers.assert_true(rig.run())
		end)
	end)

	helpers.it("pauses through set_paused and reports whether it is already idle", function()
		Rig.with(nil, function(rig)
			helpers.assert_eq(rig.owner.set_paused(true), true)
			helpers.assert_eq(rig.run(), false)
			helpers.assert_eq(rig.owner.set_paused(false), true)
			helpers.assert_true(rig.run())
			helpers.assert_eq(rig.owner.set_paused(true), false)
		end)
	end)

	for _, value in ipairs({ "true", 1 }) do
		helpers.it("changes nothing for a pause value that is a " .. type(value), function()
			Rig.with(nil, function(rig)
				helpers.assert_eq(rig.owner.set_paused(value), false)
				helpers.assert_true(rig.run())
				helpers.assert_eq(rig.owner.set_paused(value), false)
				helpers.assert_eq(rig.children[1].terminated, 0)
			end)
		end)
	end
	helpers.it("changes nothing for a missing pause value", function()
		Rig.with(nil, function(rig)
			helpers.assert_eq(rig.owner.set_paused(nil), false)
			helpers.assert_true(rig.run())
		end)
	end)
end)

helpers.describe("Window switch: resuming and invalidating", function()
	helpers.it("resumes by itself once a switch resumed while running has ended", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			rig.owner.stop()
			helpers.assert_eq(rig.owner.set_paused(false), false)
			rig.finish(1)
			ended(rig, false)
			helpers.assert_true(rig.run())
		end)
	end)

	helpers.it("stays paused after the end of a switch stopped and not resumed", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			rig.owner.stop()
			rig.finish(1)
			helpers.assert_eq(rig.run(), false)
			helpers.assert_eq(rig.results, { false }, "a refused switch reports nothing")
			helpers.assert_eq(#rig.templates, 1, "nothing is made while paused")
		end)
	end)

	helpers.it("keeps waiting callers when the completion callback starts the next switch", function()
		Rig.with(nil, function(rig)
			local settled = 0
			helpers.assert_true(rig.owner.run("binding", function() rig.run() end))
			rig.owner.when_settled(function() settled = settled + 1 end)
			rig.finish(1)
			rig.finish(2)
			helpers.assert_eq(settled, 0)
			rig.finish(3)
			rig.finish(4)
			helpers.assert_eq(settled, 1)
		end)
	end)

	helpers.it("ignores a child that answers after a pause was lifted", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			rig.owner.stop()
			rig.owner.set_paused(false)
			rig.finish(1)
			helpers.assert_eq(#rig.children, 1)
			ended(rig, false)
		end)
	end)

	helpers.it("invalidates the running switch and takes the next one", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			helpers.assert_eq(rig.owner.invalidate(), false)
			helpers.assert_eq(rig.children[1].terminated, 1)
			rig.finish(1)
			ended(rig, false)
			helpers.assert_true(rig.run())
		end)
	end)

	helpers.it("answers that it settled when invalidated while idle", function()
		Rig.with(nil, function(rig)
			helpers.assert_eq(rig.owner.invalidate(), true)
			helpers.assert_true(rig.run())
		end)
	end)

	helpers.it("stays paused when invalidated while paused", function()
		Rig.with(nil, function(rig)
			rig.owner.stop()
			rig.owner.invalidate()
			helpers.assert_eq(rig.run(), false)
		end)
	end)
end)

helpers.describe("Window switch: telling who waits", function()
	helpers.it("calls back at once when idle, once when a running switch ends", function()
		Rig.with(nil, function(rig)
			local calls = {}
			helpers.assert_eq(rig.owner.when_settled(function() calls[#calls + 1] = "idle" end), true)
			helpers.assert_eq(calls, { "idle" })
			helpers.assert_true(rig.run())
			rig.owner.when_settled(function() error("controlled listener refusal") end)
			rig.owner.when_settled(function() calls[#calls + 1] = "ended" end)
			rig.finish(1)
			helpers.assert_eq(calls, { "idle" })
			rig.finish(2)
			helpers.assert_eq(calls, { "idle", "ended" })
			helpers.assert_true(rig.run())
			rig.finish(3)
			rig.finish(4)
			helpers.assert_eq(calls, { "idle", "ended" })
		end)
	end)

	for _, value in ipairs({ "callback", false }) do
		helpers.it("refuses a settle callback that is a " .. type(value), function()
			Rig.with(nil, function(rig)
				helpers.assert_eq(rig.owner.when_settled(value), false)
				helpers.assert_true(rig.run())
				helpers.assert_eq(rig.owner.when_settled(value), false)
				rig.finish(1)
				rig.finish(2)
				ended(rig, true)
			end)
		end)
	end

	helpers.it("survives a completion callback that raises", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.owner.run("binding", function() error("controlled done refusal") end))
			local idle = false
			rig.owner.when_settled(function() idle = true end)
			rig.finish(1)
			rig.finish(2)
			helpers.assert_true(idle)
		end)
	end)

	for _, case in ipairs({
		{ "the binding is revoked", function(rig) rig.allowed = false end },
		{ "the display changes", function(rig) rig.source = ":112.0" end },
		{ "the session leaves X11", function() Display._set_for_test(Display.WAYLAND, "fixture") end },
	}) do
		for child = 1, 2 do
			helpers.it("fails when " .. case[1] .. " before child " .. child .. " answers", function()
				Rig.with(nil, function(rig)
					helpers.assert_true(rig.run())
					if child == 2 then rig.finish(1) end
					case[2](rig)
					rig.finish(child)
					helpers.assert_eq(#rig.children, child)
					ended(rig, false)
				end)
			end)
		end
	end
end)
