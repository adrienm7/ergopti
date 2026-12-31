--- tests/unit/ai/ui/menu/root/test_submenu_ollama_rows.lua

--- ==============================================================================
--- MODULE: AI Submenu Managed Ollama Rows
--- DESCRIPTION:
--- The submenu of the Ollama runtime the driver manages: which rows are offered
--- with and without a runtime, and what each click does.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")

local OLLAMA = "menu.llm.ollama_runtime.title"

--- The rows of the submenu of a fresh build.
local function ollama_rows(world)
	world.build()
	return assert(world.row(OLLAMA), OLLAMA .. " is not drawn").menu
end

helpers.describe("AI managed Ollama submenu", function()
	helpers.it("offers the install only without a runtime, the rest only with one", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			local rows = ollama_rows(world)
			local greyed = {}
			for index, row in ipairs(rows) do greyed[index] = row.disabled == true end
			helpers.assert_eq(greyed, { true, false, false, false, false, false })
			world.answers["install.is_installed"] = "unknown"
			rows = ollama_rows(world)
			for index, row in ipairs(rows) do greyed[index] = row.disabled == true end
			helpers.assert_eq(greyed, { false, true, true, true, false, true })
			helpers.assert_eq(world.last("install.is_installed"), { "ollama", false, n = 2 })
			helpers.assert_eq(rows[1].fn(), true)
			helpers.assert_eq(world.last("install.select_ollama"), { nil, n = 1 })
			world.answers["install.select_ollama"] = "asked"
			helpers.assert_eq(rows[1].fn(), false)
		end)
	end)

	helpers.it("issue-122: asks for the runtime's files only while the AI is off", function()
		with_root({ state = { llm_enabled = false } }, function(world)
			ollama_rows(world)
			helpers.assert_eq(world.last("install.is_installed"), { "ollama", true, n = 2 })
		end)
	end)

	helpers.it("starts and repairs through the dependency check", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			local rows = ollama_rows(world)
			helpers.assert_eq({ rows[2].fn(), rows[3].fn() }, { true, true })
			world.answers["ollama.check_and_install_deps"] = "started"
			helpers.assert_eq({ rows[2].fn(), rows[3].fn() }, { false, false })
			helpers.assert_eq(world.calls("ollama.check_and_install_deps"),
				{ { nil, n = 1 }, { nil, n = 1 }, { nil, n = 1 }, { nil, n = 1 } })
		end)
	end)

	helpers.it("deletes the selected model once the user confirms it by name", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			local delete = ollama_rows(world)[4].fn
			helpers.assert_eq(delete(), false, "the cancel button keeps the model")
			helpers.assert_eq(world.last("dialog.block_alert"), { "menu.llm.delete_model_title",
				"menu.llm.delete_model_body gemma", "button.delete", "button.cancel", "warning", n = 5 })
			world.answers["dialog.block_alert"] = function() error("button.delete", 0) end
			helpers.assert_eq(delete(), false)
			helpers.assert_eq(world.count("models.delete_ollama_model"), 0)
			world.answers["dialog.block_alert"] = "button.delete"
			helpers.assert_eq(delete(), true)
			helpers.assert_eq(world.last("models.backend_actual_model_name"), { "ollama", "gemma", n = 2 })
			helpers.assert_eq(world.last("models.delete_ollama_model"), { "actual:gemma", n = 1 })
			world.answers["models.delete_ollama_model"] = "deleting"
			helpers.assert_eq(delete(), false)
			helpers.assert_eq(world.count("notify"), 0)
		end)
	end)

	helpers.it("says when no model is selected", function()
		for _, model in ipairs({ "", 5 }) do
			with_root({ state = { llm_enabled = true } }, function(world)
				local delete = ollama_rows(world)[4].fn
				world.state.llm_model = model
				helpers.assert_eq(delete(), false)
				helpers.assert_eq(world.calls("notify"), { { "menu.llm.ollama_runtime.title",
					"menu.llm.ollama_runtime.no_model", "warning", n = 3 } })
				helpers.assert_eq(world.count("dialog.block_alert"), 0)
				world.answers["notify"] = function() error("no center", 0) end
				helpers.assert_eq(delete(), false)
			end)
		end
	end)
end)

helpers.describe("AI managed Ollama uninstall", function()
	helpers.it("uninstalls through the shared sequence with this menu's dialogs", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			local uninstall = ollama_rows(world)[6].fn
			local runtime = package.loaded["ai.ui.menu.ollama_runtime"]
			local seen = nil
			runtime.uninstall = function(ui) seen = ui; return "uninstalling" end
			helpers.assert_eq(uninstall(), "uninstalling")
			helpers.assert_eq(seen.block_alert("title"), "button.cancel")
			helpers.assert_eq(world.last("dialog.block_alert"), { "title", n = 1 })
			seen.notify("done", "body", "success")
			helpers.assert_eq(world.last("notify"), { "done", "body", "success", n = 3 })
			world.answers["notify"] = function() error("no center", 0) end
			seen.notify("done", "body", "success")
			helpers.assert_eq(world.count("notify"), 2)
			helpers.assert_eq(seen.i18n_get("button.delete"), "button.delete")
		end)
	end)
end)
