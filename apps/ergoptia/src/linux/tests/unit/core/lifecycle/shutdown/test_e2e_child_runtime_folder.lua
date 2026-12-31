--- tests/unit/core/lifecycle/shutdown/test_e2e_child_runtime_folder.lua

--- ==============================================================================
--- MODULE: Runtime Folder Of The End-To-End Children
--- DESCRIPTION:
--- The end-to-end runner starts the real driver, which takes the lock of its
--- runtime folder. Every child gets a folder of its own.
---
--- ROOT CAUSE ENCODED:
--- The children took the lock of the host's session. The unit suite, which
--- verify-change runs beside them, or a driver in use then held it: the child
--- refused to start and a comment in a Linux source could not be pushed.
--- ==============================================================================

local helpers = require("tests.helpers")
local ChildCapture = require("tests.support.e2e.child_capture")
local uv = require("luv")

helpers.describe("Runtime folder of the end-to-end children", function()
	helpers.it("gives each child a private folder that ends with it (e2e-child-runtime)", function()
		local seen = {}
		for _ = 1, 2 do
			local output, status = ChildCapture.run('printf "%s\\n" "$XDG_RUNTIME_DIR"; stat -c %a "$XDG_RUNTIME_DIR"')
			helpers.assert_eq(status, 0)
			local folder, mode = output:match("^(/[^\n]+)\n(%d+)\n$")
			helpers.assert_eq(mode, "700", "only this user reads it")
			helpers.assert_eq(folder == os.getenv("XDG_RUNTIME_DIR"), false, "the session's folder is the host's")
			helpers.assert_eq(seen[folder], nil, "no other child shares it")
			helpers.assert_eq(uv.fs_stat(folder), nil, "nothing stays behind")
			seen[folder] = true
		end
	end)

	helpers.it("keeps the exit status of the child (e2e-child-runtime-status)", function()
		local _, status = ChildCapture.run("exit 23")
		helpers.assert_eq(status, 23)
	end)
end)
