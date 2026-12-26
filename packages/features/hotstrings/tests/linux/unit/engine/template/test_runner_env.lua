--- tests/unit/hotstrings/engine/template/test_runner_env.lua

--- ==============================================================================
--- MODULE: Template Runner Inputs, Choices And Draws (Linux)
--- DESCRIPTION:
--- What a template is rendered with (clock, generators, language, deadline,
--- counters), and what happens to a choice or a draw: the list and its place,
--- the text typed later, a draw that failed to land and the key vocabulary a
--- drawn hotstring is typed with.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local Fakes = require("tests.support.template_fakes")
local Paths = require("core.fs.engine.paths")
local Timings = require("core.timing.engine.timings")
local OsRandom = require("core.crypto.engine.os_random")
local Runner = require("hotstrings.engine.template.runner")
local TemplateEntry = require("hotstrings.engine.template.entry")

local DESTINATION = { tag = "destination" }

--- Replaces one field of a module for the length of `body`.
local function with_field(owner, name, value, body)
	local original = owner[name]
	owner[name] = value
	local ok, failure = pcall(body)
	owner[name] = original
	if not ok then error(failure, 0) end
end

--- Fires an empty template on an engine that only records what it is given.
--- @param deps table Runner seams.
--- @return table env What the render received.
--- @return table asked What the providers were asked with.
local function rendered_env(deps)
	local env, asked
	local engine = { limits = { tag = "limits" }, requirements = function() return { "wanted" } end,
		render = function(_, given) env = given; return { ok = false, reason = "secure_field" } end }
	deps.engine, deps.notify = engine, function() end
	deps.providers = { fetch = function(requirements, options)
		asked = { requirements = requirements, options = options }
		return {}
	end }
	Runner.fire({ template = {}, backspace_count = 0 }, DESTINATION, deps)
	return env, asked
end

--- A matcher result carrying the compiled template.
local function result_for(output, alternatives)
	local engine = TemplateEntry.shared_engine(Paths.shared, require("core.fs.engine.file_head").read)
	local admitted = assert(TemplateEntry.admit(engine,
		{ template = true, output = output, alternatives = alternatives }, { os = "linux", executor = true }))
	return { template = admitted.template, backspace_count = 2 }
end

local ENTRIES = {
	{ id = "one", trigger = "o1", category = "cat", category_label = "Cat" },
	{ id = "two", trigger = "o2", category = "cat", category_label = "Cat" },
}
local RECORDS = { one = { output = "first", kind = "text" }, two = { output = "x", repl = "second{Enter}", kind = "keys" } }

--- Seams of a choice or a draw over a fake palette and output.
local function seams(world)
	local sink, events = Fakes.sink({ inject = function(erase, atoms)
		world.injected[#world.injected + 1] = { erase, atoms }
		return { ok = world.refuse ~= true, error = world.refuse and "focus" or nil }
	end })
	world.events = events
	return { sink = sink, provider_sources = Fakes.sources(), counters_path = os.tmpname() .. ".none",
		language = function() return "fr" end, random = function(low) return low end, deadline_ms = 1000,
		now_ms = function() return 0 end, notify = function() end,
		palette = function()
			return {
				choose = function(request) world.request = request; return world.opens ~= false end,
				open = function(request) world.request = request; return world.opens ~= false end,
				catalogue = function() return ENTRIES, RECORDS end,
			}
		end }
end

helpers.describe("template runner inputs (hotstring-templates)", function()
	helpers.it("renders with the injected clock, generators and limits (hotstring-templates)", function()
		local date_asked
		local uuid, random, secure = function() end, function() end, function() end
		local now_ms, sources = function() return 5 end, { tag = "sources" }
		local env, asked = rendered_env({
			clock = { time = function() return 111 end, date = function(format, at)
				date_asked = { format, at }
				return { year = 2001, month = 2, day = 3, hour = 4, min = 5, sec = 6 }
			end },
			uuid = uuid, random = random, secure_random = secure, now_ms = now_ms, deadline_ms = 77,
			provider_sources = sources, language = function() return "it" end,
		})
		helpers.assert_eq(date_asked, { "*t", 111 })
		helpers.assert_eq(env.now, { year = 2001, month = 2, day = 3, hour = 4, min = 5, sec = 6 })
		helpers.assert_eq(env.timestamp, 111)
		helpers.assert_eq(env.os, "linux")
		helpers.assert_eq(env.lang, "it")
		helpers.assert_true(env.uuid == uuid and env.random == random and env.secure_random == secure)
		helpers.assert_eq(asked.requirements, { "wanted" })
		helpers.assert_eq(asked.options.limits, { tag = "limits" })
		helpers.assert_eq(asked.options.deadline_ms, 77)
		helpers.assert_true(asked.options.now_ms == now_ms and asked.options.deps == sources)
	end)

	helpers.it("renders with the system's own clock, generators and language otherwise (hotstring-templates)", function()
		local integer = function() return 4 end
		local env, asked
		local before = os.time()
		with_field(OsRandom, "integer", integer, function()
			Seams.with_modules({ ["core.i18n.engine.locale"] = { current_locale = function() return "pt" end } },
				function() env, asked = rendered_env({}) end)
		end)
		helpers.assert_true(env.timestamp >= before and env.timestamp <= os.time())
		local moment = os.date("*t", env.timestamp)
		helpers.assert_eq(env.now, { year = moment.year, month = moment.month, day = moment.day, hour = moment.hour,
			min = moment.min, sec = moment.sec })
		helpers.assert_eq(env.lang, "pt")
		helpers.assert_true(env.random == integer and env.secure_random == integer)
		helpers.assert_eq(asked.options.deadline_ms, Timings.ms("hotstrings", "template_prefetch_deadline_ms"))
		helpers.assert_eq(type(asked.options.now_ms()), "number")
	end)

	helpers.it("draws a version 4 UUID from sixteen random bytes (hotstring-templates)", function()
		local wanted, bytes = {}, "\0\1\2\3\4\5\171\7\255\9\10\11\12\13\14\255"
		local env = rendered_env({})
		with_field(OsRandom, "bytes", function(count) wanted[#wanted + 1] = count; return bytes end, function()
			helpers.assert_eq(env.uuid(), "00010203-0405-4b07-bf09-0a0b0c0d0eff")
		end)
		helpers.assert_eq(wanted, { 16 })
		with_field(OsRandom, "bytes", function() return nil end, function()
			local ok, failure = pcall(env.uuid)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(failure, ": no random source")
		end)
	end)

	helpers.it("reads a counter from the file it was given (hotstring-templates)", function()
		local path = os.tmpname()
		local handle = assert(io.open(path, "wb"))
		handle:write('{"counters":{"c":4},"version":1}')
		handle:close()
		local env = rendered_env({ counters_path = path })
		helpers.assert_eq(env.counter("c"), 5)
		os.remove(path)
	end)
end)

helpers.describe("template runner choices and draws (hotstring-templates)", function()
	helpers.it("shows each result at the caret, where the list was asked to open (hotstring-templates)", function()
		local world = { injected = {} }
		local deps = seams(world)
		deps.place = { x = 1 }
		local outcome
		local lines = Seams.logs(function()
			outcome = Runner.fire(result_for("Hello", { "Hey" }), DESTINATION, deps)
		end)
		helpers.assert_eq(Seams.level(lines, "warn"), {}, "an open list is no fault")
		helpers.assert_eq(outcome, { ok = false, refused = true, reason = "pending" })
		helpers.assert_eq(world.request.lines, { "Hello", "Hey" })
		helpers.assert_eq(world.request.place, deps.place)
		world.request.chosen(2)
		helpers.assert_eq(world.injected, { { 2, { { text = "Hey" } } } }, "typing works with nobody to tell")
	end)

	helpers.it("tells nobody a choice landed when its output failed (hotstring-templates)", function()
		local world, landed = { injected = {}, refuse = true }, 0
		local deps = seams(world)
		deps.landed = function() landed = landed + 1 end
		Runner.fire(result_for("Hello", { "Hey" }), DESTINATION, deps)
		Seams.logs(function() world.request.chosen(1) end)
		helpers.assert_eq(#world.injected, 1)
		helpers.assert_eq(landed, 0)
	end)

	helpers.it("says a list that cannot open left the trigger (hotstring-templates)", function()
		for _, output in ipairs({ { "Hello", { "Hey" } }, { "{palette:#cat}" } }) do
			local world = { injected = {}, opens = false }
			local outcome
			local lines = Seams.logs(function()
				outcome = Runner.fire(result_for(output[1], output[2]), DESTINATION, seams(world))
			end)
			helpers.assert_eq(outcome, { ok = false, refused = true, reason = "cancelled" })
			local warnings = Seams.level(lines, "warn")
			helpers.assert_eq(warnings[#warnings], "A template hotstring was not expanded: its list could not open.")
		end
	end)

	helpers.it("does not remember a draw whose text never landed (hotstring-templates)", function()
		local world = { injected = {}, refuse = true }
		local deps = seams(world)
		deps.vocabulary = function() return require("shortcuts.engine.manager").send_vocabulary() end
		local result = result_for("{random:#cat}")
		Seams.logs(function() Runner.fire(result, DESTINATION, deps) end)
		world.refuse = false
		Runner.fire(result, DESTINATION, deps)
		Runner.fire(result, DESTINATION, deps)
		helpers.assert_eq(world.injected[2][2], { { text = "first" } })
		helpers.assert_eq(world.injected[3][2][1], { text = "second" })
	end)

	helpers.it("types a drawn hotstring's keys with the shortcuts' own vocabulary (hotstring-templates)", function()
		local world, asked = { injected = {} }, 0
		local real = require("shortcuts.engine.manager").send_vocabulary
		local result = result_for("{random:#cat}")
		result.template.draw.category = "cat"
		result.template.last = "o1"
		Seams.with_modules({ ["shortcuts.engine.manager"] = { send_vocabulary = function()
			asked = asked + 1
			return real()
		end } }, function() Runner.fire(result, DESTINATION, seams(world)) end)
		helpers.assert_eq(asked, 1)
		helpers.assert_eq(world.injected[1][2][1], { text = "second" })
		helpers.assert_eq(#world.injected[1][2], 2, "the Enter of its output is pressed")
	end)
end)
