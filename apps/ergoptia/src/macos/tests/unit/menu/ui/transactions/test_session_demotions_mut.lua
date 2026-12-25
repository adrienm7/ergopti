--- tests/unit/menu/ui/transactions/test_session_demotions_mut.lua

--- ==============================================================================
--- MODULE: Session Demotion Registry Contract
--- DESCRIPTION:
--- Pins the registry's addresses, copies and refusals: what a save serialises,
--- which entries each release detaches, and the errors a malformed call raises.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.transaction_world_mut")

local Demotions, logs = World.load("menu.ui.transactions.session_demotions")

--- Creates an empty registry and clears the recorded log lines.
local function fresh()
	World.take(logs)
	return Demotions.new()
end

--- Asserts the message and the frame an argument error is raised at.
local function assert_caller_error(expected, callback)
	local ok, message = pcall(callback)
	helpers.assert_eq(ok, false, expected)
	helpers.assert_eq(message:match("^.-([^/]+):%d+: "), "test_session_demotions_mut.lua",
		"the error names the caller, not the registry")
	helpers.assert_eq((message:gsub("^[^\n]-%.lua:%d+: ", "")), expected)
end

helpers.describe("session demotion registry contract", function()
	helpers.it("refuses a record without its feature, key or valid subkey", function()
		local registry = fresh()
		for _, record in ipairs({ 12, {}, { feature = "llm" }, { key = "llm_enabled" },
			{ feature = "llm", key = "" }, { feature = "", key = "llm_enabled" },
			{ feature = 1, key = "llm_enabled" }, { feature = "llm", key = 1 } }) do
			assert_caller_error("a session demotion needs a feature and a state key", function()
				registry.record(record)
			end)
		end
		for _, subkey in ipairs({ "", 12, false }) do
			assert_caller_error("a child preference demotion needs a nonempty subkey", function()
				registry.record({ feature = "llm", key = "delays", subkey = subkey })
			end)
		end
		helpers.assert_eq(registry.list(), {})
	end)

	helpers.it("refuses a malformed state, feature or released table", function()
		local registry = fresh()
		assert_caller_error("persisted_view needs the live state", function() registry.persisted_view(nil) end)
		assert_caller_error("settle needs the live state", function() registry.settle(nil) end)
		assert_caller_error("readopt needs released entries", function() registry.readopt(nil) end)
		World.assert_raises("a demotion feature is required", registry.release_feature, nil)
		World.assert_raises("a demotion feature is required", registry.release_feature, "")
	end)
end)

helpers.describe("session demotion records", function()
	helpers.it("logs each demotion with its feature and key", function()
		local registry = fresh()
		registry.record({ feature = "llm", key = "llm_enabled", persisted = true, demoted = false })
		helpers.assert_eq(logs, {
			"info|menu|Feature 'llm' is demoted for this session; config.toml keeps its saved 'llm_enabled'." })
	end)

	helpers.it("keeps the first saved value, false included, and the latest posture", function()
		local registry = fresh()
		registry.record({ feature = "llm", key = "mode", persisted = false, demoted = "a" })
		registry.record({ feature = "ai", key = "mode", persisted = "a", demoted = "b" })
		helpers.assert_eq(registry.list(), { { key = "mode", feature = "ai", persisted = false, demoted = "b" } })
	end)

	helpers.it("lists entries by key, then the whole key before its children", function()
		local registry = fresh()
		registry.record({ feature = "f", key = "delays", subkey = "b", persisted = 1, demoted = 2 })
		registry.record({ feature = "f", key = "zeta", persisted = 3, demoted = 4 })
		registry.record({ feature = "f", key = "delays", subkey = "a", persisted = 5, demoted = 6 })
		registry.record({ feature = "f", key = "delays", persisted = {}, demoted = {} })
		registry.record({ feature = "f", key = "alpha", persisted = 7, demoted = 8 })
		helpers.assert_eq(registry.list(), {
			{ key = "alpha", feature = "f", persisted = 7, demoted = 8 },
			{ key = "delays", feature = "f", persisted = {}, demoted = {} },
			{ key = "delays", subkey = "a", feature = "f", persisted = 5, demoted = 6 },
			{ key = "delays", subkey = "b", feature = "f", persisted = 1, demoted = 2 },
			{ key = "zeta", feature = "f", persisted = 3, demoted = 4 },
		})
	end)

	-- The table order the sort starts from is not fixed, so many pairs are listed.
	helpers.it("lists every whole key before its child whatever the storage order", function()
		local registry, expected = fresh(), {}
		for index = 1, 24 do
			local key = string.format("k%02d", index)
			registry.record({ feature = "f", key = key, subkey = "a", persisted = 1, demoted = 2 })
			registry.record({ feature = "f", key = key, persisted = 1, demoted = 2 })
			expected[#expected + 1] = key .. "/whole"
			expected[#expected + 1] = key .. "/a"
		end
		local order = {}
		for _, entry in ipairs(registry.list()) do order[#order + 1] = entry.key .. "/" .. (entry.subkey or "whole") end
		helpers.assert_eq(order, expected)
	end)

	helpers.it("keeps a whole key apart from a child address spelled alike", function()
		local registry = fresh()
		registry.record({ feature = "f", key = "a", subkey = "b", persisted = 1, demoted = 2 })
		registry.record({ feature = "f", key = "a:b", persisted = 3, demoted = 4 })
		registry.record({ feature = "f", key = "a:b", subkey = "c", persisted = 5, demoted = 6 })
		registry.record({ feature = "f", key = "a", subkey = "b:c", persisted = 7, demoted = 8 })
		helpers.assert_eq(#registry.list(), 4)
	end)

	-- Without the separator after the length, both addresses would read
	-- « 12:bcdefghijkl » and the second record would replace the first.
	helpers.it("keeps a one-letter key's child apart from a twelve-letter key", function()
		local registry = fresh()
		registry.record({ feature = "f", key = "2", subkey = "bcdefghijkl", persisted = 1, demoted = 2 })
		registry.record({ feature = "f", key = ":bcdefghijkl", persisted = 3, demoted = 4 })
		helpers.assert_eq(registry.list(), {
			{ key = "2", subkey = "bcdefghijkl", feature = "f", persisted = 1, demoted = 2 },
			{ key = ":bcdefghijkl", feature = "f", persisted = 3, demoted = 4 },
		})
	end)

	helpers.it("names each released entry by its framed address", function()
		local registry = fresh()
		registry.record({ feature = "f", key = "ab", subkey = "c", persisted = 1, demoted = 2 })
		registry.record({ feature = "f", key = "abc", persisted = 3, demoted = 4 })
		registry.record({ feature = "f", key = "ab:c", persisted = 5, demoted = 6 })
		registry.record({ feature = "f", key = "xy", subkey = "c", persisted = 7, demoted = 8 })
		local released = registry.release_all()
		helpers.assert_eq(released["2:ab:c"].persisted, 1)
		helpers.assert_eq(released["3:abc"].persisted, 3)
		helpers.assert_eq(released["4:ab:c"].persisted, 5)
		helpers.assert_eq(released["2:xy:c"].persisted, 7)
	end)
end)

helpers.describe("session demotion views", function()
	helpers.it("detaches recorded, viewed and listed values from the caller's tables", function()
		local registry = fresh()
		local persisted, demoted = { list = { 1 } }, { list = { 2 } }
		registry.record({ feature = "f", key = "apps", persisted = persisted, demoted = demoted })
		persisted.list[1], demoted.list[1] = 9, 9
		local live = { apps = { list = { 2 } }, other = { 1 } }
		local view = registry.persisted_view(live)
		helpers.assert_eq(view, { apps = { list = { 1 } }, other = { 1 } })
		view.apps.list[1], view.other[1] = 8, 8
		helpers.assert_eq(live, { apps = { list = { 2 } }, other = { 1 } })
		local listed = registry.list()[1]
		helpers.assert_eq({ listed.persisted, listed.demoted }, { { list = { 1 } }, { list = { 2 } } })
		listed.persisted.list[1], listed.demoted.list[1] = 7, 7
		helpers.assert_eq(registry.list()[1].persisted, { list = { 1 } })
		helpers.assert_eq(registry.list()[1].demoted, { list = { 2 } })
	end)

	helpers.it("detaches a restored child value from the recorded one", function()
		local registry = fresh()
		registry.record({ feature = "f", key = "delays", subkey = "x", persisted = { 1 }, demoted = 2 })
		local view = registry.persisted_view({ delays = { x = 2 } })
		helpers.assert_eq(view, { delays = { x = { 1 } } })
		view.delays.x[1] = 9
		helpers.assert_eq(registry.list()[1].persisted, { 1 })
	end)

	helpers.it("restores every demoted key of one view and returns the live state otherwise", function()
		local registry = fresh()
		local live = { a = 2, b = 4, delays = { x = 6, y = 1 } }
		helpers.assert_true(rawequal(registry.persisted_view(live), live), "no demotion copies nothing")
		registry.record({ feature = "f", key = "a", persisted = 1, demoted = 2 })
		registry.record({ feature = "f", key = "b", persisted = 3, demoted = 4 })
		registry.record({ feature = "f", key = "delays", subkey = "x", persisted = 5, demoted = 6 })
		helpers.assert_eq(registry.persisted_view(live), { a = 1, b = 3, delays = { x = 5, y = 1 } })
		helpers.assert_eq(live, { a = 2, b = 4, delays = { x = 6, y = 1 } })
		live.a, live.b, live.delays.x = 10, 11, 12
		helpers.assert_true(rawequal(registry.persisted_view(live), live), "a changed key is the user's")
	end)

	helpers.it("compares nested postures key by key in both directions", function()
		local registry = fresh()
		registry.record({ feature = "f", key = "a", persisted = "saved", demoted = { x = { 1 }, y = 2 } })
		for _, live in ipairs({ { x = { 1 } }, { x = { 1 }, y = 2, z = 3 }, { x = { 2 }, y = 2 },
			{ x = 1, y = 2 }, 12 }) do
			local state = { a = live }
			helpers.assert_true(rawequal(registry.persisted_view(state), state), helpers.inspect(live))
		end
		helpers.assert_eq(registry.persisted_view({ a = { x = { 1 }, y = 2 } }), { a = "saved" })
		registry.record({ feature = "f", key = "b", persisted = "saved", demoted = 2 })
		local state = { a = 12, b = {} }
		helpers.assert_true(rawequal(registry.persisted_view(state), state), "a table is no demoted number")
	end)

	helpers.it("treats a missing parent as a changed child", function()
		local registry = fresh()
		registry.record({ feature = "f", key = "delays", subkey = "x", persisted = 1, demoted = 2 })
		local state = { delays = 12 }
		helpers.assert_true(rawequal(registry.persisted_view(state), state), "a scalar parent holds no child")
		registry.settle(state)
		helpers.assert_eq(registry.list(), {})
	end)
end)

helpers.describe("session demotion releases", function()
	helpers.it("ends only the demotions a committed save changed, and says so", function()
		local registry = fresh()
		registry.record({ feature = "llm", key = "a", persisted = 1, demoted = 2 })
		registry.record({ feature = "gestures", key = "b", persisted = 3, demoted = 4 })
		World.take(logs)
		registry.settle({ a = 5, b = 4 })
		helpers.assert_eq(registry.list(), { { key = "b", feature = "gestures", persisted = 3, demoted = 4 } })
		helpers.assert_eq(logs, { "info|menu|Feature 'llm' was changed; its session demotion ended." })
	end)

	helpers.it("releases everything once, then readopts without replacing a newer entry", function()
		local registry = fresh()
		registry.record({ feature = "f", key = "a", persisted = 1, demoted = 2 })
		registry.record({ feature = "f", key = "b", persisted = 3, demoted = 4 })
		local released = registry.release_all()
		helpers.assert_eq(registry.list(), {})
		registry.record({ feature = "g", key = "a", persisted = 9, demoted = 8 })
		helpers.assert_eq(registry.readopt(released), true)
		helpers.assert_eq(registry.list(), {
			{ key = "a", feature = "g", persisted = 9, demoted = 8 },
			{ key = "b", feature = "f", persisted = 3, demoted = 4 },
		})
	end)

	helpers.it("releases one feature, or only its published keys", function()
		local registry = fresh()
		registry.record({ feature = "f", key = "a", persisted = 1, demoted = 2 })
		registry.record({ feature = "f", key = "b", persisted = 3, demoted = 4 })
		registry.record({ feature = "g", key = "c", persisted = 5, demoted = 6 })
		local released = registry.release_feature("f", { a = true, b = 1, c = true })
		helpers.assert_eq(released, { ["1:a"] = { key = "a", feature = "f", persisted = 1, demoted = 2 } })
		helpers.assert_eq(#registry.list(), 2)
		released = registry.release_feature("f")
		helpers.assert_eq(released, { ["1:b"] = { key = "b", feature = "f", persisted = 3, demoted = 4 } })
		helpers.assert_eq(registry.list(), { { key = "c", feature = "g", persisted = 5, demoted = 6 } })
	end)
end)

return true
