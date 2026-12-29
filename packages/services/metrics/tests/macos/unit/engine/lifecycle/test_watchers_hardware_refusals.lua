--- tests/unit/metrics/engine/lifecycle/test_watchers_hardware_refusals.lua

--- ==============================================================================
--- MODULE: A Hardware Watcher That Will Not Start Or Stop (macOS)
--- DESCRIPTION:
--- The Wi-Fi, battery, desktop and sound watchers start and stop as one. When
--- the system refuses one of them the log must name it and give the cause, the
--- others must be released, and the next start must be able to try again.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.watchers_world")

local PENDING = "error: Hardware watcher cleanup remains pending."

local function assert_logged(w, line)
	helpers.assert_true(w.logged(line), line .. " in:\n" .. table.concat(w.lines, "\n"))
end

--- Runs a scenario on started watchers whose log is empty.
local function started(body)
	world.run(function(watchers, w, state)
		helpers.assert_eq(watchers.init_hardware_watchers(), true)
		w.lines = {}
		body(watchers, w, state)
	end)
end

helpers.describe("the start of the hardware watchers", function()
	helpers.it("happens once, and is told with the stop", function()
		world.run(function(watchers, w)
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			local wifi = w.watchers.wifi
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			helpers.assert_true(rawequal(w.watchers.wifi, wifi))
			w.lines = {}
			helpers.assert_eq(watchers.stop_hardware_watchers(), true)
			helpers.assert_eq(w.lines, { "debug: Stopping hardware watcher transaction…",
				"debug: Hardware watcher transaction stopped." })
		end)
	end)

	helpers.it("names each watcher that was not built, or has no start, and can be tried again", function()
		for name, label in pairs({ wifi = "Wi-Fi", battery = "Battery", spaces = "Spaces" }) do
			for cause, candidate in pairs({
				[" watcher construction failed: nil."] = function() return nil end,
				[" watcher construction failed: false."] = function() return false end,
				[" watcher construction failed: no room"] = function() error("no room", 0) end,
			}) do
				world.run(function(watchers, w)
					local factory = _G.hs[name].watcher
					local new = factory.new
					factory.new = candidate
					helpers.assert_eq(watchers.init_hardware_watchers(), false)
					assert_logged(w, "error: " .. label .. cause)
					helpers.assert_true(w.logged("rollback remains incomplete") == false)
					factory.new = new
					helpers.assert_eq(watchers.init_hardware_watchers(), true, label)
				end)
			end
		end
	end)

	helpers.it("gives what a start answered, and what a watcher without its methods lacks", function()
		world.run(function(watchers, w)
			local bare = {}
			_G.hs.wifi.watcher.new = function() return bare end
			helpers.assert_eq(watchers.init_hardware_watchers(), false)
			for _, pattern in ipairs({ "error: Wi%-Fi watcher start failed: [^\n]*watcher has no start method",
				"error: Hardware watcher stop failed; exact handle retained: [^\n]*watcher has no stop method" }) do
				helpers.assert_true(table.concat(w.lines, "\n"):find(pattern) ~= nil, pattern)
			end
			assert_logged(w, "error: Hardware watcher rollback remains incomplete.")
			bare.start, bare.stop = function() return "busy" end, function() return bare end
			helpers.assert_eq(watchers.init_hardware_watchers(), false)
			assert_logged(w, "error: Wi-Fi watcher start failed: busy.")
		end)
	end)

	helpers.it("names the step that ended it", function()
		for step, case in pairs({
			["Wi-Fi watcher refused startup"] = function(w) w.refuse.wifi_start = true end,
			["battery watcher refused startup"] = function(w) w.refuse.battery_start = true end,
			["spaces watcher refused startup"] = function(w) w.refuse.spaces_start = true end,
			["audio watcher did not start"] = function(w) w.refuse.audio_start = true end,
			["default output device could not be read"] = function()
				_G.hs.audiodevice.defaultOutputDevice = function() error("sound server away") end
			end,
		}) do
			world.run(function(watchers, w)
				case(w)
				helpers.assert_eq(watchers.init_hardware_watchers(), false, step)
				local line = table.concat(w.lines, "\n"):match("error: Hardware watcher transaction failed: [^\n]*")
				helpers.assert_true(line ~= nil and line:find(step, 1, true) ~= nil, step .. " in " .. tostring(line))
			end)
		end
	end)
end)

helpers.describe("what the start of the hardware watchers asks of the system", function()
	helpers.it("needs every method of the sound watcher before it touches it", function()
		for _, method in ipairs({ "setCallback", "start", "stop", "isRunning" }) do
			world.run(function(watchers, w)
				local audio = _G.hs.audiodevice.watcher
				local kept = audio[method]
				audio[method] = nil
				helpers.assert_eq(watchers.init_hardware_watchers(), false, method)
				assert_logged(w, "audio watcher lifecycle API is incomplete")
				helpers.assert_nil(w.audio_callback, method)
				audio[method] = kept
				helpers.assert_eq(watchers.init_hardware_watchers(), true, method)
			end)
		end
	end)

	helpers.it("keeps no level or volume the system could not give", function()
		world.run(function(watchers, w, state)
			_G.hs.battery.percentage = function() error("battery away") end
			w.device.volume = function() error("sound server away") end
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			helpers.assert_eq({ state.current_battery_level, state.current_audio_volume }, {})
		end)
	end)
end)

helpers.describe("the stop of the hardware watchers", function()
	helpers.it("stays owed while one refuses, and blocks the next start", function()
		for _, name in ipairs({ "wifi", "battery", "spaces" }) do
			started(function(watchers, w)
				w.refuse[name .. "_stop"] = true
				helpers.assert_eq(watchers.stop_hardware_watchers(), false, name)
				assert_logged(w, "error: Hardware watcher stop failed; exact handle retained: false.")
				helpers.assert_eq(w.lines[#w.lines], PENDING)
				helpers.assert_eq(watchers.init_hardware_watchers(), false, name)
				helpers.assert_eq(w.lines[#w.lines], "error: Hardware watcher start refused: prior cleanup remains pending.")
				w.refuse[name .. "_stop"] = nil
				helpers.assert_eq(watchers.init_hardware_watchers(), true, name)
			end)
		end
	end)

	helpers.it("stays owed while a timer of a wake cannot be canceled", function()
		started(function(watchers, w)
			watchers.caffeinate_cb(world.EDGES.systemDidWake)
			local scheduler = package.loaded["core.events.timer_scheduler"]
			local cancel = scheduler.cancel
			scheduler.cancel = function() return false end
			helpers.assert_eq(watchers.stop_hardware_watchers(), false)
			helpers.assert_eq(watchers.init_hardware_watchers(), false)
			scheduler.cancel = cancel
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			helpers.assert_eq(#w.timers, 1)
		end)
	end)

	helpers.it("stays owed while the sound watcher runs on, or gives no answer", function()
		for expected, break_it in pairs({
			["true."] = function(audio) audio.isRunning = function() return true end end,
			["sound server away"] = function(audio)
				local stop = audio.stop
				audio.stop = function() stop() error("sound server away", 0) end
			end,
			["no state"] = function(audio) audio.isRunning = function() error("no state", 0) end end,
		}) do
			started(function(watchers, w)
				break_it(_G.hs.audiodevice.watcher)
				helpers.assert_eq(watchers.stop_hardware_watchers(), false, expected)
				assert_logged(w, "error: Audio watcher stop failed; ownership retained: " .. expected)
			end)
		end
	end)

	helpers.it("stays owed while the callback cannot be removed, or the sound port is gone", function()
		started(function(watchers, w)
			local audio = _G.hs.audiodevice
			_G.hs.audiodevice = nil
			helpers.assert_eq(watchers.stop_hardware_watchers(), false)
			_G.hs.audiodevice = audio
			audio.watcher.setCallback = function() error("still in use", 0) end
			helpers.assert_eq(watchers.stop_hardware_watchers(), false)
			assert_logged(w, "error: Audio watcher callback removal failed: still in use")
		end)
	end)

	helpers.it("does not stop a sound watcher that never started", function()
		world.run(function(watchers)
			local audio, stops = _G.hs.audiodevice.watcher, 0
			audio.stop = function() stops = stops + 1 end
			local set = audio.setCallback
			audio.setCallback = function(callback)
				set(callback)
				if callback then error("sound server away") end
			end
			helpers.assert_eq(watchers.init_hardware_watchers(), false)
			helpers.assert_eq(stops, 0)
		end)
	end)
end)

helpers.describe("the window and network watchers", function()
	--- Makes both report whether they run, and records what they are given.
	local function recording(w)
		w.given, w.starts, w.stops = {}, {}, {}
		for _, name in ipairs({ "topology", "network" }) do
			local watcher = package.loaded["metrics.adapters." .. name .. "_watcher"]
			watcher.is_running = function() return w.given[name] ~= nil end
			watcher.start = function(ports)
				w.given[name] = ports
				w.starts[#w.starts + 1] = name
			end
			watcher.stop = function() w.stops[#w.stops + 1] = name end
		end
	end

	helpers.it("start and stop with the others, and write through the statistics' own journal", function()
		world.run(function(watchers, w, state)
			recording(w)
			local rows = {}
			package.loaded["metrics.engine.journal.log_manager"].append_log = function(entry)
				rows[#rows + 1] = entry
				return "accepted"
			end
			package.loaded["metrics.engine.privacy.context"].allows_logging = function(asked)
				helpers.assert_true(rawequal(asked, state))
				return w.allowed
			end
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			state.session_app_name = "Notes"
			for _, name in ipairs({ "topology", "network" }) do
				local ports = w.given[name]
				helpers.assert_eq({ ports.append(name), ports.app() }, { "accepted", "Notes" })
				for _, allowed in ipairs({ true, false }) do
					w.allowed = allowed
					helpers.assert_eq(ports.private(), not allowed, name)
				end
			end
			helpers.assert_eq(rows, { "topology", "network" })
			watchers.stop_hardware_watchers()
			helpers.assert_eq(w.stops, { "topology", "network" })
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			helpers.assert_eq(w.starts, { "topology", "network" }, "those that still run are not started again")
		end)
	end)

	helpers.it("name the network watcher that could not start, without stopping the others", function()
		world.run(function(watchers, w)
			recording(w)
			package.loaded["metrics.adapters.network_watcher"].start = function() error("no route table", 0) end
			helpers.assert_eq(watchers.init_hardware_watchers(), true)
			assert_logged(w, "error: Connectivity transitions did not start: no route table")
		end)
	end)
end)
