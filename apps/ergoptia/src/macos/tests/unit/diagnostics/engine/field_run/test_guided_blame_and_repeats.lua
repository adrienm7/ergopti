--- tests/unit/diagnostics/engine/field_run/test_guided_blame_and_repeats.lua

--- ==============================================================================
--- MODULE: Guided Step Blame And Repeated Answers
--- DESCRIPTION:
--- A refused declaration points at the very line that handed it to the reader,
--- a check that answers twice finishes the step once, and a count is measured
--- from a baseline that held no number.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Guided = require("diagnostics.engine.field_run.guided")

local SECTION = { prompt = "prompt.json", answer = "answer_1.json", poll_seconds = 1 }
local ATTEST = { id = "s", mode = "attest", gesture = "Look", gesture_seconds = 10, deadline_seconds = 30 }
local OBSERVE = { id = "s", mode = "observe", gesture = "Press", gesture_seconds = 10, deadline_seconds = 30,
	check = "c", ["until"] = { condition = "rises", steps = { "n" } } }

local function changed(source, key, value)
	local result = {}
	for name, held in pairs(source) do result[name] = held end
	result[key] = value
	return result
end





-- =====================================
-- =====================================
-- ======= 1/ The Line To Blame ========
-- =====================================
-- =====================================

--- Asserts that the refusal of a declaration names the line calling its reader.
local function blamed(validate, declaration)
	local function reader() validate(declaration) end
	local expected
	local ok, err = pcall(function()
		expected = debug.getinfo(1, "l").currentline; reader()
	end)
	helpers.assert_eq(ok, false)
	helpers.assert_contains(tostring(err), "test_guided_blame_and_repeats.lua:" .. expected .. ": field run:")
end

helpers.describe("guided declaration: the blamed line", function()
	helpers.it("is the reader's caller for every refusal", function()
		for _, section in ipairs({ changed(SECTION, "prompt", "a/b"), changed(SECTION, "poll_seconds", 0) }) do
			blamed(Guided.validate_section, section)
		end
		local steps = {
			changed(ATTEST, "mode", "other"),
			changed(ATTEST, "gesture", " "),
			changed(ATTEST, "gesture_seconds", 9),
			changed(ATTEST, "check", 1),
			changed(ATTEST, "until", {}),
			changed(OBSERVE, "check", false),
			changed(OBSERVE, "until", { condition = "falls" }),
			changed(OBSERVE, "until", { condition = "rises", steps = { "n" }, steady = {} }),
		}
		for _, step in ipairs(steps) do blamed(Guided.validate_step, step) end
	end)

	helpers.it("is the reader's caller for a missing section", function()
		blamed(Guided.validate_section, nil)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Running Twice Over =======
-- =====================================
-- =====================================

--- Runs one step over recording ports whose cancel may be ineffective.
local function running(step)
	local world = { timers = {}, cancelled = {}, checks = 0, callbacks = {}, finished = {}, files = {}, now = 0 }
	local ports = {
		now_ms = function() return world.now end,
		after = function(_, fn)
			world.timers[#world.timers + 1] = fn
			return fn
		end,
		cancel = function(timer) world.cancelled[#world.cancelled + 1] = timer end,
		remove = function(path) world.files[path] = nil end,
		write = function(path, text) world.files[path] = text; return true end,
		read = function(path)
			if world.files[path] == nil then return nil, "absent" end
			return world.files[path], "ok"
		end,
	}
	Guided.run(step, { ports = ports, prompt_path = "/p", answer_path = "/a", request_id = "r", schema = 1,
		poll_seconds = 1, active = function() return true end,
		run_check = function(_, callback)
			world.checks = world.checks + 1
			world.callbacks[#world.callbacks + 1] = callback
		end }, function(verdict) world.finished[#world.finished + 1] = verdict end)
	return world
end

local function report(value)
	return { steps = { { id = "n", state = "ok", value = value } } }
end

helpers.describe("guided step: a check that answers twice", function()
	helpers.it("finishes an observation once and leaves its stale timer inert", function()
		local world = running(OBSERVE)
		world.callbacks[1]("pass", {}, report("0"))
		world.timers[1]()
		world.callbacks[2]("pass", {}, report("0"))
		world.callbacks[2]("pass", {}, report("1"))
		world.callbacks[2]("pass", {}, report("2"))
		helpers.assert_eq(world.finished, { "pass" })
		helpers.assert_eq(world.cancelled, { world.timers[2] })
		world.timers[2]()
		helpers.assert_eq(world.checks, 2)
		helpers.assert_eq(world.finished, { "pass" })
	end)

	helpers.it("finishes an attestation once", function()
		local world = running(changed(ATTEST, "check", "c"))
		world.files["/a"] = Json.encode({ step = "s", answer = "pass" })
		world.timers[1]()
		world.callbacks[1]("pass", {}, report("1"))
		world.callbacks[1]("fail", {}, report("1"))
		helpers.assert_eq(world.finished, { "pass" })
	end)

	helpers.it("sees a count rise from a baseline that held no number", function()
		local world = running(OBSERVE)
		world.callbacks[1]("pass", {}, report("none"))
		world.timers[1]()
		world.callbacks[2]("pass", {}, report("1"))
		helpers.assert_eq(world.finished, { "pass" })
	end)
end)

helpers.describe("guided step: its log", function()
	helpers.it("logs under the field run's tag", function()
		local module = "diagnostics.engine.field_run.guided"
		helpers.with_stub_scope({ "core.logger.engine.logger", module }, function()
			local tags, logger = {}, helpers.make_logger_stub()
			logger.info = function(tag) tags[#tags + 1] = tag end
			package.loaded["core.logger.engine.logger"] = logger
			package.loaded[module] = nil
			require(module).run(ATTEST, { ports = { remove = function() end, write = function() return false end,
				now_ms = function() return 0 end }, prompt_path = "/p", answer_path = "/a", request_id = "r",
				schema = 1, poll_seconds = 1 }, function() end)
			helpers.assert_eq(tags, { "field_run" })
		end)
	end)
end)
