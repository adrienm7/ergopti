--- _shared/tests/lua/layouts/sources/export_step_contract.lua

--- ==============================================================================
--- MODULE: Layout Editor Export Step Contract
--- DESCRIPTION:
--- What the macOS and Linux app windows promise the layout editor page when it
--- asks for one step of an XKB or KLC export: only the read and xkb steps run,
--- an input or a result over the bound is refused, a refusal carries the page's
--- failure code with a reason, and every request is answered exactly once.
--- The adapter is replaced by a small one where a case needs a result of a known
--- size; one case goes through the real adapter.
--- ==============================================================================

local M = {}

local STEP = "layouts.engine.composer.export_step"
local ADAPTER = "layouts.engine.composer.source_export"

--- Runs a function with a stand-in adapter, then puts the loaded one back.
--- @param adapter table { read, xkb }, the surface of the real adapter.
--- @param body function
--- @return any ... What the body returns.
local function with_adapter(adapter, body)
	local loaded = package.loaded[ADAPTER]
	package.loaded[ADAPTER] = adapter
	local results = { pcall(body) }
	package.loaded[ADAPTER] = loaded
	if not results[1] then error(results[2], 0) end
	return results[2], results[3], results[4]
end

--- Layout defaults declaring an export bound and code.
local function defaults(bound, code)
	return { source = { max_export_step_bytes = bound, failures = { export = code } } }
end

--- The settings the page's export runs with, read from the shipped defaults.
local function settings_cases(helpers, Step, shared)
	helpers.it("reads its bound and failure code from the shipped layout defaults", function()
		local handle = assert(io.open(shared("layouts/data/defaults.json"), "rb"))
		local text = handle:read("*a")
		handle:close()
		local settings, err = Step.settings(require("core.text.engine.json").decode(text))
		helpers.assert_eq(settings, { max_bytes = 16777216, failure = "target_export_refused" })
		helpers.assert_eq(err, nil)
	end)

	helpers.it("accepts the smallest bound and refuses what is not a positive whole number", function()
		helpers.assert_eq(Step.settings(defaults(1, "refused_x")), { max_bytes = 1, failure = "refused_x" })
		for label, bound in pairs({ zero = 0, negative = -4, fraction = 2.5, text = "10", missing = false }) do
			local settings, err = Step.settings(defaults(bound, "refused"))
			helpers.assert_eq(settings, nil, label .. " bound")
			helpers.assert_contains(err, "max_export_step_bytes")
		end
	end)

	helpers.it("refuses defaults without a source table or without a usable failure code", function()
		for label, value in pairs({ text = "defaults", empty = {}, flat = { source = "x" } }) do
			local settings, err = Step.settings(value)
			helpers.assert_eq(settings, nil, label)
			helpers.assert_contains(err, "no source table")
		end
		local absent, absent_err = Step.settings(nil)
		helpers.assert_eq(absent, nil)
		helpers.assert_contains(absent_err, "no source table")
		local no_failures = defaults(5, "x")
		no_failures.source.failures = nil
		for label, value in pairs({ no_failures = no_failures, number = defaults(5, 12),
			spaced = defaults(5, "two words"), empty = defaults(5, "") }) do
			local settings, err = Step.settings(value)
			helpers.assert_eq(settings, nil, label)
			helpers.assert_contains(err, "export code")
		end
	end)
end

--- One step: its allowlist, its bounds and its refusals.
local function run_cases(helpers, Step)
	local settings = { max_bytes = 40, failure = "export_refused" }
	local calls
	-- Answers { "ok": true }, eleven bytes of JSON, and notes what it was given.
	local adapter = {
		read = function(input) calls[#calls + 1] = { "read", input.n }; return { ok = true } end,
		xkb = function(input) calls[#calls + 1] = { "xkb", input.n }; return { ok = false, reason = "r" } end,
	}
	local function run(limits, step, input)
		calls = {}
		return with_adapter(adapter, function() return Step.run(limits, step, input) end)
	end

	helpers.it("runs the step the page names and answers the adapter's own result", function()
		local ok, output, detail = run(settings, "read", ' {"n":3}')
		helpers.assert_eq({ ok, output, detail }, { true, '{"ok":true}' })
		helpers.assert_eq(calls, { { "read", 3 } })
		ok, output = run(settings, "xkb", '{"n":4}')
		helpers.assert_eq({ ok, output }, { true, '{"ok":false,"reason":"r"}' }, "an adapter refusal is passed on")
		helpers.assert_eq(calls, { { "xkb", 4 } })
	end)

	helpers.it("refuses another step, a missing input and an input that is not a JSON object", function()
		for _, case in ipairs({
			{ "write", "{}", "not read or xkb" }, { 1, "{}", "not read or xkb" }, { nil, "{}", "not read or xkb" },
			{ "read", nil, "no input" }, { "read", "", "no input" }, { "read", {}, "no input" },
			{ "read", "{", "not a JSON object" }, { "read", "[1]", "not a JSON object" },
			{ "read", "12", "not a JSON object" }, { "read", '"{}"', "not a JSON object" },
		}) do
			local ok, code, detail = run(settings, case[1], case[2])
			local label = tostring(case[1]) .. " " .. tostring(case[2])
			helpers.assert_eq({ ok, code }, { false, "export_refused" }, label)
			helpers.assert_contains(detail, case[3], label)
			helpers.assert_eq(#calls, 0, label .. " never reaches the adapter")
		end
	end)

	helpers.it("holds the input and the result to the same bound, inclusive", function()
		local input = '{"n":12345}'
		helpers.assert_eq(#input, 11)
		helpers.assert_eq((run({ max_bytes = 11, failure = "f" }, "read", input)), true, "both at the bound")
		local ok, code, detail = run({ max_bytes = 10, failure = "f" }, "read", input)
		helpers.assert_eq({ ok, code }, { false, "f" })
		helpers.assert_contains(detail, "input is larger")
		helpers.assert_eq(#calls, 0, "an oversized input is not converted")
		ok, code, detail = run({ max_bytes = 10, failure = "f" }, "read", "{}")
		helpers.assert_eq({ ok, code }, { false, "f" })
		helpers.assert_contains(detail, "result is larger")
	end)

	helpers.it("answers a Lua error of the adapter as a refusal with its text", function()
		local failing = { read = function() error("the converter broke", 0) end, xkb = adapter.xkb }
		local ok, code, detail = with_adapter(failing, function() return Step.run(settings, "read", "{}") end)
		helpers.assert_eq({ ok, code, detail }, { false, "export_refused", "the converter broke" })
		-- The converters raise tables; the page only takes text.
		failing.read = function() error({ keylayout_error = "x" }, 0) end
		ok, code, detail = with_adapter(failing, function() return Step.run(settings, "read", "{}") end)
		helpers.assert_eq({ ok, code, type(detail) }, { false, "export_refused", "string" })
	end)

	helpers.it("reads a .keylayout through the real adapter", function()
		local ok, output = Step.run({ max_bytes = 4096, failure = "f" }, "read", '{"xml":"not a layout"}')
		helpers.assert_eq(ok, true)
		local result = require("core.text.engine.json").decode(output)
		helpers.assert_eq({ result.ok, type(result.reason) }, { false, "string" })
	end)
end

--- The entry a driver's layout registry gets.
local function registry_cases(helpers, Step)
	--- A registry with the entry, its log levels and the answers it gave.
	local function registry_over(read_defaults)
		local registry, levels, answers = {}, {}, {}
		local logger = {
			error = function(tag) levels[#levels + 1] = "error " .. tag end,
			warn = function(tag) levels[#levels + 1] = "warn " .. tag end,
		}
		Step.registry_entry(registry, read_defaults, logger, "layouts", "defaults_unusable")
		local function ask(payload)
			return registry.source_export_step(payload, function(ok, output, detail)
				answers[#answers + 1] = { ok = ok, output = output, detail = detail }
			end)
		end
		return ask, answers, levels
	end

	helpers.it("answers a request once, through the defaults the driver reads", function()
		local ask, answers, levels = registry_over(function() return defaults(4096, "refused") end)
		helpers.assert_eq(ask({ step = "read", input = '{"xml":""}' }), true)
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1].ok, true)
		helpers.assert_contains(answers[1].output, '"ok":false')
		helpers.assert_eq(answers[1].detail, nil)
		helpers.assert_eq(levels, {}, "a step that ran is not a problem to log")
	end)

	helpers.it("answers a malformed request with the refusal and says so in the log", function()
		local ask, answers, levels = registry_over(function() return defaults(4096, "refused") end)
		helpers.assert_eq(ask(nil), true)
		helpers.assert_eq(ask("read"), true)
		helpers.assert_eq(ask({ step = "read" }), true)
		helpers.assert_eq(#answers, 3)
		helpers.assert_eq({ answers[1].ok, answers[1].output }, { false, "refused" })
		helpers.assert_contains(answers[1].detail, "not read or xkb")
		helpers.assert_contains(answers[2].detail, "not read or xkb")
		helpers.assert_contains(answers[3].detail, "no input")
		helpers.assert_eq(levels, { "warn layouts", "warn layouts", "warn layouts" })
	end)

	helpers.it("answers the driver's own code when the layout defaults are unusable", function()
		for _, case in ipairs({
			{ function() return nil, "unreadable file" end, "unreadable file" },
			{ function() return {} end, "no source table" },
		}) do
			local ask, answers, levels = registry_over(case[1])
			helpers.assert_eq(ask({ step = "read", input = "{}" }), false, "nothing was dispatched")
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq({ answers[1].ok, answers[1].output }, { false, "defaults_unusable" })
			helpers.assert_contains(answers[1].detail, case[2])
			helpers.assert_eq(levels, { "error layouts" })
		end
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
--- @param shared function Resolves a path under _shared.
function M.register(helpers, shared)
	local Step = require(STEP)
	helpers.describe("layout editor export step (shared contract)", function()
		settings_cases(helpers, Step, shared)
		run_cases(helpers, Step)
		registry_cases(helpers, Step)
	end)
end

return M
