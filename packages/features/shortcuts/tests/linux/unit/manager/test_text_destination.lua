--- tests/unit/shortcuts/manager/test_text_destination.lua

--- ==============================================================================
--- MODULE: Retained Text Destination (Linux shortcuts)
--- DESCRIPTION:
--- A text action types only into the field that had the focus when it began: the
--- manager refuses when no field can be retained, and retires the one it holds
--- when the shortcuts change under it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.shortcuts.manager.manager_fixture")

helpers.describe("shortcuts manager: retained text destination", function()
	helpers.it("answers nothing without a capture owner", function()
		Fixture.with({ init = false }, function(world, manager)
			manager.init({ persist = false, enabled = true })
			helpers.assert_nil(manager.capture_text_destination())
			helpers.assert_eq(manager.insert_text("secret"), false)
			helpers.assert_eq(world.injected, {})
			helpers.assert_true(world.logged("warn", "no retained text destination"))
		end)
	end)

	local broken = {
		["the capture raises"] = function() error("focus lost") end,
		["the capture answers no table"] = function() return "field" end,
		["the field carries a metatable"] = function()
			return setmetatable({ current = function() return true end, cached = function() return true end }, {})
		end,
		["the field has no current check"] = function() return { cached = function() return true end } end,
		["the field has no cached check"] = function() return { current = function() return true end } end,
		["the field is no longer current"] = function()
			return { current = function() return false end, cached = function() return true end }
		end,
		["the current check answers a non-boolean"] = function()
			return { current = function() return 1 end, cached = function() return true end }
		end,
		["the current check raises"] = function()
			return { current = function() error("gone") end, cached = function() return true end }
		end,
	}
	for name, owner in pairs(broken) do
		helpers.it("refuses when " .. name, function()
			Fixture.with({ init = { capture_text_owner = owner } }, function(world, manager)
				helpers.assert_nil(manager.capture_text_destination())
				helpers.assert_eq(manager.insert_text("secret"), false)
				helpers.assert_eq(world.injected, {})
			end)
		end)
	end
end)

helpers.describe("shortcuts manager: the field a text action types into", function()
	helpers.it("asks each check of the retained field apart", function()
		Fixture.with(nil, function(world, manager)
			local publication = manager.capture_text_destination()
			helpers.assert_eq(publication.current(), true)
			helpers.assert_eq(publication.cached(), true)
			world.cached = false
			helpers.assert_eq(publication.cached(), false)
			helpers.assert_eq(publication.current(), true)
			world.cached, world.current = true, false
			helpers.assert_eq(publication.current(), false)
			helpers.assert_eq(publication.cached(), true)
		end)
	end)

	helpers.it("retires the field when the shortcuts change", function()
		Fixture.with(nil, function(_, manager)
			local publication = manager.capture_text_destination()
			manager.set_enabled(true)
			helpers.assert_eq(publication.current(), false)
			helpers.assert_eq(publication.cached(), false)
		end)
	end)

	helpers.it("refuses a field whose check changes the shortcuts", function()
		Fixture.with(nil, function(world, manager)
			world.on_current = function() manager.set_wrap_on_type_enabled(true) end
			helpers.assert_nil(manager.capture_text_destination())
		end)
	end)

	helpers.it("types text into the retained field and reports the injector's answer", function()
		Fixture.with(nil, function(world, manager)
			helpers.assert_eq(manager.insert_text("hello"), true)
			helpers.assert_eq(world.injected[1].backspaces, 0)
			helpers.assert_eq(world.injected[1].text, "hello")
			helpers.assert_eq(world.injected[1].flag, true)
			helpers.assert_eq(world.injected[1].publication.current(), true)
			local own = { current = function() return true end }
			manager.insert_text("again", own)
			helpers.assert_true(world.injected[2].publication == own)
			world.inject_result = { ok = false }
			helpers.assert_eq(manager.insert_text("hello"), false)
			world.inject_result = nil
			helpers.assert_eq(manager.insert_text("hello"), false)
		end)
	end)

	helpers.it("rejects a capture owner or an enabled override of the wrong type", function()
		Fixture.with({ init = false }, function(_, manager)
			helpers.assert_true(not pcall(manager.init, { capture_text_owner = "field" }))
			helpers.assert_true(not pcall(manager.init, { enabled = "yes" }))
		end)
	end)
end)
