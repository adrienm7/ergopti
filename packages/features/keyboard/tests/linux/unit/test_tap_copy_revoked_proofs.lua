--- tests/unit/keyboard/test_tap_copy_revoked_proofs.lua

--- ==============================================================================
--- MODULE: Tap-Hold Copy, Revoked Proofs (Linux)
--- DESCRIPTION:
--- The second copy of a tap-hold is sent only when the source, the focused
--- window and the source again all answered. A proof that raises is no answer,
--- whatever value it raises, and a retry the user has overtaken asks for no
--- further proof.
--- ==============================================================================

local helpers = require("tests.helpers")
local TapCopy = require("keyboard.engine.tap_copy")

--- Arms one checked copy whose counter never moves, so its check wants a retry.
--- @param proofs table { source = fn(asked) -> boolean, focus = fn() -> boolean }
--- @return table world { owner, asked = { source and focus names, in order }, sends, warnings, check }
local function armed(proofs)
	local world = { asked = {}, sends = 0, warnings = 0 }
	local timer, checking = nil, false
	world.owner = TapCopy.new({
		verify_ms = 10,
		read_counter = function() return 1 end,
		send_copy = function() world.sends = world.sends + 1; return true end,
		capture_destination = function()
			return { current = function()
				world.asked[#world.asked + 1] = "focus"
				return proofs.focus(world)
			end }
		end,
		after = function(_, callback) timer = callback; return callback end,
		cancel = function() end,
		log = function() end,
		warn_user = function() world.warnings = world.warnings + 1 end,
	})
	local sources = 0
	world.owner:run("tap", function() return true end, function()
		if not checking then return true end
		sources = sources + 1
		world.asked[#world.asked + 1] = "source"
		return proofs.source(sources, world)
	end)
	--- Runs the due check.
	function world.check()
		checking = true
		timer()
	end
	return world
end

local function yes() return true end

--- Raises the very value a passing proof returns.
local function raise_true() error(true, 0) end

helpers.describe("Linux tap-hold copy, revoked proofs (tap-copy-raised-proof)", function()
	helpers.it("sends the retry when the three proofs answer", function()
		local world = armed({ source = yes, focus = yes })
		world.check()
		helpers.assert_eq(world.asked, { "source", "focus", "source" })
		helpers.assert_eq(world.sends, 1)
	end)

	helpers.it("takes a proof that raises for no proof, even when it raises true", function()
		for label, proofs in pairs({
			["the first source proof"] = { source = function(asked) return asked > 1 or raise_true() end, focus = yes },
			["the focus proof"] = { source = yes, focus = raise_true },
			["the second source proof"] = { source = function(asked) return asked < 2 or raise_true() end, focus = yes },
		}) do
			local world = armed(proofs)
			world.check()
			helpers.assert_eq(world.sends, 0, label)
			helpers.assert_eq(world.warnings, 1, label .. ": the copy that never landed is told")
		end
	end)

	helpers.it("asks nothing more once the user went on during a proof", function()
		for label, overtake in pairs({
			typed = function(world) world.owner:activity() end,
			stopped = function(world) world.owner:stop() end,
		}) do
			local world = armed({ source = function(_, w) overtake(w); return true end, focus = yes })
			world.check()
			helpers.assert_eq({ world.asked, world.sends }, { { "source" }, 0 }, label .. " during the source proof")
			world = armed({ source = yes, focus = function(w) overtake(w); return true end })
			world.check()
			helpers.assert_eq({ world.asked, world.sends }, { { "source", "focus" }, 0 }, label .. " during the focus proof")
			world = armed({ source = function(asked, w) if asked == 2 then overtake(w) end; return true end, focus = yes })
			world.check()
			helpers.assert_eq({ world.asked, world.sends }, { { "source", "focus", "source" }, 0 },
				label .. " during the last proof")
		end
	end)

	helpers.it("ends the check of a copy asked for while a refused copy withdrew the one before", function()
		for label, refused in pairs({
			["a copy that raises"] = function() error("no device", 0) end,
			["a copy that is refused"] = function() return false end,
		}) do
			local owner
			local live, retries, nested = {}, 0, false
			owner = TapCopy.new({
				verify_ms = 10,
				read_counter = function() return 1 end,
				send_copy = function() retries = retries + 1; return true end,
				capture_destination = function() return { current = yes } end,
				after = function(_, callback) live[callback] = true; return callback end,
				cancel = function(handle)
					live[handle] = nil
					if not nested then
						nested = true
						owner:run("nested", yes, yes)
					end
				end,
				log = function() end,
				warn_user = function() end,
			})
			owner:run("first", yes, yes)
			pcall(owner.run, owner, "refused", refused, yes)
			helpers.assert_eq(nested, true, label)
			for check in pairs(live) do check() end
			helpers.assert_eq({ next(live), retries }, { nil, 0 }, label)
		end
	end)
end)
