--- tests/unit/diagnostics/ui/test_native_pool_probe_stages.lua

--- ==============================================================================
--- MODULE: Native Pool Probe Stage Controls
--- DESCRIPTION:
--- Each pool probe must give up on its own, publish once, hold only its pending
--- timers, and never accept a window whose business owner is half retired,
--- revived or still running. A refusal names the stage it stopped at.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.native_pool_world")

local function outcome(kind, faults)
	local world = World.start(kind, faults)
	World.drain(world)
	return world.receipt, world
end

local function refused(kind, reason, faults)
	local receipt, world = outcome(kind, faults)
	helpers.assert_not_nil(receipt, "no receipt for " .. reason)
	helpers.assert_eq(receipt.status, "error", "reported as success: " .. reason)
	local said = table.concat(receipt.errors, "\n")
	helpers.assert_true(said:find(reason, 1, true) ~= nil, "expected " .. reason .. ", said " .. said)
	return receipt, world
end

local DEADLINE = "native deadline exceeded"

--- Runs a hook once, when the second window has just opened.
local function when_b_opens(change)
	return { opened = function(world, session)
		if session.phase == "b" then change(world, world.state.entries[1], world.sessions[1]) end
	end }
end

for _, kind in ipairs({ "layout", "permission", "picker" }) do
	helpers.describe(kind .. " pool probe deadline and publication", function()
		helpers.it("gives up from its steps even when its deadline timer never fires", function()
			refused(kind, DEADLINE, { swallow = function(_, delay) return delay == 35 end,
				hidden = function() return true end })
		end)

		helpers.it("gives up from its deadline timer even when no step ever runs", function()
			local _, world = refused(kind, DEADLINE, { swallow = function(_, delay) return delay ~= 35 end })
			helpers.assert_eq(world.clock, 35)
		end)

		helpers.it("counts 35 s on the monotonic clock, to the nanosecond", function()
			local function at(elapsed)
				local calls = 0
				return { time = function() calls = calls + 1; return calls == 1 and 0 or elapsed end }
			end
			helpers.assert_eq((outcome(kind, at(35e9 - 1000))).status, "ok")
			refused(kind, DEADLINE, at(35e9))
		end)

		helpers.it("publishes once even when its own publication fails", function()
			local calls = 0
			local world = World.start(kind, { done = function()
				return function() calls = calls + 1; error("publication refused") end
			end })
			pcall(World.drain, world)
			helpers.assert_eq(calls, 1)
		end)

		helpers.it("ignores a page answer that arrives after the verdict", function()
			local receipt, world = outcome(kind)
			for _, completion in ipairs(world.completions) do completion() end
			helpers.assert_eq(#receipt.errors, 0)
		end)

		helpers.it("holds only its pending timers while it runs", function()
			for _, steps in ipairs({ 3, 7, 12 }) do
				local world = World.start(kind)
				World.drain(world, steps)
				local pending = {}
				for _, entry in ipairs(world.queue) do if not entry.stopped then pending[entry.handle] = true end end
				local held, probes = 0, 0
				for timer in pairs(world.state.timers) do
					held = held + 1
					helpers.assert_true(pending[timer] == true, "a fired timer is still held after " .. steps)
				end
				for _, entry in ipairs(world.queue) do
					if not entry.stopped and (entry.delay == 0.05 or entry.delay == 35) then probes = probes + 1 end
				end
				helpers.assert_eq(held, probes, "a pending probe timer is not held after " .. steps)
			end
		end)

		helpers.it("accepts the lowest native window number", function()
			local receipt = outcome(kind, { window_id = function(_, session) return session.number - 100 end })
			helpers.assert_eq(receipt.status, "ok")
			helpers.assert_eq(receipt.a.window_id, 1)
		end)

		helpers.it("waits for a page effect that lands after its completion", function()
			local receipt = outcome(kind, { delay = function(_, step) if step == "effect" then return 1 end end })
			helpers.assert_eq(receipt.status, "ok")
			helpers.assert_eq(receipt.b.javascript_completed, true)
		end)
	end)

	helpers.describe(kind .. " pool probe retired owner", function()
		helpers.it("refuses a second window that revives the first view", function()
			refused(kind, "A", when_b_opens(function(world, a)
				debug.setmetatable(a.view, { __index = world.view_methods })
			end))
		end)

		helpers.it("refuses a first owner that runs again behind the second window", function()
			local reason = kind == "layout" and "B revived retired A" or kind == "permission" and "B revived retired A"
				or "B confirmation revived or invoked A"
			refused(kind, reason, when_b_opens(function(_, a)
				if kind == "layout" then a.refreshes = 3 elseif kind == "permission" then a.settings = 2
				else a.confirmations = 2 end
			end))
		end)

		for _, field in ipairs({ "receiver", "callback", "domain", "sentinel" }) do
			local weak = ({ layout = { receiver = true, domain = true }, picker = { callback = true, sentinel = true },
				permission = { receiver = true, callback = true, sentinel = true } })[kind][field]
			if weak and not (kind == "picker" and field == "sentinel") then
				helpers.it("refuses a first owner whose " .. field .. " is alive again", function()
					local held = function() end
					refused(kind, "A", when_b_opens(function(_, a) a.weak[field] = held end))
				end)
			end
			if weak then
				helpers.it("never counts a window closed while its " .. field .. " is still alive", function()
					local held
					local receipt = refused(kind, DEADLINE, { retired = function(world)
						held = held or function() end
						world.state.entries[#world.state.entries].weak[field] = held
					end })
					helpers.assert_nil(receipt.a)
				end)
			end
		end

		helpers.it("never counts a window closed while its view or a product timer remains", function()
			local receipt = refused(kind, DEADLINE, { retired = function(world, session)
				world.kept = world.kept or world.state.entries[#world.state.entries].view
				debug.setmetatable(world.kept, { __index = world.view_methods })
			end })
			helpers.assert_nil(receipt.a)
			receipt = refused(kind, DEADLINE, { retired = function(world) world.product_timers = 1 end })
			helpers.assert_nil(receipt.a)
		end)
	end)
end

for _, kind in ipairs({ "layout", "permission" }) do
	local fields = kind == "layout" and { "receiver", "domain" } or { "receiver", "callback", "sentinel" }
	helpers.describe(kind .. " pool probe healthy retention", function()
		for _, field in ipairs(fields) do
			helpers.it("refuses a " .. field .. " that is not retained while the window is open", function()
				-- The sentinel is added by the probe itself, after the snapshot.
				local faults = { snapshot = function(_, _, seen)
					if field ~= "sentinel" then seen.weak[field] = nil end
				end }
				if field == "sentinel" then
					faults = { window_id = function(world) world.state_weak = true end,
						snapshot = function(world, _, seen)
							setmetatable(seen.weak, { __mode = "v", __newindex = function() end })
						end }
				end
				refused(kind, field == "sentinel" and "healthy retention absent" or field == "callback"
					and "foreign actual settings callback" or "healthy", faults)
			end)
		end
	end)
end

--- The stage reported for one failure of the layout probe.
local function observed(faults)
	local receipt, world = outcome("layout", faults)
	return receipt.failure_observation, world
end

local function entry(phase, changes)
	local value = { phase = phase, refreshes = 2, ax_close_ack = false, javascript_completed = true,
		userdata_consumed = false, receiver_collected = false, domain_collected = false }
	for key, item in pairs(changes or {}) do value[key] = item end
	return value
end

helpers.describe("layout pool probe failure observation", function()
	helpers.it("names no failure and ends on its last stage when healthy", function()
		local receipt, world = outcome("layout")
		helpers.assert_nil(receipt.failure_observation)
		helpers.assert_eq(world.state.phase, "complete")
		helpers.assert_nil(world.state.current)
		helpers.assert_eq(world.callbacks, 4)
		for _, script in ipairs(world.scripts) do
			helpers.assert_true(script:find("getElementById('btn-refresh')", 1, true) ~= nil)
		end
		helpers.assert_eq(world.ports.snapshot(), { platform = "macos", index = { layouts = {} }, installed = {},
			provided = {}, builtin = {}, active = "", busy = false })
	end)

	helpers.it("reports the stage and what each window had reached", function()
		helpers.assert_eq(observed({ close = function() return false end }),
			{ phase = "close_a", entries = { entry("a") } })
		helpers.assert_eq(observed({ hidden = function() return true end }),
			{ phase = "ready_a", entries = { entry("a", { refreshes = 1, javascript_completed = false }) } })
		helpers.assert_eq(observed({ evaluation = function() return { value = false } end }),
			{ phase = "refresh_a", entries = { entry("a", { refreshes = 1, javascript_completed = false }) } })
		helpers.assert_eq(observed({ window_pid = function() return 1 end }),
			{ phase = "open_a", entries = { entry("a", { refreshes = 0, javascript_completed = false }) } })
		helpers.assert_eq(observed({ window_pid = function(_, session) if session.phase == "b" then return 1 end end }),
			{ phase = "open_b", entries = {
				entry("a", { ax_close_ack = true, userdata_consumed = true, receiver_collected = true,
					domain_collected = true }),
				entry("b", { refreshes = 0, javascript_completed = false }) } })
	end)

	helpers.it("reports the starting stage before any window", function()
		local seen = observed({ swallow = function(_, delay) return delay ~= 35 end, open = function() return false end })
		helpers.assert_eq(seen.phase, "open_a")
		helpers.assert_eq(seen.entries[1].userdata_consumed, false)
	end)

	helpers.it("refuses a second refresh observed for one click", function()
		local ok, detail
		outcome("layout", { after_message = function(world)
			ok, detail = pcall(world.ports.refresh, function() end)
		end })
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(detail):find("duplicate native refresh observation", 1, true) ~= nil,
			tostring(detail))
	end)

	helpers.it("refuses a retired owner that refreshes again", function()
		refused("layout", "retired business owner executed again", { retired = function(world)
			pcall(world.ports.refresh, function() end)
		end })
	end)

	helpers.it("refuses every business action but the refresh", function()
		local _, world = outcome("layout")
		for _, name in ipairs({ "install", "uninstall", "select" }) do
			local ok, detail = pcall(world.ports[name])
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find("must not " .. name, 1, true) ~= nil, tostring(detail))
		end
		local ok, detail = pcall(world.ports.refresh, function() end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(detail):find("outside an active phase", 1, true) ~= nil, tostring(detail))
	end)
end)

--- Requires a permission run to stop with a reason at a named stage.
local function permission_stops(stage, reason, faults)
	local receipt = refused("permission", reason, faults)
	helpers.assert_eq(receipt.failure_phase, stage, reason)
	return receipt
end

helpers.describe("permission pool probe stages", function()
	helpers.it("shows the login items request, keeps the page action and names no failure", function()
		local receipt, world = outcome("permission")
		helpers.assert_nil(receipt.failure_phase)
		helpers.assert_eq(world.state.phase, "complete")
		helpers.assert_eq(world.kinds_shown, { "login_items", "login_items" })
		helpers.assert_eq(world.settings_result, true)
		local ready, click = world.scripts[1], world.scripts[2]
		for _, wanted in ipairs({ "document.getElementById('open')", "!document.getElementById('open').disabled",
			"typeof document.getElementById('open').onclick==='function'" }) do
			helpers.assert_true(ready:find(wanted, 1, true) ~= nil, wanted)
		end
		for _, wanted in ipairs({ "const button=document.getElementById('open');",
			"if(!button || button.disabled || typeof button.onclick!=='function') throw new Error('Settings unavailable');",
			"button.click(); true" }) do
			helpers.assert_true(click:find(wanted, 1, true) ~= nil, wanted)
		end
	end)

	helpers.it("names the stage it stopped at", function()
		permission_stops("open_a", "native window identity unavailable", { window_pid = function() return 1 end })
		permission_stops("settings_a", "native settings evaluation refused",
			{ evaluation = function(_, step) if step == "click" then return { value = false } end end })
		permission_stops("close_a", "actual AX close refused", { close = function() return false end })
	end)

	helpers.it("refuses a settings callback of another run or a second one", function()
		permission_stops("settings_a", "foreign settings callback",
			{ before_message = function(world) world.config.nonce = "other" end })
		permission_stops("settings_a", "duplicate settings callback",
			{ after_message = function(_, session) session.callback() end })
	end)

	helpers.it("refuses a callback when the native message was already observed", function()
		permission_stops("settings_a", "duplicate settings callback", { before_message = function(world)
			world.state.entries[#world.state.entries].native_message = { name = "earlier" }
		end })
	end)

	helpers.it("refuses a window whose close was not reported exactly once", function()
		for _, times in ipairs({ 0, 2 }) do
			permission_stops("close_a", "retired business or close callback differs", { opened = function(_, session)
				local report = session.on_closed
				session.on_closed = function() for _ = 1, times do report() end end
			end })
		end
	end)

	helpers.it("refuses a host that cannot close again once settled", function()
		refused("permission", "settled permission close was not idempotent",
			{ host_close = function() return false end })
	end)

	for _, field in ipairs({ "receiver", "callback", "sentinel" }) do
		helpers.it("does not call the callbacks collected while a " .. field .. " is alive", function()
			local held = function() end
			-- Revived after both windows closed, so only the receipt can tell.
			local receipt = outcome("permission", { host_close = function(world)
				world.state.entries[1].weak[field] = held
			end })
			helpers.assert_eq(receipt.settings_callbacks_collected, false)
		end)
	end
end)
