--- hotstrings/tests/macos/unit/ui/menu/test_personal_info_editor_session.lua

--- ==============================================================================
--- MODULE: Personal Information Editor Late Events
--- DESCRIPTION:
--- A page reply or a deferred injection that arrives after its session ended
--- must neither read the personal fields again nor save them.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_editor = require("tests.support.hotstrings.personal_info_fixture").with_editor

--- Loads the page and runs the injection its navigation deferred, after `before`.
local function navigate_then(world, before)
	world.options[1].on_navigation("didFinishNavigation")
	before()
	world.deferred[#world.deferred].fn()
end

helpers.describe("personal information editor: late events", function()
	helpers.it("reads no field for an injection deferred past its window", function()
		for _, refused in ipairs({ false, true }) do
			with_editor(function(world)
				package.loaded["core.timing.engine.timings"] = { sec = function() return 0 end }
				helpers.assert_true(world.open({ first_name = "private" }))
				navigate_then(world, function()
					world.refuse_delete = refused
					world.editor.close()
				end)
				helpers.assert_nil(world.payload, "close refused: " .. tostring(refused))
			end)
		end
	end)

	helpers.it("does not even log the messages of a closed page", function()
		with_editor(function(world)
			helpers.assert_true(world.open({}))
			world.editor.close()
			local before = #world.debugged
			world.send({ action = "save", values = {} })
			local logged = table.concat(world.debugged, "\n", before + 1)
			helpers.assert_eq(logged:find("message received", 1, true), nil)
			helpers.assert_eq(#world.saved, 0)
		end)
	end)

	helpers.it("saves nothing when the session ends while its message is logged", function()
		with_editor(function(world)
			helpers.assert_true(world.open({}))
			local logger = package.loaded["core.logger.engine.logger"]
			local debug_line = logger.debug
			logger.debug = function(module, message, ...)
				debug_line(module, message, ...)
				if message:find("message received", 1, true) then world.editor.close() end
			end
			world.send({ action = "save", values = { first_name = "x" } })
			helpers.assert_eq(#world.saved, 0)
		end)
	end)

	helpers.it("shows a refused save without reporting the alert as failed", function()
		with_editor(function(world)
			helpers.assert_true(world.open({}))
			world.on_save = function() return false end
			world.send({ action = "save", values = {} })
			local errors = #world.errors
			world.deferred[#world.deferred].fn()
			helpers.assert_eq({ #world.alerts, #world.errors }, { 1, errors })
		end)
	end)

	helpers.it("logs under its own name", function()
		with_editor(function(world)
			local modules = {}
			package.loaded["core.logger.engine.logger"].info = function(module) modules[#modules + 1] = module end
			helpers.assert_true(world.open({}))
			helpers.assert_eq(modules, { "personal_info_editor" })
		end)
	end)

	helpers.it("points the page at no folder when the shared tree is unknown", function()
		with_editor(function(world)
			package.loaded["core.fs.engine.paths"].shared = function() return nil end
			package.loaded["hotstrings.ui.personal_info_editor"] = nil
			world.editor = require("hotstrings.ui.personal_info_editor")
			helpers.assert_true(world.open({}))
			helpers.assert_eq(world.options[1].assets_dir, "/")
		end)
	end)
end)
