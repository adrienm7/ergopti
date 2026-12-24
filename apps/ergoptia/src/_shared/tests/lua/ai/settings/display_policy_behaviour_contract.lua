--- _shared/tests/lua/ai/settings/display_policy_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Prediction Display Polarity Behaviour Contract
--- DESCRIPTION:
--- Pins which live native snapshots admit a display change, which retained
--- checkbox or choice is refused after its source moved, and what each decision
--- publishes. Every snapshot predicate starts from one valid snapshot and lists
--- single-field departures.
--- ==============================================================================

local M = {}
local Policy = require("ai.engine.settings.display_policy")

-- Marks a departure that removes its field.
local ABSENT = {}

--- Builds a fresh valid streaming snapshot around one owner.
--- @param owner table|string Native owner.
--- @return table snapshot
local function streaming_snapshot(owner)
	return {
		owner = owner, generation = 4, streaming = true, enabled = true, paused = false,
		blocked = false, progressive = true, platform = "hs", backend = "ollama",
	}
end

--- Builds a fresh valid indentation snapshot around one owner.
--- @param owner table Native owner.
--- @return table snapshot
local function indentation_snapshot(owner)
	return {
		owner = owner, generation = 4, indentation = -2, progressive = false, enabled = true,
		paused = false, blocked = false, count = 3, backend = "ollama",
	}
end

--- Builds a fresh valid Info Bar snapshot around one owner.
--- @param owner table Native owner.
--- @return table snapshot
local function info_bar_snapshot(owner)
	return {
		owner = owner, generation = 4, backend = "mlx", info_bar = false, enabled = true,
		paused = false, blocked = false,
	}
end

--- Applies one single-field departure to a snapshot.
--- @param snapshot table Snapshot to change.
--- @param case table { field, value }.
--- @return table snapshot
local function depart(snapshot, case)
	local value = case[2]
	if value == ABSENT then value = nil end
	snapshot[case[1]] = value
	return snapshot
end

--- Checks a readiness predicate against its departures.
--- @param helpers table Driver assertions and case registration.
--- @param name string Predicate name.
--- @param build function Valid snapshot builder taking the owner.
--- @param admitted table Departures that stay ready.
--- @param refused table Departures that are not ready.
local function readiness(helpers, name, build, admitted, refused)
	helpers.it(name .. " admits the valid snapshot and its legal variants", function()
		helpers.assert_eq(Policy[name](build({})), true, "the valid snapshot")
		for _, case in ipairs(admitted) do
			local label = case[1] .. " = " .. tostring(case[2])
			helpers.assert_eq(Policy[name](depart(build({}), case)), true, label)
		end
	end)
	helpers.it(name .. " refuses every single invalid field", function()
		for _, case in ipairs(refused) do
			local label = case[1] .. " = " .. (case[2] == ABSENT and "absent" or tostring(case[2]))
			helpers.assert_eq(Policy[name](depart(build({}), case)), false, label)
		end
		helpers.assert_eq(Policy[name](nil), false, "no snapshot")
		helpers.assert_eq(Policy[name]("snapshot"), false, "a string snapshot")
	end)
end

--- Checks that a retained intent only publishes against the same live source.
--- @param helpers table Driver assertions and case registration.
--- @param name string Intent name.
--- @param build function Valid snapshot builder taking the owner.
--- @param resolve function (expected, current) returning the decision.
--- @param moved table Departures of the current snapshot that stay ready.
local function retained(helpers, name, build, resolve, moved)
	helpers.it(name .. " refuses a source that moved since rendering", function()
		local owner = {}
		for _, case in ipairs(moved) do
			local decision = resolve(build(owner), depart(build(owner), case))
			helpers.assert_eq(decision, { admitted = false }, "moved " .. case[1])
		end
	end)
	helpers.it(name .. " requires both the rendered and the current snapshot to be live", function()
		local owner = {}
		local dead = depart(build(owner), { "enabled", false })
		helpers.assert_eq(resolve(dead, build(owner)), { admitted = false }, "rendered while disabled")
		helpers.assert_eq(resolve(build(owner), dead), { admitted = false }, "now disabled")
		helpers.assert_eq(resolve(nil, build(owner)), { admitted = false }, "nothing rendered")
		helpers.assert_eq(resolve(build(owner), nil), { admitted = false }, "no current snapshot")
	end)
end

--- Polarity, multi-prediction readiness and transport capability.
--- @param helpers table Driver assertions and case registration.
local function polarity_cases(helpers)
	helpers.it("show-all is the opposite of progressive display, both ways", function()
		helpers.assert_eq(Policy.show_all(true), false)
		helpers.assert_eq(Policy.show_all(false), true)
		helpers.assert_eq(Policy.progressive(true), false)
		helpers.assert_eq(Policy.progressive(false), true)
	end)
	helpers.it("a non-boolean preference is refused by name", function()
		for _, convert in ipairs({ Policy.show_all, Policy.progressive }) do
			local ok, err = pcall(convert, "true")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "progressive display must be boolean")
		end
	end)
	helpers.it("the display mode needs an unblocked owner with two predictions or more", function()
		local cases = {
			{ "two", 2, false, true }, { "five", 5, false, true }, { "one", 1, false, false },
			{ "zero", 0, false, false }, { "a fraction", 2.5, false, false },
			{ "a numeric string", "3", false, false }, { "no count", nil, false, false },
			{ "blocked", 3, true, false }, { "unknown blocking", 3, nil, false },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(Policy.ready(case[2], case[3]), case[4], case[1])
		end
	end)
	helpers.it("only real token transports are streaming capable", function()
		local capable = {
			["hs ollama"] = true, ["hs mlx"] = true, ["ahk ollama"] = true, ["linux ollama"] = true,
		}
		for _, platform in ipairs({ "hs", "ahk", "linux", "web" }) do
			for _, backend in ipairs({ "ollama", "mlx", "api" }) do
				local label = platform .. " " .. backend
				helpers.assert_eq(Policy.streaming_capable(platform, backend), capable[label] == true, label)
			end
		end
	end)
end

--- The token streaming checkbox.
--- @param helpers table Driver assertions and case registration.
local function streaming_cases(helpers)
	readiness(helpers, "streaming_ready", streaming_snapshot, {
		{ "owner", "daemon" }, { "generation", 0 }, { "streaming", false }, { "paused", true },
		{ "platform", "linux" }, { "platform", "ahk" }, { "backend", "mlx" },
	}, {
		{ "owner", ABSENT }, { "owner", "" }, { "owner", 7 }, { "owner", true },
		{ "generation", -1 }, { "generation", 1.5 }, { "generation", "4" }, { "generation", ABSENT },
		{ "streaming", ABSENT }, { "streaming", "true" }, { "enabled", false }, { "enabled", 1 },
		{ "paused", ABSENT }, { "paused", 0 }, { "blocked", true }, { "blocked", ABSENT },
		{ "progressive", false }, { "progressive", ABSENT }, { "platform", "web" },
		{ "backend", "api" },
	})
	retained(helpers, "streaming_intent", streaming_snapshot, Policy.streaming_intent, {
		{ "owner", {} }, { "generation", 5 }, { "platform", "linux" }, { "backend", "mlx" },
		{ "streaming", false },
	})
	helpers.it("an unchanged source toggles token streaming", function()
		for _, before in ipairs({ true, false }) do
			local owner = {}
			local snapshot = depart(streaming_snapshot(owner), { "streaming", before })
			local decision = Policy.streaming_intent(snapshot, snapshot)
			helpers.assert_eq(decision, { admitted = true, value = not before })
		end
	end)
end

--- The indentation catalogue.
--- @param helpers table Driver assertions and case registration.
local function catalogue_cases(helpers)
	helpers.it("the indentation catalogue is copied in order, detached from the manifest", function()
		for _, choices in ipairs({ { 0, 1 }, { -3, -2, -1, 0, 1 } }) do
			local feature = { type = "number", choice_values = choices }
			local values = Policy.indentation_values(feature)
			helpers.assert_eq(values, choices)
			values[1] = 99
			helpers.assert_true(choices[1] ~= 99, "the manifest keeps its own list")
		end
	end)
	helpers.it("a feature without a numeric choice catalogue is refused", function()
		local cases = {
			{ "no feature" }, { "a string feature", "number" },
			{ "another type", { type = "boolean", choice_values = { 0, 1 } } },
			{ "no choices", { type = "number" } },
			{ "choices as text", { type = "number", choice_values = "01" } },
			{ "a single choice", { type = "number", choice_values = { 0 } } },
		}
		for _, case in ipairs(cases) do
			local ok, err = pcall(Policy.indentation_values, case[2])
			helpers.assert_eq(ok, false, case[1])
			helpers.assert_contains(tostring(err), "canonical numeric choice catalogue", case[1])
		end
	end)
	helpers.it("choices must be finite contiguous ascending integers", function()
		local huge = math.huge
		local cases = {
			{ "a gap", { 0, 2 } }, { "descending", { 1, 0 } }, { "a repeat", { 1, 1 } },
			{ "fractions", { 0.5, 1.5 } }, { "text", { "0", "1" } }, { "infinity", { huge, huge } },
			{ "minus infinity", { -huge, -huge } }, { "not a number", { 0 / 0, 1 } },
		}
		for _, case in ipairs(cases) do
			local ok, err = pcall(Policy.indentation_values, { type = "number", choice_values = case[2] })
			helpers.assert_eq(ok, false, case[1])
			helpers.assert_contains(tostring(err), "ordered contiguous integers", case[1])
		end
	end)
end

--- The indentation choice.
--- @param helpers table Driver assertions and case registration.
local function indentation_cases(helpers)
	local values = { -2, -1, 0, 1 }
	readiness(helpers, "indentation_ready", indentation_snapshot, {
		{ "generation", 0 }, { "indentation", 0 }, { "indentation", 3 }, { "progressive", true },
		{ "paused", true }, { "count", 2 },
	}, {
		{ "owner", ABSENT }, { "owner", "daemon" }, { "generation", -1 }, { "generation", 1.5 },
		{ "generation", "4" }, { "generation", ABSENT }, { "indentation", 0.5 },
		{ "indentation", "0" }, { "indentation", ABSENT }, { "progressive", ABSENT },
		{ "progressive", 1 }, { "enabled", false }, { "enabled", "true" }, { "paused", ABSENT },
		{ "blocked", true }, { "blocked", ABSENT }, { "count", 1 }, { "count", ABSENT },
	})
	retained(helpers, "indentation_intent", indentation_snapshot, function(expected, current)
		return Policy.indentation_intent(expected, current, 0, values)
	end, {
		{ "owner", {} }, { "generation", 5 }, { "backend", "mlx" }, { "indentation", -1 },
		{ "progressive", true }, { "count", 4 },
	})
	helpers.it("only a catalogued number is published", function()
		local snapshot = indentation_snapshot({})
		for _, value in ipairs(values) do
			helpers.assert_eq(Policy.indentation_intent(snapshot, snapshot, value, values),
				{ admitted = true, value = value })
		end
		for _, value in ipairs({ 2, -3, 0.5, "0" }) do
			helpers.assert_eq(Policy.indentation_intent(snapshot, snapshot, value, values),
				{ admitted = false }, "choice " .. tostring(value))
		end
		helpers.assert_eq(Policy.indentation_intent(snapshot, snapshot, "0", { "0" }),
			{ admitted = false }, "text stays refused even when the list holds it")
	end)
end

--- The Info Bar checkbox.
--- @param helpers table Driver assertions and case registration.
local function info_bar_cases(helpers)
	readiness(helpers, "info_bar_ready", info_bar_snapshot, {
		{ "generation", 0 }, { "info_bar", true }, { "paused", true }, { "backend", "api" },
	}, {
		{ "owner", ABSENT }, { "owner", "daemon" }, { "generation", -1 }, { "generation", 1.5 },
		{ "generation", "4" }, { "generation", ABSENT }, { "backend", "" }, { "backend", 3 },
		{ "backend", ABSENT }, { "info_bar", ABSENT }, { "info_bar", "false" },
		{ "enabled", false }, { "enabled", 1 }, { "paused", ABSENT }, { "blocked", true },
		{ "blocked", ABSENT },
	})
	retained(helpers, "info_bar_intent", info_bar_snapshot, Policy.info_bar_intent, {
		{ "owner", {} }, { "generation", 5 }, { "backend", "api" }, { "info_bar", true },
	})
	helpers.it("an unchanged source toggles the Info Bar", function()
		for _, before in ipairs({ true, false }) do
			local snapshot = depart(info_bar_snapshot({}), { "info_bar", before })
			helpers.assert_eq(Policy.info_bar_intent(snapshot, snapshot),
				{ admitted = true, value = not before })
		end
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Prediction display polarity behaviour", function()
		polarity_cases(helpers)
		streaming_cases(helpers)
		catalogue_cases(helpers)
		indentation_cases(helpers)
		info_bar_cases(helpers)
	end)
end

return M
