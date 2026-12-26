--- tests/unit/keyboard/engine/layers/test_nav_layer_save_refusals.lua

--- ==============================================================================
--- MODULE: Navigation Layer Save Refusals (macOS)
--- DESCRIPTION:
--- What a person is told when « Apply the navigation layer » cannot finish: each
--- refusal names its cause, and a layer that is saved but not running is never
--- reported as applied.
---
--- COVERAGE:
--- 1. Without a remap facade, layer data or a configuration folder, nothing is
---    written and the answer names what is missing.
--- 2. A folder that changes during the save stops the steps that follow it.
--- 3. A regeneration or a wheel owner that refuses or raises leaves the file
---    saved, and says which of the two did not follow.
--- ==============================================================================

local helpers  = require("tests.helpers")
local Recorded = require("tests.support.keyboard.recorded_module")

local FIXTURE = helpers.shared("tests/corpus/layer_editor/edited_layers.toml")
local CHANNEL = "keymap.nav_layer_save"
local INVALID = '[_meta]\nschema_version = 1\n[layers.nav.all]\n"KeyA" = "format_disk"\n'





-- ====================================
-- ====================================
-- ======= 1/ Doubles and setup =======
-- ====================================
-- ====================================

--- The file adapter's surface over real files; world.after_write runs once published.
local function file_system(world)
	local function read(path)
		local handle = io.open(path, "rb")
		if not handle then return nil, "absent" end
		local content = handle:read("*a")
		handle:close()
		return content, "ok"
	end
	local function publish(path, content, expected)
		local actual, status = read(path)
		if status ~= expected.status or actual ~= expected.content then return false, "source changed" end
		if world.refuse_write then return false, world.refuse_write end
		world.writes = world.writes + 1
		Recorded.write_file(path, content)
		if world.after_write then world.after_write() end
		return true
	end
	return {
		read_with_status = read, write_if_unchanged = publish, write_if_unchanged_admitted = publish,
		write = function() error("the save must publish against the content it read") end,
	}
end

--- Runs one scenario against the real save, with native doubles.
--- @param scenario function(save, world, log)
local function with_save(scenario)
	Recorded.with_folder({ "layers.toml" }, function(dir)
		local world = { writes = 0, regenerations = 0, reconciles = 0, notices = 0 }
		world.config_dir = function() return dir end
		world.shared_root = function() return helpers.shared() end
		world.on_regenerate = function() return true end
		world.on_reconcile = function() return true end
		world.on_notify = function() return true end
		world.dir = dir
		world.karabiner = { regenerate = function(done)
			world.regenerations, world.done = world.regenerations + 1, done
			return world.on_regenerate()
		end }
		Recorded.with("keyboard.engine.layers.nav_layer_save", {
			["core.i18n.engine.i18n"] = { get = function(key) return key end },
			["core.fs.engine.paths"] = {
				shared_root = function() return world.shared_root() end,
				shared = function(rel) return helpers.shared(rel) end,
			},
			["settings.engine.paths"] = { get_config_dir = function() return world.config_dir() end },
			["core.fs.adapters.file_system"] = file_system(world),
			["shortcuts.engine.layer_wheel"] = { reconcile = function()
				world.reconciles = world.reconciles + 1
				return world.on_reconcile()
			end },
			["core.ui.engine.notifications"] = { notify = function()
				world.notices = world.notices + 1
				return world.on_notify()
			end },
		}, function(save, log)
			log.clear()
			scenario(save, world, log)
		end)
	end)
end

--- Applies the shared fixture through the layout editor's entry.
local function apply(save, world)
	return save.apply_text(Recorded.read_file(FIXTURE), { karabiner = world.karabiner })
end





-- ===========================
-- ===========================
-- ======= 2/ No write =======
-- ===========================
-- ===========================

helpers.describe("macOS navigation layer save refusals", function()
	helpers.it("writes nothing without the remap engine, the layer data or the folder", function()
		local no_facade = "the remap facade is unavailable"
		local no_folder = "the configuration folder is unknown"
		local cases = {
			{ why = "no options", opts = false, detail = no_facade },
			{ why = "options of another type", opts = "karabiner", detail = no_facade },
			{ why = "a facade of another type", opts = { karabiner = "karabiner" }, detail = no_facade },
			{ why = "a facade that cannot regenerate", opts = { karabiner = {} }, detail = no_facade },
			{ why = "unreadable layer data", shared_root = function() error("disk gone", 0) end,
				detail = "the layer data could not be read: disk gone" },
			{ why = "a folder lookup that raises", config_dir = function() error("no home", 0) end, detail = no_folder },
			{ why = "no folder", config_dir = function() return nil end, detail = no_folder },
			{ why = "a folder of another type", config_dir = function() return 5 end, detail = no_folder },
			{ why = "an empty folder", config_dir = function() return "" end, detail = no_folder },
		}
		for _, case in ipairs(cases) do
			with_save(function(save, world, log)
				world.shared_root = case.shared_root or world.shared_root
				world.config_dir = case.config_dir or world.config_dir
				local opts = case.opts
				if opts == nil then opts = { karabiner = world.karabiner } end
				local result = save.apply_text(Recorded.read_file(FIXTURE), opts or nil)
				helpers.assert_eq(result, { saved = false, applied = false,
					errors = { { code = "write_failed", detail = case.detail } } }, case.why)
				helpers.assert_eq(world.writes + world.regenerations + world.reconciles, 0, case.why)
				helpers.assert_eq(log.count("start"), 1, "the attempt is announced: " .. case.why)
				helpers.assert_eq(log.text("error"), "The navigation layer was not applied: " .. case.detail .. ".")
				helpers.assert_eq(log.lines[1].channel, CHANNEL)
			end)
		end
	end)

	helpers.it("names the binding and the file of a layer it refuses", function()
		with_save(function(save, world, log)
			local result = save.apply_text(INVALID, { karabiner = world.karabiner })
			helpers.assert_eq(result.saved, false)
			helpers.assert_eq(result.applied, false)
			helpers.assert_eq(result.errors[1].key, "KeyA")
			helpers.assert_contains(log.text("warn"), "unknown_action (nav.all.KeyA)")
			helpers.assert_contains(log.text("error"), world.dir .. "/layers.toml")
			log.clear()
			-- An error of the whole file sits in no layer, section or key.
			helpers.assert_eq(save.apply_text(nil, { karabiner = world.karabiner }).errors[1].code, "invalid_payload")
			helpers.assert_contains(log.text("warn"), "invalid_payload (..)")
			helpers.assert_eq(world.regenerations + world.reconciles, 0)
		end)
	end)

	helpers.it("reports a write the disk refuses and regenerates nothing", function()
		with_save(function(save, world)
			world.refuse_write = "read-only volume"
			local result = apply(save, world)
			helpers.assert_eq(result.saved, false)
			helpers.assert_eq(result.errors, { { code = "write_failed", detail = "read-only volume" } })
			helpers.assert_eq(world.regenerations + world.reconciles, 0)
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Saved, not running =======
-- =====================================
-- =====================================

helpers.describe("macOS navigation layer saved but not applied", function()
	helpers.it("stops at the step where the configuration folder changed", function()
		local cases = {
			{ after = "after_write", regenerations = 0, reconciles = 0, warned = true },
			{ after = "on_regenerate", regenerations = 1, reconciles = 0 },
			{ after = "on_reconcile", regenerations = 1, reconciles = 1 },
		}
		for _, case in ipairs(cases) do
			for _, elsewhere in ipairs({ function() return "/elsewhere" end, function() error("gone", 0) end }) do
				with_save(function(save, world, log)
					world[case.after] = function()
						world.config_dir = elsewhere
						return true
					end
					local result = apply(save, world)
					helpers.assert_eq(result, { saved = true, applied = false, errors = {} }, case.after)
					helpers.assert_eq(world.regenerations, case.regenerations, case.after)
					helpers.assert_eq(world.reconciles, case.reconciles, case.after)
					helpers.assert_eq(log.count("success"), 0, "a layer for another folder is no success")
					helpers.assert_eq(log.text("warn"):find("destination changed", 1, true) ~= nil, case.warned == true)
				end)
			end
		end
	end)

	helpers.it("tells the owner of the save which file it left behind", function()
		with_save(function(save, world)
			local result = save.save({ text = Recorded.read_file(FIXTURE), ctx = save.load_context(),
				config_dir = world.dir, file_adapter = require("core.fs.adapters.file_system"),
				karabiner = world.karabiner, current = function() return false end })
			helpers.assert_eq(result, { saved = true, applied = false, errors = {}, path = world.dir .. "/layers.toml" })
		end)
	end)

	helpers.it("reports a regeneration that is refused or raises", function()
		local cases = {
			{ answer = function() return true end, applied = true },
			{ answer = function() return false end, applied = false },
			{ answer = function() return "later" end, applied = false },
			{ answer = function() error("no lease", 0) end, applied = false, cause = "request raised: no lease" },
		}
		for _, case in ipairs(cases) do
			with_save(function(save, world, log)
				world.on_regenerate = case.answer
				local result = apply(save, world)
				helpers.assert_eq(result.saved, true)
				helpers.assert_eq(result.applied, case.applied)
				helpers.assert_eq(world.reconciles, 1, "the wheel follows the file, not the regeneration")
				helpers.assert_eq(log.count("success"), case.applied and 1 or 0)
				helpers.assert_eq(log.text("error"):find("regeneration was refused", 1, true) ~= nil, not case.applied)
				helpers.assert_eq(log.text("error"):find("request raised", 1, true) ~= nil, case.cause ~= nil)
				if case.cause then helpers.assert_contains(log.text("error"), case.cause) end
			end)
		end
	end)
end)

helpers.describe("macOS navigation layer save, late answers", function()
	helpers.it("logs a late failure, and the notice that could not be shown", function()
		with_save(function(save, world, log)
			apply(save, world)
			log.clear()
			world.done(false, "cli failed")
			helpers.assert_contains(log.text("warn"), "not deployed yet: cli failed")
			helpers.assert_eq(log.count("error"), 0, "the person was told")
			world.on_notify = function() return false, "notifications are off" end
			world.done(false, "cli failed")
			helpers.assert_eq(world.notices, 2)
			helpers.assert_contains(log.text("error"), "notifications are off")
		end)
	end)

	helpers.it("logs a wheel owner that refuses or raises, and keeps the layer applied", function()
		local cases = {
			{ answer = function() return true end, warns = 0, errors = 0 },
			{ answer = function() return false end, warns = 1, errors = 0 },
			{ answer = function() return nil end, warns = 1, errors = 0 },
			{ answer = function() error("tap lost", 0) end, warns = 0, errors = 1, cause = "tap lost" },
		}
		for _, case in ipairs(cases) do
			with_save(function(save, world, log)
				world.on_reconcile = case.answer
				helpers.assert_eq(apply(save, world).applied, true)
				helpers.assert_eq(log.count("warn"), case.warns)
				helpers.assert_eq(log.count("error"), case.errors)
				helpers.assert_contains(log.text("error"), case.cause or "")
			end)
		end
	end)
end)





-- =======================================
-- =======================================
-- ======= 4/ The key of the layer =======
-- =======================================
-- =======================================

helpers.describe("macOS navigation layer key", function()
	helpers.it("reads a key's ISO override only where it names the field", function()
		with_save(function(save)
			local override = { hs = 50, macos_iso = { hs = 10 }, karabiner = "ansi" }
			helpers.assert_eq(save.iso_field(override, "hs"), 10)
			helpers.assert_eq(save.iso_field(override, "karabiner"), "ansi", "the override is silent on this field")
			helpers.assert_eq(save.iso_field({ hs = 50, macos_iso = "hs" }, "hs"), 50, "a malformed override is ignored")
			helpers.assert_eq(save.iso_field({ hs = 50 }, "hs"), 50)
		end)
	end)

	helpers.it("lists the holding keys of the board in order, and leaves the others out", function()
		with_save(function(save, world, log)
			local holds = { b = "layer", a = "layer", c = "none", fn = "layer" }
			local codes = save.layer_keys(save.load_context(), {
				TAP_HOLD_KEYS = {
					{ id = "b", from = { key_code = "tab" } }, { id = "a", from = { key_code = "caps_lock" } },
					{ id = "c", from = { key_code = "escape" } }, { id = "fn", from = { key_code = "no_such_key" } },
				},
				get_hold_action = function(id) return holds[id] end,
			})
			helpers.assert_eq(codes, { "CapsLock", "Tab" })
			helpers.assert_eq(log.count("debug"), 1)
			helpers.assert_contains(log.text("debug"), "'fn'")
			helpers.assert_eq(save.layer_keys(save.load_context(), {}), {}, "no tap-hold key, no layer key")
			helpers.assert_eq(world.writes, 0)
		end)
	end)

	helpers.it("refuses to show the layer without the remap engine", function()
		with_save(function(save)
			for _, opts in ipairs({ false, "karabiner", {}, { karabiner = "karabiner" }, { karabiner = {} } }) do
				local ok, err = pcall(save.studio_nav, opts or nil)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(err, "the remap facade is unavailable")
			end
		end)
	end)
end)
