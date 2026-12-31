--- common/tests/lua/backup/backup_code_contract.lua

--- The personal code of a configuration made on another computer: it comes in only when
--- someone agreed, and its settings alone start no code here. Registered by
--- backup_contract.lua with its in-memory folder tree.
local M = {}

-- What another computer saved, and the switch that runs the code of a person here
local SWITCH = { "hotstrings", "dynamic", "user_code", "enabled" }
local function brought(fixture, files, here, system)
	local owner, fs = fixture({ system = system })
	for path, content in pairs(here or {}) do fs.add_file("/cfg/" .. path, content) end
	for path, content in pairs(files) do fs.add_file("/work/settings/" .. path, content) end
	return owner, fs
end
local function runs_code(fs)
	local value = require("core.text.engine.toml_codec.codec").decode(fs.files["/cfg/config.toml"])
	for _, name in ipairs(SWITCH) do value = type(value) == "table" and value[name] or nil end
	return value == true
end

-- What the question speaks of when a file holds code
local FOUND = { code = true, launchers = 0 }

local function register_code(helpers, fixture)
	helpers.it("knows personal code that is not already here (config-code)", function()
		for _, case in ipairs({
			{ { ["config.toml"] = "" }, false },
			{ { ["deep/er/Mine.LUA"] = "a" }, FOUND },
			{ { ["personal_dynamic_hotstrings.lua"] = "same" }, false },
			{ { ["personal_dynamic_hotstrings.lua"] = "same\n" }, FOUND },
			{ { ["workflows.json"] = "{}" }, FOUND },
			{ { ["workflow_approvals.json"] = "{}" }, FOUND },
			{ { ["backups/x/personal.lua"] = "never brought in" }, false },
		}) do
			local owner = brought(fixture, case[1], { ["personal_dynamic_hotstrings.lua"] = "same" })
			helpers.assert_eq(owner.holds_code("/work/settings"), case[2])
		end
		local owner, fs = brought(fixture, { ["mine.lua"] = "a" })
		local list = fs.io.list
		fs.io.list = function(path) if path == "/work/settings" then return nil, "denied" end return list(path) end
		local held, reason = owner.holds_code("/work/settings")
		helpers.assert_nil(held)
		helpers.assert_contains(reason, "denied")
	end)

	helpers.it("brings in no code before someone answered (config-code)", function()
		local owner, fs = brought(fixture, { ["config.toml"] = "[new]\n", ["mine.lua"] = "a" })
		local before = fs.files["/cfg/config.toml"]
		local ok, reason, pre = owner.bring_in("/work/settings")
		helpers.assert_eq({ ok, reason, pre }, { false, "asks-code" })
		helpers.assert_eq(fs.files["/cfg/config.toml"], before)
		helpers.assert_nil(fs.files["/cfg/mine.lua"])
		assert(owner.bring_in("/work/settings", true))
		helpers.assert_eq(fs.files["/cfg/mine.lua"], "a")
		helpers.assert_eq(fs.files["/cfg/config.toml"], "[new]\n")
	end)

	helpers.it("leaves the code out, and turns on nothing that runs the code here (config-code)", function()
		local code = { ["personal_dynamic_hotstrings.lua"] = "theirs", ["autohotkey/personal_shortcuts.ahk"] = "theirs" }
		for name, text in pairs({
			table = "[a]\nb = 1\n[hotstrings.dynamic.user_code]\nenabled = true\n",
			dotted = "hotstrings.dynamic.user_code.enabled = true\n[a]\nb = 1\n",
			inline = "[hotstrings.dynamic]\nuser_code = { enabled = true }\n[a]\nb = 1\n",
			quoted = "[a]\nb = 1\n[hotstrings.\"dynamic\".'user_code']\n\"enabled\" = true\n",
			silent = "[a]\nb = 1\n",
		}) do
			local files = { ["config.toml"] = text }
			for path, content in pairs(code) do files[path] = content end
			local owner, fs = brought(fixture, files, { ["personal_dynamic_hotstrings.lua"] = "mine" })
			local ok, reason = owner.bring_in("/work/settings", false)
			helpers.assert_nil(reason, name)
			helpers.assert_true(ok, name)
			helpers.assert_eq(fs.files["/cfg/personal_dynamic_hotstrings.lua"], "mine", name)
			helpers.assert_nil(fs.files["/cfg/autohotkey/personal_shortcuts.ahk"], name)
			helpers.assert_eq(runs_code(fs), false, name)
			helpers.assert_contains(fs.files["/cfg/config.toml"], "b = 1", name)
			-- What already ran here goes on
			owner, fs = brought(fixture, files, { ["config.toml"] = "[hotstrings.dynamic.user_code]\nenabled = true\n" })
			assert(owner.bring_in("/work/settings", false))
			helpers.assert_eq(fs.files["/cfg/config.toml"], text, name)
		end
	end)

	helpers.it("refuses settings whose switch it cannot hold back (config-code)", function()
		for name, text in pairs({
			["not TOML"] = "[hotstrings.dynamic.user_code\nenabled = true\n",
			["another spelling"] = "[Hotstrings.dynamic.User_Code]\nenabled = true\n",
		}) do
			local owner, fs = brought(fixture, { ["config.toml"] = text, ["mine.lua"] = "a" })
			local before = fs.files["/cfg/config.toml"]
			local ok, reason = owner.bring_in("/work/settings", false)
			helpers.assert_eq({ ok, reason }, { false, "code-switch" }, name)
			helpers.assert_eq(fs.files["/cfg/config.toml"], before, name)
		end
	end)
end

local function register_systems(helpers, fixture)
	helpers.it("asks only about code this computer would run (config-code-here)", function()
		for system, runs in pairs({ windows = { ahk = true }, macos = { lua = true }, linux = { lua = true } }) do
			for _, extension in ipairs({ "ahk", "lua" }) do
				local path = "autohotkey/mine." .. extension
				local owner, fs = brought(fixture, { [path] = "a" }, nil, system)
				helpers.assert_eq(owner.holds_code("/work/settings"), runs[extension] and FOUND or false, system .. " " .. path)
				local ok, reason = owner.bring_in("/work/settings")
				if runs[extension] then
					helpers.assert_eq({ ok, reason }, { false, "asks-code" }, system .. " " .. path)
				else
					helpers.assert_eq({ ok, fs.files["/cfg/" .. path] }, { true, "a" }, "kept for the other computer")
				end
			end
			local owner = brought(fixture, { ["workflows.json"] = "{}" }, nil, system)
			helpers.assert_eq(owner.holds_code("/work/settings"), FOUND, "a workflow runs on " .. system)
		end
	end)
end

local function register_launchers(helpers, fixture)
	-- A key bound to an action that starts a program, as each system stores its value
	local LINUX = "[gestures]\ntap_3 = \"run_program\"\n[gesture_parameters]\ntap_3__run_program = \"theirs\"\ntap_4__send_text = \"kept\"\n"
	local MACOS = "[gestures.action_parameters]\nkeyboard__cmd_a__open_path = \"/theirs\"\nkeyboard__cmd_b__open_url = \"kept\"\n"
	local WINDOWS = "[action_parameters]\n\"tap_key__a\\u005F_run_command\" = \"theirs\"\ntap_key__b__send_text = \"kept\"\n"
	local INLINE = "[gestures]\naction_parameters = { a__open_app = \"theirs\", b__run_apple_shortcut = \"theirs\", c__send_text = \"kept\" }\n"

	helpers.it("counts the keys that start a program and are not already here (config-launch)", function()
		for index, case in ipairs({ { LINUX, 1 }, { MACOS, 1 }, { WINDOWS, 1 }, { INLINE, 2 } }) do
			local owner = brought(fixture, { ["config.toml"] = case[1] })
			helpers.assert_eq(owner.holds_code("/work/settings"), { code = false, launchers = case[2] }, tostring(index))
			helpers.assert_eq((select(2, owner.bring_in("/work/settings"))), "asks-code")
			owner = brought(fixture, { ["config.toml"] = case[1] .. "[more]\na = 1\n" }, { ["config.toml"] = case[1] })
			helpers.assert_eq(owner.holds_code("/work/settings"), false, "the very keys that are here ask nothing")
		end
		local owner = brought(fixture, { ["hammerspoon/config.toml"] = MACOS, ["config.toml"] = LINUX, ["mine.lua"] = "a" })
		helpers.assert_eq(owner.holds_code("/work/settings"), { code = true, launchers = 2 }, "in every settings file")
		owner = brought(fixture, { ["config.toml"] = "[a]\nb__run_programs = 1\nrun_program = 1\nc = \"x__run_program\"\n" })
		helpers.assert_eq(owner.holds_code("/work/settings"), false, "only a value of such an action counts")
	end)

	helpers.it("leaves out the keys that start a program, and nothing else (config-launch)", function()
		for index, text in ipairs({ LINUX, MACOS, WINDOWS, INLINE }) do
			local owner, fs = brought(fixture, { ["config.toml"] = text })
			local ok, reason = owner.bring_in("/work/settings", false)
			helpers.assert_eq({ ok, reason }, { true }, tostring(index))
			local left = fs.files["/cfg/config.toml"]
			helpers.assert_nil(left:find("theirs", 1, true), left)
			helpers.assert_contains(left, "kept")
			helpers.assert_eq(owner.holds_code("/work/settings").launchers > 0, true, "what came in is not changed")
			assert(owner.bring_in("/work/settings", true))
			helpers.assert_eq(fs.files["/cfg/config.toml"], text)
		end
		local mine = LINUX:gsub("theirs", "mine")
		local owner, fs = brought(fixture, { ["config.toml"] = mine .. "tap_5__open_path = \"/theirs\"\n" }, { ["config.toml"] = mine })
		assert(owner.bring_in("/work/settings", false))
		helpers.assert_contains(fs.files["/cfg/config.toml"], "\"mine\"")
		helpers.assert_nil(fs.files["/cfg/config.toml"]:find("theirs", 1, true))
	end)

	helpers.it("refuses settings it cannot take such a key out of (config-launch)", function()
		for name, text in pairs({ ["not TOML"] = "[gesture_parameters\na__run_program = 1\n",
			["in a list"] = "[[x]]\na__run_program = \"theirs\"\n" }) do
			local owner, fs = brought(fixture, { ["config.toml"] = text })
			local before = fs.files["/cfg/config.toml"]
			helpers.assert_eq(owner.holds_code("/work/settings"), { code = false, launchers = 1 }, name)
			local ok, reason = owner.bring_in("/work/settings", false)
			helpers.assert_eq({ ok, reason }, { false, "code-switch" }, name)
			helpers.assert_eq(fs.files["/cfg/config.toml"], before, name)
		end
	end)
end

--- @param helpers table Test helpers of the driver suite.
--- @param fixture function () -> owner, fs
function M.register(helpers, fixture)
	helpers.describe("shared configuration backup: personal code (config-code)", function()
		register_code(helpers, fixture)
		register_systems(helpers, fixture)
		register_launchers(helpers, fixture)
	end)
end

return M
