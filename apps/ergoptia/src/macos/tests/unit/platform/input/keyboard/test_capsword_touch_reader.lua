--- tests/unit/platform/input/keyboard/test_capsword_touch_reader.lua

--- ==============================================================================
--- MODULE: CapsWord Touch Reader Tests
--- DESCRIPTION:
--- Which trackpads one CapsWord reads, when a finger counts as new, and how the
--- native watchers are released, a refusal included.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.input_adapters_world")

local ADAPTER = "keyboard.adapters.capsword_touch"
local NATIVE, SHIPPED = "hs._asm.undocumented.touchdevice", "vendor.hs_asm.undocumented.touchdevice"
local MILLISECOND = 1000000
local RESTING_MS = 300
local UNAVAILABLE = "No trackpad can be read — a light touch will not end CapsWord."

local function line(level, text) return { level = level, tag = "capsword", text = text } end
local function not_read(detail) return line("error", "A trackpad could not be read for CapsWord: " .. detail .. ".") end
local function not_stopped(detail)
	return line("error", "A CapsWord trackpad watcher did not stop; retained for retry: " .. detail .. ".")
end

--- A touch API over the given pads; each pad's functions replace the usual answers.
local function touch_api(pads)
	local ids = {}
	for index, pad in ipairs(pads) do ids[index] = pad.id end
	return {
		devices = function() return ids end,
		forDeviceID = function(id)
			for _, pad in ipairs(pads) do
				if pad.id == id then
					return { frameCallback = function(_, callback)
						if pad.refused then return pad.refused() end
						pad.starts, pad.stops, pad.frame = 0, 0, function(touches) callback(pad, touches) end
						return {
							start = function(self) pad.starts = pad.starts + 1; return pad.on_start and pad.on_start() or self end,
							stop = function(self)
								pad.stops = pad.stops + 1
								if pad.on_stop then return pad.on_stop() end
								return self
							end,
						}
					end }
				end
			end
		end,
	}
end

--- Runs `body(Touch, logger, mac)` over the pads; mac holds the clock and the timers.
local function with_pads(pads, body, modules)
	local mac = { ns = 0, timers = {}, scheduled = true }
	local doubles = {
		["core.events.timer_scheduler"] = {
			now_ns = function() return mac.ns end,
			after = function(delay, callback)
				mac.timers[#mac.timers + 1] = { delay = delay, fire = callback }
				return {}, mac.scheduled
			end,
		},
		["core.timing.engine.timings"] = { ms = function(section, key)
			helpers.assert_eq({ section, key }, { "ui", "capsword_resting_contact_ms" })
			return RESTING_MS
		end },
		[NATIVE] = touch_api(pads),
	}
	for name, double in pairs(modules or {}) do doubles[name] = double end
	World.with_adapter(ADAPTER, { modules = doubles }, function(Touch, logger) body(Touch, logger, mac) end)
end

local function ignore() end

helpers.describe("CapsWord touch: which trackpads are read (capsword-touch-reader)", function()
	helpers.it("reads every trackpad and names the one a frame comes from", function()
		local pads, frames = { { id = 7 }, { id = 9 } }, {}
		with_pads(pads, function(Touch, logger)
			helpers.assert_eq(Touch.start(function(...) frames[#frames + 1] = { ... } end), true)
			helpers.assert_eq({ pads[1].starts, pads[2].starts }, { 1, 1 })
			pads[2].frame({ "finger" })
			pads[1].frame({})
			pads[1].frame(nil)
			helpers.assert_eq(frames, { { 9, { "finger" } }, { 7, {} } }, "a frame without touches says nothing")
			helpers.assert_eq(logger.lines, {})
		end)
	end)

	helpers.it("falls back to the touch API Ergopti ships", function()
		for _, absent in ipairs({ true, "text" }) do
			local shipped = { { id = 3 } }
			with_pads({}, function(Touch)
				helpers.assert_eq(Touch.start(ignore), true)
				helpers.assert_eq(shipped[1].starts, 1)
			end, { [NATIVE] = absent, [SHIPPED] = touch_api(shipped) })
		end
		local own, shipped = { { id = 7 } }, { { id = 3 } }
		with_pads(own, function(Touch)
			Touch.start(ignore)
			helpers.assert_eq({ own[1].starts, shipped[1].starts }, { 1 }, "Hammerspoon's own copy comes first")
		end, { [SHIPPED] = touch_api(shipped) })
	end)

	helpers.it("says once that no trackpad can be read", function()
		local rows = {
			{ [NATIVE] = true, [SHIPPED] = true }, { [NATIVE] = { devices = function() error("no API") end } },
			{ [NATIVE] = { devices = function() return nil end } }, { [NATIVE] = { devices = function() return {} end } },
			{ [NATIVE] = { devices = function() return "text" end } },
		}
		for index, modules in ipairs(rows) do
			with_pads({}, function(Touch, logger)
				helpers.assert_eq(Touch.start(ignore), false, "case " .. index)
				helpers.assert_eq(Touch.start(ignore), false, "a refused start leaves no session")
				helpers.assert_eq(logger.lines, { line("warn", UNAVAILABLE) }, "case " .. index)
			end, modules)
		end
	end)
end)

helpers.describe("CapsWord touch: a trackpad that refuses (capsword-touch-reader)", function()
	helpers.it("reports each trackpad that refuses, releases it and reads the others", function()
		local pads = {
			{ id = 1, refused = function() error("no callback", 0) end }, { id = 2, refused = ignore },
			{ id = 3, on_start = function() error("not started", 0) end }, { id = 4 },
		}
		with_pads(pads, function(Touch, logger)
			helpers.assert_eq(Touch.start(ignore), true)
			helpers.assert_eq(logger.lines, { not_read("no callback"), not_read("nil"), not_read("not started") })
			helpers.assert_eq({ pads[3].stops, pads[4].stops }, { 1, 0 })
		end)
	end)

	helpers.it("releases a trackpad whose start answers false", function()
		local pad = { id = 5 }
		with_pads({ pad }, function(Touch, logger)
			package.loaded[NATIVE].forDeviceID = function()
				return { frameCallback = function()
					return { start = function() return false end, stop = function() pad.stopped = true end }
				end }
			end
			helpers.assert_eq(Touch.start(ignore), false)
			helpers.assert_eq(pad.stopped, true)
			helpers.assert_eq(logger.lines, { not_read("false"), line("warn", UNAVAILABLE) })
		end)
	end)

	helpers.it("refuses a missing callback and a second session", function()
		with_pads({ { id = 7 } }, function(Touch)
			local ok, detail = pcall(Touch.start, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(detail), "capsword_touch.start needs its frame callback")
			helpers.assert_eq(Touch.start(ignore), true)
			ok, detail = pcall(Touch.start, ignore)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(detail), "capsword_touch.start needs the previous session stopped")
		end)
	end)
end)

helpers.describe("CapsWord touch: releasing the trackpads (capsword-touch-reader)", function()
	helpers.it("ignores the frames at once and releases on the next turn", function()
		local pads, frames = { { id = 7 }, { id = 9 } }, 0
		with_pads(pads, function(Touch, logger, mac)
			Touch.stop()
			helpers.assert_eq(#mac.timers, 0, "nothing is attached yet")
			Touch.start(function() frames = frames + 1 end)
			local old_frame = pads[1].frame
			Touch.stop()
			old_frame({})
			helpers.assert_eq({ frames, pads[1].stops, pads[2].stops }, { 0, 0, 0 })
			helpers.assert_eq({ #mac.timers, mac.timers[1].delay }, { 1, 0 })
			Touch.start(function() frames = frames + 1 end)
			old_frame({})
			helpers.assert_eq(frames, 0, "a frame of the earlier session")
			pads[1].frame({})
			helpers.assert_eq(frames, 1)
			pads[1].stops, pads[2].stops = 0, 0
			mac.timers[1].fire()
			helpers.assert_eq({ pads[1].stops, pads[2].stops }, { 1, 1 })
			helpers.assert_eq(logger.lines, {})
		end)
	end)

	helpers.it("releases at once when the next turn cannot be scheduled", function()
		local pad = { id = 7 }
		with_pads({ pad }, function(Touch, _, mac)
			mac.scheduled = false
			Touch.start(ignore)
			Touch.stop()
			helpers.assert_eq(pad.stops, 1)
			Touch.stop()
			helpers.assert_eq({ #mac.timers, pad.stops }, { 1, 1 }, "a released trackpad is not released again")
		end)
	end)

	helpers.it("retries every watcher that refused to stop until it does", function()
		local pads = {
			{ id = 1, on_stop = function() return false end }, { id = 2, on_stop = function() error("busy", 0) end },
			{ id = 3, on_stop = function() return nil end },
		}
		with_pads(pads, function(Touch, logger, mac)
			Touch.start(ignore)
			Touch.stop()
			mac.timers[1].fire()
			helpers.assert_eq(logger.lines, { not_stopped("false"), not_stopped("busy") })
			Touch.stop()
			helpers.assert_eq(#mac.timers, 2, "a debt alone is retried")
			pads[1].on_stop, pads[2].on_stop = nil, nil
			mac.timers[2].fire()
			helpers.assert_eq({ pads[1].stops, pads[2].stops, pads[3].stops }, { 2, 2, 1 })
			helpers.assert_eq(#logger.lines, 2)
			Touch.stop()
			helpers.assert_eq(#mac.timers, 2, "the debt is settled")
		end)
	end)
end)

helpers.describe("CapsWord touch: a finger that lands (capsword-touch-reader)", function()
	--- Counts the landings of one CapsWord; observe reads frames at a clock in ns.
	local function watching(body, fed)
		local pad, landings = { id = 7 }, 0
		with_pads({ pad }, function(Touch, _, mac)
			Touch.observe(7, { {} })
			Touch.begin(function() landings = landings + 1 end, fed)
			body({
				pad = pad, Touch = Touch, mac = mac,
				frame = function(ns, touches, source)
					mac.ns = ns
					local before = landings
					Touch.observe(source or 7, touches)
					return landings - before
				end,
			})
		end)
	end

	helpers.it("counts a landing from the resting delay on, to the nanosecond", function()
		for _, case in ipairs({ { RESTING_MS * MILLISECOND - 1, 0 }, { RESTING_MS * MILLISECOND, 1 } }) do
			watching(function(world)
				helpers.assert_eq(world.frame(case[1], { { pathIndex = 4 } }), case[2])
				helpers.assert_eq(world.frame(case[1] * 2, { { pathIndex = 4 } }), 0, "the finger rests")
			end)
		end
	end)

	helpers.it("tells fingers apart by their path, else by their place in the frame", function()
		watching(function(world)
			local late = 2 * RESTING_MS * MILLISECOND
			helpers.assert_eq(world.frame(0, { { pathIndex = 4 }, {} }), 0)
			helpers.assert_eq(world.frame(late, { { pathIndex = 4 }, {} }), 0)
			helpers.assert_eq(world.frame(late, { { pathIndex = 5 }, {} }), 1)
			helpers.assert_eq(world.frame(late, { { pathIndex = 5 }, {}, {} }), 1)
			helpers.assert_eq(world.frame(late, { { pathIndex = 5 } }, 9), 1, "another trackpad")
		end)
	end)

	helpers.it("reads the trackpads itself unless the gestures engine does", function()
		watching(function(world)
			helpers.assert_eq(world.pad.starts, 1)
			local heard = 0
			world.Touch.begin(function() heard = heard + 1 end)
			helpers.assert_eq(#world.mac.timers, 1, "a new CapsWord releases the earlier one")
			world.mac.ns = RESTING_MS * MILLISECOND
			world.pad.frame({ {} })
			helpers.assert_eq(heard, 1)
			world.Touch.stop()
			helpers.assert_eq(world.frame(world.mac.ns * 2, { {}, {} }), 0, "CapsWord is off")
			helpers.assert_eq(heard, 1)
		end)
		watching(function(world)
			helpers.assert_nil(world.pad.starts)
			helpers.assert_eq(world.frame(RESTING_MS * MILLISECOND, { {} }), 1)
		end, true)
	end)
end)
