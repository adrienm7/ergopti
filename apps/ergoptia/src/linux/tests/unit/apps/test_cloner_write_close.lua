--- tests/unit/apps/test_cloner_write_close.lua

--- ==============================================================================
--- MODULE: App Cloner Write On A Full Disk
--- DESCRIPTION:
--- A short text stays in the stream buffer until the file is closed, so a full
--- disk refuses the close and not the write: the clone must fail there too.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("apps.cloner_core")
local quote = require("core.text.engine.utils_core").shell_quote
local ClonePlan = require("tests.unit.apps.clone_plan")

local with_plan, exists = ClonePlan.with_plan, ClonePlan.exists

--- Links a path to /dev/full, which refuses every byte that reaches it.
local function fill(path)
	assert(os.execute("mkdir -p " .. quote(path:match("^(.*)/"))))
	assert(os.execute("ln -s /dev/full " .. quote(path)))
end

helpers.describe("App Cloner on a full disk (cloner-close-result)", function()
	helpers.it("reports a launcher whose close is refused and removes the clone", function()
		with_plan(function(plan, root)
			fill(plan.launcher_path)
			helpers.assert_eq({ Core.write(plan) }, { false, "cannot write the launcher: No space left on device" })
			helpers.assert_eq({ exists(root), exists(plan.desktop_path) }, { false, false })
		end)
	end)

	helpers.it("reports a desktop entry whose close is refused and removes the clone", function()
		with_plan(function(plan, root)
			fill(plan.desktop_path)
			helpers.assert_eq({ Core.write(plan) }, { false, "cannot write the desktop entry: No space left on device" })
			helpers.assert_eq({ exists(root), exists(plan.desktop_path) }, { false, false })
		end)
	end)
end)
