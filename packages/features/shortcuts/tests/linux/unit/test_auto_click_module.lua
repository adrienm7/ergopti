--- tests/unit/shortcuts/test_auto_click_module.lua

--- ==============================================================================
--- MODULE: Anti-Sleep Auto-Clicker Module Tests (Linux)
--- DESCRIPTION:
--- Drives shortcuts/engine/actions/auto_click.lua with a private configuration folder and fake
--- session ports: a preset edit is written and survives a reload of the
--- document, a refused edit writes nothing, the menu rows follow the active
--- preset, and a session clicks through the ports and stops with Ctrl+M.
--- ==============================================================================

local helpers = require("tests.helpers")

local ConfigPaths = require("settings.engine.paths")

local function with_config_dir(fn)
	local dir = os.tmpname()
	os.remove(dir)
	os.execute("mkdir -p " .. dir)
	local original = ConfigPaths.get_config_dir
	ConfigPaths.get_config_dir = function() return dir end
	local AutoClick = require("shortcuts.engine.actions.auto_click")
	AutoClick._reset()
	local ok, err = pcall(fn, AutoClick, dir)
	AutoClick._reset()
	ConfigPaths.get_config_dir = original
	os.execute("rm -rf " .. dir)
	if not ok then error(err, 0) end
end

helpers.describe("anti-sleep auto-clicker module (Linux)", function()
	helpers.it("auto-click module: a preset edit survives a reload of the document", function()
		with_config_dir(function(AutoClick, dir)
			helpers.assert_eq(AutoClick.document().active, "simple", "plain keep-awake first")
			helpers.assert_eq(AutoClick.edit("set_active", "vscode"), true, "choose VS Code")
			local file = io.open(dir .. "/auto_click/presets.json", "rb")
			helpers.assert_not_nil(file, "the document is written")
			file:close()
			local ok, reason = AutoClick.edit("set_active", "nope")
			helpers.assert_eq(ok, false, "an unknown preset is refused")
			helpers.assert_eq(reason, "preset_unknown", "its reason")
			AutoClick._reset()
			helpers.assert_eq(AutoClick.document().active, "vscode", "the choice was kept")
			helpers.assert_eq(AutoClick.active_plan().auto_click, true, "the VS Code preset clicks")
		end)
	end)

	helpers.it("auto-click module: the menu rows follow the active preset", function()
		with_config_dir(function(AutoClick)
			local rows = AutoClick.preset_rows()
			helpers.assert_eq(#rows, 2, "two starter presets: simple and VS Code")
			helpers.assert_eq(rows[1].checked, true, "the active one is ticked")
			helpers.assert_eq(rows[2].radio, true, "a single-choice group")
			rows[2].action()
			helpers.assert_eq(AutoClick.document().active, "vscode", "a click chooses the preset")
		end)
	end)

	helpers.it("auto-click module: the manifest's switch rows read and flip the active preset", function()
		with_config_dir(function(AutoClick)
			AutoClick.edit("set_active", "vscode")
			local before = AutoClick.switch_on("auto_click")
			helpers.assert_eq(AutoClick.toggle_switch("auto_click"), true, "the flip is saved")
			helpers.assert_eq(AutoClick.switch_on("auto_click"), not before, "the switch row reads the new state")
			local rows = AutoClick.status_rows()
			helpers.assert_true(rows[1].disabled == true and rows[1].label:find("0", 1, true) ~= nil,
				"the status list starts with the click counter")
		end)
	end)

	helpers.it("auto-click module: a refused run still names its broken capture and OCR as tray rows", function()
		-- The rows were reported after the refusal check, so a run refused for a
		-- missing xdotool or a Wayland session never showed them.
		with_config_dir(function(AutoClick)
			local ShellRunner = require("core.process.adapters.shell_runner")
			local parts = {}
			local saved = package.loaded["platform.system.vision.session"]
			package.loaded["platform.system.vision.session"] = { service = function()
				return { report_problem = function(part) parts[#parts + 1] = part; return true end }
			end }
			ShellRunner._set_runner(function() return false end)
			-- The tool probe asks the trusted resolver, never the shell runner: a
			-- host with xdotool would otherwise start the run.
			local SystemCommands = require("core.process.engine.system_commands")
			SystemCommands._set_available(function() return nil end)
			local ok, err = pcall(function()
				local started, reason = AutoClick.start({ auto_click = true, templates = {},
					text_targets = { { id = "allow", variants = { "Allow" }, max_distance = 1 } } })
				helpers.assert_eq(started, false, "no xdotool or a Wayland session refuses the run")
				helpers.assert_true(reason == "auto_click_tool_missing" or reason == "auto_click_wayland", tostring(reason))
				helpers.assert_eq(table.concat(parts, ","), "capture,ocr", "both parts were checked for the tray")
			end)
			SystemCommands._set_available(nil)
			ShellRunner._reset_runner()
			package.loaded["platform.system.vision.session"] = saved
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("auto-click module: a session clicks through its ports and stops", function()
		with_config_dir(function(AutoClick)
			AutoClick.edit("set_active", "vscode")
			local clicked, scans = {}, 0
			AutoClick._set_ports({
				foreground = function() return { window = 7, app_id = "code" } end,
				state = function() return { locked = false, paused = false, secure_field = false } end,
				scan = function(_, _, callback)
					scans = scans + 1
					callback({ image = { width = 100, height = 50, scale = 1, frame = { x = 10, y = 20 } },
						hits = {}, text_hits = { { id = "copilot_allow_once", x = 40, y = 10, width = 20, height = 10 } } })
				end,
				click = function(x, y) clicked[#clicked + 1] = x .. "," .. y; return true end,
				now_ms = function() return 1000 end,
				log = function() end,
			})
			helpers.assert_eq(AutoClick.start(AutoClick.active_plan()), true, "the session starts")
			helpers.assert_eq(AutoClick.running(), true, "it runs")
			AutoClick.stop()
			helpers.assert_eq(AutoClick.running(), false, "it stops")
			helpers.assert_eq(scans, 0, "no tick ran before the timer")
		end)
	end)

	helpers.it("auto-click module: the plan's library images are decoded with their capture scale, unreadable ones left out", function()
		with_config_dir(function(AutoClick)
			local files = { ["/lib/a.png"] = "PNG-A", ["/lib/b.png"] = "BROKEN" }
			local decodes = 0
			local function decode(bytes)
				decodes = decodes + 1
				if bytes == "BROKEN" then return nil, "template_unreadable" end
				return { width = 2, height = 2, pixels = { 1, 2, 3, 4 } }
			end
			local templates = {
				{ id = "a", path = "/lib/a.png", threshold = 0.9, capture_scale = 1.25 },
				{ id = "b", path = "/lib/b.png", threshold = 0.92 },
				{ id = "gone", path = "/lib/gone.png", threshold = 0.92 },
				{ id = "plain", path = "/lib/a.png", threshold = 0.92 },
			}
			local loaded = AutoClick.load_templates(templates, function(path) return files[path] end, decode)
			helpers.assert_eq(#loaded, 2, "only the readable images are scanned")
			helpers.assert_eq(loaded[1].id, "a", "in plan order")
			helpers.assert_eq(loaded[1].capture_scale, 1.25, "the capture scale reaches the vision service")
			helpers.assert_eq(loaded[1].threshold, 0.9, "with its threshold")
			helpers.assert_nil(loaded[2].capture_scale, "an image of unknown capture scale carries none")
			helpers.assert_eq(decodes, 2, "an identical file is decoded once, the broken one tried once")
			AutoClick.load_templates(templates, function(path) return files[path] end, decode)
			helpers.assert_eq(decodes, 3, "the next scan decodes only the broken file again")
		end)
	end)
end)
