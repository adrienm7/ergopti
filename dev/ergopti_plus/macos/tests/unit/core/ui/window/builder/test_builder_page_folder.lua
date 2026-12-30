--- tests/unit/core/ui/window/builder/test_builder_page_folder.lua

--- ==============================================================================
--- MODULE: Webview Page Folder
--- DESCRIPTION:
--- One page file can be asked for from two folders: the folder given is where its
--- scripts are read, so each request gets its own page, never the other's.
--- ==============================================================================

local helpers = require("tests.helpers")

local FILES = {
	["/App/x/page.html"] = '<head></head><script src="a.js"></script>',
	["/App/a.js"] = "outer()",
	["/App/x/a.js"] = "inner()",
}

helpers.describe("page assembly folder", function()
	helpers.it("reads the scripts of the folder asked for, whatever page was built before", function()
		helpers.with_fresh_modules({ "core.ui.ui.builder" }, function()
			local Builder = require("core.ui.ui.builder")
			local real_open = io.open
			io.open = function(path, ...)
				local content = FILES[path]
				if not content then return real_open(path, ...) end
				return { read = function() return content end, close = function() return true end }
			end
			local ok, outer, inner = pcall(function()
				return Builder.build_injected_html("/App/", "x/page.html"), Builder.build_injected_html("/App/x/", "page.html")
			end)
			io.open = real_open
			helpers.assert_true(ok, tostring(outer))
			helpers.assert_contains(outer, "<script>outer()</script>")
			helpers.assert_contains(inner, "<script>inner()</script>")
		end)
	end)
end)

return true
