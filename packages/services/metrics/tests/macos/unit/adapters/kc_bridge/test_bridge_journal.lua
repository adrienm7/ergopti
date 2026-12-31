--- tests/unit/metrics/adapters/kc_bridge/test_bridge_journal.lua

--- ==============================================================================
--- MODULE: What The Karabiner Bridge Writes In The Log
--- DESCRIPTION:
--- When the physical keys of a Mac stop being counted, the log is all there is
--- to find out why. These cases state the line each start, stop, drain and
--- refusal leaves, with its level, its source and the cause it names.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.kc_bridge_fixture")
local refusals = require("tests.support.kc_bridge_refusals")

local LEVELS = { "trace", "debug", "info", "start", "success", "done", "warn", "error" }
local SCHEDULER = "core.events.timer_scheduler"

local function always() return true end

--- Runs a scenario on a loaded bridge whose log lines are kept with their level.
local function with_bridge(callback)
	fixture.with_context(function(ctx)
		ctx.bridge, ctx.rows, ctx.lines = ctx.load(), {}, {}
		local logger = package.loaded["core.logger.engine.logger"]
		for _, level in ipairs(LEVELS) do
			logger[level] = function(source, message, ...)
				helpers.assert_eq(source, "keystats.kc_bridge")
				ctx.lines[#ctx.lines + 1] = level .. ": " .. string.format(message, ...)
			end
		end
		ctx.state = {}
		ctx.sink = { log_karabiner_press = function(kc) ctx.rows[#ctx.rows + 1] = kc end,
			log_karabiner_release = function() end }
		function ctx.init() return ctx.bridge.init(ctx.state, ctx.sink, {}, {}, always) end
		--- Answers the lines written during one call.
		function ctx.during(call, ...)
			ctx.lines = {}
			call(...)
			return ctx.lines
		end
		callback(ctx)
	end)
end

--- Whether a line starts with this text.
local function says(lines, start)
	for _, line in ipairs(lines) do if line:sub(1, #start) == start then return true end end
	return false
end

local function assert_says(lines, start)
	helpers.assert_true(says(lines, start), start .. " in:\n" .. table.concat(lines, "\n"))
end

helpers.describe("the log of a bridge that starts and stops", function()
	helpers.it("tells each step of a first start, and what it watches", function()
		with_bridge(function(ctx)
			local path = ctx.root .. "/metrics/karabiner_kc.log"
			helpers.assert_eq(ctx.during(ctx.init), {
				"start: Initializing KE physical-kc bridge…",
				"info: Managed output kc set rebuilt: 0 unique kc(s) claimed.",
				"debug: KC log opened (0 bytes) — draining only future writes.",
				"trace: Path watcher armed.",
				"success: KE physical-kc bridge initialized (watching '" .. path .. "').",
			})
			helpers.assert_eq(ctx.during(ctx.bridge.stop), { "done: KE physical-kc bridge stopped." })
			helpers.assert_eq(ctx.during(ctx.bridge.start),
				{ "trace: Path watcher armed.", "done: KE bridge watchers ensured." })
			helpers.assert_eq(ctx.during(ctx.bridge.set_log_manager, ctx.sink),
				{ "debug: LogManager injected into KcBridge." })
		end)
	end)

	helpers.it("tells that the configuration of the keys comes later", function()
		with_bridge(function(ctx)
			assert_says(ctx.during(ctx.bridge.init, ctx.state, ctx.sink, nil, nil, always),
				"debug: Tap/hold configuration is deferred")
		end)
	end)

	helpers.it("names what it was wrongly given, and a start before it was given anything", function()
		with_bridge(function(ctx)
			local bridge = ctx.bridge
			helpers.assert_eq(ctx.during(bridge.init, "state", ctx.sink, {}, {}, always)[2],
				"error: M.init(): core_state must be a table — bridge non-functional.")
			helpers.assert_eq(ctx.during(bridge.init, {}, ctx.sink, {}, {}, nil)[2],
				"error: M.init(): may_persist_fn must be a function — bridge non-functional.")
			local early = table.concat(ctx.during(bridge.start), "\n")
			for _, part in ipairs({ "error: ", "start", "M.init()", "bridge not functional" }) do
				helpers.assert_true(early:find(part, 1, true) ~= nil, part .. " in " .. early)
			end
		end)
	end)

	helpers.it("tells a repeated initialization from a contradictory one", function()
		with_bridge(function(ctx)
			local first = { {}, {} }
			ctx.bridge.init(ctx.state, ctx.sink, first[1], first[2], always)
			assert_says(ctx.during(ctx.bridge.init, ctx.state, ctx.sink, first[1], first[2], always),
				"warn: M.init() called more than once with the same dependencies")
			assert_says(ctx.during(ctx.bridge.init, {}, ctx.sink, first[1], first[2], always),
				"error: M.init() called again with different dependencies")
		end)
	end)
end)

helpers.describe("the log of a watcher the system refuses", function()
	helpers.it("names a watcher that was not built, and the bridge that has none", function()
		for _, candidate in ipairs({ "nil", "false" }) do
			with_bridge(function(ctx)
				_G.hs.pathwatcher.new = function() if candidate == "false" then return false end end
				local lines = ctx.during(ctx.init)
				assert_says(lines, "error: Path watcher construction failed: " .. candidate .. ".")
				assert_says(lines, "error: M.init(): watcher transaction failed — bridge non-functional.")
			end)
		end
	end)

	helpers.it("names a watcher that can neither start nor stop", function()
		with_bridge(function(ctx)
			local watcher = {}
			_G.hs.pathwatcher.new = function() return watcher end
			local lines = table.concat(ctx.during(ctx.init), "\n")
			helpers.assert_true(lines:find("Path watcher start failed: [^\n]*path watcher has no start method") ~= nil, lines)
			helpers.assert_true(lines:find("error: Path watcher cleanup failed; exact handle retained: "
				.. "[^\n]*path watcher has no stop method") ~= nil, lines)
			assert_says(ctx.during(ctx.bridge.stop), "error: Path watcher cleanup failed")
			helpers.assert_eq(ctx.lines[#ctx.lines], "error: KE physical-kc bridge stop incomplete: cleanup remains pending.")
			assert_says(ctx.during(ctx.bridge.start), "error: KE bridge start refused: prior producer cleanup remains pending.")
			-- The fixture stops the bridge at its end
			watcher.stop = always
		end)
	end)

	helpers.it("names each step that could not prove the end of the ledger", function()
		for expected, answer in pairs({
			["open failed: disk away"] = function() return nil, "disk away" end,
			["seek failed: disk away"] = function()
				return { seek = function() return nil, "disk away" end, close = always }
			end,
			["close failed: disk away"] = function()
				return { seek = function() return 0 end, close = function() return nil, "disk away" end }
			end,
		}) do
			with_bridge(function(ctx)
				ctx.init()
				ctx.bridge.stop()
				refusals.with_open("r", answer, function()
					helpers.assert_eq(ctx.during(ctx.bridge.start),
						{ "error: KE bridge start refused: cannot prove EOF resync: " .. expected .. "." })
				end)
			end)
		end
	end)
end)

helpers.describe("the log of a drain", function()
	helpers.it("counts the keys it credited, and says nothing of a drain without any", function()
		with_bridge(function(ctx)
			ctx.init()
			ctx.append("a")
			ctx.append("U:a")
			helpers.assert_eq(ctx.during(ctx.watcher_callback),
				{ "debug: Drained 2 physical kc event(s) (total since start: 2)." })
			ctx.append("")
			helpers.assert_eq(ctx.during(ctx.watcher_callback), {})
			ctx.append("b")
			helpers.assert_eq(ctx.during(ctx.watcher_callback),
				{ "debug: Drained 1 physical kc event(s) (total since start: 3)." })
		end)
	end)

	helpers.it("names the unknown key, pressed or released", function()
		with_bridge(function(ctx)
			ctx.init()
			ctx.append("mystery")
			ctx.append("U:mystery")
			local line = "warn: Unknown KE key_code name 'mystery' — skipped."
			helpers.assert_eq(ctx.during(ctx.watcher_callback), { line, line })
		end)
	end)

	helpers.it("tells that the ledger was replaced by a shorter one", function()
		with_bridge(function(ctx)
			ctx.init()
			ctx.append("abc")
			ctx.watcher_callback()
			assert(io.open(ctx.root .. "/metrics/karabiner_kc.log", "w")):close()
			helpers.assert_eq(ctx.during(ctx.watcher_callback),
				{ "info: KC log rotated or truncated (was 4 bytes, now 0) — resetting offset." })
		end)
	end)

	helpers.it("gives the cause of a ledger that broke while it was read", function()
		local function broken(handle)
			return function() return setmetatable(handle, { __index = {
				seek = function(_, from) return from ~= "cur" and 2 or nil end,
				read = function() return "\n" end, close = always,
				lines = function() return function() return "a" end end } }) end
		end
		for expected, handle in pairs({
			["error: drain_log() raised (watcher): disk away"] = { lines = function() error("disk away", 0) end },
			["the ledger has no position"] = {},
		}) do
			with_bridge(function(ctx)
				ctx.init()
				local lines
				refusals.with_open("r", broken(handle), function() lines = ctx.during(ctx.watcher_callback) end)
				helpers.assert_true(lines[1]:find(expected, 1, true) ~= nil, lines[1])
			end)
		end
	end)
end)

helpers.describe("the log of a burst of keys", function()
	--- Appends `count` presses in one write.
	local function burst(ctx, count)
		local handle = assert(io.open(ctx.root .. "/metrics/karabiner_kc.log", "a"))
		handle:write(("a\n"):rep(count))
		handle:close()
	end

	helpers.it("leaves the main loop after 200 keys, and names a continuation that fails", function()
		with_bridge(function(ctx)
			ctx.init()
			local continue
			package.loaded[SCHEDULER].after = function(_, callback) continue = callback return {}, true end
			burst(ctx, 201)
			ctx.watcher_callback()
			helpers.assert_eq(#ctx.rows, 200)
			refusals.with_open("r", function()
				return { seek = function() return 500 end, read = function() error("disk away", 0) end, close = always }
			end, function()
				assert_says(ctx.during(continue), "error: drain_log() raised (continuation): disk away")
			end)
		end)
	end)

	helpers.it("tells that the rest waits when no continuation could be armed, or canceled", function()
		with_bridge(function(ctx)
			ctx.init()
			local scheduler = package.loaded[SCHEDULER]
			scheduler.after = function() return {}, false end
			burst(ctx, 200)
			assert_says(ctx.during(ctx.watcher_callback),
				"error: Drain continuation refused; the remainder waits for the next append.")
			scheduler.after = function() return {}, true end
			burst(ctx, 200)
			ctx.watcher_callback()
			scheduler.cancel = function() return "still armed" end
			assert_says(ctx.during(ctx.bridge.stop),
				"error: Drain continuation cleanup failed; exact handle retained: still armed.")
			scheduler.cancel = always
		end)
	end)
end)
