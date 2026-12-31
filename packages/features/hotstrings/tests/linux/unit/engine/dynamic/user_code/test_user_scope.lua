--- tests/unit/hotstrings/engine/dynamic/user_code/test_user_scope.lua

--- ==============================================================================
--- MODULE: Programmable Configuration Inverse
--- DESCRIPTION:
--- What a configuration snapshot admits, and when adopting or restoring it is
--- refused: a changed generation, source, revision or posture.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scope = require("hotstrings.engine.dynamic.user_scope")

--- A native world with scripted answers, and the scope over it.
local function world()
	local w = { identity = {}, native = {}, seconds = 1, enabled = true, desired = true, quiet = true,
		current = true, set = {} }
	w.source = { path = "/p", present = true, content = "c" }
	w.policy = { ready = true, enabled = true, source = { path = "/p", present = true, content = "c" } }
	local scope
	local function operation(name, key)
		return function(value)
			local token = scope.begin()
			w.set[#w.set + 1] = name
			if w.on_set then w.on_set(name) end
			w[key] = value
			if w.refuse == name then return false, token end
			if w.no_token == name then return true end
			if w.nested == name then scope.begin() end
			return true, token
		end
	end
	scope = Scope.new({
		identity = function()
			if w.on_identity then w.on_identity() end
			return w.identity, w.native
		end,
		read_source = function() return w.source end,
		source_current = function(receipt) w.asked = receipt; return w.current end,
		policy = function()
			if w.on_policy then w.on_policy() end
			local copy = {}
			for key, value in pairs(w.policy) do copy[key] = value end
			return copy
		end,
		quiescent = function()
			local answer = w.quiet
			if w.on_quiet then w.on_quiet() end
			return answer
		end,
		seconds = function() return w.seconds end,
		enabled = function() return w.enabled end,
		desired = function() return w.desired end,
		set_seconds = operation("seconds", "seconds"),
		set_enabled = operation("enabled", "enabled"),
		restore = function(snapshot, token)
			w.restored = { snapshot, token }
			if w.restore_nested then scope.begin() end
			return w.restore_answer == nil or w.restore_answer
		end,
	})
	w.scope = scope
	return w
end

--- A world whose source was never published and is closed.
local function closed(source)
	local w = world()
	w.source = source
	w.policy = { ready = false, enabled = false }
	w.enabled = false
	return w
end

helpers.describe("programmable scope: capture", function()
	helpers.it("records the whole posture of a published source", function()
		local w = world()
		w.desired = false
		local snapshot = w.scope.capture()
		helpers.assert_eq(snapshot.identity, w.identity)
		helpers.assert_eq(snapshot.native, w.native)
		helpers.assert_eq(snapshot.seconds, 1)
		helpers.assert_eq(snapshot.enabled, true)
		helpers.assert_eq(snapshot.desired, false)
		helpers.assert_eq(snapshot.source, w.source)
		helpers.assert_eq(snapshot.expected, w.scope.revision())
		helpers.assert_nil(snapshot.closed_only)
		helpers.assert_eq(w.scope.current(snapshot.expected), true)
		helpers.assert_eq(w.scope.current({}), false)
	end)

	helpers.it("captures nothing without a generation", function()
		local w = world()
		w.identity = nil
		helpers.assert_nil(w.scope.capture())
	end)

	helpers.it("refuses a published policy that no longer matches the file", function()
		for _, change in ipairs({ { "path", "/q" }, { "present", false }, { "content", "d" } }) do
			local w = world()
			w.policy.source[change[1]] = change[2]
			helpers.assert_nil(w.scope.capture(), change[1])
		end
		local w = world()
		w.policy.source = nil
		helpers.assert_nil(w.scope.capture())
		w = world()
		w.current = false
		helpers.assert_nil(w.scope.capture())
		w = world()
		w.current = "yes"
		helpers.assert_nil(w.scope.capture())
		w = world()
		w.policy.ready = false
		w.current = false
		helpers.assert_eq(w.scope.capture().seconds, 1, "an unpublished policy owes the file nothing")
	end)
end)

helpers.describe("programmable scope: closed capture", function()
	helpers.it("captures a missing source only while everything is closed", function()
		local snapshot = closed(nil).scope.capture()
		helpers.assert_eq(snapshot.closed_only, true)
		helpers.assert_eq(snapshot.source.unavailable, true)
		helpers.assert_eq(snapshot.policy.ready, false)
		helpers.assert_eq(snapshot.policy.enabled, false)
		local absent = { path = "/p", present = false, content = "" }
		helpers.assert_eq(closed(absent).scope.capture().source, absent)
		for _, open in ipairs({ { "ready", true }, { "enabled", true } }) do
			local w = closed(nil)
			w.policy[open[1]] = open[2]
			helpers.assert_nil(w.scope.capture(), open[1])
		end
		local w = closed(nil)
		w.enabled = true
		helpers.assert_nil(w.scope.capture())
		w = closed(nil)
		w.quiet = false
		helpers.assert_nil(w.scope.capture())
	end)

	helpers.it("rechecks the closed posture after reading it", function()
		local w = closed(nil)
		w.on_quiet = function() w.enabled = true end
		helpers.assert_nil(w.scope.capture(), "the gate opened meanwhile")
		w = closed(nil)
		w.on_quiet = function() w.quiet = false end
		helpers.assert_nil(w.scope.capture(), "native work started meanwhile")
		w = closed(nil)
		local calls = 0
		w.on_policy = function()
			calls = calls + 1
			if calls == 2 then w.policy.ready = true end
		end
		helpers.assert_nil(w.scope.capture(), "a source was published meanwhile")
	end)

	helpers.it("discards a capture the world moved under", function()
		for _, move in ipairs({ "identity", "native", "revision" }) do
			local w = world()
			local calls = 0
			w.on_identity = function()
				calls = calls + 1
				if calls ~= 2 then return end
				if move == "revision" then w.scope.begin() else w[move] = {} end
			end
			helpers.assert_nil(w.scope.capture(), move)
		end
	end)
end)

helpers.describe("programmable scope: adopt and restore", function()
	helpers.it("sets the interval then the gate and follows its own revisions", function()
		local w = world()
		local snapshot = w.scope.capture()
		helpers.assert_eq(w.scope.current_snapshot(snapshot), true)
		helpers.assert_eq(w.scope.adopt(snapshot, 3, false), true)
		helpers.assert_eq(table.concat(w.set, " "), "seconds enabled")
		helpers.assert_eq(w.seconds, 3)
		helpers.assert_eq(w.enabled, false)
		helpers.assert_eq(w.scope.current_snapshot(snapshot), true)
	end)

	helpers.it("stops at a refused, tokenless or interleaved operation", function()
		for _, kind in ipairs({ "refuse", "no_token", "nested" }) do
			for _, name in ipairs({ "seconds", "enabled" }) do
				local w = world()
				local snapshot = w.scope.capture()
				w[kind] = name
				helpers.assert_eq(w.scope.adopt(snapshot, 3, false), false, kind .. " " .. name)
				helpers.assert_eq(#w.set, name == "seconds" and 1 or 2)
			end
		end
	end)

	helpers.it("does not set the gate once the source moved", function()
		local w = world()
		local snapshot = w.scope.capture()
		w.on_set = function() w.current = false end
		helpers.assert_eq(w.scope.adopt(snapshot, 3, false), false)
		helpers.assert_eq(#w.set, 1)
	end)

	helpers.it("refuses a snapshot of another world", function()
		for _, move in ipairs({ "identity", "native", "revision", "source" }) do
			local w = world()
			local snapshot = w.scope.capture()
			if move == "revision" then w.scope.begin()
			elseif move == "source" then w.current = false
			else w[move] = {} end
			helpers.assert_eq(w.scope.current_snapshot(snapshot), false, move)
			helpers.assert_eq(w.scope.adopt(snapshot, 3, false), false, move)
			helpers.assert_eq(w.scope.restore(snapshot), false, move)
			helpers.assert_eq(#w.set, 0)
			helpers.assert_nil(w.restored)
		end
		helpers.assert_eq(world().scope.current_snapshot("x"), false)
	end)

	helpers.it("rechecks the world after asking about the source", function()
		for _, move in ipairs({ "identity", "native", "revision" }) do
			local w = world()
			local snapshot = w.scope.capture()
			local calls = 0
			w.on_identity = function()
				calls = calls + 1
				if calls ~= 2 then return end
				if move == "revision" then w.scope.begin() else w[move] = {} end
			end
			helpers.assert_eq(w.scope.current_snapshot(snapshot), false, move)
		end
	end)
end)

helpers.describe("programmable scope: closed adopt and restore", function()
	helpers.it("only restates a closed snapshot while everything stays closed", function()
		local w = closed(nil)
		local snapshot = w.scope.capture()
		helpers.assert_eq(w.scope.current_snapshot(snapshot), true)
		helpers.assert_eq(w.scope.adopt(snapshot, 2, true), false)
		helpers.assert_eq(#w.set, 0)
		helpers.assert_eq(w.scope.adopt(snapshot, 2, false), true)
		for _, change in ipairs({ "enabled", "quiet", "ready", "policy_enabled", "snapshot" }) do
			w = closed(nil)
			snapshot = w.scope.capture()
			if change == "enabled" then w.enabled = true
			elseif change == "quiet" then w.quiet = false
			elseif change == "ready" then w.policy.ready = true
			elseif change == "policy_enabled" then w.policy.enabled = true
			else snapshot.enabled = true end
			helpers.assert_eq(w.scope.current_snapshot(snapshot), false, change)
		end
	end)

	helpers.it("admits an unreadable source only in a closed snapshot", function()
		local w = world()
		local snapshot = w.scope.capture()
		snapshot.source = { unavailable = true }
		helpers.assert_eq(w.scope.current_snapshot(snapshot), false)
	end)

	helpers.it("restores under a new revision that must survive", function()
		local w = world()
		local snapshot = w.scope.capture()
		local before = snapshot.expected
		helpers.assert_eq(w.scope.restore(snapshot), true)
		helpers.assert_eq(w.restored[1], snapshot)
		helpers.assert_eq(w.restored[2], snapshot.expected)
		helpers.assert_true(snapshot.expected ~= before)
		w.restore_answer = false
		helpers.assert_eq(w.scope.restore(snapshot), false)
		w.restore_answer = "yes"
		helpers.assert_eq(w.scope.restore(snapshot), false)
		w.restore_answer, w.restore_nested = true, true
		helpers.assert_eq(w.scope.restore(snapshot), false)
	end)
end)

helpers.describe("programmable scope: an operation that never began", function()
	helpers.it("keeps the snapshot current", function()
		local scope
		scope = Scope.new({
			identity = function() return "owner", "native" end,
			read_source = function() return { path = "/p", present = true, content = "" } end,
			source_current = function() return true end,
			policy = function() return { ready = false } end,
			quiescent = function() return true end,
			seconds = function() return 1 end,
			enabled = function() return false end,
			desired = function() return false end,
			set_seconds = function() return false end,
			set_enabled = function() return false end,
			restore = function() return true end,
		})
		local snapshot = scope.capture()
		helpers.assert_eq(scope.adopt(snapshot, 2, false), false)
		helpers.assert_eq(scope.current_snapshot(snapshot), true)
	end)
end)
