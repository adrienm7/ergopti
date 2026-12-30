--- _shared/tests/lua/metrics/typing/physical_accepted_context_contract.lua

--- ==============================================================================
--- MODULE: Accepted Context Contract
--- DESCRIPTION:
--- A key press is stored with the application and the date it was accepted
--- under, or not at all. These cases drive the projection over scripted ports:
--- permission withdrawn at any moment reads nothing more, a broken port or a
--- reentrant call retires the projection, and the refusal is reported once.
--- ==============================================================================

local M = {}

local Context = require("metrics.engine.capture.physical_accepted_context")

local DATE = "2026-11-10 09:08:07.006"

--- A world whose ports are logged, and each replaceable by `script[name]`.
local function world()
	local w = { calls = {}, script = {}, allowed = true, revision = 4, app = "kate", refusals = {} }
	local defaults = {
		current = function() return w.allowed end,
		revision = function() return w.revision end,
		convert = function(ticks) return tonumber(ticks) end,
		resolve_interval = function() return { allowed = true, app = { name = w.app } } end,
		calendar = function() return DATE end,
		on_refused = function(reason) w.refusals[#w.refusals + 1] = reason end,
	}
	local ports = {}
	for name, default in pairs(defaults) do
		ports[name] = function(...)
			if name ~= "current" then w.calls[#w.calls + 1] = { name, ... } end
			return (w.script[name] or default)(...)
		end
	end
	w.ports, w.owner = ports, {}
	w.projection = Context.new(w.owner, ports)
	return w
end

--- The names of the ports called, in order.
local function called(w)
	local names = {}
	for index, call in ipairs(w.calls) do names[index] = call[1] end
	return table.concat(names, " ")
end

local DENIED = { allowed = false }

--- What an accepted press carries, and what refuses one.
local function acceptance_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_accepted_context: what is stored with a press", function()
		helpers.it("gives the original application and the date of acceptance", function()
			local w = world()
			helpers.assert_eq(w.projection.context("0"), { allowed = true, app = "kate", timestamp = DATE })
			helpers.assert_eq(w.calls[2], { "convert", "0" })
			helpers.assert_eq(w.calls[3], { "resolve_interval", 0, 0 })
		end)

		helpers.it("judges a whole hold over its two converted ends, and asks no date", function()
			local w = world()
			helpers.assert_eq(w.projection.context_interval("10", "25"), { allowed = true })
			helpers.assert_eq(w.calls[4], { "resolve_interval", 10, 25 })
			helpers.assert_true(called(w):find("calendar", 1, true) == nil, called(w))
			w.script.resolve_interval = function() return { allowed = "yes" } end
			helpers.assert_eq(w.projection.context_interval("10", "25"), DENIED)
		end)

		helpers.it("reads nothing at all while the capture is not permitted or once stopped", function()
			local w = world()
			w.allowed = false
			helpers.assert_eq(w.projection.context("1"), DENIED)
			helpers.assert_eq(w.projection.context_interval("1", "2"), DENIED)
			w.allowed = "yes"
			helpers.assert_eq(w.projection.context("1"), DENIED)
			helpers.assert_eq(called(w), "")
			w.allowed = true
			w.projection.stop()
			local asked = 0
			w.script.current = function() asked = asked + 1; return true end
			helpers.assert_eq(w.projection.context("1"), DENIED)
			helpers.assert_eq(w.projection.context_interval("1", "2"), DENIED)
			helpers.assert_eq({ asked, called(w) }, { 0, "" })
		end)
	end)
end

--- What changes while a press is being read.
local function interruption_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_accepted_context: permission withdrawn midway", function()
		helpers.it("stops at once when permission is withdrawn while a port runs", function()
			local paths = {
				context = { "revision", "convert", "resolve_interval", "calendar", "revision", "resolve_interval",
					"revision" },
				context_interval = { "revision", "convert", "convert", "resolve_interval", "revision" },
			}
			for method, path in pairs(paths) do
				for withdrawn = 1, #path do
					for _, how in ipairs({ "revoked", "stopped" }) do
						local w, seen = world(), 0
						local function step(name, answer)
							w.script[name] = function(...)
								seen = seen + 1
								if seen == withdrawn then
									if how == "revoked" then w.allowed = false else w.projection.stop() end
								end
								return answer(...)
							end
						end
						step("revision", function() return 4 end)
						step("convert", tonumber)
						step("resolve_interval", function() return { allowed = true, app = { name = "kate" } } end)
						step("calendar", function() return DATE end)
						local label = method .. " " .. how .. " during call " .. withdrawn
						helpers.assert_eq(w.projection[method]("1", "2"), DENIED, label)
						helpers.assert_eq(seen, withdrawn, label)
					end
				end
			end
		end)

		helpers.it("refuses a press whose history or application changed while it was read", function()
			local w, asked = world(), 0
			w.script.revision = function() asked = asked + 1; return asked end
			helpers.assert_eq(w.projection.context("1"), DENIED)
			helpers.assert_eq(w.projection.context_interval("1", "2"), DENIED)
			w.script.revision = nil
			for label, second in pairs({ ["another application"] = { allowed = true, app = { name = "vault" } },
				["permission gone"] = { allowed = false, app = { name = "kate" } } }) do
				local answers = 0
				w.script.resolve_interval = function()
					answers = answers + 1
					if answers == 1 then return { allowed = true, app = { name = "kate" } } end
					return second
				end
				helpers.assert_eq(w.projection.context("1"), DENIED, label)
			end
			w.script.resolve_interval = function() return { allowed = false } end
			helpers.assert_eq(w.projection.context("1"), DENIED)
			helpers.assert_eq(#w.refusals, 0, "a plain refusal retires nothing")
		end)
	end)
end

--- What retires the projection for good.
local function failure_cases(helpers)
	--- The error a call raises with a port answering `value`.
	local function failure(port, value, method)
		local w = world()
		w.script[port] = function() return value end
		local ok, why = pcall(w.projection[method or "context"], "1", "2")
		helpers.assert_true(not ok, port .. " accepted " .. tostring(value))
		helpers.assert_eq(w.refusals, { why }, "the refusal is reported with its reason")
		helpers.assert_eq(w.projection.context("1"), DENIED, "a retired projection accepts nothing")
		return tostring(why)
	end

	helpers.describe("metrics.engine.capture.physical_accepted_context: a broken port retires it", function()
		helpers.it("takes only whole non-negative numbers for the revision and the times", function()
			for _, value in ipairs({ -1, 0.5, 0 / 0, math.huge, "1", false }) do
				helpers.assert_contains(failure("revision", value), "Invalid accepted context history revision")
				helpers.assert_contains(failure("convert", value), "Invalid accepted context original timestamp")
			end
			helpers.assert_contains(failure("convert", -1, "context_interval"), "original timestamp")
		end)

		helpers.it("needs the name of the application and a dated calendar", function()
			for _, decision in ipairs({ { allowed = true }, { allowed = true, app = {} },
				{ allowed = true, app = { name = "" } }, { allowed = true, app = "kate" } }) do
				helpers.assert_contains(failure("resolve_interval", decision), "Missing original accepted context application")
			end
			for _, value in ipairs({ "2026-11-10 09:08:07", "yesterday", 12 }) do
				helpers.assert_contains(failure("calendar", value), "Invalid accepted context calendar")
			end
		end)

		helpers.it("hands a port's own error to the caller unchanged, and reports it once", function()
			local w = world()
			w.script.convert = function() error("clock gone", 0) end
			w.script.on_refused = function(reason) w.refusals[#w.refusals + 1] = reason; error("listener failed") end
			local ok, why = pcall(w.projection.context, "1")
			helpers.assert_eq({ ok, why }, { false, "clock gone" })
			helpers.assert_eq(w.refusals, { "clock gone" })
		end)
	end)
end

--- Reentrancy, construction and detach.
local function wiring_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_accepted_context: its wiring", function()
		helpers.it("refuses a reentrant call, the outer one with it", function()
			local w = world()
			local inner
			w.script.calendar = function()
				inner = { w.projection.context("2"), w.projection.context_interval("2", "3") }
				return DATE
			end
			helpers.assert_eq(w.projection.context("1"), DENIED)
			helpers.assert_eq(inner, { DENIED, DENIED })
			helpers.assert_eq(w.refusals, { "Accepted context reentered" })
		end)

		helpers.it("reports one refusal when the call it refused also fails", function()
			local w = world()
			w.script.calendar = function()
				w.projection.context("2")
				error("calendar failed", 0)
			end
			local ok, why = pcall(w.projection.context, "1")
			helpers.assert_eq({ ok, why }, { false, "calendar failed" })
			helpers.assert_eq(w.refusals, { "Accepted context reentered" })
		end)

		helpers.it("refuses to start without its owner or one of its ports", function()
			local ports = world().ports
			for _, arguments in ipairs({ { nil, ports }, { "owner", ports }, { {}, nil }, { {}, "ports" } }) do
				local ok, why = pcall(Context.new, arguments[1], arguments[2])
				helpers.assert_true(not ok and tostring(why):find("Missing accepted context owner", 1, true) ~= nil, tostring(why))
			end
			for name in pairs(ports) do
				local partial = {}
				for other, port in pairs(ports) do if other ~= name then partial[other] = port end end
				local ok, why = pcall(Context.new, {}, partial)
				helpers.assert_true(not ok and tostring(why):find("Missing accepted context port: " .. name, 1, true) ~= nil,
					tostring(why))
			end
		end)

		helpers.it("lets its owner detach the subscription", function()
			local w = world()
			local subscription = w.projection.subscription()
			local token = subscription.identity(w.owner)
			helpers.assert_eq(subscription.current(w.owner, token), true)
			helpers.assert_eq(subscription.detach(w.owner, token), true)
			helpers.assert_eq(subscription.retired(w.owner, token), true)
			helpers.assert_eq(w.projection.context("1"), DENIED)
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	acceptance_cases(helpers)
	interruption_cases(helpers)
	failure_cases(helpers)
	wiring_cases(helpers)
end

return M
