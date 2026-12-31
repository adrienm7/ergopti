--- tests/unit/core/network/adapters/pac/test_pac_engine_evaluation.lua

--- ==============================================================================
--- MODULE: PAC Evaluation Over a Scripted Engine
--- DESCRIPTION:
--- What core/network/adapters/pac_runtime.lua asks its engine to evaluate, when the
--- answer is refused, how the engine is loaded, and the text it reads around it.
--- The real engine is covered by the container proof named in test_pac_runtime.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local Ports = require("tests.support.core.network.pac_engine_ports")

-- Native callbacks run from this file's calls: a compiled caller would forbid them.
if jit then jit.off(true, true) end

local MODULE, URL = Ports.MODULE, Ports.URL
-- duktape.h 2.x: EVAL | SAFE | NORESULT | NOSOURCE | NOFILENAME.
local EVAL_FLAGS = 0xB88
-- The same without NORESULT: the function that asks the script stays on the stack.
local ASK_FLAGS = 0xA88
local ASK = "(function(url,host){return FindProxyForURL(url,host);})"

helpers.describe("PAC engine calls: what is evaluated", function()
	helpers.it("(pac-engine-calls) stacks the question, evaluates the helpers, then the script, then asks for the one destination", function()
		local proxies, refusal, world = Ports.evaluate(Ports.answering(function() end, "PROXY a:1; HTTP b:65535; DIRECT"))
		helpers.assert_nil(refusal)
		helpers.assert_eq(proxies, { "http://a:1", "http://b:65535", "direct://" })
		-- The question and its two texts are there before any line of the script runs: it may
		-- leave no memory, or make FindProxyForURL a getter that throws.
		helpers.assert_eq(world.evals, { { ASK, #ASK, ASK_FLAGS, stacked = 0 },
			{ "the helpers", 11, EVAL_FLAGS, stacked = 3 }, { "the script", 10, EVAL_FLAGS, stacked = 3 } })
		helpers.assert_eq(world.called, { source = ASK })
		helpers.assert_eq(world.arguments, { { text = URL, length = #URL }, { text = "relay.example", length = 13 } })
		helpers.assert_eq(world.pushed_functions, { -1, -1, -1 }, "each helper takes any number of arguments")
		helpers.assert_eq(world.destroyed, 1)
		helpers.assert_eq(world.exits, {})
	end)

	helpers.it("(pac-engine-calls) refuses every engine failure with the one closed code", function()
		local function fine() return "DIRECT" end
		local cases = {
			{ fine, { eval_status = { 1 } }, 1 }, { fine, { eval_status = { 0, 1 } }, 2 }, { fine, { eval_status = { 0, 0, 1 } }, 3 },
			{ fine, { call_status = 1 }, 3 },
			{ function() return 7 end, {}, 3 }, { function() return "" end, {}, 3 }, { function() return "FTP a:1" end, {}, 3 },
			{ fine, { no_text = true }, 3 }, { fine, { no_heap = true }, 0 },
		}
		for index, case in ipairs(cases) do
			local proxies, refusal, world, Runtime = Ports.evaluate(case[1], { world = case[2] })
			helpers.assert_nil(proxies, "case " .. index)
			helpers.assert_eq(refusal, Runtime.EVALUATION_FAILED, "case " .. index)
			helpers.assert_eq(#world.evals, case[3], "nothing runs after a failure, case " .. index)
			helpers.assert_eq(world.destroyed or 0, case[2].no_heap and 0 or 1, "case " .. index)
		end
		helpers.assert_eq(helpers.fresh_module(MODULE).EVALUATION_FAILED, "proxy-pac-evaluation-failed")
	end)

	helpers.it("(pac-engine-calls) admits an answer up to the output bound", function()
		local text = "PROXY " .. string.rep("a", 20) .. ":1"
		helpers.assert_not_nil((Ports.evaluate(function() return text end, { limits = { max_output_bytes = #text } })))
		helpers.assert_nil((Ports.evaluate(function() return text end, { limits = { max_output_bytes = #text - 1 } })))
		for _, neighbour in ipairs({ 0, 2 ^ 40 }) do
			helpers.assert_eq((Ports.evaluate(function() return text end, { world = { neighbour = neighbour } })), { "http://" .. string.rep("a", 20) .. ":1" })
		end
		helpers.assert_not_nil((Ports.evaluate(function() return "DIRECT;DIRECT" end, { limits = { max_selections = 2 } })))
		helpers.assert_nil((Ports.evaluate(function() return "DIRECT;DIRECT" end, { limits = { max_selections = 1 } })))
	end)

	helpers.it("(pac-engine-calls) refuses incomplete input before touching the engine", function()
		local fake, world = Ports.scripted()
		local Runtime = helpers.fresh_module(MODULE)
		local cases = {
			{ nil, "h", URL, Ports.limits() }, { "", "h", URL, Ports.limits() }, { "s", nil, URL, Ports.limits() }, { "s", "", URL, Ports.limits() },
			{ "s", "h", "no url", Ports.limits() }, { "s", "h", nil, Ports.limits() }, { "s", "h", URL, nil }, { 7, "h", URL, Ports.limits() },
			{ "s", 7, URL, Ports.limits() },
		}
		for index, case in ipairs(cases) do
			local proxies, refusal = Ports.with_ffi(fake, function() return Runtime.evaluate(case[1], case[2], case[3], case[4]) end)
			helpers.assert_nil(proxies, "case " .. index)
			helpers.assert_eq(refusal, "proxy-pac-evaluation-failed", "case " .. index)
		end
		helpers.assert_eq(world.loads, {})
	end)

	helpers.it("(pac-engine-calls) ends the lookup child on an unrecoverable engine error", function()
		local _, _, world = Ports.evaluate(Ports.answering(function(world) world.fatal(nil, "engine panic") end))
		helpers.assert_eq(world.exits, { 125 })
	end)
end)

helpers.describe("PAC engine calls: loading the engine", function()
	helpers.it("(pac-engine-calls) loads the catalogued engine once", function()
		local fake, world = Ports.scripted(function() return "DIRECT" end)
		local Runtime = helpers.load_module_with_dependency(MODULE, "_generated.native_runtime",
			{ network_runtime = { pac_engine = "libfixture-engine.so.9" } })
		for _ = 1, 2 do
			helpers.assert_eq(Ports.with_ffi(fake, function() return Runtime.evaluate("s", "h", URL, Ports.limits()) end), { "direct://" })
		end
		helpers.assert_eq(world.loads, { "libfixture-engine.so.9" })
	end)

	helpers.it("(pac-engine-calls) refuses a runtime, catalogue or ABI it cannot use", function()
		local function raise() error("fixture refusal") end
		local function run(replace, catalogue)
			local fake = false
			if replace then
				fake = Ports.scripted(function() return "DIRECT" end)
				for key, value in pairs(replace) do fake[key] = value end
			end
			local Runtime = helpers.load_module_with_dependency(MODULE, "_generated.native_runtime",
				catalogue or { network_runtime = { pac_engine = "lib.so" } })
			return Ports.with_ffi(fake, function() return Runtime.evaluate("s", "h", URL, Ports.limits()) end)
		end
		local refused = {
			{ false }, { { load = raise } }, { { typeof = raise, cdef = raise } }, { {}, {} }, { {}, { network_runtime = {} } },
			{ {}, { network_runtime = { pac_engine = 7 } } }, { {}, { network_runtime = "none" } },
		}
		for index, case in ipairs(refused) do
			local proxies, refusal = run(case[1], case[2])
			helpers.assert_nil(proxies, "case " .. index)
			helpers.assert_eq(refusal, "proxy-pac-engine-unavailable", "case " .. index)
		end
		helpers.assert_eq(run({ cdef = raise }), { "direct://" }, "another instance already declared the ABI")
		helpers.assert_eq(run({ typeof = raise, cdef = function() end }), { "direct://" }, "this instance declares it")
	end)

	helpers.it("(pac-engine-calls) keeps the evaluation out of compiled traces", function()
		local original, asked = jit.off, {}
		jit.off = function(...) asked[#asked + 1] = { ... } end
		local ok, Runtime = pcall(helpers.fresh_module, MODULE)
		jit.off = original
		helpers.assert_true(ok, tostring(Runtime))
		local found = false
		for _, call in ipairs(asked) do found = found or (call[1] == Runtime.evaluate and call[2] == true) end
		helpers.assert_true(found, "a compiled caller cannot be called back by the engine")
	end)
end)

helpers.describe("PAC engine calls: answers and destinations", function()
	helpers.it("(pac-engine-calls) reads the host whatever surrounds it", function()
		local Runtime = helpers.fresh_module(MODULE)
		for index, case in ipairs({
			{ "http://A.b?x@c", "a.b" }, { "http://A.b#x@c", "a.b" }, { "h+t.t-p1://A/x@c", "a" }, { "http://a@b@c:1", "c" },
			{ "http://[::FFFF:1.2.3.4]", "::ffff:1.2.3.4" }, { "http://:80" }, { "http:///x" }, { "1http://a" }, { "" }, { 7 }, {},
		}) do helpers.assert_eq(Runtime.host_of(case[1]), case[2], "case " .. index) end
	end)

	helpers.it("(pac-engine-calls) admits exactly the entries it can honour", function()
		local Runtime = helpers.fresh_module(MODULE)
		for index, case in ipairs({
			{ "HTTP a_b-c.d:1", "http://a_b-c.d:1" }, { "direct", "direct://" }, { "DIRECT; ", "direct://" },
			{ "PROXY\t[2001:DB8::1.2.3.4]:65535", "http://[2001:DB8::1.2.3.4]:65535" }, { "SOCKS4 a:01", "socks4://a:1" },
			{ "PROXY a:65536" }, { "PROXY a:0" }, { ";" }, { " " }, { "" }, { "DIRECT;;" }, { "DIRECT\r" }, { "DIRECT\n" }, { "DIRECT\0" },
			{ "PROXY a:1 b" }, { "PROXY:1" }, { "SOCKS55 a:1" }, { "PROXY [::1]" }, { 7 }, {},
		}) do
			local proxies = Runtime.parse_answer(case[1], 4)
			helpers.assert_eq(proxies, case[2] and { case[2] } or nil, "case " .. index)
		end
	end)
end)

return helpers
