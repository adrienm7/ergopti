--- tests/unit/diagnostics/engine/test_field_run_blame_survivors.lua

--- ==============================================================================
--- MODULE: Field Run Blame And Abandoned Steps
--- DESCRIPTION:
--- The line each declaration or publication refusal blames, and the silence of a
--- guided step abandoned because its run stopped.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.logger.engine.logger", "diagnostics.engine.field_run.guided",
	"diagnostics.engine.field_run.selftest" }

--- Loads one module fresh over a silent logger.
local function with_module(name, body)
	helpers.with_stub_scope(MODULES, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded[name] = nil
		body(require(name))
	end)
end

--- Calls `failing` from a named frame; returns the error and that frame's line.
local function blamed(failing)
	local line
	-- Not a tail call, or the blamed level would move
	local function inner()
		line = debug.getinfo(1, "l").currentline + 1
		failing()
		return nil
	end
	local ok, err = pcall(inner)
	helpers.assert_eq(ok, false)
	return tostring(err), ":" .. line .. ": "
end

helpers.describe("guided steps: an observing step without a check", function()
	helpers.it("blames the caller of the validation's caller", function()
		with_module("diagnostics.engine.field_run.guided", function(Guided)
			local err, place = blamed(function()
				Guided.validate_step({ id = "s", mode = "observe", gesture = "Press.", gesture_seconds = 30,
					deadline_seconds = 60 })
				return nil
			end)
			helpers.assert_contains(err, "observes no check")
			helpers.assert_contains(err, place)
		end)
	end)
end)

helpers.describe("selftest window: what a refusal blames", function()
	helpers.it("blames the line that called publish or retract", function()
		with_module("diagnostics.engine.field_run.selftest", function(Selftest)
			Selftest.publish(7)
			-- Each case is one line, so the line that calls the module is the line that defines it
			for _, case in ipairs({
				{ function() Selftest.publish(0) end, "positive integer" },
				{ function() Selftest.publish(4) end, "already published" },
				{ function() Selftest.retract(99) end, "not the published" },
			}) do
				local err = blamed(case[1])
				helpers.assert_contains(err, case[2])
				helpers.assert_contains(err, ":" .. debug.getinfo(case[1], "S").linedefined .. ": ")
			end
		end)
	end)
end)





helpers.describe("guided steps: a run that stopped", function()
	helpers.it("publishes nothing when a late baseline arrives after the step was abandoned", function()
		with_module("diagnostics.engine.field_run.guided", function(Guided)
			local writes, fire, deliver, finished = 0, nil, nil, 0
			local active = true
			Guided.run({ id = "s", mode = "observe", check = "c", gesture = "Press.", gesture_seconds = 30,
				["until"] = { condition = "rises", steps = { "n" } } }, {
				prompt_path = "/p", answer_path = "/a", request_id = "r", schema = 1, poll_seconds = 1,
				active = function() return active end,
				run_check = function(_, callback) deliver = callback end,
				ports = {
					now_ms = function() return 0 end,
					write = function() writes = writes + 1; return true end,
					read = function() return nil, "absent" end,
					remove = function() return true end,
					after = function(_, fn) fire = fn; return {} end,
					cancel = function() end,
				},
			}, function() finished = finished + 1 end)
			deliver("pass", {}, { steps = {} })
			active = false
			fire()
			deliver("pass", {}, { steps = {} })
			helpers.assert_eq({ writes, finished }, { 1, 0 })
		end)
	end)
end)
