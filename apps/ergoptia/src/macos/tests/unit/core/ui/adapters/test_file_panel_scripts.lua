--- tests/unit/core/ui/adapters/test_file_panel_scripts.lua

--- ==============================================================================
--- MODULE: File Panel Scripts
--- DESCRIPTION:
--- What each panel asks AppKit for (title, folder, types, selection rules) and
--- what each answer means: a cancellation is nil, a broken panel raises.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.ui.adapters.file_panel", "core.logger.engine.logger", "core.ui._generated.window_titles", "hs" }

local function with_panel(body)
	helpers.with_fresh_modules(MODULES, function()
		local f = { answer = { true, "/tmp/x" }, scripts = {}, modal = 0 }
		package.loaded["core.logger.engine.logger"] = { run_modal = function(fn, script)
			f.modal = f.modal + 1
			return fn(script)
		end }
		package.loaded["core.ui._generated.window_titles"] = { compose = function(title) return "T " .. title end }
		local previous = rawget(_G, "hs")
		_G.hs = { osascript = { applescript = function(script)
			f.scripts[#f.scripts + 1] = script
			return f.answer[1], f.answer[2]
		end } }
		local saved_getenv = os.getenv
		os.getenv = function(name)
			if name == "HOME" then return "/Users/o\"neil" end
			return saved_getenv(name)
		end
		local ok, err = xpcall(function()
			f.panel = require("core.ui.adapters.file_panel")
			os.getenv = saved_getenv
			body(f)
		end, debug.traceback)
		os.getenv = saved_getenv
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

local function has(script, line)
	helpers.assert_contains(script, line .. "\n")
end

local COMMON = {
	'panel\'s setTitle:"T a \\"b\\""',
	'panel\'s setDirectoryURL:(current application\'s NSURL\'s fileURLWithPath:"/Users/o\\"neil")',
	"set response to panel's runModal()",
}

local function common(script)
	for _, line in ipairs(COMMON) do has(script, line) end
end

helpers.describe("file panels", function()
	helpers.it("opens one file of the kind's types", function()
		local kinds = { workflows = '"json"', png = '"png"', preset = '"json"', statistics = '"metrics-transfer"',
			images = '"png", "jpg", "jpeg", "gif", "bmp", "tif", "tiff", "webp", "heic"' }
		for kind, types in pairs(kinds) do
			with_panel(function(f)
				helpers.assert_eq(f.panel.choose_file('a "b"', kind), "/tmp/x")
				local script = f.scripts[1]
				common(script)
				has(script, "panel's setAllowedFileTypes:{" .. types .. "}")
				has(script, "set panel to current application's NSOpenPanel's openPanel()")
				has(script, "panel's setCanChooseFiles:true")
				has(script, "panel's setCanChooseDirectories:false")
				has(script, "panel's setAllowsMultipleSelection:false")
				has(script, "if response is not (current application's NSModalResponseOK) then return missing value")
				helpers.assert_eq(f.modal, 1)
			end)
		end
	end)

	helpers.it("refuses an unknown kind before any panel", function()
		with_panel(function(f)
			helpers.assert_eq(pcall(f.panel.choose_file, "t", "exe"), false)
			helpers.assert_eq(f.scripts, {})
		end)
	end)

	helpers.it("chooses a folder that the panel can create", function()
		with_panel(function(f)
			helpers.assert_eq(f.panel.choose_folder('a "b"'), "/tmp/x")
			local script = f.scripts[1]
			common(script)
			has(script, "panel's setCanChooseFiles:false")
			has(script, "panel's setCanChooseDirectories:true")
			has(script, "panel's setCanCreateDirectories:true")
			has(script, "panel's setAllowsMultipleSelection:false")
		end)
	end)

	helpers.it("saves under the proposed name", function()
		with_panel(function(f)
			helpers.assert_eq(f.panel.save_file('a "b"', 'n"m.json'), "/tmp/x")
			local script = f.scripts[1]
			common(script)
			has(script, "set panel to current application's NSSavePanel's savePanel()")
			has(script, 'panel\'s setNameFieldStringValue:"n\\"m.json"')
		end)
	end)
end)

helpers.describe("file panel answers", function()
	helpers.it("answers nil for a cancelled panel and raises for a broken one", function()
		with_panel(function(f)
			local calls = {
				function() return f.panel.choose_file("t", "png") end,
				function() return f.panel.choose_folder("t") end,
				function() return f.panel.save_file("t", "n") end,
			}
			for _, call in ipairs(calls) do
				for _, value in ipairs({ "", false, 3 }) do
					f.answer = { true, value or nil }
					helpers.assert_nil(call())
				end
				f.answer = { false, "/tmp/x" }
				helpers.assert_eq(pcall(call), false)
			end
		end)
	end)

	helpers.it("returns every file chosen, an empty list when cancelled", function()
		with_panel(function(f)
			f.answer = { true, { "/a", "/b" } }
			helpers.assert_eq(f.panel.choose_files('a "b"'), { "/a", "/b" })
			local script = f.scripts[1]
			common(script)
			has(script, "panel's setAllowsMultipleSelection:true")
			has(script, "panel's setCanChooseFiles:true")
			has(script, "if response is not (current application's NSModalResponseOK) then return {}")
			f.answer = { true, {} }
			helpers.assert_eq(f.panel.choose_files("t"), {})
			for _, answer in ipairs({ { false, {} }, { true, "text" }, { true } }) do
				f.answer = answer
				helpers.assert_eq(pcall(f.panel.choose_files, "t"), false)
			end
		end)
	end)
end)

return true
