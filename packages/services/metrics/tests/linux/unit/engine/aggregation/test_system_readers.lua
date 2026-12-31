--- tests/unit/metrics/engine/aggregation/test_system_readers.lua

--- ==============================================================================
--- MODULE: What Each Program Of The Machine Is Asked And Believed
--- DESCRIPTION:
--- Battery, network, lock and sound come from programs a distribution may lack
--- and whose answers may be refusals. These cases fix which answers count, which
--- program is asked next, and what the log says about it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Machine = require("tests.support.metrics.system_machine")

--- Samples twice with an answer changed in between, and gives the day.
--- @param before function (machine)
--- @param after function (machine)
local function two_samples(before, after)
	local day
	Machine.with(function(metrics, machine)
		before(machine)
		metrics.sample()
		after(machine)
		machine.run(metrics._sample_interval_ms())
		day = metrics.sample()
	end)
	return day
end

--- Whether the sound was heard as muted over one interval, and the machine and log of it.
local function muted(answers)
	local heard, machine_of, lines_of
	Machine.with(function(metrics, machine, lines)
		for reading, output in pairs(answers) do machine.answer(reading, output) end
		metrics.sample()
		machine.run(metrics._sample_interval_ms())
		heard = metrics.sample().audio_muted_ms > 0
		machine_of, lines_of = machine, lines
	end)
	return heard, machine_of, lines_of
end

helpers.describe("system readers: the battery", function()
	helpers.it("system-read: a charge from 0 to 100 counts, anything else is no reading", function()
		for _, case in ipairs({ { "0", 1 }, { "42", 1 }, { "100", 1 }, { "-1", 0 }, { "101", 0 }, { "full", 0 }, { nil, 0 } }) do
			Machine.with(function(metrics, machine)
				machine.answer("battery", case[1])
				helpers.assert_eq(metrics.sample().battery_count, case[2], tostring(case[1]))
			end)
		end
	end)
end)

helpers.describe("system readers: the network", function()
	helpers.it("system-read: nmcli answers first, then iwgetid, then the kernel's listing", function()
		local function listing(name) return { "header", "header", name .. ": 0000" } end
		for label, case in pairs({
			nmcli = { nmcli = { "yes:home", "yes:work" }, iwgetid = { "same", "same" } },
			iwgetid = { nmcli = { "", "" }, iwgetid = { "home", "work" } },
			["iwgetid alone"] = { iwgetid = { "home", "work" } },
			["the listing after an empty iwgetid"] = { iwgetid = { "", "" }, interface = true },
			["the listing after a silent iwgetid"] = { iwgetid = { false, false }, interface = true },
			["the listing alone"] = { interface = true },
		}) do
			local function set(index)
				return function(machine)
					for _, reading in ipairs({ "nmcli", "iwgetid" }) do
						if case[reading] then machine.answer(reading, case[reading][index] or nil) end
					end
					machine.wireless = listing(case.interface and "wlan" .. index or "wlan0")
				end
			end
			helpers.assert_eq(two_samples(set(1), set(2)).wifi_changes, 1, label)
		end
	end)

	helpers.it("system-read: readings handed over are compared with those taken from the same source", function()
		for source, answer in pairs({ nmcli = "yes:home", iwgetid = "home", interface = false }) do
			Machine.with(function(metrics, machine)
				if answer then machine.answer(source, answer) end
				machine.wireless = { "header", "header", "wlan0: 0000" }
				metrics.sample()
				helpers.assert_eq(metrics.sample({ ssid = "elsewhere", ssid_source = source }).wifi_changes, 1, source)
				helpers.assert_eq(metrics.sample({ ssid = "elsewhere", ssid_source = "another" }).wifi_changes, 1, source)
			end)
		end
	end)

	helpers.it("system-read: a listing that has ended is not read on", function()
		local day = two_samples(function(machine) machine.wireless = { "header", false, "wlan0: 0000" } end,
			function(machine) machine.wireless = { "header", false, "wlan1: 0000" } end)
		helpers.assert_eq(day.wifi_changes, 0)
	end)

	helpers.it("system-read: a network that changes its name is counted, no answer is none", function()
		Machine.with(function(metrics, machine)
			machine.installed.iwgetid = true
			local step = metrics._sample_interval_ms()
			local function read(result)
				machine.run(step)
				metrics.tick(function() return true end)
				machine.finish(function(command)
					return command == Machine.COMMANDS.iwgetid and result or { stdout = "" }
				end)
				return metrics.current().wifi_changes
			end
			read({ stdout = "office\n" })
			helpers.assert_eq(read({ stdout = "home\n" }), 1)
			read({ stdout = "\n" })
			helpers.assert_eq(read({ stdout = "home\n" }), 1, "an answer that is one empty line")
			read({ stdout = nil })
			helpers.assert_eq(read({ stdout = "home\n" }), 1, "an answer without output")
			read({ stdout = "ho", timed_out = true })
			helpers.assert_eq(read({ stdout = "home\n" }), 1, "an answer cut at its deadline")
			machine.refusal = "no process left"
			read()
			machine.refusal = nil
			helpers.assert_eq(read({ stdout = "home\n" }), 1, "a program that could not start")
		end)
	end)
end)

helpers.describe("system readers: the sound", function()
	local function channel(name, switch) return "  " .. name .. " 30 [47%] [-34.50dB] [" .. switch .. "]\n" end
	local LEFT, RIGHT = "Front Left: Playback", "Front Right: Playback"

	helpers.it("system-read: the first stack that answers decides, a refusal never does", function()
		for label, case in pairs({
			["pactl says audible"] = { false, { pactl = "Mute: no", wpctl = "Volume: 1.00 [MUTED]" } },
			["pactl says muted"] = { true, { pactl = "Mute: yes", wpctl = "Volume: 1.00" } },
			["wpctl refuses"] = { true, { wpctl = "could not connect", master = channel(LEFT, "off") } },
			["wpctl says audible"] = { false, { wpctl = "Volume: 0.40", master = channel(LEFT, "off") } },
			["wpctl names a device"] = { false, { wpctl = "Volume: 0.40 [DEVICE]" } },
			["one channel on"] = { false, { master = channel(LEFT, "on") .. channel(RIGHT, "off"), pcm = channel(LEFT, "off") } },
			["the microphone on"] = { true, { master = channel("Mono: Capture", "on") .. channel(LEFT, "off") } },
			["a line without a channel name"] = { true, { master = "Playback 30 [47%] [off]\n" } },
			["Master without a switch"] = { true, { master = "  Capabilities: pvolume\n", pcm = channel(LEFT, "off") } },
			["amixer prints nothing"] = { false, { master = false } },
		}) do
			helpers.assert_eq((muted(case[2])), case[1], label)
		end
	end)

	helpers.it("system-read: the log names the stack that answers, once until another one does", function()
		for source, case in pairs({ ["pulseaudio (pactl)"] = { "pactl", "Mute: no" },
			["pipewire (wpctl)"] = { "wpctl", "Volume: 0.40" }, ["alsa (amixer)"] = { "master", channel(LEFT, "on") } }) do
			local _, _, lines = muted({ [case[1]] = case[2] })
			helpers.assert_eq(Machine.times(lines, "info", source), 1, source)
			helpers.assert_eq(Machine.times(lines, "warn", "No sound stack"), 0)
			World.assert_tag(lines, Machine.MODULE)
		end
	end)

	helpers.it("system-read: a machine without sound is told once, and again after a stack answered", function()
		Machine.with(function(metrics, machine, lines)
			local function sample(output)
				machine.answer("pactl", output)
				machine.run(metrics._sample_interval_ms())
				metrics.sample()
			end
			for _, output in ipairs({ "", "", "Mute: no", "", "", "Mute: no" }) do sample(output) end
			helpers.assert_eq(Machine.times(lines, "warn", "No sound stack answers"), 2)
			helpers.assert_eq(Machine.times(lines, "info", "pulseaudio"), 2)
		end)
	end)

	helpers.it("system-read: the mixer is read on the daemon's loop too", function()
		Machine.with(function(metrics, machine)
			machine.answer("master", channel(LEFT, "off"))
			for _ = 1, 2 do
				metrics.tick(function() return true end)
				machine.finish()
				machine.run(metrics._sample_interval_ms())
			end
			helpers.assert_eq(metrics.current().audio_muted_ms, metrics._sample_interval_ms())
		end)
	end)
end)

helpers.describe("system readers: the programs", function()
	helpers.it("system-read: a program that is not installed is never asked", function()
		Machine.with(function(metrics, machine)
			metrics.sample()
			helpers.assert_eq(machine.asked, { Machine.COMMANDS.battery })
		end)
	end)

	helpers.it("system-read: the session's lock is read from logind", function()
		local day = two_samples(function(machine) machine.answer("loginctl", "yes") end, function() end)
		helpers.assert_eq(day.locked_ms, 30000)
	end)
end)
