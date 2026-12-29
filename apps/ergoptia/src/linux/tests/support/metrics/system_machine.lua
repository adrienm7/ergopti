--- tests/support/metrics/system_machine.lua

--- ==============================================================================
--- MODULE: A Machine For The System Sampler
--- DESCRIPTION:
--- A machine whose programs answer only the exact commands they are asked with,
--- whose clocks move when the case says so, and whose log lines are kept. The
--- sampler is loaded afresh over it and every module is put back afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.module_world")

local M = {}

M.MODULE = "metrics.engine.system.metrics"

local SHELL = "core.process.adapters.shell_runner"
local CALENDAR = "metrics.engine.calendar"
local WIRELESS_PATH = "/proc/net/wireless"

local function program(name) return helpers.program(name) end

--- The command each reading is asked with.
M.COMMANDS = {
	battery = program("cat") .. " /sys/class/power_supply/BAT*/capacity 2>/dev/null | " .. program("head") .. " -1",
	nmcli = "LC_ALL=C " .. program("nmcli") .. " --colors no -t -f active,ssid dev wifi 2>/dev/null | "
		.. program("grep") .. " '^yes:' | " .. program("head") .. " -1",
	iwgetid = program("iwgetid") .. " -r 2>/dev/null",
	loginctl = program("loginctl") .. " show-session $(" .. program("loginctl")
		.. " show-user $USER -p Display --value) -p LockedHint --value 2>/dev/null",
	pactl = "LC_ALL=C " .. program("pactl") .. " get-sink-mute @DEFAULT_SINK@ 2>/dev/null",
	wpctl = "LC_ALL=C " .. program("wpctl") .. " get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null",
	master = "LC_ALL=C " .. program("amixer") .. " sget 'Master' 2>/dev/null",
	pcm = "LC_ALL=C " .. program("amixer") .. " sget 'PCM' 2>/dev/null",
}

--- The program that must be installed for a reading, when it is probed first.
local PROBED = { nmcli = "nmcli", iwgetid = "iwgetid", loginctl = "loginctl", pactl = "pactl", wpctl = "wpctl",
	master = "amixer", pcm = "amixer" }

--- The files of /proc as the machine shows them; any other file is this host's.
local function kernel_files(machine, original_open)
	return function(path, mode)
		if path:sub(1, 6) ~= "/proc/" then return original_open(path, mode) end
		machine.opened[path] = true
		local listing = path == WIRELESS_PATH and machine.wireless
		if not listing then return nil end
		local index = 0
		return { read = function() index = index + 1; return listing[index] or nil end, close = function() return true end }
	end
end

--- Runs a body with a sampler over a machine of its own.
--- @param body function body(metrics, machine, lines)
function M.with(body)
	local calendar = require(CALENDAR)
	-- Noon, long after boot: no clock starts at zero on a real machine.
	local machine = { wall = os.time({ year = 2026, month = 8, day = 6, hour = 12 }) * 1000, active = 1000000,
		boot = 5000000, installed = {}, answers = {}, asked = {}, pending = {}, wireless = nil, opened = {} }

	--- Installs a reading's program and sets its answer; a function answers each time.
	function machine.answer(reading, output)
		if PROBED[reading] then machine.installed[PROBED[reading]] = true end
		machine.answers[M.COMMANDS[reading]] = output
	end
	--- Lets time pass with the machine running.
	function machine.run(ms)
		machine.wall, machine.active = machine.wall + ms, machine.active + ms
		if machine.boot then machine.boot = machine.boot + ms end
	end
	--- Suspends the machine: only the clock that counts suspension moves.
	function machine.suspend(ms)
		machine.wall = machine.wall + ms
		if machine.boot then machine.boot = machine.boot + ms end
	end
	--- Answers every waiting program and those its answer starts.
	--- @param result function|nil (command) -> result fields over a plain success.
	function machine.finish(result)
		while #machine.pending > 0 do
			local request = table.remove(machine.pending, 1)
			local answer = result and result(request.command) or { stdout = machine.reply(request.command) or "" }
			request.callback(answer)
		end
	end
	function machine.reply(command)
		machine.asked[#machine.asked + 1] = command
		local output = machine.answers[command]
		if type(output) == "function" then return output() end
		return output
	end
	--- The dates the sampler holds figures for, in order.
	function machine.dates(metrics)
		local dates = {}
		for date in pairs(metrics.snapshot().values) do dates[#dates + 1] = date end
		table.sort(dates)
		return dates
	end

	local original_open = io.open
	local doubles = {
		[SHELL] = {
			quote = function(value) return "'" .. value .. "'" end,
			has_command = function(name) return machine.installed[name] == true end,
			exec = machine.reply,
			exec_line = machine.reply,
			run_async = function(_, args, options, callback)
				if machine.refusal then return nil, machine.refusal end
				machine.deadline = options.timeout_ms
				machine.pending[#machine.pending + 1] = { command = args[2], callback = callback }
				return {}
			end,
		},
		[CALENDAR] = setmetatable({ capture = function(include_boot)
			local seconds = math.floor(machine.wall / 1000)
			return { wall_ms = machine.wall, mono_ms = machine.active, boot_ms = include_boot and machine.boot or nil,
				date = os.date("%Y-%m-%d", seconds), ts = os.date("!%Y-%m-%d %H:%M:%S", seconds) }
		end }, { __index = calendar }),
	}
	local ok, failure = pcall(World.with, doubles, { M.MODULE }, function(lines)
		-- The kernel's own files answer what the case says, never this host's.
		io.open = kernel_files(machine, original_open)
		local metrics = require(M.MODULE)
		metrics.bind_event_capture(function() return true end)
		body(metrics, machine, lines)
	end)
	io.open = original_open
	if not ok then error(failure, 0) end
end

--- How often one log line of a level holds a text.
--- @return integer
function M.times(lines, level, text)
	local count = 0
	for _, line in ipairs(lines) do
		if line.level == level and line.text:find(text, 1, true) then count = count + 1 end
	end
	return count
end

--- Runs a call that must be refused and answers its reason.
--- @return string
function M.refusal(call)
	local ok, reason = pcall(call)
	helpers.assert_eq(ok, false)
	return tostring(reason)
end

return M
