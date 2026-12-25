--- tests/unit/ai/ui/menu/models/mutation_manager/test_mutation_models_manager_system_check_1.lua

--- ==============================================================================
--- MODULE: Models Manager System Check Behaviour
--- DESCRIPTION:
--- Behaviour of the models manager: system check. The doubles and shared
--- assertions live in tests/support/ai/models_mutation/.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.manager_fixture")
local Kit = require("tests.support.ai.models_mutation.manager_kit")

local eq, same, GIB, with, cancelled, has_error = Kit.eq, Kit.same, Kit.GIB, Kit.with, Kit.cancelled, Kit.has_error
local warnings, df, bytes = Kit.warnings, Kit.df, Kit.bytes





helpers.describe("models manager: system check ownership", function()
	helpers.it("refuses a caller without a complete requirement lifecycle", function()
		local bad = {
			false, "text", {}, { adopt = function() end }, { settle = function() end },
			{ adopt = "x", settle = function() end }, { adopt = function() end, settle = 1 },
		}
		for index, lifecycle in ipairs(bad) do
			with(function(f)
				local options = lifecycle and { _requirement_lifecycle = lifecycle } or {}
				eq(f.start(nil, nil, nil, options), false, "lifecycle " .. index)
				eq(Fixture.lines(f, "error"), { "Model system-check timer has no exact requirement lifecycle." })
				cancelled(f, "Unowned model system-check cancellation", nil)
				eq(#f.runs, 0)
			end)
		end
		with(function(f)
			eq(f.start(nil, nil, nil, false), false, "no options at all")
			cancelled(f, "Unowned model system-check cancellation", nil)
		end)
		with(function(f)
			eq(f.deps.shared_system_check("m", "MLX", nil, f.do_download, "not callable", nil), false)
			eq(f.labels, {})
		end)
	end)

	helpers.it("adopts its owner under a named child and refuses any other answer", function()
		for _, mode in ipairs({ false, "yes", "throw" }) do
			with(function(f)
				f.adopt_mode = mode
				eq(f.start(), false, tostring(mode))
				eq(Fixture.lines(f, "error"), { "Model system-check timer adoption was refused." })
				cancelled(f, "Unadopted model system-check cancellation", nil)
				eq(#f.runs, 0)
				eq(f.settles, 0)
			end)
		end
		with(function(f)
			eq(f.start(), true)
			eq(#f.adopts, 1)
			eq(f.adopts[1].label, "Model system-check timer")
			eq(type(f.adopts[1].pause_join), "function")
		end)
	end)

	helpers.it("settles the owner it cannot start when the caller is already stale", function()
		for index, case in ipairs({
			function(f) f.stale_at = 1 end,
			function(f) f.current_hook = function() return "truthy" end end,
			function(f) f.current_hook = function() error("freshness") end end,
		}) do
			with(function(f)
				case(f)
				eq(f.start(), false, index)
				cancelled(f, "Stale model system-check cancellation", nil)
				eq(f.settles, 1)
				same(f.settled_child, f.owner)
				eq(#f.runs, 0)
				eq(f.labels[1], "Model system-check freshness check")
			end)
		end
	end)
end)

helpers.describe("models manager: system check ownership", function()
	helpers.it("logs a refused settlement and retries it from a later pause", function()
		for _, mode in ipairs({ false, "yes", "throw" }) do
			with(function(f)
				f.stale_at, f.settle_mode = 1, mode
				eq(f.start(), false)
				eq(has_error(f, "Model system-check probe owner settlement"),
					"Model system-check probe owner settlement was refused.")
				eq(f.pause_join(), false, "the retained owner cannot join")
				f.settle_mode = true
				eq(f.pause_join(), true)
				eq(f.settles, 3)
				eq(f.pause_join(), true, "a settled owner joins without settling again")
				eq(f.settles, 3)
			end)
		end
		with(function(f)
			f.stale_at = 1
			f.start()
			eq(Fixture.lines(f, "error"), {})
			eq(f.pause_join(), true)
			eq(f.settles, 1)
		end)
	end)

	helpers.it("treats a caller without a freshness check as current", function()
		with(function(f)
			eq(f.start(nil, nil, nil, { _requirement_lifecycle = f.lifecycle }), true)
			eq(#f.runs, 2)
			eq(Fixture.label_count(f, "Model system-check freshness check"), 1)
		end)
	end)
end)

helpers.describe("models manager: system check probes", function()
	helpers.it("runs the memory and disk probes and waits for both", function()
		with(function(f)
			eq(f.start(), true)
			eq(#f.runs, 2)
			eq({ f.runs[1].executable, f.runs[1].args }, { "/usr/sbin/sysctl", { "-n", "hw.memsize" } })
			eq({ f.runs[2].executable, f.runs[2].args }, { "/bin/df", { "-g", "/" } })
			f.runs[1].on_done(true, tostring(GIB))
			eq(#f.timers, 0)
			f.runs[2].on_done(true, "h\nfs 1 2 50\n")
			eq(#f.timers, 1)
			eq(Fixture.lines(f, "warn"), {})
		end)
		with(function(f)
			f.start()
			f.runs[2].on_done(true, "h\nfs 1 2 50\n")
			eq(#f.timers, 0)
			f.runs[1].on_done(true, tostring(GIB))
			eq(#f.timers, 1)
		end)
	end)

	helpers.it("warns about a failed probe and reports it as unknown", function()
		with(function(f)
			f.start()
			f.finish_probes(nil, nil, false, false)
			eq(Fixture.lines(f, "warn"), { "Model system-check ram_bytes probe failed.",
				"Model system-check df_output probe failed." })
			f.settle_timer()
			f.fire()
			helpers.assert_true(f.dialogs[1][2]:find("RAMOK 6 0", 1, true) ~= nil)
			eq(f.dialogs[1][2]:find("DISK", 1, true), nil, "no disk line without a figure")
		end)
	end)

	helpers.it("stops the unfinished probe tasks when paused and only those", function()
		with(function(f)
			f.start()
			eq(f.pause_join(), false, "probes still running")
			eq({ f.runs[1].terminated, f.runs[2].terminated }, { 1, 1 })
			eq(f.settles, 0)
			f.finish_probes(nil, nil, false, false)
			eq(f.settles, 1)
			eq(#f.timers, 0)
		end)
		with(function(f)
			f.on_i18n = function(key)
				if key == "menu.llm.model_label" then f.during = { f.pause_join(), f.runs[1].terminated } end
			end
			f.start()
			f.finish_probes()
			eq(f.during, { false, 0 }, "finished probes are not terminated again")
		end)
	end)

	helpers.it("tolerates a probe handle it cannot terminate", function()
		for index, handle in ipairs({ "text", {}, { terminate = "x" }, { terminate = function() error("gone") end } }) do
			with(function(f)
				f.task_handle = function() return handle end
				eq(f.start(), true, index)
				eq(f.pause_join(), false, index)
			end)
		end
	end)
end)

helpers.describe("models manager: system check probes", function()
	helpers.it("logs a continuation that raises after the probes and settles", function()
		with(function(f)
			f.Manager.parse_df_available_gb = function() error("parser boom") end
			f.start()
			f.finish_probes()
			local line = has_error(f, "Model system-check continuation after probes raised: ")
			helpers.assert_true(line:find("parser boom", 1, true) ~= nil)
			cancelled(f, "System-check probe continuation failure", nil)
			eq(f.settles, 1)
			eq(#f.timers, 0)
		end)
	end)

	helpers.it("logs a message preparation that raises and arms nothing", function()
		with(function(f)
			f.on_i18n = function(key) if key == "menu.llm.req_ram_ok" then error("i18n boom") end end
			f.start()
			f.finish_probes()
			local line = has_error(f, "Model system-check preparation raised: ")
			helpers.assert_true(line:find("i18n boom", 1, true) ~= nil)
			cancelled(f, "System-check preparation failure", nil)
			eq(f.settles, 1)
			eq(#f.timers, 0)
		end)
	end)
end)

helpers.describe("models manager: system check verdicts", function()
	helpers.it("states the RAM as low only below the requirement", function()
		local function message(ram) return warnings(nil, nil, ram, df(100)).message end
		eq(message(bytes(5)), "MODEL big:8b\n\nRAMLOW 6 5\nDISKOK 2.6 100")
		eq(message(bytes(6)), "MODEL big:8b\n\nRAMOK 6 6\nDISKOK 2.6 100")
		eq(message(string.format("%.0f", 5 * GIB + 1)), "MODEL big:8b\n\nRAMOK 6 6\nDISKOK 2.6 100")
		eq(message("0"), "MODEL big:8b\n\nRAMOK 6 0\nDISKOK 2.6 100")
		eq(message("garbage"), "MODEL big:8b\n\nRAMOK 6 0\nDISKOK 2.6 100")
		eq(message(bytes(1)), "MODEL big:8b\n\nRAMLOW 6 1\nDISKOK 2.6 100")
	end)

	helpers.it("takes the MLX figures when the engine names MLX", function()
		eq(warnings(nil, "Apple MLX server", bytes(6), df(100)).message, "MODEL big:8b\n\nRAMLOW 7 6\nDISKOK 4.0 100")
	end)

	helpers.it("estimates the download as 40 percent of the RAM when unknown, rounded up", function()
		local catalogue = { { families = { { models = {
			{ name = "nodl", hardware_requirements = { ollama = { ram_gb = 10 } } },
			{ name = "exact", hardware_requirements = { ollama = { ram_gb = 7, download_gb = 2.01 } } } } } } } }
		local function message(model) return warnings(model, nil, bytes(16), df(100), catalogue).message end
		eq(message("nodl"), "MODEL nodl\n\nRAMOK 10 16\nDISKOK 4.0 100")
		eq(message("exact"), "MODEL exact\n\nRAMOK 7 16\nDISKOK 2.1 100")
		eq(message("unknown"), "MODEL unknown\n\nRAMOK 8 16\nDISKOK 3.2 100")
	end)

	helpers.it("grades the disk space left after the download", function()
		local catalogue = { { families = { { models = {
			{ name = "m", hardware_requirements = { ollama = { ram_gb = 1, download_gb = 3 } } } } } } } }
		local function at(gb) return warnings("m", nil, bytes(16), df(gb), catalogue).message end
		eq(at(1), "MODEL m\n\nRAMOK 1 16\nDISKNO 3.0 1")
		eq(at(4), "MODEL m\n\nRAMOK 1 16\nDISKNO 3.0 4")
		eq(at(5), "MODEL m\n\nRAMOK 1 16\n⚠️ DISKTIGHT 3.0 5")
		eq(at(17), "MODEL m\n\nRAMOK 1 16\n⚠️ DISKTIGHT 3.0 17")
		eq(at(18), "MODEL m\n\nRAMOK 1 16\nDISKOK 3.0 18")
		eq(at(0), "MODEL m\n\nRAMOK 1 16")
	end)

	helpers.it("shows a critical alert and cancels for an insufficient disk", function()
		local out = warnings(nil, nil, bytes(16), df(2))
		local call = out.call
		eq(call.n, 5)
		eq(call[1], "menu.llm.download_failed")
		eq(call[2], "MODEL big:8b\n\nRAMOK 6 16\nDISKNO 2.6 2")
		eq(call[3], "common.close")
		eq(call[4], nil)
		eq(call[5], "critical")
		eq(#out.f.dialogs, 1)
		eq(out.f.downloads, 0)
		cancelled(out.f, "System-check cancellation", "disk_insufficient")
		eq(out.f.settles, 1)
	end)

	helpers.it("asks before downloading, with the repository named", function()
		with(function(f)
			f.run_check(nil, nil, "org/repo", bytes(16), df(100))
			local call = f.dialogs[1]
			local rule = string.rep("─", 25)
			eq(call.n, 5)
			eq(call[1], "HEADER Ollama")
			eq(call[2], rule .. "\nMODEL big:8b\n\nRAMOK 6 16\nDISKOK 2.6 100\n" .. rule
				.. "\n\nmenu.llm.not_installed_body\n ➜ org/repo\n\nmenu.llm.launch_download_prompt")
			eq(call[3], "menu.llm.btn_download")
			eq(call[4], "common.cancel")
			eq(call[5], "informational")
		end)
	end)
end)

helpers.describe("models manager: system check verdicts", function()
	helpers.it("warns in the dialog style and omits an empty repository line", function()
		for _, repo in ipairs({ "", false }) do
			with(function(f)
				f.run_check(nil, nil, repo or nil, bytes(16), df(10))
				local rule = string.rep("─", 25)
				eq(f.dialogs[1][2], rule .. "\nMODEL big:8b\n\nRAMOK 6 16\n⚠️ DISKTIGHT 2.6 10\n" .. rule
					.. "\n\nmenu.llm.not_installed_body\n\nmenu.llm.launch_download_prompt")
				eq(f.dialogs[1][5], "warning")
			end)
		end
	end)

	helpers.it("downloads on consent after clearing a previous abort", function()
		with(function(f)
			local cleared = 0
			f.deps.clear_download_abort = function() cleared = cleared + 1; return true end
			f.run_check()
			eq(cleared, 1)
			eq(f.downloads, 1)
			eq(#f.cancels, 0)
			eq(Fixture.label_count(f, "Download-abort reset"), 1)
			eq(Fixture.label_count(f, "Approved model download"), 1)
			eq(Fixture.lines(f, "error"), {})
			eq(f.settles, 1)
		end)
		with(function(f)
			f.deps.clear_download_abort = nil
			f.run_check()
			eq(f.downloads, 1)
		end)
	end)

	helpers.it("downloads nothing when the abort cannot be cleared", function()
		for index, clear in ipairs({ function() return false end, function() return "yes" end,
			function() error("clear") end }) do
			with(function(f)
				f.deps.clear_download_abort = clear
				f.run_check()
				eq(f.downloads, 0, index)
				eq(has_error(f, "Download refused"), "Download refused because its prior abort state could not be reset.")
				cancelled(f, "Download reset failure", nil)
				eq(f.settles, 1)
			end)
		end
	end)

	helpers.it("cancels a download that does not accept", function()
		for index, hook in ipairs({ function() return false end, function() return "yes" end,
			function() error("dispatch") end }) do
			with(function(f)
				f.download_hook = hook
				f.run_check()
				eq(f.downloads, 1, index)
				cancelled(f, "Model download dispatch failure", nil)
				eq(f.settles, 1)
			end)
		end
	end)

	helpers.it("reports a declined download with its reason", function()
		for _, choice in ipairs({ "common.cancel", false }) do
			with(function(f)
				f.choice = choice or nil
				f.run_check()
				eq(f.downloads, 0)
				cancelled(f, "Download prompt cancellation", "download_declined")
			end)
		end
		with(function(f)
			f.on_dialog = function() error("menu.llm.btn_download", 0) end
			f.run_check()
			eq(f.downloads, 0, "a failed dialog is no consent, whatever it raised")
			cancelled(f, "Download prompt cancellation", "download_declined")
		end)
	end)
end)

helpers.describe("models manager: system check verdicts", function()
	helpers.it("logs a continuation that raises and cancels it", function()
		with(function(f)
			f.on_i18n = function(key) if key == "menu.llm.not_installed_body" then error("body boom") end end
			f.run_check()
			local line = has_error(f, "Model system-check continuation raised: ")
			helpers.assert_true(line:find("body boom", 1, true) ~= nil)
			cancelled(f, "System-check continuation failure", nil)
			eq(f.settles, 1)
			eq(#f.dialogs, 0)
		end)
	end)

	helpers.it("brings Hammerspoon forward by its application, else by hs.focus", function()
		with(function(f)
			local activations = {}
			f.app = { activate = function(app, all) activations[#activations + 1] = { app, all } end }
			f.run_check()
			eq(f.app_calls, 1)
			eq(#activations, 1)
			same(activations[1][1], f.app)
			eq(activations[1][2], true)
			eq(f.focus, 0)
		end)
		for index, app in ipairs({ false, {}, { activate = "no" } }) do
			with(function(f)
				f.app = app or nil
				f.run_check()
				eq(f.focus, 1, index)
				eq(#f.dialogs, 1)
			end)
		end
	end)

	helpers.it("survives a raising activation or focus", function()
		with(function(f)
			f.app = { activate = function() error("activate") end }
			f.run_check()
			eq(f.downloads, 1)
		end)
		with(function(f)
			f.on_focus = function() error("focus") end
			f.run_check()
			eq(f.downloads, 1)
		end)
	end)

	helpers.it("logs an application lookup that raises and shows no dialog", function()
		with(function(f)
			f.on_app = function() error("lookup boom") end
			f.run_check()
			local line = has_error(f, "Model system-check application lookup raised: ")
			helpers.assert_true(line:find("lookup boom", 1, true) ~= nil)
			cancelled(f, "System-check application lookup failure", nil)
			eq(f.focus, 0)
			eq(#f.dialogs, 0)
			eq(f.settles, 1)
		end)
	end)
end)
