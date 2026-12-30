--- tests/unit/metrics/engine/lifecycle/test_watchers_sound_output.lua

--- ==============================================================================
--- MODULE: Following The Sound Output (macOS)
--- DESCRIPTION:
--- The volume is read from the output in use, which changes when headphones are
--- plugged in. These cases state which device is followed, when a failed change
--- is tried again, what is recorded, and what the log says of each callback.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.watchers_world")

local UNSETTLED = "error: Audio output device watcher could not settle; retry remains pending."

--- Runs a scenario on started watchers whose log is empty.
local function started(body)
	world.run(function(watchers, w, state)
		helpers.assert_eq(watchers.init_hardware_watchers(), true)
		w.lines = {}
		body(watchers, w, state)
	end)
end

--- Counts the calls of one method of a device.
local function counted(device, method)
	local calls, original = { n = 0 }, device[method]
	device[method] = function(...)
		calls.n = calls.n + 1
		return original(...)
	end
	return calls
end

local function count(w, line)
	local found = 0
	for _, written in ipairs(w.lines) do if written == line then found = found + 1 end end
	return found
end

helpers.describe("the output that is followed", function()
	helpers.it("is looked for again at the next idle check once it is gone, and reported once", function()
		started(function(watchers, w)
			w.device = nil
			w.audio_callback("dOut")
			watchers.check_idle()
			helpers.assert_eq(count(w, UNSETTLED), 1)
			local headset = w.new_device("headset")
			watchers.check_idle()
			watchers.check_idle()
			helpers.assert_eq({ headset.installs, count(w, UNSETTLED) }, { 1, 1 })
			w.device = nil
			w.audio_callback("dOut")
			helpers.assert_eq(count(w, UNSETTLED), 2, "a new failure is a new report")
		end)
	end)

	helpers.it("is found later on a Mac that had none at the start", function()
		world.run(function(watchers, w)
			w.device = nil
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			local speaker = w.new_device("speaker")
			watchers.check_idle()
			helpers.assert_eq({ speaker.installs, speaker.running }, { 1, true })
		end)
	end)

	helpers.it("is reported when the first one ever found cannot be followed", function()
		world.run(function(watchers, w)
			w.device = nil
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			w.new_device("speaker").watcherStart = function() return nil end
			watchers.check_idle()
			helpers.assert_eq(count(w, UNSETTLED), 1)
		end)
	end)

	helpers.it("is taken once more when it changed while it was being taken", function()
		started(function(watchers, w)
			local headset = w.new_device("headset")
			w.hooks.device_start = function()
				w.hooks.device_start = nil
				w.audio_callback("dOut")
			end
			w.audio_callback("dOut")
			helpers.assert_eq(headset.installs, 1, "a change inside a change waits")
			watchers.check_idle()
			helpers.assert_eq(headset.installs, 2)
		end)
	end)

	helpers.it("records nothing before its watcher is committed", function()
		started(function(_, w)
			local headset = w.new_device("headset")
			local during
			w.hooks.device_start = function()
				local before = #w.events
				headset.callback("headset", "vmvc", "outp")
				during = #w.events - before
			end
			w.audio_callback("dOut")
			helpers.assert_eq(during, 0)
		end)
	end)
end)

helpers.describe("the release of the output", function()
	helpers.it("does not stop a watcher that never ran", function()
		world.run(function(watchers, w)
			local stops = counted(w.device, "watcherStop")
			local install = w.device.watcherCallback
			w.device.watcherCallback = function(device, callback)
				install(device, callback)
				return callback == nil and device or nil
			end
			helpers.assert_eq(watchers.init_hardware_watchers(), false)
			helpers.assert_eq(stops.n, 0)
		end)
	end)

	helpers.it("stays owed while the device runs on", function()
		started(function(watchers, w)
			w.device.watcherIsRunning = function() return true end
			helpers.assert_eq(watchers.stop_hardware_watchers(), false)
		end)
	end)

	helpers.it("stays owed while its callback is refused, and stops the device only once", function()
		for index, refusal in ipairs({ function() return nil end, function() error("still in use") end }) do
			started(function(watchers, w)
				local stops = counted(w.device, "watcherStop")
				local install = w.device.watcherCallback
				w.device.watcherCallback = refusal
				helpers.assert_eq(watchers.stop_hardware_watchers(), false, tostring(index))
				w.device.watcherCallback = install
				helpers.assert_eq(watchers.stop_hardware_watchers(), true, tostring(index))
				helpers.assert_eq(stops.n, 1, tostring(index))
			end)
		end
	end)
end)

helpers.describe("a notification of the system", function()
	helpers.it("about a sound output that is gone records nothing and is no failure", function()
		started(function(_, w)
			w.device = nil
			w.audio_callback("vOut ")
			helpers.assert_eq({ #w.events, #w.lines }, { 0, 0 })
		end)
	end)

	helpers.it("leaves one line that says what changed", function()
		started(function(_, w)
			w.device.volume = function() return nil end
			w.audio_callback("vOut ")
			w.watchers.battery.callback()
			w.watchers.wifi.callback()
			package.loaded["core.network.adapters.info"].getSsidHash = function() end
			w.watchers.wifi.callback()
			helpers.assert_eq(w.lines, {
				"debug: Audio: volume=0%, muted=false.",
				"debug: Battery: 81% (AC Power, charging=false).",
				"debug: Wi-Fi changed (network known: true).",
				"debug: Wi-Fi changed (network known: false).",
			})
		end)
	end)

	helpers.it("that fails names its source", function()
		started(function(_, w)
			package.loaded["metrics.engine.journal.log_manager"].log_system_event = function() error("journal broke", 0) end
			w.watchers.wifi.callback()
			w.watchers.spaces.callback(3)
			w.audio_callback("vOut ")
			w.device.callback("output-1", "vmvc", "outp")
			for index, source in ipairs({ "Wi-Fi", "Spaces", "Audio", "Audio device" }) do
				local start = "error: " .. source .. " watcher callback failed: journal broke"
				helpers.assert_eq(w.lines[index]:sub(1, #start), start)
			end
		end)
	end)
end)
