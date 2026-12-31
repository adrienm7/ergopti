--- common/tests/lua/settings/backup_code_contract.lua

--- The personal code of a configuration made on another computer: it comes in only when
--- someone agreed, and its settings alone start no code here. Registered by
--- backup_contract.lua with its in-memory folder tree.
local M = {}

-- What another computer saved, and the switch that runs the code of a person here
local SWITCH = { "hotstrings", "dynamic", "user_code", "enabled" }
local function brought(fixture, files, here)
	local owner, fs = fixture()
	for path, content in pairs(here or {}) do fs.add_file("/cfg/" .. path, content) end
	for path, content in pairs(files) do fs.add_file("/work/settings/" .. path, content) end
	return owner, fs
end
local function runs_code(fs)
	local value = require("core.text.engine.toml_codec.codec").decode(fs.files["/cfg/config.toml"])
	for _, name in ipairs(SWITCH) do value = type(value) == "table" and value[name] or nil end
	return value == true
end

--- @param helpers table Test helpers of the driver suite.
--- @param fixture function () -> owner, fs
function M.register(helpers, fixture)
	helpers.describe("shared configuration backup: personal code (config-code)", function()
		helpers.it("knows personal code that is not already here (config-code)", function()
			for _, case in ipairs({
				{ { ["config.toml"] = "" }, false },
				{ { ["autohotkey/personal_shortcuts.ahk"] = "a" }, true },
				{ { ["deep/er/Mine.LUA"] = "a" }, true },
				{ { ["personal_dynamic_hotstrings.lua"] = "same" }, false },
				{ { ["personal_dynamic_hotstrings.lua"] = "same\n" }, true },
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
	end)
end

return M
