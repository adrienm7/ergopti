--- tests/unit/gestures/engine/actions/test_window_switch_revocation.lua

--- ==============================================================================
--- MODULE: Window Switch Revocation
--- DESCRIPTION:
--- One refused admission, wherever it falls, is final; a switch holding debt or
--- an unexpected answer from a port never turns into a permit, a second program
--- or a success.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.unit.gestures.engine.actions.window_switch_parent_rig")
local Fs = require("tests.unit.gestures.engine.actions.window_switch_fs")
local Display = require("core.ui.engine.display_server")

--- Runs `body` once per position of a single refused admission during `act`,
--- until a run whose admission is asked fewer times than that position.
--- @param prepare function prepare(rig) Brings the switch where `act` starts.
--- @param act function act(rig) The step whose admissions are refused in turn.
--- @param verdict function verdict(rig)
local function refusing_each_admission(prepare, act, verdict)
	for position = 1, 30 do
		local left, refused = nil, false
		local capture = function()
			return function()
				if not left then return true end
				left = left - 1
				if left ~= 0 then return true end
				refused = true
				return false
			end
		end
		Rig.with({ capture = capture }, function(rig)
			prepare(rig)
			left = position
			act(rig)
			if refused then verdict(rig) end
		end)
		if not refused then
			helpers.assert_true(position > 1, "the step never asked for admission")
			return
		end
	end
	error("admission is asked without end")
end

local function started(rig) helpers.assert_true(rig.run()) end

local function focusing(rig)
	started(rig)
	rig.finish(1)
end

--- Makes the transport keep its debt: the fifth file is refused, then removals.
local function refuse_last_file(fs)
	fs.hooks.fs_open = function(call, path, flags, mode)
		if flags == "wx" and path:match("/digest$") then return nil end
		return call(path, flags, mode)
	end
	fs.hooks.fs_unlink = function() return nil end
end

helpers.describe("Window switch: one refused admission is final", function()
	helpers.it("prepares no second program when admission is lost while the snapshot is read", function()
		Rig.with(nil, function(rig)
			started(rig)
			rig.fs.hooks.fs_read = function(call, fd, size, offset)
				rig.allowed = false
				return call(fd, size, offset)
			end
			rig.finish(1)
			helpers.assert_eq(#rig.children, 1)
			helpers.assert_eq(rig.results, { false })
		end)
	end)

	--- Refuses the one admission asked `position` asks after a program's timer
	--- closed: the worker's delivery check is the first, the switch's own the next.
	local function refused_after_close(position, body)
		local asks_left
		local capture = function()
			return function()
				if not asks_left then return true end
				asks_left = asks_left - 1
				return asks_left ~= 0
			end
		end
		Rig.with({ capture = capture }, function(rig)
			body(rig, function()
				rig.fs.native.close = function(_, callback)
					asks_left = position
					callback()
				end
			end)
		end)
	end

	helpers.it("asks again after the program's timer closed, before it reads the snapshot", function()
		refused_after_close(2, function(rig, arm)
			arm()
			started(rig)
			local opened = #rig.fs.opens
			rig.finish(1)
			helpers.assert_eq(#rig.fs.opens, opened)
			helpers.assert_eq(rig.results, { false })
		end)
	end)

	helpers.it("asks once more right before it reports a success", function()
		refused_after_close(3, function(rig, arm)
			focusing(rig)
			arm()
			rig.finish(2)
			helpers.assert_eq(rig.results, { false })
		end)
	end)

	helpers.it("never reports success once the focus conclusion was refused", function()
		refusing_each_admission(focusing, function(rig) rig.finish(2) end, function(rig)
			helpers.assert_eq(rig.results, { false })
		end)
	end)

	helpers.it("terminates the focus program even when admission comes straight back", function()
		refusing_each_admission(function(rig)
			focusing(rig)
			rig.node("request").bytes = "READY 1\n"
		end, function(rig) rig.tick() end, function(rig)
			helpers.assert_eq(rig.children[2].terminated, 1)
		end)
	end)
end)

helpers.describe("Window switch: debt and unexpected answers", function()
	helpers.it("stops while holding a folder whose fifth file was never made", function()
		Rig.with(nil, function(rig)
			refuse_last_file(rig.fs)
			helpers.assert_eq(rig.run(), false)
			helpers.assert_true(rig.owner.has_pending())
			helpers.assert_eq(rig.owner.stop(), false)
			helpers.assert_eq(rig.node("permit").bytes, "REVOKED\n")
		end)
	end)

	helpers.it("never writes a permit file it removed, even answering at its path again", function()
		Rig.with(nil, function(rig)
			focusing(rig)
			local permit = rig.node("permit")
			rig.fs.hooks.fs_rmdir = function() return nil end
			rig.allowed = false
			rig.finish(2)
			helpers.assert_eq(rig.node("permit"), nil)
			rig.fs.nodes[rig.path("permit")] = permit
			permit.bytes = ""
			rig.tick()
			helpers.assert_eq(permit.bytes, "")
		end)
	end)

	helpers.it("knows an empty request by its size, without a zero-length read", function()
		Rig.with(nil, function(rig)
			rig.fs.hooks.fs_read = function(call, fd, size, offset)
				assert(size > 0, "zero-length read refused")
				return call(fd, size, offset)
			end
			focusing(rig)
			rig.tick()
			helpers.assert_eq(rig.children[2].terminated, 0)
		end)
	end)

	helpers.it("lets the last exit status a program reports decide", function()
		Rig.with(nil, function(rig)
			local closed
			rig.fs.native.close = function(_, callback) closed = callback end
			started(rig)
			local child = rig.children[1]
			child.settled = true
			child.completed(0)
			child.retire()
			child.completed(1)
			closed()
			helpers.assert_eq(#rig.children, 1)
			helpers.assert_eq(rig.results, { false })
		end)
	end)
end)

--- Refuses the first removal of a transport file, then lets the others through.
local function refuse_first_removal(fs)
	local removals = 0
	fs.hooks.fs_unlink = function(call, path)
		removals = removals + 1
		if removals == 1 then return nil end
		return call(path)
	end
end

helpers.describe("Window switch: refused removals", function()
	helpers.it("ends a switch that a late exit status turned into a failure", function()
		Rig.with(nil, function(rig)
			local closed
			rig.fs.native.close = function(_, callback) closed = callback end
			started(rig)
			local child = rig.children[1]
			child.settled = true
			child.completed(0)
			child.retire()
			child.completed(1)
			refuse_first_removal(rig.fs)
			closed()
			helpers.assert_eq(rig.results, { false })
			helpers.assert_eq(rig.owner.has_pending(), false, "the next switch is not held back")
			helpers.assert_true(rig.cleared())
		end)
	end)

	helpers.it("ends a switch whose windows cannot be read even when one removal is refused", function()
		Rig.with(nil, function(rig)
			rig.outputs.snapshot = "no window list"
			refuse_first_removal(rig.fs)
			focusing(rig)
			helpers.assert_eq(rig.results, { false })
			helpers.assert_eq(rig.owner.has_pending(), false, "the next switch is not held back")
			helpers.assert_true(rig.cleared())
		end)
	end)

	helpers.it("ends a switch whose focus program cannot be prepared after a refused removal", function()
		Rig.with(nil, function(rig)
			local prepared = 0
			rig.fs.native.exepath = function()
				prepared = prepared + 1
				assert(prepared == 1, "no interpreter left")
				return "/fixture/luajit"
			end
			refuse_first_removal(rig.fs)
			focusing(rig)
			helpers.assert_eq(rig.results, { false })
			helpers.assert_eq(rig.owner.has_pending(), false)
			helpers.assert_true(rig.cleared())
		end)
	end)

end)

helpers.describe("Window switch: unexpected callbacks", function()
	helpers.it("tells the outcome to a function only", function()
		Rig.with(nil, function(rig)
			local called = 0
			local callable = setmetatable({}, { __call = function() called = called + 1 end })
			helpers.assert_true(rig.owner.run("binding", callable))
			rig.finish(1)
			rig.finish(2)
			helpers.assert_eq(rig.owner.has_pending(), false)
			helpers.assert_eq(called, 0)
		end)
	end)

	helpers.it("refuses a capture that raised, even when what it raised is a function", function()
		local capture = function() error(function() return true end) end
		Rig.with({ capture = capture }, function(rig)
			helpers.assert_eq(rig.run(), false)
			helpers.assert_eq(#rig.children, 0)
		end)
	end)
end)

--- Loads the owner on a system without luv, then puts everything back.
local function without_luv(body)
	local name = "shortcuts.adapters.window_switch"
	local cached, luv, preload = package.loaded[name], package.loaded.luv, package.preload.luv
	local previous = Display.kind()
	package.loaded[name], package.loaded.luv = nil, nil
	package.preload.luv = function() error("luv is not installed") end
	Display._set_for_test(Display.X11, "window switch without luv")
	local ok, failure = pcall(function() body(require(name)) end)
	package.loaded[name], package.loaded.luv, package.preload.luv = cached, luv, preload
	Display._set_for_test(previous, "restored")
	if not ok then error(failure, 0) end
end

helpers.describe("Window switch: a port without open flags", function()
	helpers.it("opens nothing for writing", function()
		local fs = Fs.new()
		fs.native.constants = nil
		refuse_last_file(fs)
		without_luv(function(Switch)
			local owner = Switch.new(function() return function() return true end end,
				{ native = fs.native, runner = {}, source = function() return ":0" end })
			helpers.assert_eq(owner.run("binding"), false)
			local opened = #fs.opens
			owner.stop()
			helpers.assert_eq(#fs.opens, opened)
		end)
	end)
end)
