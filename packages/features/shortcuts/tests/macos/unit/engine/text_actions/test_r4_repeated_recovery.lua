--- tests/unit/shortcuts/engine/text_actions/test_r4_repeated_recovery.lua

--- ==============================================================================
--- MODULE: Text Recovery Delivered Twice
--- DESCRIPTION:
--- A transaction that already gave up its business work does not run its
--- release or its abort a second time, whether a deferred restore is delivered
--- twice or a completion ends the paste from inside its own dispatch.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local PLAIN = World.PLAIN_UTI
local logged = World.logged

--- Delivers the queued restore recovery twice, the release it runs first being
--- unable to stop the stage timer, and checks that only that timer settles it.
local function deliver_twice(world)
	local recovery = world.deferred[1].callback
	world.complete("complete")
	helpers.assert_eq(#world.armed(), 1)
	world.now = world.now + 1
	world.plan.cancel = { "false" }
	recovery()
	helpers.assert_eq(world.clipboard, world.initial)
	local cancels = world.calls.cancel
	recovery()
	helpers.assert_eq(world.calls.cancel, cancels)
	helpers.assert_eq(logged(world, "error", "restore retry refused"), false)
	helpers.assert_eq(world.text.has_pending_text_action(), true)
	world.fire()
	helpers.assert_eq(world.text.has_pending_text_action(), false)
end

--- Counts the error lines holding a fragment.
local function errors(world, fragment)
	local count = 0
	for _, line in ipairs(world.logs) do
		if line.level == "error" and line.text:find(fragment, 1, true) then count = count + 1 end
	end
	return count
end

helpers.describe("text recovery: a deferred restore delivered twice", function()
	helpers.it("releases a transform through its retained timer only", function()
		World.run(nil, function(world)
			helpers.assert_true(world.text.toggle_uppercase())
			world.complete("complete")
			world.count = world.count + 1
			world.clipboard = { [PLAIN] = "abc" }
			world.fire()
			world.fire()
			-- Only the ownership failsafe is left: the paste is still unanswered
			world.plan.after = { "nil" }
			world.fire()
			helpers.assert_eq(#world.deferred, 1)
			deliver_twice(world)
		end)
	end)

	helpers.it("releases a plain paste through its retained timer only", function()
		World.run(nil, function(world)
			helpers.assert_true(world.text.paste_as_plain_text())
			world.plan.seal = { "false" }
			world.plan.input_cancel = { "false" }
			world.plan.after = { "nil" }
			world.fire()
			helpers.assert_eq(#world.deferred, 1)
			deliver_twice(world)
		end)
	end)
end)

helpers.describe("text recovery: a paste ended from inside its dispatch", function()
	helpers.it("reports a plain paste aborted once", function()
		World.run(nil, function(world)
			helpers.assert_true(world.text.paste_as_plain_text())
			world.plan.seal = { function(tx)
				world.complete("failed", tx)
				return false
			end }
			world.fire()
			helpers.assert_eq(errors(world, "Plain-text paste aborted"), 1)
			helpers.assert_eq(world.clipboard, world.initial)
		end)
	end)
end)

helpers.describe("wrap catalogue file: what reaches the decoder", function()
	helpers.it("decodes every non-empty file, a single stray word included", function()
		local codec = require("core.fs.adapters.json_codec")
		local path = "/catalogue/r4_wrap_symbols.json"
		for _, content in ipairs({ "x", "mutated" }) do
			local real_open, real_decode, seen = io.open, codec.decode, {}
			io.open = function(asked, mode)
				if asked ~= path then return real_open(asked, mode) end
				return { read = function() return content end, close = function() end }
			end
			codec.decode = function(document)
				seen[document] = true
				return real_decode(document)
			end
			local ok, failure = pcall(World.run, { shared_path = path }, function(world)
				helpers.assert_not_nil(world.text.DEFAULT_WRAP_PAIRS["("])
			end)
			io.open, codec.decode = real_open, real_decode
			if not ok then error(failure, 0) end
			helpers.assert_true(seen[content] == true, content)
		end
	end)
end)
