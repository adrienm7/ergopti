--- tests/unit/core/ui/webview/window/test_window_title_table.lua

--- ==============================================================================
--- MODULE: Generated Window Titles (Linux)
--- DESCRIPTION:
--- The generated title composer against the manifest it is generated from: the
--- title keys, the app constants, the contextual and native presentations.
--- The private tables are reached through their upvalues only to check that a
--- damaged declaration is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Titles = require("core.ui._generated.window_titles")

local function manifest()
	local Paths = require("core.fs.engine.paths")
	local handle = assert(io.open(Paths.shared("ui/apps.manifest.json"), "rb"))
	local text = handle:read("*a")
	handle:close()
	return Json.decode(text)
end

local PLATFORMS = { "ahk", "hs", "linux" }
-- Enough calls for LuaJIT to compile the composer.
local CALLS_THAT_COMPILE = 300

local function listed(list, value)
	for _, item in ipairs(list) do if item == value then return true end end
	return false
end

--- Runs a case with one upvalue of a function replaced, then puts it back.
local function with_upvalue(fn, name, value, case)
	for index = 1, 30 do
		local found, original = debug.getupvalue(fn, index)
		if found == name then
			-- LuaJIT compiles in an upvalue nothing assigns: a function already compiled
			-- would keep the original.
			debug.setupvalue(fn, index, value)
			if type(jit) == "table" then jit.flush() end
			local ok, err = pcall(case, original)
			debug.setupvalue(fn, index, original)
			if type(jit) == "table" then jit.flush() end
			if not ok then error(err, 0) end
			return
		end
	end
	error("no upvalue " .. name)
end

helpers.describe("generated window titles", function()
	-- The captions captured before the shared policy existed, which Windows and macOS
	-- replay; the dialog the table names is a macOS one, so Linux owes its policy.
	helpers.it("composes the captured caption policy (window-title-captions)", function()
		local handle = assert(io.open(require("core.fs.engine.paths").shared(
			"tests/corpus/native_presentations/original_captions.json"), "rb"))
		local corpus = Json.decode(handle:read("*a"))
		handle:close()
		local policy = corpus.window_title_policy
		helpers.assert_eq(Titles.compose(""), policy.prefix)
		helpers.assert_eq(Titles.compose("Label"), policy.prefix .. policy.separator .. "Label")
		for id, port in pairs(corpus.ports) do
			helpers.assert_true(Titles.native_presentation(id, port.kind, port.platform) ~= nil, id .. " is declared")
			helpers.assert_nil(Titles.native_presentation(id, port.kind, "linux"), id .. " is no Linux dialog")
		end
	end)

	helpers.it("composes the manifest's caption", function()
		local policy = manifest().window_title
		helpers.assert_eq(Titles.compose("Page"), policy.prefix .. policy.separator .. "Page")
		for _, value in ipairs({ "", 3, false }) do helpers.assert_eq(Titles.compose(value), policy.prefix) end
		helpers.assert_eq(Titles.compose(nil), policy.prefix)
		helpers.assert_true(#policy.product_names > 0)
		for _, name in ipairs(policy.product_names) do helpers.assert_eq(Titles.compose(name), name) end
	end)

	helpers.it("shows the bare label when the policy has no prefix", function()
		-- Compiled first, as the files run before may have left it: the replaced
		-- prefix must still be read. The calls come from code left uncompiled, so
		-- that the composer gets a trace of its own.
		local function call_often()
			for _ = 1, CALLS_THAT_COMPILE do Titles.compose("Page") end
		end
		if jit then jit.off(call_often) end
		call_often()
		with_upvalue(Titles.compose, "PREFIX", "", function()
			helpers.assert_eq(Titles.compose("Page"), "Page")
			helpers.assert_eq(Titles.compose(nil), "")
		end)
	end)

	helpers.it("knows the title key and constant of every app, and no other", function()
		local apps, count = manifest().apps, 0
		for app, entry in pairs(apps) do
			count = count + 1
			helpers.assert_eq(Titles.key_for_app(app), entry.title_key, app)
			helpers.assert_eq(Titles.APP[app:upper()], app, app)
		end
		local constants = 0
		for _ in next, Titles.APP do constants = constants + 1 end
		helpers.assert_eq(constants, count)
		helpers.assert_nil(Titles.key_for_app("unknown"))
	end)

	helpers.it("raises at the caller for an unknown or written app constant", function()
		for _, case in ipairs({
			{ function() local x = Titles.APP.NOPE; return x end, "window_titles: no UI app NOPE" },
			{ function() Titles.APP.NOPE = "nope" end, "window_titles: the UI app ids are read-only" },
		}) do
			local ok, err = pcall(case[1])
			helpers.assert_eq(ok, false)
			local at = debug.getinfo(case[1], "S").linedefined
			helpers.assert_true(err:find("test_window_title_table.lua:" .. at .. ": " .. case[2], 1, true) ~= nil, err)
		end
		helpers.assert_nil(rawget(Titles.APP, "NOPE"))
	end)

end)

helpers.describe("generated window title presentations", function()
	local function declared()
		local out = {}
		for app, entry in pairs(manifest().apps) do
			for id, presentation in pairs(entry.presentations or {}) do out[#out + 1] = { app, id, presentation } end
		end
		return out
	end

	helpers.it("projects each declared presentation on its platforms only", function()
		local all = declared()
		helpers.assert_true(#all >= 8)
		for _, case in ipairs(all) do
			local app, id, presentation = case[1], case[2], case[3]
			for _, platform in ipairs(PLATFORMS) do
				local out = Titles.presentation_for_app(app, id, platform)
				if listed(presentation.platforms, platform) then
					helpers.assert_eq(out, presentation, app .. "/" .. id)
					out.platforms[1] = "changed"
					helpers.assert_eq(Titles.presentation_for_app(app, id, platform), presentation, "a fresh copy")
				else
					helpers.assert_nil(out, app .. "/" .. id .. " on " .. platform)
				end
			end
		end
	end)

	helpers.it("refuses unknown or mistyped identities", function()
		local present = Titles.presentation_for_app
		for _, args in ipairs({ { 1, "hf_login", "hs" }, { "token_prompt", 1, "hs" }, { "token_prompt", "hf_login", 1 },
			{ "nope", "hf_login", "hs" }, { "token_prompt", "nope", "hs" }, { "token_prompt", "hf_login", "nope" } }) do
			helpers.assert_nil(present(args[1], args[2], args[3]))
		end
		helpers.assert_nil(present(nil, nil, nil))
	end)

	helpers.it("refuses a damaged app declaration", function()
		local present = Titles.presentation_for_app
		local function entry() return { kind = "window_title", title_key = "a", platforms = { "hs" } } end
		for name, table_value in pairs({
			app_scalar = { app = "text" },
			app_meta = { app = setmetatable({ id = entry() }, {}) },
			entry_scalar = { app = { id = "text" } },
			entry_meta = { app = { id = setmetatable(entry(), {}) } },
			platforms_scalar = { app = { id = { kind = "window_title", platforms = "hs" } } },
			platforms_number = { app = { id = { kind = "window_title", platforms = 3 } } },
			platforms_meta = { app = { id = { kind = "window_title", platforms = setmetatable({ "hs" }, {}) } } },
		}) do
			with_upvalue(present, "PRESENTATIONS", table_value, function()
				local ok, out = pcall(present, "app", "id", "hs")
				helpers.assert_true(ok, name .. " is refused, not raised")
				helpers.assert_nil(out, name)
			end)
		end
		with_upvalue(present, "PRESENTATIONS", { app = { id = entry() } }, function()
			helpers.assert_eq(present("app", "id", "hs"), entry())
		end)
	end)
end)

helpers.describe("generated native presentations", function()
	helpers.it("projects each native presentation for its kind and platforms only", function()
		local count = 0
		for id, entry in pairs(manifest().native_presentations) do
			count = count + 1
			for _, platform in ipairs(PLATFORMS) do
				local out = Titles.native_presentation(id, entry.kind, platform)
				if listed(entry.platforms, platform) then
					helpers.assert_eq(out, entry, id)
					out.platforms[1] = "changed"
					helpers.assert_eq(Titles.native_presentation(id, entry.kind, platform), entry, "a fresh copy")
				else
					helpers.assert_nil(out, id .. " on " .. platform)
				end
			end
			helpers.assert_nil(Titles.native_presentation(id, "notification_x", "hs"))
		end
		helpers.assert_true(count >= 1)
		for _, args in ipairs({ { 1, "dialog", "hs" }, { "profile_shortcut_dialog", 1, "hs" },
			{ "profile_shortcut_dialog", "dialog", 1 }, { "nope", "dialog", "hs" } }) do
			helpers.assert_nil(Titles.native_presentation(args[1], args[2], args[3]))
		end
	end)

	helpers.it("refuses a damaged native declaration", function()
		local native = Titles.native_presentation
		local function entry() return { kind = "dialog", title_key = "a", platforms = { "hs" } } end
		for name, value in pairs({
			entry_scalar = "text",
			entry_meta = setmetatable(entry(), {}),
			platforms_scalar = { kind = "dialog", platforms = "hs" },
			platforms_number = { kind = "dialog", platforms = 3 },
			platforms_meta = { kind = "dialog", platforms = setmetatable({ "hs" }, {}) },
		}) do
			with_upvalue(native, "NATIVE_PRESENTATIONS", { id = value }, function()
				local ok, out = pcall(native, "id", "dialog", "hs")
				helpers.assert_true(ok, name .. " is refused, not raised")
				helpers.assert_nil(out, name)
			end)
		end
		with_upvalue(native, "NATIVE_PRESENTATIONS", { id = entry() }, function()
			helpers.assert_eq(native("id", "dialog", "hs"), entry())
		end)
	end)
end)
