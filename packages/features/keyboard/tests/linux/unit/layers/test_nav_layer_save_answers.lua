--- tests/unit/keyboard/layers/test_nav_layer_save_answers.lua

--- ==============================================================================
--- MODULE: Navigation Layer Save Answers (Linux)
--- DESCRIPTION:
--- What keyboard/engine/layers/nav_layer_save says when the apply cannot run,
--- which keys it marks as entering the layer, and what the studio window shows.
--- ==============================================================================

local helpers = require("tests.helpers")
local Save = require("keyboard.engine.layers.nav_layer_save")
local capture = require("tests.support.logger_capture")

local TAG = " keymap.nav_layer_save "

local SHARED_ROOT = helpers.driver_root() .. "/../_shared"
local FIXTURE = SHARED_ROOT .. "/tests/corpus/layer_editor/edited_layers.toml"
local LAYER_KEYS = SHARED_ROOT .. "/tests/corpus/layer_editor/layer_keys.json"

local function read_file(path)
	local fh = assert(io.open(path, "rb"))
	local content = fh:read("*a")
	fh:close()
	return content
end

local function with_dir(body)
	local dir = os.tmpname()
	os.remove(dir)
	assert(os.execute('mkdir "' .. dir .. '"'))
	local ok, err = pcall(body, dir)
	os.remove(dir .. "/layers.toml")
	os.execute('rmdir "' .. dir .. '"')
	if not ok then error(err, 0) end
end

local function state_for(dir, remap)
	return { tap_hold = remap or { reload = function() return true end },
		paths = { shared_root = function() return SHARED_ROOT end },
		config_paths = { get_config_dir = function() return dir end } }
end

local function register_apply()
	helpers.it("reports a saved layer the remap could not apply (layout-editor-nav-apply)", function()
		for label, reload in pairs({
			["no reload"] = false,
			raises = function() error("reload broke") end,
			["answers nothing"] = function() end,
		}) do
			with_dir(function(dir)
				local remap = { reload = reload or nil }
				local result = Save.apply_text(read_file(FIXTURE), state_for(dir, remap))
				helpers.assert_eq(result, { saved = true, applied = false, errors = {} }, label)
				helpers.assert_eq(read_file(dir .. "/layers.toml"), read_file(FIXTURE), label)
			end)
		end
	end)

	helpers.it("says the layer data could not be read when the folders are unknown", function()
		for label, broken in pairs({
			["no shared tree"] = { paths = { shared_root = function() error("no tree") end } },
			["no registry"] = { paths = { shared_root = function() return "/nonexistent-ergopti-shared" end },
				config_paths = { get_config_dir = function() return "/nonexistent-ergopti-config" end } },
		}) do
			local result = Save.apply_text("", broken)
			helpers.assert_eq({ result.saved, result.applied, #result.errors }, { false, false, 1 }, label)
			helpers.assert_eq(result.errors[1].code, require("layouts.engine.layers.editor").WRITE_FAILED, label)
			helpers.assert_true(result.errors[1].detail:find("the layer data could not be read: ", 1, true) == 1, label)
		end
	end)

	helpers.it("leaves a layer unapplied when the folder changed under the save", function()
		with_dir(function(dir)
			local reloads = 0
			local state = state_for(dir, { reload = function() reloads = reloads + 1; return true end })
			local asked = 0
			state.config_paths.get_config_dir = function()
				asked = asked + 1
				return asked == 1 and dir or dir .. "-moved"
			end
			local result = Save.apply_text(read_file(FIXTURE), state)
			helpers.assert_eq({ result.saved, result.applied, reloads }, { true, false, 0 })
		end)
	end)
end

--- Runs body with the named modules answering as given, then restores them.
local function with_modules(doubles, body)
	local names = {}
	for name in pairs(doubles) do names[#names + 1] = name end
	local restore = helpers.keep_loaded(names)
	for name, value in pairs(doubles) do package.loaded[name] = value end
	local ok, err = pcall(body)
	restore()
	if not ok then error(err, 0) end
end

local function register_defaults()
	helpers.it("finds its collaborators itself when the daemon state holds none", function()
		with_dir(function(dir)
			local reloads = 0
			local layer = require("layouts.engine.layers.preset").read(SHARED_ROOT,
				require("core.text.engine.toml_codec").decode).layer_id
			with_modules({
				["core.fs.engine.paths"] = { shared_root = function() return SHARED_ROOT end },
				["settings.engine.paths"] = { get_config_dir = function() return dir end },
				["tap_hold.engine.manager"] = { reload = function() reloads = reloads + 1; return true end,
					keys = function() return { space = { hold_layer = layer } } end },
				["tap_hold.engine.engine"] = require("tap_hold.engine.engine"),
			}, function()
				helpers.assert_eq(Save.apply_text(read_file(FIXTURE)).applied, true)
				helpers.assert_eq(reloads, 1)
				helpers.assert_eq(Save.studio_nav().hold, "Space")
			end)
		end)
	end)

	helpers.it("says which folder is unknown and that no layer was applied", function()
		for _, name in ipairs({ "core.fs.engine.paths", "settings.engine.paths" }) do
			with_modules({ [name] = true }, function()
				local result
				local lines = capture(function() result = Save.apply_text("", {}) end)
				local detail = "the layer data could not be read: the shared tree or the configuration folder is unknown"
				helpers.assert_eq(result.errors[1].detail, detail, name)
				helpers.assert_eq(lines, { "start" .. TAG .. "Applying the navigation layer from the layout editor…",
					"error" .. TAG .. "The navigation layer was not applied: " .. detail .. "." })
			end)
		end
	end)
end

local function register_log()
	helpers.it("logs what became of each save", function()
		with_dir(function(dir)
			local function lines(text, remap)
				local state = state_for(dir, remap)
				return table.concat(capture(function() Save.apply_text(text, state) end), "\n")
			end
			local function has(log, line) helpers.assert_true(log:find(line, 1, true) ~= nil, line .. " in " .. log) end
			local text, path = read_file(FIXTURE), dir .. "/layers.toml"
			has(lines(text), "success" .. TAG .. "Navigation layer saved to '" .. path .. "' and applied.")
			has(lines(text, {}), "error" .. TAG .. "No remap manager: the saved navigation layer cannot be applied.")
			has(lines(text, {}), "error" .. TAG .. "Navigation layer saved to '" .. path .. "' but not applied.")
			has(lines(text, { reload = function() error("broke", 0) end }),
				"error" .. TAG .. "The native remap reload raised: broke.")
			local log = lines('[_meta]\nschema_version = 1\n[layers.nav.all]\n"KeyA" = "format_disk"\n')
			has(log, "warn" .. TAG .. "Refused: unknown_action (nav.all.KeyA) — ")
			has(log, "error" .. TAG .. "The navigation layer was not saved to '" .. path .. "'.")
		end)
		local unknown = capture(function() Save.layer_keys({ tap_hold = { keys = function() return "none" end } }, {}, "") end)
		helpers.assert_eq(unknown, { "warn" .. TAG .. "The tap-hold keys are unknown, so no layer key is marked: none." })
	end)

	helpers.it("marks a save the configuration folder moved away from as stale", function()
		with_dir(function(dir)
			local result = Save.save(state_for(dir), { text = read_file(FIXTURE), ctx = Save.load_context(SHARED_ROOT),
				config_dir = dir, current = function() return false end })
			helpers.assert_eq({ result.saved, result.applied, result.stale }, { true, false, true })
		end)
	end)
end

local function register_studio()
	local ctx = Save.load_context(SHARED_ROOT)

	helpers.it("marks the keys whose hold enters the layer, sorted", function()
		local layer = require("layouts.engine.layers.preset").read(SHARED_ROOT,
			require("core.text.engine.toml_codec").decode).layer_id
		local Engine = require("tap_hold.engine.engine")
		local keys = { space = { hold_layer = layer }, caps_lock = { hold_layer = layer },
			tab = { hold_layer = layer }, left_shift = { hold_layer = layer }, enter = { hold_layer = layer },
			left_alt = { hold_layer = "other" }, right_alt = "plain", unknown_key = { hold_layer = layer } }
		local state = { tap_hold = { keys = function() return keys end }, tap_hold_engine = Engine }
		helpers.assert_eq(Save.layer_keys(state, ctx, SHARED_ROOT),
			{ "CapsLock", "Enter", "ShiftLeft", "Space", "Tab" })
		helpers.assert_eq(Save.layer_keys({ tap_hold = state.tap_hold, tap_hold_engine = { KEY_CODES = {} } },
			ctx, SHARED_ROOT), {}, "the daemon's engine names the keys")
		local failing = { tap_hold = { keys = function() error("not ready") end }, tap_hold_engine = Engine }
		helpers.assert_eq(Save.layer_keys(failing, ctx, SHARED_ROOT), {})
		helpers.assert_eq(Save.layer_keys({ tap_hold = { keys = function() return "none" end },
			tap_hold_engine = Engine }, ctx, SHARED_ROOT), {})
	end)

	-- The macOS and Windows suites read the same file for their own key.
	helpers.it("names the recommended layer key the shared table gives Linux", function()
		local corpus = require("core.text.engine.json").decode(read_file(LAYER_KEYS))
		local loaded = require("tap_hold.engine.loader").load_document(SHARED_ROOT .. "/tap_hold/data/defaults.toml",
			{ tap_hold = { inherit_defaults = true } })
		local state = { tap_hold = { keys = function() return loaded.keys end },
			tap_hold_engine = require("tap_hold.engine.engine") }
		helpers.assert_eq(Save.layer_keys(state, ctx, SHARED_ROOT), corpus.recommended_layer_keys.linux)
	end)

	helpers.it("shows the studio window the user's layer and the first key entering it", function()
		with_dir(function(dir)
			local layer = require("layouts.engine.layers.preset").read(SHARED_ROOT,
				require("core.text.engine.toml_codec").decode).layer_id
			local state = state_for(dir, { keys = function() return { space = { hold_layer = layer } } end })
			state.tap_hold_engine = require("tap_hold.engine.engine")
			local handle = assert(io.open(dir .. "/layers.toml", "wb"))
			handle:write(read_file(FIXTURE))
			handle:close()
			local nav = Save.studio_nav(state)
			helpers.assert_eq(nav.hold, "Space")
			helpers.assert_eq(nav.text, read_file(FIXTURE))
			os.remove(dir .. "/layers.toml")
			helpers.assert_true(Save.studio_nav(state).text ~= read_file(FIXTURE), "else the preset")
		end)
	end)
end

helpers.describe("Linux navigation layer save answers", function()
	register_apply()
	register_studio()
	register_defaults()
	register_log()
end)
