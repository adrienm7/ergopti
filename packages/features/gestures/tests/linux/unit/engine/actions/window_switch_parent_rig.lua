--- tests/unit/gestures/engine/actions/window_switch_parent_rig.lua

--- ==============================================================================
--- MODULE: Window Switch Parent Rig
--- DESCRIPTION:
--- The production window switch owner over stand-in ports: an in-memory
--- transport folder, a program runner whose children the case ends, and timers
--- the case ticks. A child that starts writes what its stage would record.
--- ==============================================================================

local M = {}

local Fs = require("tests.unit.gestures.engine.actions.window_switch_fs")
local Packets = require("tests.unit.gestures.engine.actions.window_switch_packets")
local Switch = require("shortcuts.adapters.window_switch")
local Display = require("core.ui.engine.display_server")

M.DIRECTORY = "/tmp/ergopti-window-000001"
M.SOURCE = ":111.0"

--- Builds an owner over stand-ins.
--- @param options table|nil `capture(binding, rig)` replaces the binding admission,
--- `no_constants` injects a native port without open flags.
--- @return table rig
function M.new(options)
	options = options or {}
	local fs = Fs.new()
	local rig = { fs = fs, children = {}, timers = {}, results = {}, allowed = true, source = M.SOURCE,
		templates = {}, outputs = { snapshot = Packets.INITIAL, focus = Packets.FINAL } }
	local native = fs.native
	if options.no_constants then native.constants = nil end
	local make = native.fs_mkdtemp
	native.fs_mkdtemp = function(template)
		rig.templates[#rig.templates + 1] = template
		return make(template)
	end
	native.exepath = function() return "/fixture/luajit" end
	native.new_timer = function() return {} end
	native.timer_start = function(timer, first, repeated, callback)
		rig.timers[timer] = { first = first, repeated = repeated, callback = callback }
		return 0
	end
	native.timer_stop = function(timer) rig.timers[timer] = nil; return 0 end
	native.close = function(_, callback) callback() end

	local runner = { spawn = function(executable, arguments, completed, admitted)
		local child = { executable = executable, arguments = arguments, completed = completed,
			admitted = admitted, stage = arguments[4], settled = false, terminated = 0 }
		rig.children[#rig.children + 1] = child
		return {
			start = function()
				if not admitted() or rig.refuse_start == child.stage then return false end
				if rig.outputs[child.stage] then
					fs.nodes[arguments[5]].bytes = rig.outputs[child.stage]
				end
				return true
			end,
			isSettled = function() return child.settled end,
			terminate = function() child.terminated = child.terminated + 1; return false end,
			onSettled = function(callback) child.retire = callback; return true end,
		}
	end }

	rig.owner = Switch.new(function(binding)
		if options.capture then return options.capture(binding, rig) end
		rig.binding = binding
		return function() return rig.allowed end, rig.config_path
	end, { native = native, runner = runner, source = function() return rig.source end })

	--- Asks for one switch, collecting what `done` receives.
	function rig.run()
		return rig.owner.run("binding", function(value) rig.results[#rig.results + 1] = value end)
	end

	--- Ends one child with an exit status.
	function rig.finish(index, status)
		local child = assert(rig.children[index], "no child " .. index)
		child.settled = true
		child.completed(status or 0)
		child.retire()
	end

	--- Fires every armed timer once.
	function rig.tick(times)
		for _ = 1, times or 1 do
			local armed = {}
			for _, timer in pairs(rig.timers) do armed[#armed + 1] = timer end
			for _, timer in ipairs(armed) do timer.callback() end
		end
	end

	function rig.path(name) return M.DIRECTORY .. "/" .. name end
	function rig.node(name) return fs.nodes[rig.path(name)] end

	--- @return boolean Nothing of the transport folder is left.
	function rig.cleared()
		for path in pairs(fs.nodes) do
			if path:sub(1, #M.DIRECTORY) == M.DIRECTORY then return false end
		end
		return fs.held() == 0
	end

	return rig
end

--- Runs a case with an X11 display, then restores the one that was set. The session
--- names no temporary folder of its own, whatever the machine says: the containers of
--- the distributions name one, and every case then looked for its files elsewhere.
--- @param options table|nil See M.new; `temporary` is the folder TMPDIR names.
--- @param body function body(rig)
function M.with(options, body)
	local previous, getenv = Display.kind(), os.getenv
	Display._set_for_test(Display.X11, "window switch rig")
	os.getenv = function(name)
		if name == "TMPDIR" then return options and options.temporary end
		return getenv(name)
	end
	local ok, failure = pcall(function() body(M.new(options)) end)
	os.getenv = getenv
	Display._set_for_test(previous, "restored")
	if not ok then error(failure, 0) end
end

return M
