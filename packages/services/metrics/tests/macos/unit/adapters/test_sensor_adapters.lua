--- tests/unit/metrics/adapters/test_sensor_adapters.lua

--- ==============================================================================
--- MODULE: Sensor Adapters: What They Record
--- DESCRIPTION:
--- The connectivity, window topology and Dock readers answer the store and the
--- widget: each row, each cadence, each refusal and each private window is
--- stated here, so a lost, doubled or leaked row cannot pass.
--- ==============================================================================

local helpers = require("tests.helpers")

local REACH_MS, VPN_MS, TOPO_MS, SCAN_MS = 30000, 20000, 1500, 30000

--- Runs a body against a fresh adapter with a recording logger.
--- @param name string Module name.
--- @param body function Receives the module and the log lines by level.
local function with_adapter(name, body)
	helpers.with_fresh_modules({ name, "core.logger.engine.logger" }, function()
		local lines = { error = {}, warn = {} }
		local logger = helpers.make_logger_stub()
		for level in pairs(lines) do
			logger[level] = function(_, format, ...) table.insert(lines[level], string.format(format, ...)) end
		end
		package.loaded["core.logger.engine.logger"] = logger
		body(helpers.load_with_stubs(name), lines)
	end)
end

--- A recorder whose ports are scripted.
local function network_world()
	local world = { rows = {}, private = false, app = "Editor", clock = 0, stops = 0, vpn_calls = 0 }
	world.options = {
		append = function(entry) table.insert(world.rows, entry) end,
		app = function() return world.app end,
		private = function() return world.private end,
		ports = {
			watch_reachability = function(host, on_status)
				world.host, world.reach = host, on_status
				return { stop = function()
					world.stops = world.stops + 1
					if world.refuse_stop then error("native refusal") end
				end }
			end,
			probe_vpn = function(answer)
				world.vpn_calls = world.vpn_calls + 1
				world.vpn = answer
				return world.probe_refused ~= true
			end,
			now_ms = function() return world.clock end,
		},
	}
	return world
end

helpers.describe("connectivity transitions", function()
	helpers.it("records internet and VPN changes once, with their app and adapter", function()
		with_adapter("metrics.adapters.network_watcher", function(Watcher)
			local world = network_world()
			helpers.assert_eq(Watcher.is_running(), false)
			helpers.assert_eq(Watcher.start(world.options), true)
			helpers.assert_eq(Watcher.is_running(), true)
			helpers.assert_eq(world.host, "dns.msftncsi.com")
			Watcher.tick()
			helpers.assert_eq(#world.rows, 0, "an unanswered resolver keeps the Internet up")
			world.vpn("up")
			helpers.assert_eq(world.rows[1], { type = "vpn_connected", app = "Editor", adapter = "vpn" })
			world.reach("down")
			world.clock = REACH_MS - 1
			Watcher.tick()
			helpers.assert_eq(#world.rows, 1, "the reachability answer waits for its cadence")
			world.clock = REACH_MS
			world.app = nil
			Watcher.tick()
			helpers.assert_eq(world.rows[2], { type = "internet_down", app = "Unknown" })
			world.reach("up")
			world.clock = REACH_MS * 2
			Watcher.tick()
			helpers.assert_eq(world.rows[3].type, "internet_up")
		end)
	end)

	helpers.it("records nothing for a private context and probes the tunnels on their cadence", function()
		with_adapter("metrics.adapters.network_watcher", function(Watcher)
			local world = network_world()
			Watcher.start(world.options)
			world.private = true
			Watcher.tick()
			world.vpn("up")
			helpers.assert_eq(#world.rows, 0)
			world.clock = VPN_MS - 1
			Watcher.tick()
			helpers.assert_eq(world.vpn_calls, 1)
			world.clock = VPN_MS
			Watcher.tick()
			helpers.assert_eq(world.vpn_calls, 2)
		end)
	end)

	helpers.it("reports a tunnel probe that did not start", function()
		with_adapter("metrics.adapters.network_watcher", function(Watcher, lines)
			local world = network_world()
			world.probe_refused = true
			Watcher.start(world.options)
			Watcher.tick()
			helpers.assert_eq(#lines.error, 1)
			helpers.assert_true(lines.error[1]:find("ifconfig did not start", 1, true) ~= nil)
		end)
	end)

end)

helpers.describe("connectivity lifecycle", function()
	helpers.it("refuses a second start, and a late answer after stop records nothing", function()
		with_adapter("metrics.adapters.network_watcher", function(Watcher, lines)
			local world = network_world()
			Watcher.start(world.options)
			helpers.assert_eq(Watcher.start(world.options), false)
			helpers.assert_eq(#lines.warn, 1)
			Watcher.tick()
			local late = world.vpn
			Watcher.stop()
			helpers.assert_eq(world.stops, 1)
			helpers.assert_eq(Watcher.is_running(), false)
			late("up")
			helpers.assert_eq(#world.rows, 0, "a closed session records nothing")
			Watcher.tick()
			Watcher.stop()
			helpers.assert_eq(world.stops, 1, "a stopped watcher stops nothing")
			helpers.assert_eq(world.vpn_calls, 1)
			Watcher.start(world.options)
			late("up")
			helpers.assert_eq(#world.rows, 0, "a previous session's answer stays dead")
		end)
	end)

	helpers.it("reports a watch it could not release and still stops", function()
		with_adapter("metrics.adapters.network_watcher", function(Watcher, lines)
			local world = network_world()
			Watcher.start(world.options)
			world.refuse_stop = true
			Watcher.stop()
			helpers.assert_eq(Watcher.is_running(), false)
			helpers.assert_true(lines.error[1]:find("native refusal", 1, true) ~= nil)
		end)
	end)

	helpers.it("refuses to start without its recorder, app or privacy predicate", function()
		with_adapter("metrics.adapters.network_watcher", function(Watcher)
			for _, missing in ipairs({ "append", "app", "private" }) do
				local world = network_world()
				world.options[missing] = nil
				helpers.assert_eq(pcall(Watcher.start, world.options), false, missing)
				helpers.assert_eq(Watcher.is_running(), false, missing)
			end
		end)
	end)
end)

--- A scripted focused window and application list.
local function topology_world()
	local world = { rows = {}, private = false, app = "Editor", clock = 0, reads = 0, scans = 0,
		window = { window = 1, x = 0, y = 0, w = 500, h = 400, state = "normal" }, running = {} }
	world.options = {
		append = function(entry) table.insert(world.rows, entry) end,
		app = function() return world.app end,
		private = function() return world.private end,
		ports = {
			focused = function() world.reads = world.reads + 1 return world.window end,
			running_bundle_ids = function() world.scans = world.scans + 1 return world.running end,
			now_ms = function() return world.clock end,
		},
	}
	return world
end

--- Ticks the watcher at successive topology cadences.
local function ticks(Watcher, world, count)
	for _ = 1, count do
		world.clock = world.clock + TOPO_MS
		Watcher.tick()
	end
end

helpers.describe("window topology and capture presence", function()
	helpers.it("records a settled move under the front app", function()
		with_adapter("metrics.adapters.topology_watcher", function(Watcher)
			local world = topology_world()
			helpers.assert_eq(Watcher.start(world.options), true)
			Watcher.tick()
			helpers.assert_eq(world.reads, 1)
			world.window = { window = 1, x = 300, y = 0, w = 500, h = 400, state = "normal" }
			world.clock = TOPO_MS - 1
			Watcher.tick()
			helpers.assert_eq(world.reads, 1, "the window is read on its cadence only")
			ticks(Watcher, world, 2)
			helpers.assert_eq(#world.rows, 1)
			local row = world.rows[1]
			helpers.assert_eq({ row.type, row.app, row.from_x, row.to_x }, { "window_move", "Editor", 0, 300 })
		end)
	end)

	helpers.it("keeps the comparison across an unanswered read and breaks it on a private window", function()
		with_adapter("metrics.adapters.topology_watcher", function(Watcher)
			local world = topology_world()
			Watcher.start(world.options)
			Watcher.tick()
			local answer = world.window
			world.window = nil
			ticks(Watcher, world, 1)
			world.window = { window = 1, x = 300, y = 0, w = 500, h = 400, state = "normal" }
			ticks(Watcher, world, 2)
			helpers.assert_eq(#world.rows, 1, "no answer is no change")
			world.private = true
			ticks(Watcher, world, 1)
			local reads = world.reads
			ticks(Watcher, world, 1)
			helpers.assert_eq(world.reads, reads, "a private window is not read")
			world.private = false
			world.window = answer
			ticks(Watcher, world, 3)
			helpers.assert_eq(#world.rows, 1, "the move across a private window is never recorded")
		end)
	end)

	helpers.it("records the capture interval, scans on the slow cadence and closes it on stop", function()
		with_adapter("metrics.adapters.topology_watcher", function(Watcher)
			local world = topology_world()
			world.app = nil
			world.running = { "us.zoom.xos" }
			Watcher.start(world.options)
			Watcher.tick()
			local row = world.rows[1]
			helpers.assert_eq({ row.type, row.app, row.exe }, { "screen_recording_start", "Unknown", "us.zoom.xos" })
			world.clock = SCAN_MS - 1
			Watcher.tick()
			helpers.assert_eq(world.scans, 1)
			world.clock = SCAN_MS
			Watcher.tick()
			helpers.assert_eq(world.scans, 2)
			helpers.assert_eq(#world.rows, 1, "a running capture is recorded once")
			Watcher.stop()
			helpers.assert_eq(world.rows[2].type, "screen_recording_end")
			helpers.assert_eq(world.rows[2].exe, "us.zoom.xos")
			helpers.assert_eq(Watcher.is_running(), false)
			Watcher.tick()
			Watcher.stop()
			helpers.assert_eq(#world.rows, 2)
		end)
	end)

end)

helpers.describe("window topology refusals", function()
	helpers.it("writes no capture row while the context is private", function()
		with_adapter("metrics.adapters.topology_watcher", function(Watcher)
			local world = topology_world()
			world.private = true
			world.running = { "us.zoom.xos" }
			Watcher.start(world.options)
			Watcher.tick()
			Watcher.stop()
			helpers.assert_eq(#world.rows, 0)
		end)
	end)

	helpers.it("reports an unclosed capture interval and still stops", function()
		with_adapter("metrics.adapters.topology_watcher", function(Watcher, lines)
			local world = topology_world()
			world.running = { "us.zoom.xos" }
			world.options.append = function(entry)
				if entry.type == "screen_recording_end" then error("disk full") end
			end
			Watcher.start(world.options)
			Watcher.tick()
			Watcher.stop()
			helpers.assert_eq(Watcher.is_running(), false)
			helpers.assert_true(lines.error[1]:find("disk full", 1, true) ~= nil)
		end)
	end)

	helpers.it("refuses a second start and a start without its ports", function()
		with_adapter("metrics.adapters.topology_watcher", function(Watcher, lines)
			for _, missing in ipairs({ "append", "app", "private" }) do
				local world = topology_world()
				world.options[missing] = nil
				helpers.assert_eq(pcall(Watcher.start, world.options), false, missing)
			end
			local world = topology_world()
			Watcher.start(world.options)
			helpers.assert_eq(Watcher.start(world.options), false)
			helpers.assert_eq(#lines.warn, 1)
		end)
	end)
end)

--- A cached Dock reader over a scripted read.
local function cached_reader(Dock, world)
	return Dock.new({
		timeout_s = 0.25, recheck_s = 10,
		now = function() return world.clock end,
		read = function(timeout)
			world.reads = world.reads + 1
			world.timeout = timeout
			if world.raises then error("no permission") end
			return world.frame, world.reason
		end,
	})
end

helpers.describe("Dock frame cache", function()
	helpers.it("reads again on a new screen, after the recheck delay or once invalidated", function()
		with_adapter("metrics.adapters.dock_frame", function(Dock)
			local world = { clock = 100, reads = 0, frame = { x = 1 } }
			local reader = cached_reader(Dock, world)
			helpers.assert_eq(reader.frame("a"), world.frame)
			helpers.assert_eq(world.timeout, 0.25)
			world.clock = 109.9
			reader.frame("a")
			helpers.assert_eq(world.reads, 1)
			world.clock = 110
			reader.frame("a")
			helpers.assert_eq(world.reads, 2)
			reader.frame("b")
			helpers.assert_eq(world.reads, 3)
			reader.invalidate()
			reader.frame("b")
			helpers.assert_eq(world.reads, 4)
		end)
	end)

	helpers.it("answers the reason of a failed read, cached like a frame", function()
		with_adapter("metrics.adapters.dock_frame", function(Dock)
			local world = { clock = 0, reads = 0, reason = "the Dock is not running" }
			local reader = cached_reader(Dock, world)
			local frame, reason = reader.frame("a")
			helpers.assert_nil(frame)
			helpers.assert_eq(reason, "the Dock is not running")
			local _, again = reader.frame("a")
			helpers.assert_eq(again, "the Dock is not running")
			world.raises = true
			local raised_frame, raised = reader.frame("b")
			helpers.assert_nil(raised_frame)
			helpers.assert_true(raised:find("Accessibility read failed", 1, true) ~= nil)
			helpers.assert_true(raised:find("no permission", 1, true) ~= nil)
		end)
	end)

	helpers.it("keys a screen by both of its frames", function()
		with_adapter("metrics.adapters.dock_frame", function(Dock)
			local full, visible = { x = 0, y = 0, w = 800, h = 600 }, { x = 0, y = 25, w = 800, h = 500 }
			helpers.assert_eq(Dock.screen_key(full, visible), "0,0,800,600|0,25,800,500")
		end)
	end)
end)

--- Runs the native Dock read against a scripted Accessibility tree.
--- @param world table { app, root, children }
--- @return table|nil frame, string|nil reason
local function native_read(world)
	local frame, reason
	helpers.with_fresh_modules({ "metrics.adapters.dock_frame", "platform.focus.running_application",
		"core.logger.engine.logger" }, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["platform.focus.running_application"] = {
			by_bundle_id = function(id) world.bundle = id return world.app end,
		}
		local Dock = helpers.load_with_stubs("metrics.adapters.dock_frame", {
			axuielement = { applicationElement = function() return world.root end },
		})
		local reader = Dock.new({ timeout_s = 0.5, recheck_s = 1, now = function() return 0 end })
		frame, reason = reader.frame("screen")
	end)
	return frame, reason
end

--- An Accessibility element with the given attributes.
local function element(attributes, timeouts)
	return {
		attributeValue = function(_, name) return attributes[name] end,
		setTimeout = function(_, seconds) table.insert(timeouts, seconds) end,
	}
end

helpers.describe("Dock frame native read", function()
	helpers.it("answers the tile list's frame from AXFrame, with every request bounded", function()
		local timeouts = {}
		local list = element({ AXRole = "AXList", AXFrame = { x = 1, y = 2, w = 3, h = 4, extra = true } }, timeouts)
		local world = { app = {}, root = element({ AXChildren = { element({ AXRole = "AXButton" }, timeouts), list } },
			timeouts) }
		local frame = native_read(world)
		helpers.assert_eq(frame, { x = 1, y = 2, w = 3, h = 4 })
		helpers.assert_eq(world.bundle, "com.apple.dock")
		helpers.assert_eq(timeouts, { 0.5, 0.5, 0.5 })
	end)

	helpers.it("falls back to position and size, and refuses any non-finite number", function()
		local function read_list(attributes)
			attributes.AXRole = "AXList"
			return native_read({ app = {}, root = element({ AXChildren = { element(attributes, {}) } }, {}) })
		end
		local position, size = { x = 5, y = 6 }, { w = 7, h = 8 }
		helpers.assert_eq(read_list({ AXPosition = position, AXSize = size }), { x = 5, y = 6, w = 7, h = 8 })
		for _, key in ipairs({ "x", "y", "w", "h" }) do
			for _, bad in ipairs({ 0 / 0, math.huge, -math.huge, "1" }) do
				local whole = { x = 1, y = 2, w = 3, h = 4 }
				whole[key] = bad
				local frame, reason = read_list({ AXFrame = whole })
				helpers.assert_nil(frame, key .. " " .. tostring(bad))
				helpers.assert_eq(reason, "the Dock's tile list has no frame")
				local p, s = { x = 1, y = 2 }, { w = 3, h = 4 }
				if key == "x" or key == "y" then p[key] = bad else s[key] = bad end
				helpers.assert_nil((read_list({ AXPosition = p, AXSize = s })), key .. " " .. tostring(bad))
			end
		end
		helpers.assert_nil((read_list({ AXPosition = position })))
		helpers.assert_nil((read_list({ AXSize = size })))
	end)

	helpers.it("names why no frame could be read", function()
		local _, reason = native_read({})
		helpers.assert_eq(reason, "the Dock is not running")
		_, reason = native_read({ app = {} })
		helpers.assert_eq(reason, "the Dock has no Accessibility element")
		_, reason = native_read({ app = {}, root = element({}, {}) })
		helpers.assert_eq(reason, "the Dock has no tile list")
	end)
end)
