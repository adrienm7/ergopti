--- tests/unit/hotstrings/engine/expander/keymap_utils/test_paste_admission.lua

--- ==============================================================================
--- MODULE: Keymap Paste Admission Tests
--- DESCRIPTION:
--- A paste that cannot prove it owns the clipboard sends nothing and leaves the
--- user's clipboard as it found it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keymap_output_fixture")

local USER = { text = "user copy" }

local function held(world)
	return world.borrowers.foreign_holder("probe") == "keymap_output"
end

local function refused(utils, world)
	helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
	helpers.assert_eq(world.pasted, {})
end

helpers.describe("keymap paste: admission", function()
	for name, count in pairs({
		absent = function() return nil end,
		textual = function() return "7" end,
		negative = function() return -1 end,
		fractional = function() return 7.5 end,
		raising = function() error("no count") end,
	}) do
		helpers.it("touches nothing with a change count that is " .. name, function()
			local utils, world = Fixture.new()
			world.refuse.changeCount = count
			refused(utils, world)
			helpers.assert_eq(world.calls, {})
			helpers.assert_true(Fixture.logged(world, "error: ", "snapshot ownership is unavailable"))
		end)
	end

	for name, owner in pairs({ ordinary = "clipboard_restore" }) do
		helpers.it("cancels the " .. name .. " debt transaction it could not seal", function()
			local utils, world = Fixture.new()
			world.refuse["seal:" .. owner] = "false"
			refused(utils, world)
			helpers.assert_true(world.transactions[1].cancelled)
		end)
	end

	helpers.it("types nothing when the payload cannot be re-read after a late copy", function()
		local utils, world = Fixture.new()
		local begin = world.synthetic.begin
		world.synthetic.begin = function(...)
			world.board.count = world.board.count + 1
			return begin(...)
		end
		refused(utils, world)
		helpers.assert_eq(world.calls, {})
		helpers.assert_eq(held(world), false)
		helpers.assert_eq(world.transactions[1].retains[1].active, false)
		world.synthetic.begin = begin
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(#world.pasted, 1)
	end)

	helpers.it("accepts a change count of zero", function()
		local utils, world = Fixture.new()
		world.board.count = 0
		utils.emit_text(Fixture.LONG)
		helpers.assert_eq(world.pasted, { Fixture.LONG })
	end)

	for name, save in pairs({
		refused = function() return nil, false end,
		raising = function() error("snapshot exploded") end,
	}) do
		helpers.it("sends nothing when the snapshot is " .. name, function()
			local utils, world = Fixture.new()
			world.refuse.save = save
			refused(utils, world)
			helpers.assert_eq(world.calls, {})
			helpers.assert_true(Fixture.logged(world, "error: ", "snapshot failed",
				name == "raising" and "snapshot exploded" or "nil"))
		end)
	end

	helpers.it("sends nothing when the snapshot is of another generation", function()
		local utils, world = Fixture.new()
		world.refuse.save = function() return USER, true, 3 end
		refused(utils, world)
		helpers.assert_eq(world.calls, {})
	end)
end)

helpers.describe("keymap paste: admission, continued", function()
	helpers.it("sends nothing when the user copies during the snapshot", function()
		local utils, world = Fixture.new()
		world.refuse.save = function()
			local count = world.board.count
			world.board.count = count + 1
			return USER, true, count
		end
		refused(utils, world)
		helpers.assert_eq(world.calls, {})
		helpers.assert_true(Fixture.logged(world, "error: ", "changed during acquisition"))
	end)

	for name, setup in pairs({
		["the transaction is refused"] = function(world) world.refuse.begin = "throw" end,
		["the transaction cannot be sealed"] = function(world) world.refuse["seal:clipboard_restore"] = "false" end,
		["the retain is refused"] = function(world) world.refuse.retain = "throw" end,
	}) do
		helpers.it("sends nothing when " .. name, function()
			local utils, world = Fixture.new()
			setup(world)
			refused(utils, world)
			helpers.assert_eq(world.calls, {})
			helpers.assert_eq(held(world), false)
			helpers.assert_true(Fixture.logged(world, "error: ", "drain ownership was refused"))
			if world.transactions[1] then
				helpers.assert_true(world.transactions[1].cancelled)
			end
		end)
	end

	helpers.it("names a transaction that could not be sealed", function()
		local utils, world = Fixture.new()
		world.refuse.seal = "false"
		refused(utils, world)
		helpers.assert_true(Fixture.logged(world, "error: ", "clipboard debt transaction could not be sealed"))
	end)

	for name, mode in pairs({ refused = "false", raising = "throw" }) do
		helpers.it("restores at once when the payload write is " .. name, function()
			local utils, world = Fixture.new()
			world.refuse.setContents = mode
			refused(utils, world)
			helpers.assert_eq(world.board.data, USER)
			helpers.assert_eq(held(world), false)
			helpers.assert_eq(world.transient, 0)
			helpers.assert_true(Fixture.logged(world, "error: ", "payload was rejected", "(restore=nil)"))
		end)
	end

	helpers.it("accepts a write refused after it already changed the clipboard once", function()
		local utils, world = Fixture.new()
		world.refuse.setContents = function()
			world.board.count, world.board.data = world.board.count + 1, { text = "partial" }
			return false
		end
		refused(utils, world)
		helpers.assert_eq(world.board.data, USER)
		helpers.assert_eq(held(world), false)
	end)
end)

helpers.describe("keymap paste: admission, continued 2", function()
	for name, write in pairs({
		["changes the clipboard twice"] = { steps = 2, result = true },
		["claims success without a change"] = { steps = 0, result = true },
		["fails after two changes"] = { steps = 2, result = false },
	}) do
		helpers.it("keeps the snapshot when a write " .. name, function()
			local utils, world = Fixture.new()
			world.refuse.setContents = function()
				world.board.count = world.board.count + write.steps
				return write.result
			end
			refused(utils, world)
			helpers.assert_true(held(world))
			helpers.assert_eq(world.calls, { "setContents" })
			helpers.assert_true(Fixture.logged(world, "error: ", "write ownership unproven"))
			helpers.assert_eq(Fixture.armed(world, "after"), 1)
			Fixture.tick(world)
			helpers.assert_eq(world.calls, { "setContents" })
			world.refuse.setContents = nil
			refused(utils, world)
			helpers.assert_true(Fixture.logged(world, "error: ", "refused: builtin clipboard ownership unproven"))
		end)
	end
end)

helpers.describe("keymap paste: an unreadable receipt around the write", function()
	--- Answers each change count read from a script, then from the pasteboard.
	local function script(world, readings)
		local reads = 0
		world.refuse.changeCount = function()
			reads = reads + 1
			local value = readings[reads]
			if value == false then return nil end
			return value or world.board.count
		end
	end

	helpers.it("releases a first paste whose ownership cannot be read", function()
		local utils, world = Fixture.new()
		script(world, { nil, nil, false })
		refused(utils, world)
		helpers.assert_eq(world.calls, {})
		helpers.assert_eq(held(world), false)
		helpers.assert_true(Fixture.logged(world, "error: ", "native ownership is unproven"))
	end)

	helpers.it("releases a first paste overtaken just before the write", function()
		local utils, world = Fixture.new()
		script(world, { nil, nil, 9 })
		refused(utils, world)
		helpers.assert_eq(world.calls, {})
		helpers.assert_eq(held(world), false)
	end)

	helpers.it("keeps an owed snapshot when the receipt is unreadable", function()
		local utils, world = Fixture.new()
		utils.emit_text(Fixture.LONG)
		script(world, { nil, false })
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_true(held(world))
		helpers.assert_eq(#world.pasted, 1)
		helpers.assert_eq(Fixture.armed(world, "after"), 1)
	end)

	helpers.it("yields an owned clipboard that changed before the write", function()
		local utils, world = Fixture.new()
		utils.emit_text(Fixture.LONG)
		script(world, { nil, 99 })
		helpers.assert_eq(pcall(utils.emit_text, Fixture.LONG), false)
		helpers.assert_eq(held(world), false)
		helpers.assert_eq(#world.pasted, 1)
	end)
end)
