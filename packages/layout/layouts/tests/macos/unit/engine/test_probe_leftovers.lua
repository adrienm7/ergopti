--- tests/unit/layouts/engine/test_probe_leftovers.lua

--- ==============================================================================
--- MODULE: Probe Leftovers Cleanup Tests
--- DESCRIPTION:
--- The input-source field probe left « EPProbeKeep6125 » and « EPProbe50466a »
--- in the input menu across a reboot. The driver's start removes every EPProbe*
--- layout file and bundle, the probe's after-logout marker and the enabled-list
--- entries, touches nothing else, and edits the list only when it found one.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The application's names and folders come from the products manifest (the
-- generated app_dirs and repo_paths), so a rename needs no edit here.
local AppDirs = require("core.fs._generated.app_dirs")
local STEM = require("core.text._generated.repo_paths").products["app.file_stem"]
local SLUG = require("core.text._generated.repo_paths").products["app.slug"]

--- Fills a test text's {LOGS}, {CACHE}, {SUPPORT}, {CONFIG} (the macOS
--- folders), {STEM} and {SLUG} with the application's names.
--- @param text string
--- @return string
local function named(text)
	local values = {
		LOGS = AppDirs.macos.relative, CACHE = AppDirs.macos.cache_relative,
		SUPPORT = AppDirs.macos.support_relative, CONFIG = AppDirs.config.macos_relative,
		STEM = STEM, SLUG = SLUG,
	}
	return (text:gsub("{(%u+)}", values))
end

local DIR = "/home/u/Library/Keyboard Layouts"
local MARKER = named("/home/u/{CACHE}/tis-probe/keep.plist")

--- Loads the module over an in-memory folder.
--- @param paths table Path → "file" | "directory" | "link".
--- @return table Leftovers, table state
local function load(paths)
	package.loaded["layouts.engine.probe_leftovers"] = nil
	local state = { paths = paths, removed = {}, edits = {}, logs = {} }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "info", "start", "success", "error" }) do
		logger[level] = function(_, message, ...)
			state.logs[#state.logs + 1] = level .. ": " .. string.format(message, ...)
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	local Leftovers = helpers.load_with_stubs("layouts.engine.probe_leftovers")
	Leftovers.init({
		layouts_dir = DIR,
		marker_path = MARKER,
		list_dir = function(dir)
			if state.paths[dir] ~= "directory" then return {}, false, "absent" end
			local names = {}
			for path in pairs(state.paths) do
				local parent, name = path:match("^(.*)/([^/]+)$")
				if parent == dir then names[#names + 1] = name end
			end
			table.sort(names)
			return names, true, nil
		end,
		kind = function(path) return state.paths[path] end,
		remove = function(path)
			if state.remove_fails == path then return false, "Operation not permitted" end
			for other in pairs(state.paths) do
				if other:sub(1, #path + 1) == path .. "/" then return false, "directory not empty" end
			end
			state.paths[path] = nil
			state.removed[#state.removed + 1] = path
			return true
		end,
		disable_prefix = function(prefix, _label, on_done)
			state.edits[#state.edits + 1] = prefix
			on_done(state.edit_fails ~= true, "OK", state.edit_fails and "process_failed" or nil)
			return true
		end,
	})
	return Leftovers, state
end

helpers.describe("probe leftovers cleanup", function()
	helpers.it("removes the probe's layouts, bundles, marker and list entries, nothing else", function()
		local Leftovers, state = load({
			[DIR] = "directory",
			[DIR .. "/EPProbeKeep6125.keylayout"] = "file",
			[DIR .. "/EPProbe50466a.bundle"] = "directory",
			[DIR .. "/EPProbe50466a.bundle/Contents"] = "directory",
			[DIR .. "/EPProbe50466a.bundle/Contents/Info.plist"] = "file",
			[DIR .. "/EPProbeLink.keylayout"] = "link",
			[DIR .. "/Ergopti_v2_2_2.bundle"] = "directory",
			[DIR .. "/EPProbeNotes.txt"] = "file",
			[MARKER] = "file",
		})
		local result
		Leftovers.run(function(ok, removed, err) result = { ok = ok, removed = removed, err = err } end)
		helpers.assert_eq(result.ok, true)
		helpers.assert_eq(result.err, nil)
		helpers.assert_eq(table.concat(result.removed, ","),
			"EPProbe50466a.bundle,EPProbeKeep6125.keylayout,EPProbeLink.keylayout")
		helpers.assert_eq(state.paths[DIR .. "/EPProbe50466a.bundle"], nil)
		helpers.assert_eq(state.paths[DIR .. "/EPProbeKeep6125.keylayout"], nil)
		helpers.assert_eq(state.paths[MARKER], nil)
		helpers.assert_eq(state.paths[DIR .. "/Ergopti_v2_2_2.bundle"], "directory")
		helpers.assert_eq(state.paths[DIR .. "/EPProbeNotes.txt"], "file")
		helpers.assert_eq(table.concat(state.edits, ","), "EPProbe")
	end)

	helpers.it("edits nothing on an ordinary start", function()
		local Leftovers, state = load({ [DIR] = "directory", [DIR .. "/Ergopti_v2_2_2.bundle"] = "directory" })
		local result
		Leftovers.run(function(ok, removed) result = { ok = ok, removed = removed } end)
		helpers.assert_eq(result.ok, true)
		helpers.assert_eq(#result.removed, 0)
		helpers.assert_eq(#state.edits, 0)
		helpers.assert_eq(#state.removed, 0)
	end)

	-- Field report 2026-12-20: the leftovers were still there and the log could
	-- not tell whether the cleanup had run or which folder it had read.
	helpers.it("names the folder it read and what it found on a run that removes nothing", function()
		local Leftovers, state = load({ [DIR] = "directory", [DIR .. "/Ergopti_v2_2_2.bundle"] = "directory" })
		Leftovers.run(function() end)
		helpers.assert_eq(table.concat(state.logs, "\n"),
			"start: Looking for input-source probe leftovers in '" .. DIR .. "'.\n"
			.. "success: No input-source probe leftover in '" .. DIR .. "' (1 entries listed).")
	end)

	helpers.it("names the missing folder", function()
		local Leftovers, state = load({})
		Leftovers.run(function() end)
		helpers.assert_eq(table.concat(state.logs, "\n"),
			"start: Looking for input-source probe leftovers in '" .. DIR .. "'.\n"
			.. "success: No input-source probe leftover: there is no keyboard layouts folder at '" .. DIR .. "'.")
	end)

	helpers.it("announces each leftover before removing it and logs a failed removal as an error", function()
		local Leftovers, state = load({
			[DIR] = "directory",
			[DIR .. "/EPProbe50466b.bundle"] = "directory",
			[DIR .. "/EPProbe50466e.bundle"] = "directory",
		})
		state.remove_fails = DIR .. "/EPProbe50466b.bundle"
		local result
		Leftovers.run(function(ok, removed, err) result = { ok = ok, removed = removed, err = err } end)
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(result.err, "Operation not permitted")
		helpers.assert_eq(#state.edits, 0)
		helpers.assert_eq(state.logs[1], "start: Looking for input-source probe leftovers in '" .. DIR .. "'.")
		helpers.assert_eq(state.logs[2], "info: Removing the input-source probe leftovers from '" .. DIR
			.. "': EPProbe50466b.bundle, EPProbe50466e.bundle.")
		helpers.assert_eq(state.logs[3],
			"error: The probe layout 'EPProbe50466b.bundle' could not be removed: Operation not permitted.")
	end)

	helpers.it("treats a missing layouts folder as nothing to remove", function()
		local Leftovers, state = load({})
		local result
		Leftovers.run(function(ok) result = ok end)
		helpers.assert_eq(result, true)
		helpers.assert_eq(#state.edits, 0)
	end)

	helpers.it("still clears the list entries when only the marker is left", function()
		local Leftovers, state = load({ [DIR] = "directory", [MARKER] = "file" })
		Leftovers.run(function() end)
		helpers.assert_eq(table.concat(state.edits, ","), "EPProbe")
		helpers.assert_eq(state.paths[MARKER], nil)
	end)

	helpers.it("reports a failed list edit", function()
		local Leftovers, state = load({ [DIR] = "directory", [DIR .. "/EPProbe1.keylayout"] = "file" })
		state.edit_fails = true
		local result
		Leftovers.run(function(ok, _, err) result = { ok = ok, err = err } end)
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(result.err, "process_failed")
	end)

	helpers.it("refuses a second init and a run before init", function()
		local Leftovers = load({})
		helpers.assert_contains(tostring(helpers.assert_throws(function() Leftovers.init({}) end)), "called twice")
		Leftovers._reset()
		helpers.assert_contains(tostring(helpers.assert_throws(function() Leftovers.run() end)), "before init()")
	end)
end)

--- Runs the enabled-list editor of input_sources.lua against a fake `defaults`.
--- @param mode string Script mode.
--- @param target string Script target.
--- @param names table KeyboardLayout Names listed before the edit.
--- @return string output, table names_after
local function run_enabled_list_script(mode, target, names)
	local source = assert(helpers.read_driver_source("local ENABLED_LIST_SCRIPT = [["), "input sources owner not found")
	local script = assert(source:match("local ENABLED_LIST_SCRIPT = %[%[\n(.-)\n%]%]"), "script not found")
	local root = os.tmpname()
	os.remove(root)
	assert(os.execute("mkdir -p '" .. root .. "/bin'"))
	local function write(path, text)
		local file = assert(io.open(path, "w"))
		file:write(text)
		file:close()
	end
	-- The script names defaults by its absolute path, so the fake is swapped in
	-- by that path: a PATH entry must not reach it (field report 2026-12-20).
	local production = 'DEFAULTS      = "/usr/bin/defaults"'
	assert(script:find(production, 1, true), "the editor names /usr/bin/defaults")
	local start = script:find(production, 1, true)
	script = script:sub(1, start - 1) .. 'DEFAULTS      = "' .. root .. '/bin/defaults"' .. script:sub(start + #production)
	write(root .. "/edit.py", script)
	write(root .. "/bin/defaults", "#!/bin/sh\nif [ \"$1\" = export ]; then cat '" .. root
		.. "/store.plist'; else cp \"$3\" '" .. root .. "/store.plist'; fi\n")
	assert(os.execute("chmod +x '" .. root .. "/bin/defaults'"))
	write(root .. "/seed.py", "import plistlib, sys\nplistlib.dump({'AppleEnabledInputSources': [{'InputSourceKind': "
		.. "'Keyboard Layout', 'KeyboardLayout ID': 1, 'KeyboardLayout Name': n} for n in sys.argv[2:]]}, "
		.. "open(sys.argv[1], 'wb'))\n")
	local quoted = {}
	for _, name in ipairs(names) do quoted[#quoted + 1] = "'" .. name .. "'" end
	assert(os.execute("python3 '" .. root .. "/seed.py' '" .. root .. "/store.plist' " .. table.concat(quoted, " ")))
	local handle = assert(io.popen("python3 '" .. root .. "/edit.py' '"
		.. mode .. "' '" .. target .. "' 10"))
	local output = handle:read("a"):gsub("%s+$", "")
	handle:close()
	local listed = assert(io.popen("python3 -c \"import plistlib, sys; print('\\n'.join(s['KeyboardLayout Name'] "
		.. "for s in plistlib.load(open(sys.argv[1], 'rb'))['AppleEnabledInputSources']))\" '"
		.. root .. "/store.plist'"))
	local after = {}
	for line in listed:read("a"):gmatch("[^\n]+") do after[#after + 1] = line end
	listed:close()
	os.execute("rm -rf '" .. root .. "'")
	return output, after
end

helpers.describe("enabled-list prefix removal", function()
	if not os.execute("command -v python3 >/dev/null 2>&1") then return end

	helpers.it("removes every entry whose name starts with the prefix", function()
		local output, after = run_enabled_list_script("disable_prefix", "EPProbe",
			{ "French", "EPProbeKeep6125", "Ergopti_v2_2_2", "EPProbe50466a" })
		helpers.assert_eq(output, "OK")
		helpers.assert_eq(table.concat(after, ","), "French,Ergopti_v2_2_2")
	end)

	-- The maintainer's PATH can hold a replacement named defaults; the editor
	-- must still run /usr/bin/defaults and never the PATH entry.
	helpers.it("runs defaults by its absolute path, never through PATH", function()
		local source = assert(helpers.read_driver_source("local ENABLED_LIST_SCRIPT = [["), "input sources owner not found")
		local script = assert(source:match("local ENABLED_LIST_SCRIPT = %[%[\n(.-)\n%]%]"), "script not found")
		helpers.assert_true(script:find('DEFAULTS      = "/usr/bin/defaults"', 1, true) ~= nil, "defaults is absolute")
		helpers.assert_eq(script:find('["defaults"', 1, true), nil, "no argv names defaults bare")
		helpers.assert_eq(select(2, script:gsub("run_child%(%[DEFAULTS,", "")), 2, "export and import use the constant")
	end)

	helpers.it("answers ABSENT and keeps the list when none matches", function()
		local output, after = run_enabled_list_script("disable_prefix", "EPProbe", { "French" })
		helpers.assert_eq(output, "ABSENT")
		helpers.assert_eq(table.concat(after, ","), "French")
	end)
end)
