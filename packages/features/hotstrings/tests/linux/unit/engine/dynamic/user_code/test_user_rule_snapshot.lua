--- tests/unit/hotstrings/engine/dynamic/user_code/test_user_rule_snapshot.lua

--- ==============================================================================
--- MODULE: Programmable Publication Snapshot
--- DESCRIPTION:
--- A snapshot restores rules, source and posture exactly, or is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.hotstrings.engine.dynamic.user_code.user_rule_world")

local function refused(change)
	local w = World.ready()
	local snapshot = w.owner.scope_snapshot()
	change(snapshot, w)
	helpers.assert_eq(w.owner.scope_restore(snapshot), false)
end

helpers.describe("programmable snapshot", function()
	helpers.it("detaches the posture it captures", function()
		local w = World.ready()
		local snapshot = w.owner.scope_snapshot()
		helpers.assert_eq(snapshot.owner, w.owner)
		helpers.assert_eq(snapshot.ready, true)
		helpers.assert_eq(snapshot.enabled, true)
		helpers.assert_eq(snapshot.stopped, false)
		helpers.assert_eq(snapshot.quiescent, true)
		helpers.assert_eq(snapshot.source.path, "/p")
		helpers.assert_eq(snapshot.source.present, true)
		helpers.assert_eq(snapshot.source.content, "c")
		helpers.assert_eq(#snapshot.rules, 1)
		local empty = World.new().owner.scope_snapshot()
		helpers.assert_nil(empty.source)
		helpers.assert_eq(#empty.rules, 0)
	end)

	helpers.it("restores rules, source and posture", function()
		local w = World.ready()
		local snapshot = w.owner.scope_snapshot()
		w.owner.reload({}, { path = "/q", present = true, content = "d" })
		w.owner.refuse_source()
		helpers.assert_eq(w.owner.scope_restore(snapshot), true)
		local restored = w.owner.scope_snapshot()
		helpers.assert_eq(restored.ready, true)
		helpers.assert_eq(restored.enabled, true)
		helpers.assert_eq(restored.source.path, "/p")
		helpers.assert_eq(restored.source.content, "c")
		helpers.assert_eq(w.owner.request("x@c"), true)
		local closed = World.new()
		helpers.assert_eq(closed.owner.scope_restore(closed.owner.scope_snapshot()), true)
		helpers.assert_nil(closed.owner.scope_snapshot().source)
	end)

	helpers.it("refuses a snapshot that is not its own or is malformed", function()
		refused(function(snapshot) snapshot.owner = World.ready().owner end)
		refused(function(snapshot) setmetatable(snapshot, {}) end)
		for _, key in ipairs({ "ready", "enabled", "stopped" }) do
			refused(function(snapshot) snapshot[key] = "yes" end)
		end
		refused(function(snapshot) snapshot.rules = "x" end)
		refused(function(snapshot) snapshot.source.path = "" end)
		refused(function(snapshot) snapshot.source = nil end)
		refused(function(snapshot) snapshot.source.present, snapshot.source.content = false, "" end)
		refused(function(_, w) w.owner.stop() end)
		local w = World.ready()
		helpers.assert_eq(w.owner.scope_restore("x"), false)
	end)

	helpers.it("accepts an unready snapshot without a source and a stopped one after stop", function()
		local w = World.ready()
		local snapshot = w.owner.scope_snapshot()
		snapshot.ready, snapshot.source = false, nil
		helpers.assert_eq(w.owner.scope_restore(snapshot), true)
		helpers.assert_eq(w.owner.admitted_count(), 0)
		w.owner.stop()
		helpers.assert_eq(w.owner.scope_restore(w.owner.scope_snapshot()), true)
	end)

	helpers.it("changes nothing while a cancellation is refused", function()
		local w = World.ready()
		local snapshot = w.owner.scope_snapshot()
		w.owner.request("x@c")
		w.cancel_answer = false
		snapshot.enabled = false
		helpers.assert_eq(w.owner.scope_restore(snapshot), false)
		helpers.assert_eq(w.owner.scope_snapshot().enabled, true)
	end)
end)
