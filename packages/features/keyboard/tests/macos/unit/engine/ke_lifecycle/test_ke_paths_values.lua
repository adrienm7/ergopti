--- tests/unit/keyboard/engine/ke_lifecycle/test_ke_paths_values.lua

--- ==============================================================================
--- MODULE: Every Path Of The Two Karabiner Runtimes
--- DESCRIPTION:
--- The shared runtime is the official installation, at fixed places. The owned
--- one takes its folder and service names from the product data, so the names
--- here are invented: a path that keeps a typed name is seen at once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Identifiers = require("core.text._generated.identifiers")

local MODULE = "keyboard.adapters.karabiner.ke_paths"
local MODULES = { MODULE, "core.fs._generated.app_dirs", "core.text._generated.identifiers" }
local OFFICIAL = "/Library/Application Support/org.pqrs/Karabiner-Elements/"
local APP = Identifiers.product_names.app_file
local USER = "~/Library/Application Support/"

--- Runs a scenario on the paths of an invented product.
--- @param scenario function fn(paths).
local function with_paths(scenario)
	helpers.with_fresh_modules(MODULES, function()
		package.loaded["core.fs._generated.app_dirs"] = {
			macos = { support_relative = "Library/Logs/Product" },
			owned_runtime = {
				macos_folder_name = "Per User",
				macos_user_config_folder = "settings",
				macos_system_folder_name = "System",
				macos_former_system_folder_names = { "Older", "Oldest" },
			},
		}
		package.loaded["core.text._generated.identifiers"] = {
			service_labels = { macos_core = "test.core", macos_virtual_hid = "test.vhid" },
		}
		package.loaded[MODULE] = nil
		scenario(require(MODULE))
	end)
end





-- ========================
-- ========================
-- ======= 1/ Paths =======
-- ========================
-- ========================

helpers.describe("Karabiner paths: both runtimes", function()
	helpers.it("places the official installation", function()
		with_paths(function(paths)
			helpers.assert_eq(paths.CLI, OFFICIAL .. "bin/karabiner_cli")
			helpers.assert_eq(paths.CONSOLE_USER_SERVER, OFFICIAL .. "bin/karabiner_console_user_server")
			helpers.assert_eq(paths.GRABBER, OFFICIAL .. "bin/karabiner_grabber")
			helpers.assert_eq(paths.CORE_SERVICE,
				OFFICIAL .. "Karabiner-Core-Service.app/Contents/MacOS/Karabiner-Core-Service")
			helpers.assert_eq(paths.NON_PRIVILEGED_AGENTS, OFFICIAL
				.. "Karabiner-Elements Non-Privileged Agents v2.app/Contents/MacOS/Karabiner-Elements Non-Privileged Agents v2")
			helpers.assert_eq(paths.EXTENSIONS_SETTINGS_URL,
				"x-apple.systempreferences:com.apple.LoginItems-Settings.extension?Extensions")
		end)
	end)

	helpers.it("places the owned runtime under the product's own names", function()
		with_paths(function(paths)
			local runtime = "/Library/Application Support/System/Runtime"
			helpers.assert_eq(paths.OWNED, {
				RUNTIME_DIR = runtime,
				FORMER_DIRS = { "/Library/Application Support/Older", "/Library/Application Support/Oldest" },
				CLI = runtime .. "/bin/" .. APP:lower() .. "_remap_cli",
				CORE_SERVICE = runtime .. "/" .. APP .. "-Remap-Core.app/Contents/MacOS/" .. APP .. "-Remap-Core",
				CONSOLE = runtime .. "/" .. APP .. "-Remap-Console.app/Contents/MacOS/" .. APP .. "-Remap-Console",
				CORE_JOB_FILE = "/Library/LaunchDaemons/test.core.plist",
				CORE_LABEL = "test.core",
				VIRTUAL_HID_LABEL = "test.vhid",
				CONFIG_HOME = USER .. "Per User",
				CONFIG_FILE = USER .. "Per User/settings/karabiner.json",
				ARTIFACT_HOME = "~/Library/Logs/Product/RemapRuntime",
				INSTALL_JOURNAL = "~/Library/Logs/Product/RemapRuntime/install-attempt",
				CLOSED_OTHER_MARKER = USER .. "Per User/settings/closed-other-karabiner",
			})
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Selection =======
-- ============================
-- ============================

--- Calls a function that must refuse and returns its explanation, without the
--- source position the runner's assert puts before it.
local function refusal(ask, name)
	local ok, reason = pcall(ask, name)
	helpers.assert_eq(ok, false)
	return (tostring(reason):gsub("^[^\n]-%.lua:%d+: ", ""))
end

helpers.describe("Karabiner paths: one runtime for the whole session", function()
	helpers.it("answers for each runtime and follows the selected one", function()
		with_paths(function(paths)
			local shared = paths.CLI
			helpers.assert_eq(paths.selected_runtime(), "shared")
			helpers.assert_eq(paths.select_runtime("owned"), true)
			helpers.assert_eq(paths.select_runtime("owned"), true)
			helpers.assert_eq({ paths.selected_runtime(), paths.CLI }, { "owned", paths.OWNED.CLI })
			helpers.assert_eq({ paths.cli_for("shared"), paths.cli_for("owned") }, { shared, paths.OWNED.CLI })
			helpers.assert_eq({ paths.config_file_for("shared"), paths.config_file_for("owned") },
				{ "~/.config/karabiner/karabiner.json", paths.OWNED.CONFIG_FILE })
		end)
	end)

	helpers.it("explains the reload a second runtime needs, and changes nothing", function()
		with_paths(function(paths)
			local shared = paths.CLI
			paths.select_runtime("shared")
			helpers.assert_eq(refusal(paths.select_runtime, "owned"),
				"Karabiner runtime is already selected as shared; reload to switch to owned")
			helpers.assert_eq({ paths.selected_runtime(), paths.CLI }, { "shared", shared })
		end)
	end)

	helpers.it("names the runtime it does not know", function()
		with_paths(function(paths)
			for _, ask in ipairs({ paths.cli_for, paths.config_file_for, paths.select_runtime }) do
				for _, name in ipairs({ "both", "", false }) do
					helpers.assert_eq(refusal(ask, name), "unknown Karabiner runtime: " .. tostring(name))
				end
			end
			-- A refused name selects nothing: the first valid choice is still open.
			helpers.assert_eq(paths.select_runtime("owned"), true)
		end)
	end)
end)
