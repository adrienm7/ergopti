--- tests/unit/ai/ui/menu/backend/test_panel_rows.lua

--- ==============================================================================
--- MODULE: Backend Panel Rows And Selections
--- DESCRIPTION:
--- Drives the real backend panel and pins what each row shows (label, check,
--- disabled, action), the Apple Silicon detection behind the MLX row, and the
--- exact ordered effects of every successful selection.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.menu.backend_panel_world")

local ROW = World.ROW
local MLX = "MLX 🚀 — menu.llm.backend_mlx_suffix"
local OLLAMA = "Ollama 🦙 — menu.llm.backend_ollama_suffix"
local API = "API 🌐 — menu.llm.backend_api_suffix"
local MISSING = " (menu.llm.backend_runtime_missing)"





-- ===================================
-- ===================================
-- ======= 1/ Row Presentation =======
-- ===================================
-- ===================================

helpers.describe("backend panel rows", function()
	helpers.it("labels, ticks and titles the selected backend", function()
		local titles = { mlx = "MLX 🚀", ollama = "Ollama 🦙", api = "API 🌐" }
		for selected, title in pairs(titles) do
			World.run({ backend = selected }, function(world)
				local rows = world.build()
				helpers.assert_eq(#rows, 3)
				helpers.assert_eq(rows[1].label, MLX)
				helpers.assert_eq(rows[2].label, OLLAMA)
				helpers.assert_eq(rows[3].label, API)
				for name, index in pairs(ROW) do
					helpers.assert_eq(rows[index].checked, name == selected)
					helpers.assert_true(rows[index].disabled == nil)
					helpers.assert_type(rows[index].action, "function")
				end
				helpers.assert_eq(world.title, title)
				helpers.assert_eq(world.menu.menu_id, "llm_backend")
				helpers.assert_true(world.menu == world.renders[1], "the rendered menu is returned")
				helpers.assert_eq(world.journal, {}, "building a menu has no effect on any port")
			end)
		end
	end)

	helpers.it("flags a runtime that is not installed, on its own row only", function()
		World.run({ backend = "api", mlx_installed = false }, function(world)
			local rows = world.build()
			helpers.assert_eq(rows[1].label, MLX .. MISSING)
			helpers.assert_eq(rows[2].label, OLLAMA)
		end)
		World.run({ backend = "api", ollama_installed = false }, function(world)
			local rows = world.build()
			helpers.assert_eq(rows[1].label, MLX)
			helpers.assert_eq(rows[2].label, OLLAMA .. MISSING)
			helpers.assert_eq(rows[3].label, API)
		end)
	end)

	helpers.it("disables MLX alone on a Mac without Apple Silicon", function()
		World.run({ backend = "api", arch = "x86_64", mlx_installed = false }, function(world)
			local rows = world.build()
			helpers.assert_eq(rows[1].label, MLX .. " (menu.llm.backend_mlx_unsupported)")
			helpers.assert_eq(rows[1].disabled, true)
			helpers.assert_true(rows[2].disabled == nil)
			helpers.assert_true(rows[3].disabled == nil)
		end)
	end)

	helpers.it("disables every row and publishes no selection while paused", function()
		local collect = {}
		World.run({ backend = "mlx", paused = true,
			context = function(ctx) ctx.collect = collect end }, function(world)
			local rows = world.build()
			for _, index in pairs(ROW) do
				helpers.assert_eq(rows[index].disabled, true)
				helpers.assert_true(rows[index].action == nil)
			end
			helpers.assert_eq(rows[1].checked, true)
			helpers.assert_eq(collect.select, {})
			helpers.assert_eq(collect.local_rows, {})
			helpers.assert_true(world.alternatives[1].action == nil)
		end)
	end)

	helpers.it("warns and names an unknown backend", function()
		World.run({ backend = "weird" }, function(world)
			world.build()
			helpers.assert_eq(world.title, "menu.llm.backend_unknown")
			helpers.assert_eq(world.logged("warn"),
				{ "The Backend submenu offers no option for backend 'weird'." })
			helpers.assert_eq(world.logs[1].module, "backend_panel")
		end)
	end)
end)

helpers.describe("backend panel rows, part 2", function()
	helpers.it("appends local server rows, titles the last ticked one and collects the selections", function()
		local collect, received = {}, nil
		local extra = {
			{ label = "LM Studio — port", checked = true },
			{ label = "Jan — port", checked = false },
		}
		World.run({ backend = "api", context = function(ctx)
			ctx.collect = collect
			ctx.local_server_rows = function(select_api)
				received = select_api
				return extra
			end
		end }, function(world)
			local rows = world.build()
			helpers.assert_eq(#rows, 5)
			helpers.assert_true(rows[4] == extra[1] and rows[5] == extra[2])
			helpers.assert_eq(world.title, "LM Studio")
			helpers.assert_true(received == rows[3].action, "a local row selects through the API row")
			helpers.assert_true(collect.select.mlx == rows[1].action)
			helpers.assert_true(collect.select.ollama == rows[2].action)
			helpers.assert_true(collect.select.api == rows[3].action)
			helpers.assert_eq(#collect.local_rows, 2)
			helpers.assert_true(collect.local_rows[1] == extra[1] and collect.local_rows[2] == extra[2])
			helpers.assert_eq(#world.alternatives, 1)
			helpers.assert_true(world.alternatives[1].action == rows[2].action)
		end)
	end)

	helpers.it("builds without creating a global", function()
		World.run({ backend = "api" }, function(world)
			local before = {}
			for key in pairs(_G) do before[key] = true end
			world.build()
			for key in pairs(_G) do
				helpers.assert_true(before[key], "leaked global " .. tostring(key))
			end
		end)
	end)

	helpers.it("names each backend and starts idle", function()
		World.run({ backend = "api" }, function(_, panel)
			helpers.assert_eq(panel.runtime_label("mlx"), "MLX 🚀")
			helpers.assert_eq(panel.runtime_label("ollama"), "Ollama 🦙")
			helpers.assert_eq(panel.runtime_label("api"), "API 🌐")
			helpers.assert_true(panel.runtime_label("weird") == nil)
			helpers.assert_eq(panel.scope_idle(), true)
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 2/ Apple Silicon Detection =======
-- ==========================================
-- ==========================================

helpers.describe("backend panel Apple Silicon detection", function()
	helpers.it("reads the process architecture without a shell, once", function()
		for arch, expected in pairs({ arm64 = true, x86_64 = false }) do
			World.run({ backend = "api", arch = arch }, function(world, panel)
				helpers.assert_eq(panel.is_apple_silicon(), expected)
				hs.processInfo = { arch = expected and "x86_64" or "arm64" }
				helpers.assert_eq(panel.is_apple_silicon(), expected, "the first answer is cached")
				helpers.assert_eq(world.shell, {})
			end)
		end
	end)

	helpers.it("falls back to uname when the architecture is unknown", function()
		local cases = {
			{ info = { arch = "" }, uname = "arm64\n", expected = true },
			{ info = {}, uname = "x86_64\n", expected = false },
			{ info = false, uname = "arm64\n", expected = true },
			{ info = {}, uname = nil, expected = false },
			{ info = {}, uname = "throw", expected = false },
		}
		for _, case in ipairs(cases) do
			World.run({ backend = "api", process_info = case.info, uname = case.uname }, function(world, panel)
				helpers.assert_eq(panel.is_apple_silicon(), case.expected)
				helpers.assert_eq(world.shell, { "/usr/bin/uname -m" })
			end)
		end
	end)
end)





-- =======================================
-- =======================================
-- ======= 3/ Committed Selections =======
-- =======================================
-- =======================================

--- The journal every transition starts with before its successors.
local function acquisition(previous, target)
	return {
		"get_backend", "save:" .. previous, "set_backend:" .. target, "save:" .. target,
		"get_backend", "reset_health", "get_backend",
	}
end

local function joined(head, tail)
	local out = {}
	for _, list in ipairs({ head, tail }) do
		for _, item in ipairs(list) do out[#out + 1] = item end
	end
	return out
end

helpers.describe("backend panel committed selections", function()
	helpers.it("publishes MLX in order and retires the owned Ollama daemon", function()
		World.run({ backend = "api" }, function(world, panel)
			world.build()
			helpers.assert_eq(world.click("mlx"), true)
			helpers.assert_eq(world.journal, joined(acquisition("api", "mlx"), {
				"select_mlx", "set_label:MLX 🚀", "resolve:mlx-model", "switch_model:mlx-model",
				"update_menu:mlx", "stop_owned_server",
			}))
			helpers.assert_eq(world.selections[1].argc, 0)
			helpers.assert_eq(world.state.llm_backend, "mlx")
			helpers.assert_eq(world.persisted, "mlx")
			helpers.assert_eq(panel.scope_idle(), true)
			helpers.assert_eq(world.logged("info"), { "Activating MLX backend…" })
			helpers.assert_eq(world.logged("error"), {})
			helpers.assert_eq(world.logged("warn"), {})
		end)
	end)

	helpers.it("publishes Ollama from the API without stopping any server", function()
		World.run({ backend = "api" }, function(world)
			world.build()
			helpers.assert_eq(world.click("ollama"), true)
			helpers.assert_eq(world.journal, joined(acquisition("api", "ollama"), {
				"select_ollama", "set_label:Ollama 🦙", "resolve:ollama-model",
				"switch_model:ollama-model", "update_menu:ollama",
			}))
			helpers.assert_eq(world.selections[1].argc, 0)
			helpers.assert_eq(world.logged("info"), { "Deactivating MLX backend (switching to Ollama)…" })
		end)
	end)

	helpers.it("publishes the API in order, then runs the caller's successor", function()
		World.run({ backend = "ollama" }, function(world)
			local rows = world.build()
			helpers.assert_eq(rows[ROW.api].action(function() return world.call("chained") end), true)
			helpers.assert_eq(world.journal, joined(acquisition("ollama", "api"), {
				"set_label:API 🌐", "load_api_entries", "update_menu:api",
				"warmup:api_backend_switch", "stop_owned_server", "chained",
			}))
			helpers.assert_eq(world.logged("info"), { "Activating remote API backend…" })
		end)
	end)

	helpers.it("keeps the API commit when the caller's successor refuses", function()
		World.run({ backend = "ollama" }, function(world)
			local rows = world.build()
			helpers.assert_eq(rows[ROW.api].action(function() return false end), true)
			helpers.assert_eq(world.state.llm_backend, "api")
			helpers.assert_eq(world.logged("error"), { "API backend successor refused: false." })
		end)
	end)

	helpers.it("runs only the successor when the API is already selected", function()
		World.run({ backend = "api" }, function(world)
			local rows = world.build()
			helpers.assert_true(rows[ROW.api].action() == nil)
			helpers.assert_true(rows[ROW.api].action("not a function") == nil)
			helpers.assert_eq(world.journal, {})
			helpers.assert_eq(rows[ROW.api].action(function() return world.call("chained") end), true)
			helpers.assert_eq(rows[ROW.api].action(function() return false end), false)
			helpers.assert_eq(world.journal, { "chained" })
			helpers.assert_eq(world.logged("error"), { "API backend successor refused: false." })
		end)
	end)
end)

helpers.describe("backend panel committed selections, part 2", function()
	helpers.it("leaves the runtimes alone while the AI is disabled", function()
		for target, previous in pairs({ mlx = "api", ollama = "api", api = "ollama" }) do
			World.run({ backend = previous, enabled = false,
				mlx_installed = false, ollama_installed = false }, function(world)
				world.build()
				helpers.assert_eq(world.click(target), true)
				helpers.assert_eq(world.selections, {})
				helpers.assert_eq(world.state.llm_backend, target)
				for _, entry in ipairs(world.journal) do
					helpers.assert_true(entry ~= "stop_owned_server")
				end
			end)
		end
	end)

	helpers.it("warns, and still commits, when the Ollama retirement is refused", function()
		for _, target in ipairs({ "mlx", "api" }) do
			World.run({ backend = "ollama" }, function(world)
				world.results.stop_owned_server = { false }
				world.build()
				helpers.assert_eq(world.click(target), true)
				helpers.assert_eq(world.logged("warn"),
					{ "The prior owned Ollama daemon retains retirement debt." })
				helpers.assert_eq(world.logged("error"), { "Owned Ollama retirement refused: false." })
			end)
		end
	end)

	helpers.it("uses the default model, then No Model, when none is stored", function()
		for _, target in ipairs({ "mlx", "ollama" }) do
			World.run({ backend = "api" }, function(world)
				world.state["llm_model_" .. target] = nil
				world.build()
				helpers.assert_eq(world.click(target), true)
				helpers.assert_true(table.concat(world.journal, "|"):find(
					"resolve:" .. target .. "-default|switch_model:" .. target .. "-default|", 1, true) ~= nil)
			end)
			World.run({ backend = "api" }, function(world)
				world.state["llm_model_" .. target] = nil
				world.engine.DEFAULT_STATE["llm_model_" .. target] = nil
				world.build()
				helpers.assert_eq(world.click(target), true)
				helpers.assert_true(table.concat(world.journal, "|"):find(
					"resolve:|disable_model|update_menu:" .. target, 1, true) ~= nil)
			end)
		end
	end)
end)





-- ========================================
-- ========================================
-- ======= 4/ Reselecting A Backend =======
-- ========================================
-- ========================================

helpers.describe("backend panel reselection of the current backend", function()
	helpers.it("answers exactly false without an install entry", function()
		World.run({ backend = "mlx", mlx_installed = false }, function(world)
			world.build()
			package.loaded["ai.ui.menu.runtime_install_offer"].select_mlx = nil
			helpers.assert_true(world.click("mlx") == false)
			helpers.assert_eq(world.logged("error"),
				{ "MLX runtime selection refused because its callback is unavailable." })
		end)
	end)

	helpers.it("does nothing for an installed runtime or a disabled AI", function()
		for _, name in ipairs({ "mlx", "ollama" }) do
			World.run({ backend = name }, function(world)
				world.build()
				helpers.assert_eq(world.click(name), true)
				helpers.assert_eq(world.journal, {})
			end)
			World.run({ backend = name, enabled = false,
				mlx_installed = false, ollama_installed = false }, function(world)
				world.build()
				helpers.assert_eq(world.click(name), true)
				helpers.assert_eq(world.journal, {})
			end)
		end
	end)

	helpers.it("installs a missing runtime and reports the offer's verdict", function()
		for _, name in ipairs({ "mlx", "ollama" }) do
			local label = name == "mlx" and "MLX" or "Ollama"
			World.run({ backend = name, mlx_installed = false, ollama_installed = false }, function(world)
				world.build()
				helpers.assert_eq(world.click(name), true)
				helpers.assert_eq(world.journal, { "select_" .. name })
				helpers.assert_eq(world.selections[1].argc, 0)
				world.results["select_" .. name] = { false, "nil" }
				helpers.assert_eq(world.click(name), false)
				helpers.assert_eq(world.click(name), false)
				helpers.assert_eq(world.logged("error"), {
					label .. " runtime selection refused: false.",
					label .. " runtime selection refused: nil.",
				})
			end)
		end
	end)
end)

helpers.describe("backend panel rows while the AI is off", function()
	-- Issue 122: each start with the AI off built this menu, and its Ollama row
	-- started a Python process that read the runtime's metadata.
	helpers.it("issue-122: asks for files only while the AI is off", function()
		for _, case in ipairs({ { enabled = false, files_only = true }, { enabled = true, files_only = false } }) do
			World.run({ backend = "api", context = function(ctx) ctx.state.llm_enabled = case.enabled end }, function(world)
				world.build()
				helpers.assert_eq(world.presence_questions, {
					{ backend = "mlx", files_only = case.files_only }, { backend = "ollama", files_only = case.files_only } })
			end)
		end
	end)
end)
