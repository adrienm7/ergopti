--- _shared/tests/lua/metrics/typing/physical_permission_history_contract.lua

--- ==============================================================================
--- MODULE: Physical Permission History Contract
--- DESCRIPTION:
--- A physical key press is kept only if every source allowed it over the whole
--- hold. These cases feed the history its receipts: what makes a composite
--- allowed, what ends the history for good, its bounds, and when it lets go.
--- ==============================================================================

local M = {}

local History = require("metrics.engine.capture.physical_permission_history")

local COMPONENTS = { "configuration", "context", "lifecycle", "pause", "capture" }
local OWNERS = { "configuration", "context", "lifecycle", "pause", "capture", "clock" }

--- A history over scripted ports, with the identities it was built with.
local function world(capacity, change)
	local w = { authority = true, records = {}, refusals = {}, at = 0, revision = {}, settled = {} }
	local d = { capture = {}, clock = {}, observers = {}, retirement = {} }
	for _, component in ipairs(COMPONENTS) do d.observers[component], w.revision[component] = {}, 0 end
	for _, component in ipairs(OWNERS) do
		d.retirement[component] = { token = {}, settled = function(capture, token)
			w.settled[#w.settled + 1] = { component, capture, token }
			if w.settling then return w.settling(component) end
			return true
		end }
	end
	d.current = function(capture)
		w.asked = capture
		if w.during_current then return w.during_current() end
		return w.authority
	end
	d.receive = function(record)
		w.records[#w.records + 1] = record
		if w.during then return w.during(record) end
		return true
	end
	d.on_refused = function(reason) w.refusals[#w.refusals + 1] = reason; error("a listener's own failure") end
	if change then change(d) end
	w.ports = d
	w.history = History.new(capacity or 64, d)
	return w
end

--- Sends one receipt, numbered and dated after the last unless `record` says so.
local function send(w, component, record, overrides)
	overrides = overrides or {}
	w.at = w.at + 10
	local full = { kind = "physical_" .. component, revision = (w.revision[component] or 0) + 1, at = w.at }
	for key, value in pairs(record or {}) do full[key] = value end
	local accepted, why = w.history.observe(overrides.capture or w.ports.capture, overrides.clock or w.ports.clock,
		component, overrides.observer or w.ports.observers[component], full)
	if accepted then w.revision[component] = full.revision end
	return accepted, why
end

local function filters(selectors)
	return { private_filter_enabled = true, secure_field_filter_enabled = true, system_auth_filter_enabled = true,
		disabled_apps = selectors or {} }
end

local APP = { name = "Kate", bundle_id = "org.kde.kate", path = "/Apps/Kate.app", pid = 42 }

local function boundary(source) return { source = source or "activation", stage = "boundary", complete = false, allowed = false } end

local function completion(overrides)
	local record = { source = "activation", stage = "complete", complete = true, allowed = true, fields_complete = true,
		correlated = true, private = false, secure = false, app = APP }
	for key, value in pairs(overrides or {}) do record[key] = value end
	return record
end

local GRANT = { complete = true, allowed = true }

--- Feeds every source a grant; answers the last published composite.
local function grant(w, context)
	assert(send(w, "configuration", filters()))
	assert(send(w, "context", boundary()))
	assert(send(w, "context", context or completion()))
	for _, component in ipairs({ "lifecycle", "pause", "capture" }) do assert(send(w, component, GRANT)) end
	return w.records[#w.records]
end

local function decision(w, first, last)
	return w.history.resolve_interval(w.ports.capture, w.ports.clock, first, last)
end

--- One receipt that ends the history, with the reason told.
local function ends(helpers, w, why, component, record, overrides)
	helpers.assert_eq(send(w, component, record, overrides), false, why)
	helpers.assert_eq(#w.refusals, 1, why)
	helpers.assert_contains(w.refusals[1], why)
	helpers.assert_eq(send(w, "pause", GRANT), false, "nothing repairs an ended history")
	helpers.assert_eq(decision(w, 1), { allowed = false })
	helpers.assert_eq(#w.refusals, 1)
end

--- What a composite holds and what a hold resolves to.
local function composite_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_permission_history: what allows a press", function()
		helpers.it("allows only once every source granted, with the application of that moment", function()
			local w = world()
			local last = grant(w)
			helpers.assert_true(rawequal(w.asked, w.ports.capture))
			helpers.assert_eq(last, { at = 60, allowed = true, app = APP })
			for index = 1, 5 do helpers.assert_eq(w.records[index], { at = index * 10, allowed = false }, index) end
			helpers.assert_eq(w.history.retained_count(), 6)
			helpers.assert_eq(decision(w, 60), { at = 60, allowed = true, app = APP })
			helpers.assert_eq(decision(w, 61, 99), { at = 60, allowed = true, app = APP })
			helpers.assert_eq(decision(w, 59, 61), { allowed = false })
			helpers.assert_eq(decision(w, 61, 60), { allowed = false })
			for _, bad in ipairs({ -1, 61.5, "61", math.huge }) do
				helpers.assert_eq(decision(w, bad), { allowed = false }, tostring(bad))
				helpers.assert_eq(decision(w, 61, bad), { allowed = false }, tostring(bad))
			end
		end)

		helpers.it("hands out copies", function()
			local w = world()
			grant(w)
			decision(w, 60).app.name = "forged"
			w.records[6].app.name = "forged"
			helpers.assert_eq(decision(w, 60).app.name, "Kate")
		end)

		helpers.it("denies while any one of the three admissions is withdrawn or incomplete", function()
			for _, component in ipairs({ "lifecycle", "pause", "capture" }) do
				for _, verdict in ipairs({ { complete = false, allowed = true }, { complete = true, allowed = false } }) do
					local w = world()
					grant(w)
					assert(send(w, component, verdict))
					helpers.assert_eq(w.records[#w.records].allowed, false, component)
					assert(send(w, component, GRANT))
					helpers.assert_eq(w.records[#w.records].allowed, true, component)
				end
			end
		end)

		helpers.it("denies on a context the writer did not complete whole", function()
			local denied = { { stage = "incomplete" }, { complete = false }, { fields_complete = false },
				{ correlated = false }, { allowed = false } }
			for _, overrides in ipairs(denied) do
				helpers.assert_eq(grant(world(), completion(overrides)).allowed, false, next(overrides))
			end
		end)
	end)
end

--- Which context receipts still count.
local function context_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_permission_history: the context in force", function()
		helpers.it("drops the context at every boundary and every configuration", function()
			local w = world()
			grant(w)
			assert(send(w, "context", boundary("private")))
			helpers.assert_eq(w.records[#w.records].allowed, false)
			assert(send(w, "context", completion({ source = "private" })))
			helpers.assert_eq(w.records[#w.records].allowed, true)
			assert(send(w, "configuration", filters()))
			helpers.assert_eq(w.records[#w.records].allowed, false, "the context predates this configuration")
		end)

		helpers.it("denies a context begun before the configuration in force", function()
			local w = world()
			assert(send(w, "context", boundary()))
			assert(send(w, "configuration", filters()))
			assert(send(w, "context", completion()))
			for _, component in ipairs({ "lifecycle", "pause", "capture" }) do assert(send(w, component, GRANT)) end
			helpers.assert_eq(w.records[#w.records].allowed, false)
			local changed = world()
			assert(send(changed, "configuration", filters()))
			assert(send(changed, "context", boundary()))
			assert(send(changed, "configuration", filters()))
			assert(send(changed, "context", completion()))
			for _, component in ipairs({ "lifecycle", "pause", "capture" }) do assert(send(changed, component, GRANT)) end
			helpers.assert_eq(changed.records[#changed.records].allowed, false)
		end)

		helpers.it("forgets an open writer when the context is bound again", function()
			local w = world()
			assert(send(w, "context", boundary()))
			assert(send(w, "context", boundary("binding")))
			assert(send(w, "context", boundary()), "a new writer may begin")
		end)
	end)
end

--- Receipts that end the history.
local function receipt_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_permission_history: what ends it", function()
		helpers.it("refuses a stranger's capture, clock or observer", function()
			ends(helpers, world(), "Physical history identity changed", "pause", GRANT, { capture = {} })
			ends(helpers, world(), "Physical history identity changed", "pause", GRANT, { clock = {} })
			ends(helpers, world(), "Physical observer identity changed", "pause", GRANT, { observer = {} })
			local w = world()
			ends(helpers, w, "Physical observer identity changed", "keyboard", GRANT, { observer = {} })
		end)

		helpers.it("refuses a receipt that is not this source's next one", function()
			ends(helpers, world(), "Invalid physical source receipt", "pause", { kind = "physical_capture" })
			ends(helpers, world(), "Physical receipt revision gap or replay", "pause", { revision = 2, complete = true, allowed = true })
			ends(helpers, world(), "Physical receipt revision gap or replay", "pause", { revision = 0, complete = true, allowed = true })
			for _, at in ipairs({ -1, 1.5, "20" }) do
				ends(helpers, world(), "Unordered native permission clock", "pause", { at = at, complete = true, allowed = true })
			end
			for _, at in ipairs({ 10, 9 }) do
				local w = world()
				assert(send(w, "pause", GRANT))
				ends(helpers, w, "Unordered native permission clock", "capture", { at = at, complete = true, allowed = true })
			end
			ends(helpers, world(), "Invalid authority verdict", "pause", { complete = "yes", allowed = true })
			ends(helpers, world(), "Invalid authority verdict", "pause", { complete = true })
		end)

		helpers.it("refuses a context that does not follow its own boundary", function()
			ends(helpers, world(), "Missing physical context writer source", "context", { source = "", stage = "boundary" })
			ends(helpers, world(), "Invalid context verdict", "context", { source = "x", stage = "boundary", allowed = false })
			ends(helpers, world(), "Invalid context verdict", "context", { source = "x", stage = "boundary", complete = false })
			ends(helpers, world(), "Invalid physical context stage", "context", completion({ stage = "done" }))
			ends(helpers, world(), "has no exact boundary", "context", completion())
			local w = world()
			assert(send(w, "context", boundary()))
			ends(helpers, w, "Physical context transaction reentered", "context", boundary())
			w = world()
			assert(send(w, "context", boundary("private")))
			ends(helpers, w, "has no exact boundary", "context", completion())
			w = world()
			assert(send(w, "context", boundary()))
			assert(send(w, "context", boundary("binding")))
			ends(helpers, w, "has no exact boundary", "context", completion())
		end)

		helpers.it("refuses an allowed context without its privacy fields or its application", function()
			local function after_boundary(why, overrides)
				local w = world()
				assert(send(w, "configuration", filters()))
				assert(send(w, "context", boundary()))
				ends(helpers, w, why, "context", completion(overrides))
			end
			after_boundary("Incomplete context privacy fields", { private = "no" })
			after_boundary("Incomplete context privacy fields", { secure = 0 })
			local broken = { { name = "" }, { bundle_id = "" }, { path = 3 }, { pid = 0 }, { pid = 1.5 }, { pid = "42" } }
			for _, change in ipairs(broken) do
				local app = { name = APP.name, bundle_id = APP.bundle_id, path = APP.path, pid = APP.pid }
				for key, value in pairs(change) do app[key] = value end
				after_boundary("Invalid retained physical application", { app = app })
			end
			after_boundary("Invalid retained physical application", { app = setmetatable({}, { __index = APP }) })
			local w = world()
			helpers.assert_eq(grant(w, completion({ app = { name = "a", bundle_id = "b", path = "c", pid = 1 } })).allowed, true)
		end)
	end)
end

--- The bounds of what the history retains.
local function bound_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_permission_history: its bounds", function()
		helpers.it("publishes its own limits", function()
			helpers.assert_eq({ History.MAX_HISTORY, History.MAX_SELECTORS, History.MAX_TEXT_BYTES }, { 4096, 256, 4096 })
		end)

		helpers.it("takes a capacity from one to the maximum", function()
			local one = world(1)
			assert(send(one, "pause", GRANT))
			ends(helpers, world(History.MAX_HISTORY), "Physical history identity changed", "pause", GRANT, { clock = {} })
			local accepted, why = send(one, "pause", GRANT)
			helpers.assert_eq(accepted, false)
			helpers.assert_contains(why, "Physical permission history exhausted")
			for _, capacity in ipairs({ 0, -1, 1.5, History.MAX_HISTORY + 1, "4" }) do
				local ok, failure = pcall(History.new, capacity, one.ports)
				helpers.assert_true(not ok and tostring(failure):find("Invalid permission history capacity", 1, true) ~= nil,
					tostring(capacity) .. " " .. tostring(failure))
			end
		end)

		helpers.it("retains the selectors up to their number and length", function()
			local function selectors(count, field, length)
				local list = {}
				for index = 1, count do list[index] = {} end
				if field then list[1][field] = string.rep("a", length) end
				return filters(list)
			end
			helpers.assert_eq(send(world(), "configuration", selectors(History.MAX_SELECTORS)), true)
			ends(helpers, world(), "Retained physical selector budget exhausted", "configuration",
				selectors(History.MAX_SELECTORS + 1))
			for _, field in ipairs({ "bundleID", "appPath" }) do
				helpers.assert_eq(send(world(), "configuration", selectors(1, field, History.MAX_TEXT_BYTES)), true)
				ends(helpers, world(), "Retained physical selector text budget exhausted", "configuration",
					selectors(1, field, History.MAX_TEXT_BYTES + 1))
			end
			ends(helpers, world(), "Invalid retained physical selectors", "configuration", filters(setmetatable({}, {})))
		end)

		helpers.it("retains an application text up to the same length", function()
			local long = string.rep("a", History.MAX_TEXT_BYTES)
			local app = { name = long, bundle_id = "b", path = "c", pid = 9 }
			helpers.assert_eq(grant(world(), completion({ app = app })).allowed, true)
			local w = world()
			assert(send(w, "configuration", filters()))
			assert(send(w, "context", boundary()))
			app.name = long .. "a"
			ends(helpers, w, "Invalid retained physical application", "context", completion({ app = app }))
		end)
	end)
end

--- The authority around each publication.
local function authority_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_permission_history: authority and reentry", function()
		helpers.it("ends without authority, however it is missing", function()
			for _, answer in ipairs({ false, "yes" }) do
				local w = world()
				w.authority = answer
				helpers.assert_eq(send(w, "pause", GRANT), false)
				helpers.assert_contains(w.refusals[1], "Physical capture authority is unavailable")
				helpers.assert_eq(#w.records, 0, "nothing is published")
			end
			local w = world()
			grant(w)
			w.during_current = function() error("gone") end
			helpers.assert_eq(decision(w, 60), { allowed = false })
			helpers.assert_contains(w.refusals[1], "Physical capture authority is unavailable")
		end)

		helpers.it("ends when authority goes around the publication", function()
			for _, case in ipairs({ { 2, "revoked before publication" }, { 3, "revoked after publication" } }) do
				local w, asked = world(), 0
				w.during_current = function() asked = asked + 1; return asked < case[1] end
				helpers.assert_eq(send(w, "pause", GRANT), false, case[2])
				helpers.assert_eq(w.history.retained_count(), 0, case[2])
			end
			local w, asked = world(), 0
			grant(w)
			w.during_current = function() asked = asked + 1; return asked < 2 end
			helpers.assert_eq(decision(w, 60), { allowed = false }, "withdrawn while the hold is resolved")
		end)

		helpers.it("keeps nothing its consumer did not acknowledge", function()
			for _, during in ipairs({ function() return false end, function() return "yes" end,
				function() error("consumer failed") end }) do
				local w = world()
				w.during = during
				helpers.assert_eq(send(w, "pause", GRANT), false)
				helpers.assert_contains(w.refusals[1], "subscriber refused or revoked")
				helpers.assert_eq(w.history.retained_count(), 0)
			end
		end)

		helpers.it("ends on a call made from inside its own publication", function()
			local w = world()
			local inner
			w.during = function() inner = decision(w, 1); return true end
			helpers.assert_eq(send(w, "pause", GRANT), false)
			helpers.assert_eq(inner, { allowed = false })
			helpers.assert_eq(w.refusals, { "Physical permission history reentered" })
		end)
	end)
end

--- Stopping, source retirement and the final release of the history.
local function retirement_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_permission_history: retirement", function()
		helpers.it("stops for its exact capture only", function()
			local w = world()
			grant(w)
			helpers.assert_eq(w.history.stop({}), false)
			helpers.assert_eq(w.history.gap({}), false)
			helpers.assert_eq(decision(w, 60).allowed, true)
			helpers.assert_eq(w.history.stop(w.ports.capture), true)
			helpers.assert_eq(decision(w, 60), { allowed = false })
			helpers.assert_eq(send(w, "pause", GRANT), false)
			helpers.assert_eq({ w.history.retained_count(), #w.refusals }, { 6, 0 })
		end)

		helpers.it("ends when a source detaches or refuses", function()
			for _, method in ipairs({ "detach", "refused" }) do
				local w = world()
				local accepted, why = w.history[method](w.ports.capture, "pause", w.ports.observers.pause)
				helpers.assert_eq({ accepted, why }, { false, "Physical observer detached or refused receipts" }, method)
				helpers.assert_eq(w.history[method](w.ports.capture, "pause", w.ports.observers.pause), false)
				helpers.assert_eq(#w.refusals, 1)
				for _, wrong in ipairs({ { {}, "pause", w.ports.observers.pause }, { false, "keyboard", nil },
					{ false, "pause", {} } }) do
					local other = world()
					local _, reason = other.history[method](wrong[1] or other.ports.capture, wrong[2], wrong[3])
					helpers.assert_eq(reason, "Physical source retirement identity changed")
				end
			end
		end)

		helpers.it("lets go of the history once every native owner settled", function()
			local w = world()
			grant(w)
			local capture = w.ports.capture
			helpers.assert_eq(w.history.retired(capture), false, "still running")
			w.history.stop(capture)
			helpers.assert_eq(w.history.retired({}), false)
			helpers.assert_eq(#w.settled, 0)
			for _, component in ipairs(OWNERS) do
				for _, answer in ipairs({ false, "yes", "raise" }) do
					w.settling = function(asked)
						if asked ~= component then return true end
						if answer == "raise" then error("unsettled") end
						return answer
					end
					helpers.assert_eq(w.history.retired(capture), false, component)
					helpers.assert_eq(w.history.retained_count(), 6)
				end
			end
			w.settling, w.settled = nil, {}
			helpers.assert_eq(w.history.retired(capture), true)
			for index, component in ipairs(OWNERS) do
				helpers.assert_eq(w.settled[index][1], component)
				helpers.assert_true(rawequal(w.settled[index][2], capture))
				helpers.assert_true(rawequal(w.settled[index][3], w.ports.retirement[component].token))
			end
			helpers.assert_eq(w.history.retained_count(), 0)
			helpers.assert_eq(w.history.retired(capture), false, "once")
		end)

		helpers.it("is not retired by a call made while it asks its owners", function()
			local w = world()
			w.history.stop(w.ports.capture)
			local inner
			w.settling = function(component)
				if component == "context" then w.settling, inner = nil, w.history.retired(w.ports.capture) end
				return true
			end
			helpers.assert_eq(w.history.retired(w.ports.capture), false)
			helpers.assert_eq(inner, false)
			helpers.assert_eq(w.history.retired(w.ports.capture), true)
		end)
	end)
end

--- What construction demands.
local function construction_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_permission_history: construction", function()
		helpers.it("needs every identity, port, observer and retirement owner", function()
			local function refused(why, change)
				local ok, failure = pcall(world, 4, change)
				helpers.assert_true(not ok and tostring(failure):find(why, 1, true) ~= nil,
					why .. " expected, got " .. tostring(failure))
			end
			for _, field in ipairs({ "capture", "clock", "observers" }) do
				refused("Missing exact physical history identities", function(d) d[field] = "x" end)
			end
			for _, field in ipairs({ "current", "receive", "on_refused" }) do
				refused("Missing physical permission history ports", function(d) d[field] = nil end)
			end
			for _, component in ipairs(COMPONENTS) do
				refused("Missing physical observer: " .. component, function(d) d.observers[component] = nil end)
			end
			refused("Missing native permission-history retirement owners", function(d) d.retirement = nil end)
			for _, component in ipairs(OWNERS) do
				for _, broken in ipairs({ false, { settled = print }, { token = {}, settled = 1 }, { token = "t", settled = print } }) do
					refused("Missing native retirement owner: " .. component, function(d) d.retirement[component] = broken end)
				end
			end
			local ok, failure = pcall(History.new, 4, nil)
			helpers.assert_true(not ok and tostring(failure):find("Missing exact physical history identities", 1, true) ~= nil,
				tostring(failure))
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	composite_cases(helpers)
	context_cases(helpers)
	receipt_cases(helpers)
	bound_cases(helpers)
	authority_cases(helpers)
	retirement_cases(helpers)
	construction_cases(helpers)
end

return M
