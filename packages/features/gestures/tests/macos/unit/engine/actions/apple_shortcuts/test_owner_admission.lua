--- tests/unit/gestures/engine/actions/apple_shortcuts/test_owner_admission.lua

--- ==============================================================================
--- MODULE: What the Apple Shortcut Owner Admits (macOS)
--- DESCRIPTION:
--- The ports, the tool, the picker key and the consumer the owner accepts, one
--- fault at a time, each refused with its own category before any native call.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Fixture = require("tests.support.gestures.apple_shortcuts_owner_fixture")
local Adapter = require("shortcuts.adapters.apple_shortcuts")

local BIN = "/usr/bin/shortcuts"
local function nothing() end
local function yes() return true end

--- Asserts a refusal, its category and that no further native call was made.
local function assert_refused(f, tasks, expected, label, accepted, reason)
	helpers.assert_eq(accepted, false, label)
	helpers.assert_eq(reason, expected, label)
	helpers.assert_eq(#f.tasks, tasks, label .. ": no native query")
	helpers.assert_eq(#f.invocations, 0, label .. ": no native run")
end

helpers.describe("the ports of the owner (macOS)", function()
	helpers.it("are all required", function()
		for _, missing in ipairs({ "qualified", "identity", "query", "invoke" }) do
			local ports = Fixture.new().ports
			ports[missing] = nil
			local owner, reason = Adapter.new(ports)
			helpers.assert_nil(owner, missing)
			helpers.assert_eq(reason, "ports_unavailable")
		end
		local owner, reason = Adapter.new(nil)
		helpers.assert_nil(owner)
		helpers.assert_eq(reason, "ports_unavailable")
	end)

	helpers.it("receive a complete numbered request, with the chosen identifier when there is one", function()
		local f = Fixture.new()
		local result = f.discover()
		helpers.assert_eq(f.tasks[1].request, { version = 1, nonce = 1, operation = "discover", limit = 65536, timeout = 20 })
		helpers.assert_eq(f.owner.resolve(result.choices[2].key, {}, nothing), true)
		helpers.assert_eq(f.tasks[2].request, { version = 1, nonce = 2, operation = "revalidate", id = Fixture.SECOND,
			limit = 65536, timeout = 20 })
	end)
end)

helpers.describe("the tool the owner admits (macOS)", function()
	helpers.it("is the system one with a readable fingerprint", function()
		local mixed = Json.array({})
		mixed.executable, mixed.token = BIN, "CLI"
		local cases = {
			["no answer"] = function() return nil end, ["a failure"] = function() error("no such file") end,
			["another tool"] = function() return { executable = "/opt/shortcuts", token = "CLI" } end,
			["a number"] = function() return { executable = BIN, token = 5 } end,
			["an empty fingerprint"] = function() return { executable = BIN, token = "" } end,
			["a NUL"] = function() return { executable = BIN, token = "a\0b" } end,
			["no text"] = function() return { executable = BIN, token = "\255" } end,
			["too long"] = function() return { executable = BIN, token = string.rep("t", 65537) } end,
			["no fingerprint"] = function() return { executable = BIN } end,
			["an additional field"] = function() return { executable = BIN, token = "CLI", uid = 0 } end,
			["an array"] = function() return mixed end,
		}
		for label, identity in pairs(cases) do
			local f = Fixture.new()
			f.ports.identity = identity
			assert_refused(f, 0, "identity_refused", label, f.owner.discover(nothing))
			helpers.assert_eq(f.owner.pending(), false, label)
		end
		local f = Fixture.new()
		f.token = string.rep("t", 65536)
		helpers.assert_eq(#f.discover().choices, 2)
	end)

	helpers.it("is qualified only by a plain yes", function()
		for _, answer in ipairs({ "false", "number", "failure" }) do
			local f = Fixture.new()
			f.ports.qualified = function()
				if answer == "failure" then error("probe failed") end
				return answer == "number" and 1 or false
			end
			assert_refused(f, 0, "discovery_unqualified", answer, f.owner.discover(nothing))
		end
	end)

	helpers.it("replaced since the choice, is refused before the revalidation", function()
		local f = Fixture.new()
		local key = f.discover().choices[1].key
		f.token = "REPLACED"
		assert_refused(f, 1, "identity_refused", "replaced", f.owner.resolve(key, {}, nothing))
	end)
end)

helpers.describe("the keys of the picker (macOS)", function()
	helpers.it("name the discovery and the row", function()
		local f = Fixture.new()
		local choices = f.discover().choices
		helpers.assert_eq(choices, { { key = "1:1", label = "Resize", provider = "apple_shortcuts" },
			{ key = "1:2", label = "Translate", provider = "apple_shortcuts" } })
		helpers.assert_eq(f.discover().choices[1].key, "2:1")
	end)

	helpers.it("say whether the library was cut", function()
		local f, result = Fixture.new(), nil
		helpers.assert_eq(f.discover().truncated, false)
		f.owner.discover(function(value) result = value end)
		f.reply(f.tasks[2], nil, { truncated = true })
		helpers.assert_eq(result.truncated, true)
	end)

	helpers.it("never come back after the choice was dropped", function()
		local f = Fixture.new()
		local old = f.discover().choices[1].key
		helpers.assert_eq(f.owner.invalidate(), true)
		helpers.assert_eq(f.discover().choices[1].key, "3:1", "the dropped choice used a number too")
		assert_refused(f, 2, "stale_discovery", old, f.owner.resolve(old, {}, nothing))
	end)

	helpers.it("of an eleventh row are not those of the eleventh discovery", function()
		local f, rows = Fixture.new(), {}
		for index = 1, 11 do
			rows[index] = { id = string.format("%08d-1111-1111-1111-111111111111", index), name = "n", accepts_input = true }
		end
		local old = f.discover(rows).choices[11].key
		for _ = 2, 11 do f.discover(rows) end
		assert_refused(f, 11, "stale_discovery", old, f.owner.resolve(old, {}, nothing))
	end)
end)

helpers.describe("the requests the owner refuses (macOS)", function()
	helpers.it("name what is wrong with the request", function()
		local f = Fixture.new()
		local key = f.discover().choices[1].key
		assert_refused(f, 1, "invalid_callback", "no callback", f.owner.discover(nil))
		assert_refused(f, 1, "invalid_callback", "no callback", f.owner.resolve(key, {}, nil))
		assert_refused(f, 1, "stale_discovery", "no key", f.owner.resolve(nil, {}, nothing))
		assert_refused(f, 1, "stale_discovery", "unknown key", f.owner.resolve("9:9", {}, nothing))
		assert_refused(f, 1, "unsupported_input", "no arguments", f.owner.resolve(key, nil, nothing))
		assert_refused(f, 1, "unsupported_input", "arguments", f.owner.resolve(key, { "--input-path" }, nothing))
		helpers.assert_eq(f.owner.resolve(key, {}, nothing), true, "the choice survived each refusal")
	end)

	helpers.it("wait for the query in flight", function()
		local f = Fixture.new()
		local key = f.discover().choices[1].key
		helpers.assert_eq(f.owner.resolve(key, {}, nothing), true)
		assert_refused(f, 2, "cleanup_pending", "resolve", f.owner.resolve(key, {}, nothing))
		assert_refused(f, 2, "cleanup_pending", "discover", f.owner.discover(nothing))
		assert_refused(f, 2, "cleanup_pending", "invoke", f.owner.invoke(key, "gesture", yes, nothing))
	end)

	helpers.it("are busy while a port is being observed", function()
		local f, answers, asked = Fixture.new(), {}, 0
		local key = f.discover().choices[1].key
		local function admitted() asked = asked + 1; return true end
		local identity = f.ports.identity
		f.ports.identity = function()
			answers = { { f.owner.discover(nothing) }, { f.owner.resolve(key, {}, nothing) },
				{ f.owner.invoke(key, "gesture", admitted, nothing) } }
			return identity()
		end
		helpers.assert_eq(f.owner.resolve(key, {}, nothing), true)
		helpers.assert_eq(answers, { { false, "busy" }, { false, "busy" }, { false, "busy" } })
		helpers.assert_eq({ #f.tasks, asked }, { 2, 0 }, "a busy owner asks its consumer nothing")
	end)

	helpers.it("name an invalid consumer", function()
		local f = Fixture.new()
		local key = f.discover().choices[1].key
		local cases = { { nil, yes, nothing }, { "", yes, nothing }, { string.rep("c", 257), yes, nothing },
			{ "a\0b", yes, nothing }, { "gesture", nil, nothing }, { "gesture", yes, nil } }
		for index = 1, #cases do
			assert_refused(f, 1, "invalid_consumer", "case " .. index,
				f.owner.invoke(key, cases[index][1], cases[index][2], cases[index][3]))
		end
		helpers.assert_eq(f.owner.invoke(key, string.rep("c", 256), yes, nothing), true)
	end)

	helpers.it("name the role that is missing for a run", function()
		for role, expected in pairs({ invocation = "invocation_unqualified", cancellation = "cancellation_unqualified" }) do
			local f = Fixture.new()
			local key = f.discover().choices[1].key
			f.roles[role] = false
			assert_refused(f, 1, expected, role, f.owner.invoke(key, "gesture", yes, nothing))
		end
	end)

	helpers.it("are not admitted by the consumer or for an unknown key", function()
		local f = Fixture.new()
		local key = f.discover().choices[1].key
		for label, admitted in pairs({ no = function() return false end, one = function() return 1 end,
			failure = function() error("consumer gone") end }) do
			assert_refused(f, 1, "admission_refused", label, f.owner.invoke(key, "gesture", admitted, nothing))
		end
		assert_refused(f, 1, "admission_refused", "unknown key", f.owner.invoke("9:9", "gesture", yes, nothing))
	end)
end)
