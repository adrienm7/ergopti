--- tests/unit/hotstrings/engine/dynamic/user_code/test_user_driver_scope.lua

--- ==============================================================================
--- MODULE: Programmable Driver Configuration Inverse
--- DESCRIPTION:
--- The route and native fences of a running callback, and the configuration
--- inverse the driver exposes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.hotstrings.engine.dynamic.user_code.user_driver_world")

--- A world with one request still running.
local function running()
	local w = World.ready()
	w.hold = true
	assert(w.module.request("x@c"))
	return w
end

--- A world with one committed output still queued.
local function queued()
	local w = World.ready()
	w.receipt = { cancel = function() return true end, is_settled = function() return false end,
		on_settled = function() return true end }
	assert(w.module.request("x@c"))
	return w
end

helpers.describe("programmable driver: fences", function()
	helpers.it("drops a completion once the route, source or native context moved", function()
		for _, move in ipairs({ "native", "route", "source" }) do
			local w = running()
			if move == "native" then w.native_current = false
			elseif move == "route" then w.dir = "/other"
			else w.source = w.source .. " " end
			helpers.assert_eq(w.done("a"), false, move)
			helpers.assert_nil(w.publication, move)
		end
		local w = running()
		helpers.assert_eq(w.done("a"), true)
		w = running()
		w.native_current = "yes"
		helpers.assert_eq(w.done("a"), false)
	end)

	helpers.it("guards a queued output by route, source and native context", function()
		local w = queued()
		helpers.assert_eq(w.publication.current(), true)
		helpers.assert_eq(w.publication.cached(), true)
		for _, key in ipairs({ "publication_current", "publication_cached" }) do
			w[key] = "yes"
			helpers.assert_eq(w.publication.current(), false, key)
			w[key] = true
		end
		w.publication_cached = false
		helpers.assert_eq(w.publication.cached(), false)
		w.publication_cached = true
		w.dir = "/other"
		helpers.assert_eq(w.publication.current(), false)
		helpers.assert_eq(w.publication.cached(), false)
		w.dir = "/owned"
		local source = w.source
		w.source = source .. " "
		helpers.assert_eq(w.publication.current(), false)
		helpers.assert_eq(w.publication.cached(), true, "the raw output callback reads no file")
		w.source = source
		w.on_read = function() w.publication_cached = false end
		helpers.assert_eq(w.publication.current(), false, "the context moved while the file was read")
	end)
end)

helpers.describe("programmable driver: configuration inverse", function()
	helpers.it("adopts other controls then restores the captured posture", function()
		local applied = {}
		local w = World.ready({ apply_time = function(_, seconds) applied[#applied + 1] = seconds; return true end })
		local snapshot = w.module.scope_snapshot()
		helpers.assert_eq(w.module.scope_current(snapshot), true)
		helpers.assert_eq(w.module.scope_adopt(snapshot, 4, false), true)
		helpers.assert_eq(w.module.is_enabled(), false)
		helpers.assert_eq(w.module.time_activation(), 4)
		helpers.assert_eq(w.module.scope_restore(snapshot), true)
		helpers.assert_eq(w.module.is_enabled(), true)
		helpers.assert_eq(w.module.time_activation(), 0.5)
		helpers.assert_eq(applied[#applied], 0.5)
		helpers.assert_eq(w.module.request("x@c"), true)
		helpers.assert_eq((w.module.set_enabled(false)), true, "the restored wish is enabled")
		helpers.assert_eq(w.module.is_enabled(), false)
	end)

	helpers.it("refuses a restore the native interval owner declines", function()
		local answer = true
		local w = World.ready({ apply_time = function() return answer end })
		local snapshot = w.module.scope_snapshot()
		answer = "yes"
		helpers.assert_eq(w.module.scope_restore(snapshot), false)
	end)

	helpers.it("refuses an inverse captured before another change", function()
		local w = World.ready()
		local snapshot = w.module.scope_snapshot()
		w.module.set_time_activation(1)
		helpers.assert_eq(w.module.scope_current(snapshot), false)
		helpers.assert_eq(w.module.scope_adopt(snapshot, 2, false), false)
		helpers.assert_eq(w.module.scope_restore(snapshot), false)
		helpers.assert_eq(w.module.time_activation(), 1)
	end)

	helpers.it("captures a closed generation without its source", function()
		local w = World.new()
		w.module.start(w.native)
		local snapshot = w.module.scope_snapshot()
		helpers.assert_eq(snapshot.closed_only, true)
		helpers.assert_eq(snapshot.desired, false)
		helpers.assert_eq(w.module.scope_current(snapshot), true)
		w.source = World.SOURCE
		helpers.assert_eq(w.module.scope_current(snapshot), false, "a source appeared")
	end)

	helpers.it("keeps a closed inverse of an unreadable source", function()
		local w = World.new()
		w.status = "denied"
		w.module.start(w.native)
		local snapshot = w.module.scope_snapshot()
		helpers.assert_eq(snapshot.source.unavailable, true)
		helpers.assert_eq(snapshot.closed_only, true)
		w.status, w.source = nil, World.SOURCE
		helpers.assert_eq(w.module.scope_current(snapshot), true, "an unread source is not asked again")
		helpers.assert_eq(w.module.scope_adopt(snapshot, 1, true), false)
	end)

	helpers.it("captures nothing closed while native work is retained", function()
		local w = running()
		helpers.assert_eq(w.module.scope_snapshot().seconds, 0.5)
		w.cancel_answer = false
		w.module.set_enabled(false)
		w.source = nil
		helpers.assert_nil(w.module.scope_snapshot())
	end)
end)

helpers.describe("programmable driver: claims and previews", function()
	helpers.it("passes the native owner to the claim and shapes no missing row", function()
		local seen, shaped = {}, 0
		local w = World.ready({
			claims = function(native, buffer) seen = { native, buffer }; return false end,
			preview_view = function(row) shaped = shaped + 1; return row.id end,
		})
		helpers.assert_eq(w.module.preview("x@c"), "a")
		helpers.assert_eq(seen[1], w.native)
		helpers.assert_eq(seen[2], "x@c")
		helpers.assert_nil(w.module.preview("nothing"))
		helpers.assert_eq(shaped, 1)
		helpers.assert_eq(w.module.request("x@c"), true)
		helpers.assert_eq(w.captured_seconds, 0.5)
	end)
end)
