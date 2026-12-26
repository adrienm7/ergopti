--- tests/unit/hotstrings/ui/test_personal_info_editor_release.lua

--- ==============================================================================
--- MODULE: Personal Information Editor Release Tests
--- DESCRIPTION:
--- Native callbacks that arrive out of turn: closes made while the window is
--- built, deleted or released, and the callbacks of a window already replaced.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_editor = require("tests.support.hotstrings.personal_info_fixture").with_editor





-- ===============================
-- ===============================
-- ======= 1/ Out Of Turn ========
-- ===============================
-- ===============================

helpers.describe("personal information editor: closes out of turn", function()
	helpers.it("cancels a window closed by the host while it is built, and deletes it", function()
		with_editor(function(world)
			local nested, reopened
			local builder = package.loaded["core.ui.ui.builder"]
			local show = builder.show_webview
			builder.show_webview = function(options)
				builder.show_webview = show
				reopened = world.open({})
				local view = show(options)
				nested = world.editor.close()
				return view
			end
			helpers.assert_eq(world.open({}), false)
			helpers.assert_eq({ nested, reopened }, { false, false })
			helpers.assert_eq({ world.views[1].deletes, world.releases }, { 1, 1 })
			helpers.assert_contains(table.concat(world.debugged, "\n"), "cancelled before publication")
		end)
	end)

	helpers.it("deletes what a failing factory had already created", function()
		with_editor(function(world)
			local builder = package.loaded["core.ui.ui.builder"]
			local show = builder.show_webview
			builder.show_webview = function(options)
				show(options)
				error("after creation")
			end
			helpers.assert_eq(world.open({}), false)
			helpers.assert_eq({ world.views[1].deletes, world.releases }, { 1, 1 })
		end)
	end)

	helpers.it("releases the bridge once, on a user close as on its own", function()
		with_editor(function(world)
			world.open({})
			helpers.assert_eq(world.options[1].on_webview_created(world.views[1]), true)
			world.options[1].on_close()
			helpers.assert_eq(world.releases, 1)
			helpers.assert_eq(world.editor.close(), true)
			helpers.assert_eq(world.releases, 1)
			world.open({})
			world.editor.close()
			helpers.assert_eq({ world.releases, world.views[2].deletes }, { 2, 1 })
		end)
	end)

	helpers.it("refuses a second close or an opening while it closes", function()
		with_editor(function(world)
			world.open({})
			local seen = {}
			world.views[1].delete = function()
				world.options[1].on_close()
				seen = { world.editor.close(), world.open({}) }
			end
			helpers.assert_eq(world.editor.close(), true)
			helpers.assert_eq(seen, { false, false })
			helpers.assert_eq({ #world.views, world.releases }, { 1, 1 })
		end)
	end)
end)

helpers.describe("personal information editor: closes out of turn (2)", function()
	helpers.it("keeps a window whose delete reports the close and then fails", function()
		with_editor(function(world)
			world.open({})
			world.views[1].delete = function()
				world.options[1].on_close()
				error("refused")
			end
			helpers.assert_eq(world.editor.close(), false)
			helpers.assert_eq(world.open({}), false, "the window is still there")
			helpers.assert_eq(#world.views, 1)
		end)
	end)

	helpers.it("ignores the late callbacks of a window already replaced, saying so once", function()
		with_editor(function(world)
			world.open({})
			world.editor.close()
			world.open({})
			world.options[1].on_close()
			world.send({ action = "cancel" }, 1)
			world.send({ action = "cancel" }, 1)
			helpers.assert_eq(world.views[2].deletes, 0)
			local discarded = 0
			for _, line in ipairs(world.debugged) do
				if line:find("Discarding", 1, true) then
					discarded = discarded + 1
					helpers.assert_contains(line, "session=1")
				end
			end
			helpers.assert_eq(discarded, 1)
		end)
	end)

	helpers.it("fills no page of a window whose close was refused", function()
		with_editor(function(world)
			helpers.provide_timings()
			world.open({})
			world.options[1].on_navigation("didFinishNavigation")
			world.refuse_delete = true
			world.editor.close()
			world.deferred[1].fn()
			helpers.assert_eq(#world.views[1].scripts, 0)
		end)
	end)

	helpers.it("reports a missing receiver once per save", function()
		with_editor(function(world)
			world.editor.open({}, nil)
			world.send({ action = "save", values = {} })
			helpers.assert_eq({ #world.deferred, #world.errors }, { 1, 1 })
		end)
	end)

	helpers.it("focuses the open form without keeping it above other applications", function()
		with_editor(function(world)
			world.open({})
			world.open({})
			helpers.assert_eq(world.raised, false)
		end)
	end)
end)
