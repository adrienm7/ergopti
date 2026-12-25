--- tests/unit/platform/focus/atspi/answers/test_capture_start.lua

--- ==============================================================================
--- MODULE: Owned Capture Start Tests
--- DESCRIPTION:
--- A context or a selection is asked of one owned process, only for an exact
--- field and an accountable owner, with one deadline and a bounded private
--- output. Nothing starts otherwise.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")
local Timings = require("core.timing.engine.timings")

local LARGEST = require("ai.engine.policy.process_limits").defaults().max_output_bytes
local FIELD = { bus = ":1.7", path = "/field", role = 61 }
local LONGEST = Timings.ms("privacy", "atspi_probe_timeout_ms")
local Files = require("tests.support.platform.module_files")
local WORKER = Paths.driver_root() .. Files.below_driver("platform.focus.atspi_context_worker")

local function authorized() return true end
local function ignore() end

--- Starts one capture against a recorded process.
--- @param kind string "context" or "selection".
--- @param call table { field, options, callback, native } over good ones; false gives nil.
--- @return table started { operation, executable, argv, ports, settle, clear }
local function start(kind, call)
	local names = { "platform.focus.atspi_focus", "core.process.adapters.owned_process", "luv" }
	local restore, started = helpers.keep_loaded(names), {}
	local preload = package.preload["luv"]
	local function given(name, default)
		if call[name] == nil then return default end
		return call[name] or nil
	end
	package.loaded["core.process.adapters.owned_process"] = { start = function(executable, argv, ports, settle)
		started.executable, started.argv, started.ports, started.settle = executable, argv, ports, settle
		return { on_settled = function(_, clear) started.clear = clear end }
	end }
	package.loaded["luv"] = given("native", { exepath = function() return "/runtime/lua" end, os_getpid = function() return 4321 end })
	if call.native == false then package.preload["luv"] = function() error("module 'luv' not found") end end
	package.loaded["platform.focus.atspi_focus"] = nil
	local called, operation = pcall(function()
		return require("platform.focus.atspi_focus")["start_" .. kind .. "_capture"](given("field", FIELD),
			given("options", { owner = "request:1", authorized = authorized }), given("callback", ignore))
	end)
	package.preload["luv"] = preload
	restore()
	assert(called, operation)
	started.operation = operation
	return started
end

--- Copies a record with one field changed; nil removes it.
local function with(record, key, value)
	local copy = {}
	for name, kept in pairs(record) do copy[name] = kept end
	copy[key] = value
	return copy
end

for _, kind in ipairs({ "context", "selection" }) do
	helpers.describe("owned " .. kind .. " capture", function()
		helpers.it("starts one private process with the probe's deadline", function()
			local started = start(kind, {})
			helpers.assert_not_nil(started.operation)
			helpers.assert_eq(started.executable, "/runtime/lua")
			helpers.assert_eq(started.argv, { WORKER, ":1.7", "/field", "61", Paths.shared_root(), "4321", kind == "selection" and "selection" or nil })
			started.ports.on_output = nil
			helpers.assert_eq(started.ports, { owner = "request:1", authorized = authorized, timeout_ms = LONGEST,
				max_output_bytes = LARGEST, capture_tail = false, capture_output = false })
			helpers.assert_not_nil(start(kind, { field = { bus = ":12.34", path = "/", role = 1 } }).operation)
		end)

		helpers.it("starts nothing for a field that is not exact", function()
			local fields = { false, "field" }
			for key, values in pairs({ bus = { 7, "org.a11y.Bus", "x:1.7", ":1.7x" }, path = { 7, "field", "", "/fi\0eld" }, role = { "61", 0, -1, 1.5 } }) do
				fields[#fields + 1] = with(FIELD, key, nil)
				for _, value in ipairs(values) do fields[#fields + 1] = with(FIELD, key, value) end
			end
			for _, field in ipairs(fields) do
				local started = start(kind, { field = field })
				helpers.assert_eq({ started.operation, started.argv }, {}, helpers.inspect(field))
			end
		end)

		helpers.it("starts nothing without an accountable owner or someone to answer", function()
			for _, call in ipairs({ { options = false }, { options = "request:1" }, { options = { authorized = authorized } }, { options = { owner = 1, authorized = authorized } },
				{ options = { owner = "request:1" } }, { options = { owner = "request:1", authorized = true } }, { callback = false }, { callback = "callback" } }) do
				local started = start(kind, call)
				helpers.assert_eq({ started.operation, started.argv }, {}, helpers.inspect(call))
			end
		end)

		helpers.it("starts nothing without a runtime to run it", function()
			local function runtime(path) return { exepath = function() return path end, os_getpid = function() return 1 end } end
			for _, native in ipairs({ false, {}, { exepath = "/runtime/lua" }, runtime(nil), runtime(""), runtime(7) }) do
				local started = start(kind, { native = native })
				helpers.assert_eq({ started.operation, started.argv }, {}, helpers.inspect(native))
			end
		end)
	end)
end

helpers.describe("owned selection capture options", function()
	--- Starts a selection with some options.
	local function selection(options)
		options.owner, options.authorized = "request:1", authorized
		return start("selection", { options = options })
	end

	helpers.it("shorten the deadline, never extend it", function()
		for _, case in ipairs({ { 1, 1 }, { 1.9, 1 }, { LONGEST, LONGEST }, { LONGEST + 1, nil }, { 0.5, nil }, { "9", nil } }) do
			local started = selection({ timeout_ms = case[1] })
			helpers.assert_eq(started.ports and started.ports.timeout_ms, case[2], tostring(case[1]))
			helpers.assert_eq(started.operation ~= nil, case[2] ~= nil, tostring(case[1]))
		end
	end)

	helpers.it("ask for a span, or for so much text around the caret, in whole characters", function()
		local function words(options) return { select(7, unpack(selection(options).argv)) } end
		helpers.assert_eq(words({ span = { first = 0, last = LARGEST } }), { "span", "0", tostring(LARGEST) })
		helpers.assert_eq(words({ span = { first = 2 ^ 40, last = 2 ^ 40 + 1 }, context_chars = 9 }), { "span", "1099511627776", "1099511627777" })
		helpers.assert_eq(words({ context_chars = 200 }), { "selection", "200" })
		helpers.assert_nil(selection({ span = { first = 0, last = LARGEST + 1 } }).argv)
		helpers.assert_nil(selection({ span = { first = 3, last = 3 } }).argv)
	end)
end)

helpers.describe("owned context answer", function()
	local CONTEXT = { app_id = "editor", title = "", native_identity = "native:window" }

	--- Delivers one frame to a context capture.
	--- @return table answers Every value the callback got, one entry per call.
	local function deliver(body, ok, kind)
		local answers = {}
		local started = start("context", { callback = function(context) answers[#answers + 1] = context or "nothing" end })
		started.ports.on_output(body:sub(1, 5), "stdout")
		started.ports.on_output(body:sub(6), kind or "stdout")
		helpers.assert_eq(answers, {}, "nothing before the process has settled")
		started.settle({ ok = ok })
		return answers
	end

	--- A frame with the field and the context given.
	local function frame(field, context) return "CONTEXT:" .. Json.encode({ field = field, context = context }) end

	helpers.it("is delivered once, with its three fields alone", function()
		helpers.assert_eq(deliver(frame(FIELD, with(CONTEXT, "extra", 1)), true), { CONTEXT })
	end)

	helpers.it("is nothing for another field, a broken context or a failed process", function()
		local good = frame(FIELD, CONTEXT)
		helpers.assert_eq(deliver(good, false), { "nothing" })
		helpers.assert_eq(deliver(good, 1), { "nothing" }, "a truthy result is no success")
		helpers.assert_eq(deliver(good, true, "stderr"), { "nothing" })
		local bodies = { "", "x" .. good, good .. "x", "CONTEXT:5", "CONTEXT:", frame("field", CONTEXT), frame(nil, CONTEXT), frame(FIELD, "editor"), frame(FIELD, nil) }
		for key, value in pairs({ bus = ":1.8", path = "/other", role = 40 }) do bodies[#bodies + 1] = frame(with(FIELD, key, value), CONTEXT) end
		for key in pairs(CONTEXT) do
			bodies[#bodies + 1] = frame(FIELD, with(CONTEXT, key, nil))
			bodies[#bodies + 1] = frame(FIELD, with(CONTEXT, key, 7))
		end
		for _, key in ipairs({ "app_id", "native_identity" }) do bodies[#bodies + 1] = frame(FIELD, with(CONTEXT, key, "")) end
		for _, body in ipairs(bodies) do helpers.assert_eq(deliver(body, true), { "nothing" }, body) end
	end)
end)

helpers.describe("owned capture output", function()
	helpers.it("is dropped once delivered, and once the process is gone", function()
		for kind, record in pairs({ context = { context = { app_id = "editor", title = "", native_identity = "native:window" } },
			selection = { selection = with(with(with(FIELD, "first", 0), "last", 1), "text", "T") } }) do
			for _, gone in ipairs({ false, true }) do
				record.field = FIELD
				local delivered = {}
				local started = start(kind, { callback = function(answer) delivered[#delivered + 1] = answer ~= nil end })
				started.ports.on_output(kind:upper() .. ":" .. Json.encode(record), "stdout")
				if gone then started.clear() end
				started.settle({ ok = true })
				started.settle({ ok = true })
				helpers.assert_eq(delivered, { not gone, false }, kind)
			end
		end
	end)

	helpers.it("is refused whole when the process also complained", function()
		local answers = {}
		local bodies = { context = "CONTEXT:" .. Json.encode({ field = FIELD, context = { app_id = "editor", title = "", native_identity = "native:window" } }),
			selection = "SELECTION:" .. Json.encode({ field = FIELD, reason = "no_selection" }) }
		for kind, body in pairs(bodies) do
			local started = start(kind, { callback = function(answer, why) answers[kind] = answer or why or "nothing" end })
			started.ports.on_output(body, "stdout")
			started.ports.on_output("warning", "stderr")
			started.settle({ ok = true })
		end
		helpers.assert_eq(answers, { context = "nothing", selection = "nothing" })
	end)

	helpers.it("ruins a selection when the process complained or failed", function()
		local body = "SELECTION:" .. Json.encode({ field = FIELD, reason = "no_selection" })
		for _, case in ipairs({ { true, "stdout", "no_selection" }, { true, "stderr", nil }, { false, "stdout", nil }, { 1, "stdout", nil } }) do
			local reason
			local started = start("selection", { callback = function(_, why) reason = why end })
			started.ports.on_output(body, case[2])
			started.settle({ ok = case[1] })
			helpers.assert_eq(reason, case[3], tostring(case[1]) .. case[2])
		end
	end)
end)
