--- tests/unit/hotstrings/engine/template/test_template_runtime.lua

--- ==============================================================================
--- MODULE: Template Runtime (macOS)
--- DESCRIPTION:
--- The one executor of the driver: what it is built over, the guard that says
--- whether an expansion is still wanted, installation, stop, reset, the draw of
--- a result and the window of the choices.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.template_fixture")

local function runtime()
	package.loaded["hotstrings.engine.template.runtime"] = nil
	return require("hotstrings.engine.template.runtime")
end

--- Runs a case with stand-ins for the desktop-bound modules the real build reads.
local function with_build(case)
	Fixture.build(helpers)
	local seen = { files = {}, sent = {}, text = "content" }
	local names = {
		["hotstrings.adapters.template_desktop"] = Fixture.fake_desktop(),
		["core.fs.adapters.file_system"] = {
			read_with_status = function(path) seen.files.read = path return seen.text, "ok", "extra" end,
			write = function(path, content) seen.files.written = { path, content } return seen.write_answer end,
		},
		["core.fs.adapters.json_codec"] = { encode = function(value) return "json:" .. value.version end,
			decode = function(text) return { version = 1, counters = { n = #text } } end },
		["settings.engine.paths"] = { get_config_dir = function() return "/home/x/config///" end },
		["core.fs.engine.paths"] = { shared = helpers.shared },
		["core.events.timer_scheduler"] = { after = function() end, cancel = function() end },
		["hotstrings.engine.expander.utils"] = {
			send_vocabulary = function() return Fixture.load_json(helpers.shared("shortcuts/data/actions/send_keys.json")) end,
			emit_tokens = function() end,
			is_secure_field = function() return seen.secure, "why" end,
		},
		["keyboard.engine.composed_text"] = { count = function() return 7 end },
		["core.crypto.engine.os_random"] = { integer = function() return 3 end },
		["core.i18n.engine.i18n"] = { get = function(key) return "tr:" .. key end },
		["platform.system.notifier"] = { send = function(text, options) seen.sent[#seen.sent + 1] = { text, options } end },
	}
	local previous = {}
	for name, stub in pairs(names) do previous[name] = package.loaded[name]; package.loaded[name] = stub end
	local Executor = require("hotstrings.engine.template.executor")
	local real_new = Executor.new
	Executor.new = function(deps) seen.deps = deps; return real_new(deps) end
	local ok, failure = pcall(case, seen, names)
	Executor.new = real_new
	for name in pairs(names) do package.loaded[name] = previous[name] end
	package.loaded["hotstrings.engine.template.runtime"] = nil
	assert(ok, failure)
end

helpers.describe("macOS template runtime: the real executor (template-runtime)", function()
	helpers.it("is built once over the driver's collaborators (template-runtime)", function()
		with_build(function(seen, stubs)
			local R = runtime()
			local executor = R.executor()
			helpers.assert_eq(R.executor(), executor)
			local deps = seen.deps
			helpers.assert_eq(deps.timer, stubs["core.events.timer_scheduler"])
			helpers.assert_eq(deps.desktop, stubs["hotstrings.adapters.template_desktop"])
			helpers.assert_eq(deps.language, deps.desktop.lang)
			helpers.assert_eq(deps.emit_tokens, stubs["hotstrings.engine.expander.utils"].emit_tokens)
			helpers.assert_eq(deps.caret_steps, stubs["keyboard.engine.composed_text"].count)
			helpers.assert_eq(deps.secure_random, stubs["core.crypto.engine.os_random"].integer)
			helpers.assert_eq(deps.random, math.random)
			helpers.assert_eq(deps.deadline_sec,
				require("core.timing.engine.timings").sec("hotstrings", "template_prefetch_deadline_ms"))
			helpers.assert_eq(deps.translate("a.b"), "tr:a.b")
			deps.notice("careful")
			helpers.assert_eq(seen.sent[1][1], "careful")
			helpers.assert_eq(seen.sent[1][2].kind, "warn")
			seen.secure = true
			helpers.assert_eq(select("#", deps.secure_field()), 1)
			helpers.assert_eq(deps.secure_field(), true)
			seen.secure = nil
			helpers.assert_eq(deps.secure_field(), nil)
			helpers.assert_eq(deps.clock.time, os.time)
			helpers.assert_eq(deps.clock.now().year, os.date("*t").year)
			helpers.assert_eq(deps.engine.limits, deps.engine.registry.limits)
			helpers.assert_eq(deps.keys.key_name("enter"), "return")
		end)
	end)

	helpers.it("keeps the counters in the configuration folder (template-runtime)", function()
		with_build(function(seen)
			runtime().executor()
			local counters = seen.deps.counters
			helpers.assert_eq(counters.next_value("n"), 8, "the file's content is decoded")
			local path = "/home/x/config/" .. require("hotstrings.engine.template.counters").FILE_NAME
			helpers.assert_eq(seen.files.read, path)
			seen.write_answer = true
			helpers.assert_eq(counters.commit({ { counter = "n", value = 9 } }), true)
			helpers.assert_eq(seen.files.written[1], path)
			helpers.assert_eq(seen.files.written[2], "json:1")
			seen.write_answer = "yes"
			helpers.assert_eq(counters.commit({ { counter = "n", value = 10 } }), false, "only a confirmed write counts")
		end)
	end)
end)

helpers.describe("macOS template runtime: ownership and guard (template-runtime-guard)", function()
	helpers.it("installs one executor, stops it and forgets it on reset (template-runtime-guard)", function()
		local R = runtime()
		R.stop("nothing built yet")
		local reasons = {}
		local first = { stop = function(reason) reasons[#reasons + 1] = reason end }
		R.install(first)
		helpers.assert_eq(R.executor(), first)
		local ok, err = pcall(R.install, {})
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("already installed", 1, true) ~= nil)
		R.stop("paused")
		helpers.assert_eq(reasons[1], "paused")
		R.reset()
		R.stop("after")
		helpers.assert_eq(#reasons, 1)
		local second = { stop = function() end }
		R.install(second)
		helpers.assert_eq(R.executor(), second)
		R.reset()
	end)

	helpers.it("asks the palette's loader at each choice, and requires one (template-runtime-guard)", function()
		local R = runtime()
		local ok, err = pcall(R.palette)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("gave the template runtime no palette", 1, true) ~= nil)
		ok, err = pcall(R.set_palette, "module")
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("needs the palette's loader", 1, true) ~= nil)
		local loads = 0
		R.set_palette(function() loads = loads + 1 return "palette " .. loads end)
		helpers.assert_eq(loads, 0)
		helpers.assert_eq(R.palette(), "palette 1")
		helpers.assert_eq(R.palette(), "palette 2")
	end)

	helpers.it("says why an expansion is no longer wanted (template-runtime-guard)", function()
		local R = runtime()
		local owned, checked = true, nil
		local utils = { capture_text_destination = function() return "field-1" end,
			owns_text_destination = function(destination) checked = destination return owned end }
		local function guard()
			local state = { lifecycle_generation = 4, last_key_time = 10 }
			return state, R.guard(state, utils)
		end
		local function answer(current)
			local ok, why = current()
			return tostring(ok) .. ":" .. tostring(why)
		end
		local state, current = guard()
		helpers.assert_eq(answer(current), "true:nil")
		helpers.assert_eq(checked, "field-1")
		state.processing_paused = false
		helpers.assert_eq(answer(current), "true:nil")
		owned = false
		helpers.assert_eq(answer(current), "false:focus_changed")
		state.last_key_time = 11
		helpers.assert_eq(answer(current), "false:new_input")
		state.processing_paused = true
		helpers.assert_eq(answer(current), "false:paused")
		state.lifecycle_generation = 5
		helpers.assert_eq(answer(current), "false:driver_stopped")
		utils.capture_text_destination = function() return nil end
		local _, unknown = guard()
		helpers.assert_eq(answer(unknown), "true:nil", "no captured field, nothing to lose")
	end)
end)

helpers.describe("macOS template runtime: ownership and guard, part 2 (template-runtime-guard)", function()
	helpers.it("draws one of several results and leaves a single one (template-runtime-guard)", function()
		local R = runtime()
		local single = { nodes = {} }
		helpers.assert_eq((R.take(single)), single)
		local several = { results = { "a", "b" }, pick = "random" }
		local previous = R.random
		helpers.assert_eq(previous, math.random)
		R.random = function(_, high) return high end
		local taken, typed = R.take(several)
		helpers.assert_eq(taken, "b")
		typed()
		helpers.assert_eq(several.last, 2)
		R.random = previous
	end)
end)

helpers.describe("macOS template runtime: the key names (template-runtime-keys)", function()
	helpers.it("reads the key vocabulary once for every admission (template-runtime-keys)", function()
		with_build(function(_, stubs)
			local utils = stubs["hotstrings.engine.expander.utils"]
			local reads, vocabulary = 0, utils.send_vocabulary
			utils.send_vocabulary = function() reads = reads + 1; return vocabulary() end
			local R = runtime()
			helpers.assert_eq(R.admit({ nodes = {} }), true)
			helpers.assert_eq(R.admit({ nodes = {} }), true)
			helpers.assert_eq(reads, 1)
		end)
	end)
end)
