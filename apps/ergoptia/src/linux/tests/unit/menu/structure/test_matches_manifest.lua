--- tests/unit/menu/structure/test_matches_manifest.lua

--- ==============================================================================
--- MODULE: The Menu the User Sees Is the Menu the Manifest Declares
--- DESCRIPTION:
--- Builds the whole tray with the daemon's own builder and checks, row by row,
--- that every entry the manifest promises this platform actually appears.
---
--- WHY THIS AND NOT ANOTHER STATIC GATE:
--- The cross-driver gates in {tools.test} read the manifest and the SOURCE. They
--- catch a manifest that promises a row no handler answers, and a driver that
--- builds rows no manifest describes. What neither can see is the third case:
--- a handler that exists, is registered, is reached — and appends nothing,
--- because a guard above it returned early, a context key was misspelled, or the
--- row it builds is conditional on state the daemon never sets. That row is
--- declared, handled, and invisible, and every gate stays green.
---
--- It happened. The gestures submenu declared eleven rows and rendered one; the
--- hotstrings dynamic category was a greyed "(aucun groupe chargé)" while the
--- engine behind it was expanding dates. Both were found by reading, not by a
--- test, because no test ever built the menu and looked at it.
---
--- WHAT IT CHECKS, AND WHAT IT CANNOT:
--- Only rows the RENDERER materialises with a label it owns — `action`, `group`,
--- `section_header`, `list`. A `dynamic` row's rows are the handler's to name,
--- and a `feature` or `toggle` row is built by the caller by contract, so
--- neither has a label this test could look for. Those stay with the
--- bijection ratchet, which asks the narrower question of whether a handler is
--- registered at all.
---
--- WHY IT LIVES IN THE DRIVER SUITE:
--- It needs the driver to actually run. That also means it runs on every
--- distribution's LuaJIT in CI, on a real Linux, rather than against a regex.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The application folder under every XDG base, from the shared registry.
local FOLDER = require("core.fs._generated.app_dirs").linux.folder_name

-- Rebound rather than required: `infra.manifest_menu` captures the i18n MODULE
-- TABLE when it is loaded, and tests/unit/core/i18n/test_persistence.lua wipes
-- `package.loaded["core.i18n.engine.i18n"]` nine times. Whichever of them ran first, the
-- renderer would then be resolving labels against an i18n instance this file
-- cannot see, and every comparison below would be between two different
-- catalogues. Production is unaffected — `set_locale` mutates the module in
-- place and nothing there ever wipes the cache — so this is the harness being
-- made to agree with itself, not a defect being worked around.
local ManifestMenu = helpers.load_module("menu.engine.manifest_menu")
local i18n         = require("core.i18n.engine.i18n")

-- The platform token this driver is declared under in the manifest.
local PLATFORM = "linux"

-- Row types the shared renderer materialises itself, with a label it resolves
-- from the manifest's own i18n key. Every other type is built by a handler or by
-- the caller, and carries no label this test could look for.
local RENDERED_TYPES = { action = true, group = true, section_header = true }

-- Sections the tray draws only for state the whole-tray fixture does not hold.
-- Each is certified by its own test, which builds the tray with that state.
local STATE_GATED_SECTIONS = {
	-- Drawn only when the user registry holds a profile (llm_profile_custom_present),
	-- a section header since 2026-11; the profile-headings cases of
	-- tests/unit/ai/engine/settings/test_profile_preferences_canonical_prompt_profiles.lua
	-- draw it, and prove it absent with an empty registry.
	llm_profile_custom_heading = true,
}

--- Whether the manifest declares a row for this platform.
--- @param row table
--- @return boolean
local function visible(row)
	if type(row.platforms) ~= "table" then return true end
	for _, platform in ipairs(row.platforms) do
		if platform == PLATFORM then return true end
	end
	return false
end

--- Every title in a built menu tree, flattened.
--- @param items table
--- @param out table|nil
--- @return table
local function all_titles(items, out)
	out = out or {}
	for _, item in ipairs(items or {}) do
		if type(item.title) == "string" then out[#out + 1] = item.title end
		if type(item.menu) == "table" then all_titles(item.menu, out) end
	end
	return out
end

--- Finds the first rendered row with an exact title.
--- @param items table
--- @param title string
--- @return table|nil
local function find_item(items, title)
	for _, item in ipairs(items or {}) do
		if item.title == title then return item end
		-- Absent native owners retain the declared inert child and its exact reason.
		local reasoned = nil
		for _, key in ipairs({ "llm_native_parent_linux", "agent_native_parent" }) do
			for _, declaration in ipairs(ManifestMenu.get_array(key) or {}) do
				if declaration.type == "group" and i18n.get(declaration.i18n) == title
					and type(declaration.disabled_reason_key) == "string" then
					local projected = ManifestMenu.render_rows({ { label = title, disabled = true,
						disabled_reason_key = declaration.disabled_reason_key } }, "absent-parent-selection")
					if #projected == 1 then reasoned = projected[1].title end
				end
			end
		end
		if item.disabled == true and reasoned ~= nil and item.title == reasoned then return item end
		local nested = type(item.menu) == "table" and find_item(item.menu, title) or nil
		if nested then return nested end
	end
	return nil
end

-- The provider list is genuine, while its entries file belongs to this fixture.
-- Fresh backend and builder modules must capture this exact private owner, not
-- a prior module whose source path or cached entries belong to another test.
local API_SOURCE_MODULES = {
	"ai.engine.settings.api_entries", "ai.ui.menu.backend_rows", "menu.ui.builder.builder",
}

--- Builds with a genuine private API source and restores the complete module cohort.
--- @param scenario function Receives the actual builder, entries owner and source path.
--- @return any
local function with_api_source(scenario)
	local path = os.tmpname()
	local source = '{"version":1,"active_id":"","entries":[]}\n'
	local previous = {}
	for _, name in ipairs(API_SOURCE_MODULES) do previous[name] = rawget(package.loaded, name) end
	local file
	local ok, result = xpcall(function()
		file = assert(io.open(path, "wb"))
		assert(file:write(source)); assert(file:close()); file = nil
		for _, name in ipairs(API_SOURCE_MODULES) do rawset(package.loaded, name, nil) end
		local entries = require("ai.engine.settings.api_entries")
		entries._set_path_for_test(path)
		require("ai.ui.menu.backend_rows")
		local builder = require("menu.ui.builder.builder")
		return scenario(builder, entries, path)
	end, debug.traceback)
	local closed = true
	if file then
		local close_ok, close_receipt = pcall(file.close, file)
		closed = close_ok and close_receipt == true
	end
	for _, name in ipairs(API_SOURCE_MODULES) do rawset(package.loaded, name, previous[name]) end
	for _, owned_path in ipairs({ path, path .. ".corrupt" }) do
		local owned = io.open(owned_path, "rb")
		if owned then assert(owned:close()); assert(os.remove(owned_path)) end
	end
	for _, name in ipairs(API_SOURCE_MODULES) do
		helpers.assert_true(rawequal(rawget(package.loaded, name), previous[name]), name)
	end
	helpers.assert_eq(closed, true, "the private seed descriptor closes on every exit")
	if not ok then error(result, 0) end
	return result
end

-- The complete tray requires the actual live-mode reader, not a fabricated state.
-- Its profiles read an owned physical neutral source through the real preference
-- transaction preview; engine initialization and native output are not exercised.
local LIVE_SOURCE_MODULES = {
	"ai.engine.preferences", "ai.engine.settings.profile_settings", "ai.engine.prediction.engine",
	-- Settings cache source values, and Agent rows retain that actual module table.
	"ai.engine.settings.agent_settings", "ai.ui.menu.agent_rows",
}

-- The agent reads on: an off category greys every row of its submenu and drops
-- its frames (category-off rule), and this certification walks every row.
local AGENT_ON_SOURCE = '[llm]\nagent_mode = "auto"\n'

local function with_live_source(context, scenario)
	if type(context.llm) ~= "table" or context.llm.get_live ~= nil then return scenario() end
	local prior = {}; for _, name in ipairs(LIVE_SOURCE_MODULES) do prior[name] = rawget(package.loaded, name) end
	local old_read, old_write = context.llm.get_live, context.llm.set_live
	local path, preferences, owner = os.tmpname(), nil, { pending = function() return false end }
	local descriptor
	local acquired, result = false, nil
	local ok, detail = xpcall(function()
		descriptor = assert(io.open(path, "wb")); assert(descriptor:write(AGENT_ON_SOURCE)); assert(descriptor:close()); descriptor = nil
		for _, name in ipairs(LIVE_SOURCE_MODULES) do rawset(package.loaded, name, nil) end
		preferences = require("ai.engine.preferences")
		local bytes, status = require("core.text.engine.toml_codec.writer").read_classified(path)
		assert(status == "ok" and bytes == AGENT_ON_SOURCE)
		assert(preferences.acquire(owner)); acquired = true
		assert(preferences.with_configuration(owner, { status = status, content = bytes }, function()
			-- Independent physical input: the agent on, both systems Off, no model or excluded app.
			local settings = require("ai.engine.settings.agent_settings")
			for _, system in ipairs({ "system1", "system2" }) do
				helpers.assert_eq(settings.get_spec(system), "")
				local model, reason = settings.resolve(system)
				helpers.assert_nil(model)
				helpers.assert_eq(reason, "off")
			end
			helpers.assert_eq(#settings.get_disabled_apps(), 0)
			helpers.assert_eq(settings.get_mode(), "auto")
			local engine = require("ai.engine.prediction.engine")
			assert(engine.get_live() == nil)
			context.llm.get_live, context.llm.set_live = engine.get_live, engine.set_live
			result = scenario()
			return true
		end))
	end, debug.traceback)
	context.llm.get_live, context.llm.set_live = old_read, old_write
	local released, release_receipt = true, true
	if acquired then released, release_receipt = pcall(preferences.release, owner) end
	local closed, close_receipt = true, true
	if descriptor then closed, close_receipt = pcall(descriptor.close, descriptor) end
	for _, name in ipairs(LIVE_SOURCE_MODULES) do rawset(package.loaded, name, prior[name]) end
	local retained = io.open(path, "rb")
	if retained then assert(retained:close()); assert(os.remove(path)) end
	assert(released and release_receipt == true and closed and close_receipt == true)
	for _, name in ipairs(LIVE_SOURCE_MODULES) do
		helpers.assert_true(rawequal(rawget(package.loaded, name), prior[name]), name)
	end
	helpers.assert_true(rawequal(context.llm.get_live, old_read) and rawequal(context.llm.set_live, old_write))
	if not ok then error(detail, 0) end
	return result
end

--- Builds the real tray with a scoped entries source, retaining native callbacks.
--- @param context table
--- @return table
--- Builds with the actual ordered-pair owner over an owned neutral source.
--- Native editing is not exercised by this menu-shape fixture.
local function build_fixture_menu(context)
	local names = {"shortcuts.engine.key_combinations", "keyboard.engine.keys.combinations_scope", "keyboard.ui.menu_key_combinations",
		"core.fs.adapters.storage", "hotstrings.ui.hotstring_editor.bridge", "gestures.ui.conflicts",
		"core.i18n.engine.i18n", "menu.engine.manifest_menu"}
	local editor_directory, editor_source, editor_fs
	local original_getenv, original_i18n_safe = os.getenv, rawget(_G, "i18n_safe")
	local all_previous = {}; for name, value in pairs(package.loaded) do all_previous[name] = value end
	local saved = {}; for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	local ok, rows = pcall(function()
		local lfs = require("lfs"); editor_fs = lfs
		editor_directory = os.tmpname(); assert(os.remove(editor_directory)); assert(lfs.mkdir(editor_directory))
		assert(lfs.mkdir(editor_directory .. "/" .. FOLDER))
		editor_source = editor_directory .. "/" .. FOLDER .. "/storage.json"
		local seed = assert(io.open(editor_source, "wb"))
		assert(seed:write('{"hotstring_editor.default_section":"","future":{"keep":true}}\n')); assert(seed:close())
		os.getenv = function(name)
			if name == "XDG_CONFIG_HOME" then return editor_directory end
			return original_getenv(name)
		end
		rawset(package.loaded, "core.fs.adapters.storage", nil); rawset(package.loaded, "hotstrings.ui.hotstring_editor.bridge", nil)
		helpers.assert_eq(require("hotstrings.ui.hotstring_editor.bridge").get_pref("default_section"), "",
			"the real editor reads the independent neutral default-section source")
		local Paths = require("core.fs.engine.paths")
		local file = assert(io.open(Paths.shared("tap_hold/data/defaults.toml"), "rb"))
		local defaults = assert(require("core.text.engine.toml_codec").decode(file:read("*a"))); assert(file:close())
		local Pair = helpers.load_module("shortcuts.engine.key_combinations")
		context.is_paused = function() return false end
		-- Layout on pause / resume: a desktop listing no layout, so only « No change ».
		if context.pause_layout == nil then
			context.pause_layout = { switcher = function()
				return { backend = function() return "gnome" end, choices = function() return {} end,
					refresh = function() end }
			end }
		end
		context.gestures.is_assignable = function() return false end
		context.gestures.capture_parameter_source_guard = function() return function() return true end end
		local owner = Pair.new({keys = context.tap_holds.key_catalog(), hold_picker = defaults.tap_hold.hold_picker,
			route = function() return "/controlled/menu-certification.toml" end,
			files = {read_with_status = function() return nil, "absent" end},
			actions = context.gestures, is_paused = context.is_paused, changed = function() return true end})
		helpers.assert_true(Pair.set_instance(owner))
		package.loaded["keyboard.engine.keys.combinations_scope"] = {retry_restore = function() return true end,
			edit = function() error("menu-shape fixture cannot publish") end}
		package.loaded["keyboard.ui.menu_key_combinations"] = nil
		-- Native delegates retain module tables. This fixture's new producer must
		-- share the exact current locale/manifest cohort used by its assertions.
		package.loaded["core.i18n.engine.i18n"], package.loaded["menu.engine.manifest_menu"] = i18n, ManifestMenu
		helpers.load_module("gestures.ui.conflicts")
		local built = with_live_source(context, function()
			return with_api_source(function(builder) return builder.build(context) end)
		end)
		local source = assert(io.open(editor_source, "rb"))
		local content = source:read("*a"); assert(source:close())
		helpers.assert_eq(content, '{"hotstring_editor.default_section":"","future":{"keep":true}}\n',
			"the actual menu read preserves its independent editor source and foreign metadata")
		return built
	end)
	os.getenv = original_getenv
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	for name in pairs(package.loaded) do if all_previous[name] == nil then rawset(package.loaded, name, nil) end end
	for name, value in pairs(all_previous) do rawset(package.loaded, name, value) end
	rawset(_G, "i18n_safe", original_i18n_safe)
	-- Independent owned resources retire even when another native cleanup fails.
	-- Preserve the first exact native error and never return a successful build.
	local cleanup_ok, cleanup_error = true, nil
	local function cleanup(action)
		local retired, failure = pcall(action)
		if not retired and cleanup_ok then cleanup_ok, cleanup_error = false, failure end
	end
	if editor_directory then cleanup(function()
		local lfs = editor_fs
		for file in lfs.dir(editor_directory .. "/" .. FOLDER) do
			if file ~= "." and file ~= ".." then assert(os.remove(editor_directory .. "/" .. FOLDER .. "/" .. file)) end
		end
		assert(lfs.rmdir(editor_directory .. "/" .. FOLDER)); assert(lfs.rmdir(editor_directory))
	end) end
	helpers.assert_true(rawequal(rawget(_G, "i18n_safe"), original_i18n_safe))
	for _, name in ipairs(names) do helpers.assert_true(rawequal(rawget(package.loaded, name), saved[name]), name) end
	helpers.assert_true(rawequal(os.getenv, original_getenv))
	if not cleanup_ok then error(cleanup_error, 0) end
	if not ok then error(rows, 0) end
	return rows
end

--- Composes both genuine native source owners for the whole-tray fixture.
local function build_full_menu(context)
	return build_fixture_menu(context)
end

--- A menu context complete enough for every submenu to build.
---
--- Stubs rather than real modules: this test asks whether the BUILDER renders
--- what the manifest declares, and a real module that happens to be unavailable
--- on the test host would answer a different question — one about the host.
--- @return table
local function full_context()
	local function noop() end
	return {
		_version = "9.9.9",
		-- The API backend reaches the real provider-list builder. Without this
		-- collaborator the whole-tray fixture takes the unavailable-LLM branch
		-- before any declared API control can be rendered.
		llm = {
			is_enabled  = function() return true end,
			toggle      = noop,
			get_backend = function() return "api" end,
			set_backend = noop,
		},
		config = {
			get_groups         = function() return {} end,
			is_group_enabled   = function() return true end,
			toggle_group       = noop,
			is_section_enabled = function() return true end,
			toggle_section     = noop,
			set_all_sections   = noop,
			get_category       = function() return nil end,
			reload             = noop,
			enable_all         = noop,
			disable_all        = noop,
		},
		shortcuts = {
			is_enabled          = function() return true end,
			toggle              = noop,
			is_caps_word_active = function() return false end,
			toggle_caps_word    = noop,
			transform_uppercase = noop,
			transform_lowercase = noop,
			transform_titlecase = noop,
			select_word         = noop,
			select_line         = noop,
			paste_plain         = noop,
			wrap_selection      = noop,
			get_wrap_pairs      = function() return { ["("] = { left = "(", right = ")" } } end,
			get_wrap_pair_list  = function() return { { left = "(", right = ")" } } end,
		},
		gestures = {
			-- The cached native status producer already consumed these collaborators.
			-- A neutral reader and genuine defaults describe fixture state only.
			DEFAULT_GESTURES = require("gestures.engine.manager").DEFAULT_GESTURES,
			is_reading     = function() return false end,
			get_action_label = require("gestures.engine.manager").get_action_label,
			slot_label     = require("gestures.engine.manager").slot_label,
			is_enabled     = function() return true end,
			toggle         = noop,
			get_action     = function() return nil end,
			set_action     = noop,
			get_slots      = function() return {} end,
			get_sg_names   = function() return {} end,
			-- Each swipe slot's mode and step rows, read from the genuine defaults:
			-- without them the slot submenus drop the sensitivity header.
			MODE_SINGLE           = require("gestures.engine.manager").MODE_SINGLE,
			MODE_INCREMENTAL      = require("gestures.engine.manager").MODE_INCREMENTAL,
			DEFAULT_MODES         = require("gestures.engine.manager").DEFAULT_MODES,
			DEFAULT_SENSITIVITIES = require("gestures.engine.manager").DEFAULT_SENSITIVITIES,
			get_mode        = function(slot) return require("gestures.engine.manager").DEFAULT_MODES[slot] end,
			get_sensitivity = function(slot) return require("gestures.engine.manager").DEFAULT_SENSITIVITIES[slot] end,
			set_mode        = noop,
			set_sensitivity = noop,
		},
		-- `keystats`, which is what _build_metrics reads. Named `metrics` in a
		-- first draft, and the metrics submenu then collapsed to "(métriques non
		-- disponibles)" — three manifest rows reported missing for a reason that
		-- was in the stub, not the driver.
		keystats = {
			is_enabled        = function() return true end,
			toggle            = noop,
			get_session_stats = function() return { keystrokes = 0, words = 0, duration_ms = 0 } end,
			get_wpm           = function() return 0 end,
			get_ngrams        = function() return {} end,
			get_app_stats     = function() return {} end,
			get_privacy_state = function() return {} end,
			flush             = noop,
		},
		-- The tap-hold manager (platform/remap/tap_hold_manager). It replaced the
		-- kanata stub on 2026-09-24, when the tap-holds moved into the daemon:
		-- without it _build_tap_holds renders a disabled title and every row the
		-- manifest declares in tap_holds_menu goes unchecked.
		tap_holds = {
			is_enabled    = function() return true end,
			file_enabled  = function() return true end,
			feature_enabled = function() return true end,
			set_enabled   = noop,
			keys          = function() return {} end,
			-- The shared builder, so every hold picker holds at least « none ».
			hold_options  = function() return require("tap_hold.engine.hold_options").build({}) end,
			tap_actions   = function() return {} end,
			tap_dance_fields = function() return require("tap_hold.engine.loader").tap_dance_fields() end,
			-- Without the delays every key's submenu was refused, and nothing here
			-- looked at the rows inside one.
			global_seconds = function() return 0 end,
			has_own_delay = function() return false end,
			-- The shipped catalogue, so both hand lists have their rows.
			key_catalog   = function()
				return require("tap_hold.engine.key_catalog").load(
					require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml"), "linux", require("core.fs.engine.file_head").read)
			end,
		},
		dyn_hotstrings = {
			is_enabled      = function() return true end,
			set_enabled     = noop,
			get_rules_count = function() return 0 end,
			active_count    = function() return 0 end,
			-- Two independent sections make the declared order controls reachable.
			rule_families   = function() return {
				{ id = "date_fr", section = "datefr", label = "French date", enabled = true },
				{ id = "date", section = "date", label = "International date", enabled = true },
			} end,
			-- The programmable row reads the source problem when it is drawn.
			user_code_problem = function() return nil end,
			set_rule_enabled = noop,
		},
	}
end




-- =================================================================
-- =================================================================
-- ======= 1/ Every declared row is on screen ======================
-- =================================================================
-- =================================================================

--- Decorates a cache-restoration case with an absent genuine native owner.
--- The inner component journal must retire its actual inserted module entry;
--- this outer finally restores the pre-test identity, including false/absence.
--- @param body function Original complete restoration test body.
--- @return function Protected registered test body.
local function with_uncached_ai_parent(body)
	return function()
		local previous = rawget(package.loaded, "ai.ui.menu.parent")
		local ok, result = xpcall(function()
			package.loaded["ai.ui.menu.parent"] = nil
			body()
			helpers.assert_nil(rawget(package.loaded, "ai.ui.menu.parent"),
				"the inner component journal removes the genuine newly inserted owner")
		end, debug.traceback)
		package.loaded["ai.ui.menu.parent"] = previous
		if not ok then error(result, 0) end
		helpers.assert_true(rawequal(rawget(package.loaded, "ai.ui.menu.parent"), previous),
			"the outer finally restores the exact original native owner cache state")
	end
end

--- Observes the actual inserted owner at its registered Agent construction seam.
--- The original fresh builder must consume this table; a disconnected cached
--- upvalue gives zero calls. Every observation forwards the genuine owner.
--- @param body function Builds with the existing real native builder fixture.
--- @return table rows
local function with_actual_ai_parent_probe(body)
	local owner = require("ai.ui.menu.parent")
	local begin, agent_calls = owner.begin, 0
	owner.begin = function(renderer, kind, ...)
		if kind == "agent" then agent_calls = agent_calls + 1 end
		return begin(renderer, kind, ...)
	end
	local ok, rows = xpcall(body, debug.traceback)
	owner.begin = begin
	if not ok then error(rows, 0) end
	helpers.assert_eq(agent_calls, 1, "the fresh actual builder consumes the inserted native Agent owner exactly once")
	helpers.assert_true(rawequal(rawget(package.loaded, "ai.ui.menu.parent"), owner),
		"the native construction uses the actual newly inserted cache entry")
	return rows
end

--- Runs a component scenario under the independently published Agent declaration.
--- Public-policy scenarios keep the actual current declaration unchanged.
--- Every setup step and the body are protected; cache/global/source identities
--- are restored even if setup, fixture decoding or a completed scenario throws.
--- @param component boolean Use the recorded available declaration for coverage.
--- @param body function Scenario accepting the actual renderer and declaration.
--- @return any result
local function with_agent_declaration(component, body)
	local previous = {}; for name, value in pairs(package.loaded) do previous[name] = value end
	local original_getenv, original_i18n_safe = os.getenv, rawget(_G, "i18n_safe")
	local renderer, build, group_row, root, top, agent_index, public_agent, file
	local ok, result = xpcall(function()
		-- Use the same genuine locale/manifest cohort as all original assertions.
		package.loaded["core.i18n.engine.i18n"], package.loaded["menu.engine.manifest_menu"] = i18n, ManifestMenu
		renderer = require("menu.engine.manifest_menu")
		build, group_row = renderer.build, renderer.group_row
		root = renderer.get_root(); top = root and root.top_level
		helpers.assert_type(top, "table", "the actual top-level declaration must exist")
		for index, row in ipairs(top) do
			if row.id == "agent" then
				helpers.assert_nil(agent_index, "the actual Agent declaration must be unique")
				agent_index, public_agent = index, row
			end
		end
		helpers.assert_type(public_agent, "table", "the actual Agent declaration must exist")
		if component then
			-- Existing shared source fixture, published at 1028f6bd: not output
			-- expectations, current availability or a synthetic owner/engine.
			file = assert(io.open(helpers.driver_root()
				.. "/tests/support/fixtures/agent_available_top_level_published_1028.json", "rb"))
			local contents = assert(file:read("*a")); assert(file:close()); file = nil
			local available = require("core.text.engine.json").decode(contents)
			helpers.assert_type(available, "table", "the published declaration must decode")
			helpers.assert_eq(available.id, "agent", "the historical source owns only Agent")
			helpers.assert_eq(available.boot_deferred, true, "the published boot shell mark is retained")
			local fields = 0
			for key in pairs(available) do
				helpers.assert_true(key == "id" or key == "boot_deferred",
					"the fixture cannot introduce readiness or owner fields")
				fields = fields + 1
			end
			helpers.assert_eq(fields, 2, "the independently published declaration has exactly two fields")
			top[agent_index] = available
		end
		return body(renderer, top[agent_index], public_agent)
	end, debug.traceback)
	local closed, close_error = true, nil
	if file then closed, close_error = pcall(function() assert(file:close()) end) end
	if root and top then root.top_level = top end
	if top and agent_index and public_agent then top[agent_index] = public_agent end
	if renderer then renderer.build, renderer.group_row = build, group_row end
	os.getenv = original_getenv; rawset(_G, "i18n_safe", original_i18n_safe)
	for name in pairs(package.loaded) do if previous[name] == nil then rawset(package.loaded, name, nil) end end
	for name, value in pairs(previous) do rawset(package.loaded, name, value) end
	if not ok then error(result, 0) end
	if not closed then error(close_error, 0) end
	return result
end

helpers.describe("menu certification: published available component rows are rendered", function()

	local built = nil
	local titles = nil

	helpers.before_each(function()
		if built then return end
		built = with_agent_declaration(true, function()
			local context = full_context()
			-- The About submenu draws its version, channel, mode and frequency rows
			-- from the updater owner; without one they are absent.
			context.updater = {
				TIMING = require("updater.engine.manager").TIMING,
				get_channel = function() return "stable" end,
				get_check_interval = function() return 0 end,
				get_cached_release = function() return nil end,
				get_menu_label = function() return i18n.get("menu.about.check_for_updates") end,
				get_state = function() return "idle" end,
			}
			return build_full_menu(context)
		end)
		titles = {}
		for _, title in ipairs(all_titles(built)) do titles[title] = true end
	end)

	helpers.it("builds a tray at all", function()
		helpers.assert_true(#built > 0, "an empty tray means everything below asserts nothing")
		helpers.assert_true(#all_titles(built) > 40,
			"the menu is dozens of rows deep; a handful means most submenus refused "
				.. "to build and the coverage below is measuring their absence")
	end)

	helpers.it("renders every action, group and header the manifest promises Linux", function()
		local root = ManifestMenu and ManifestMenu.get_root() or nil
		helpers.assert_not_nil(root, "the manifest must load, or this test checks nothing")

		-- The complete fixture has no configured key, so these independent captions
		-- name the native tap and absent hold. Provider templates format their rows.
		local fixture_captions = {
			tap_hold_key_tap_caption = i18n.get("tap_hold.tap.none"),
			tap_hold_key_hold_caption = i18n.get("tap_hold.hold.none"),
			tap_hold_key_delay_caption = "0 ms",
			personal_default_label = i18n.get("common.none"),
			-- The genuine source scope above owns these independently chosen neutral values.
			agent_system_backend_current_caption = i18n.get("menu.agent.off"),
			agent_system_model_caption = "",
			agent_disabled_apps_count = "0",
			-- No configuration: both pause layouts are « No change ».
			layout_pause_caption = i18n.get("menu.layout.layout_auto"),
			layout_resume_caption = i18n.get("menu.layout.layout_auto"),
		}
		local checked, missing = 0, {}
		for menu_key in pairs(root) do
			local rows = ManifestMenu.get_array(menu_key)
			if type(rows) == "table" and not STATE_GATED_SECTIONS[menu_key] then
				for _, row in ipairs(rows) do
					local kind = row.type or ""
					if RENDERED_TYPES[kind] and visible(row) and type(row.i18n) == "string" then
						checked = checked + 1
						-- The renderer decorates a section header — `i18n.section`, not
						-- `i18n.get` — so comparing against the bare translation looks for
						-- a string the menu never contains. Resolved the same way the
						-- renderer resolves it, which is the only comparison that means
						-- anything.
						local label = (kind == "section_header")
							and i18n.section(row.i18n)
							or i18n.get(row.i18n)
						if row.caption_getter ~= nil then
							local caption = fixture_captions[row.caption_getter]
							helpers.assert_type(caption, "string", "every declared caption needs independent fixture state")
							if row.caption_format == "numbered" then
								-- Independently fill the declared old one-value caption; native bytes stay literal.
								label = label:gsub("{1}", function() return caption end)
							elseif row.caption_layout == "prefix" then
								helpers.assert_type(row.caption_joiner, "string")
								label = label .. row.caption_joiner .. caption
							elseif row.caption_layout == "suffix" then
								helpers.assert_type(row.caption_joiner, "string")
								label = caption .. row.caption_joiner .. label
							else label = string.format(label, caption) end
						end
						local shown = titles[label] == true
						if not shown and row.caption_count_policy ~= nil then
							-- « Raccourcis personnels (n) »: the renderer appends the
							-- count its policy reads, so the title starts with the label.
							for title in pairs(titles) do
								if title:sub(1, #label + 2) == label .. " (" then shown = true; break end
							end
						end
						if not shown then
							missing[#missing + 1] = menu_key .. "/" .. (row.id or row.i18n)
						end
					end
				end
			end
		end

		helpers.assert_true(checked > 0,
			"no row was examined — the projection is broken, not the menu, and a "
				.. "check that silently examines nothing is the failure this exists "
				.. "to prevent")
		helpers.assert_eq(#missing, 0,
			"the manifest declares these for Linux and the tray does not show them: "
				.. table.concat(missing, ", ")
				.. ". A row that is declared, handled and invisible passes every gate "
				.. "that reads only the manifest and the source.")
	end)

	helpers.it("(menu-item-ref) tags every bindable row it draws, each runnable or greyed", function()
		local Ref = require("menu.engine.item_ref")
		local root = ManifestMenu.get_root()
		local handle = assert(io.open(require("core.fs.engine.paths").shared(
			"tests/corpus/menu/menu_item_ref_untagged.json"), "rb"))
		local untagged = {}
		for _, key in ipairs(assert(require("core.text.engine.json").decode(handle:read("*a"))).linux) do
			untagged[key] = true
		end
		handle:close()
		local found = {}
		local function walk(rows)
			for _, row in ipairs(rows or {}) do
				local tag = ManifestMenu.row_ref(row)
				if tag then
					local base = tag:gsub("=.*$", "")
					found[base] = true
					-- A greyed row without a reason (the « native » value a platform
					-- cannot leave) refuses with the shared « greyed » reason.
					helpers.assert_true(type(row.fn) == "function" or type(row.menu) == "table" or row.disabled == true,
						tag .. " runs, opens its values, or is greyed")
				end
				walk(row.menu)
			end
		end
		walk(built)
		local drawn, missing = 0, {}
		for _, entry in ipairs(Ref.bindable_rows(root)) do
			if Ref.for_platform(entry.item, PLATFORM) or entry.item.unavailable == "grey" then
				local key = entry.menu_key .. "/" .. entry.row
				if untagged[key] then
					helpers.assert_true(not found[key], key .. " is tagged now: remove it from menu_item_ref_untagged.json")
				elseif found[key] then
					drawn = drawn + 1
				else
					missing[#missing + 1] = key
				end
			end
		end
		helpers.assert_true(#missing == 0, "drawn without their reference tag: " .. table.concat(missing, " "))
		helpers.assert_true(drawn > 150, "the tray draws its bindable rows (" .. drawn .. ")")
	end)

	helpers.it("does not advertise per-application settings without a profile model", function()
		local rows = ManifestMenu.get_array("apps_menu") or {}
		for _, row in ipairs(rows) do
			helpers.assert_true(not (visible(row) and row.id == "apps_per_app_config"),
				"Linux must not promise per-app settings until app identity, persistence, "
					.. "focus application, and restart restoration are implemented")
		end
	end)

	helpers.it("opens the personal-information editor from the production menu", function()
		local context = full_context()
		local opened = nil
		context.webview = {
			show = function(app_name)
				opened = app_name
				return true
			end,
		}
		local row = find_item(build_full_menu(context), i18n.get("menu.shortcuts.edit_personal_info"))
		helpers.assert_not_nil(row, "the shared editor must have a production caller")
		helpers.assert_true(type(row.fn) == "function")
		row.fn()
		helpers.assert_eq(opened, "personal_info_editor")
	end)

end)




-- =================================================================
-- =================================================================
-- ======= 2/ No submenu is a dead end =============================
-- =================================================================
-- =================================================================

helpers.describe("menu certification: no empty submenu", function()

	helpers.it("gives every submenu at least one row", function()
		local empty = {}

		local function walk(items, path)
			for _, item in ipairs(items or {}) do
				if type(item.menu) == "table" then
					local where = path .. "/" .. tostring(item.title)
					if #item.menu == 0 then empty[#empty + 1] = where end
					walk(item.menu, where)
				end
			end
		end
		walk(build_full_menu(full_context()), "")

		helpers.assert_eq(#empty, 0,
			"a submenu that opens onto nothing is worse than a missing one: the user "
				.. "cannot tell it apart from a feature that failed to load. "
				.. table.concat(empty, ", "))
	end)

	-- Arch field report of 2026-11-25: Shortcuts, Gestures and Hotstrings had a
	-- check on the root and Tap-Holds none, its receiver answering nil.
	for _, on in ipairs({ true, false }) do
		helpers.it("ticks the root Tap-Holds row like its siblings, feature=" .. tostring(on), function()
			local context = full_context()
			context.tap_holds.feature_enabled = function() return on end
			local row = find_item(build_full_menu(context), i18n.get("menu.tapholds.title"))
			helpers.assert_true(row ~= nil and type(row.menu) == "table", "the Tap-Holds row and its submenu")
			helpers.assert_eq(row.checked, on, "the parent shows the feature state its switch shows")
			helpers.assert_eq(row.menu[1].checked, on, "the switch, first row of the submenu")
		end)
	end

	-- Arch field report of 2026-11-25 (KDE Plasma, Wayland): with a feature off,
	-- every row of its submenu was greyed and followed by the same reason row,
	-- and Plasma could not scroll back to the first row, the switch itself.
	for _, case in ipairs({
		{ id = "shortcuts", title = "menu.shortcuts.title", off = function(ctx) ctx.shortcuts.is_enabled = function() return false end end },
		{ id = "gestures", title = "menu.gestures.title", off = function(ctx) ctx.gestures.is_enabled = function() return false end end },
		{ id = "tap_holds", title = "menu.tapholds.title", off = function(ctx) ctx.tap_holds.feature_enabled = function() return false end end },
		{ id = "gestures_on", title = "menu.gestures.title", off = function() end },
	}) do
		helpers.it("(tray-submenu-height) bounds every tray submenu, the " .. case.id .. " switch first", function()
			local Renderer = require("menu.engine.renderer")
			local limit = require("tray.adapters.menu").MAX_SUBMENU_ENTRIES
			local context = full_context()
			case.off(context)
			local built = build_full_menu(context)
			local shown = Renderer.fold_tall_menus(Renderer.with_reason_rows(built), limit)
			local tall = {}
			local function walk(items, path)
				if #items > limit then tall[#tall + 1] = path .. " (" .. #items .. ")" end
				for _, row in ipairs(items) do
					if type(row.menu) == "table" then walk(row.menu, path .. " > " .. tostring(row.title)) end
				end
			end
			walk(shown, "root")
			helpers.assert_eq(tall, {}, "every submenu fits the panel's screen")
			local group = find_item(shown, i18n.get(case.title))
			helpers.assert_true(group ~= nil and type(group.menu) == "table", "the feature's submenu")
			local switch = group.menu[1]
			helpers.assert_true(type(switch.fn) == "function" and type(switch.checked) == "boolean",
				"the first row is the feature's switch, live: " .. tostring(switch.title))
			local reasons = {}
			for _, row in ipairs(group.menu) do
				if type(row.title) == "string" and row.title:match("^    %S") then
					reasons[row.title] = (reasons[row.title] or 0) + 1
					helpers.assert_eq(reasons[row.title], 1, "a reason is said once per menu: " .. row.title)
				end
			end
		end)
	end

	-- The group builder handed the renderer's finished rows back as row data:
	-- none had a label, so « Rangées émulées » opened onto nothing.
	helpers.it("lists the four emulated row switches under « Rangées émulées »", function()
		local caption = i18n.get("menu.layout.emulated_rows")
		local found
		local function walk(items)
			for _, item in ipairs(items or {}) do
				if item.title == caption and type(item.menu) == "table" then found = item.menu end
				if type(item.menu) == "table" then walk(item.menu) end
			end
		end
		walk(build_full_menu(full_context()))
		helpers.assert_eq(type(found), "table", "the emulated rows submenu is drawn")
		local rows = { "number_row", "top_row", "home_row", "bottom_row" }
		helpers.assert_eq(#found, #rows, "one switch per emulated row")
		for index, row in ipairs(rows) do
			helpers.assert_eq(found[index].title, i18n.get("menu.layout.emulate_" .. row))
			helpers.assert_eq(type(found[index].fn), "function", row .. " can be switched")
			helpers.assert_eq(type(found[index].checked), "boolean", row .. " shows its state")
		end
	end)

end)


--- The model selector button, at any depth: its title starts with the API
--- emoji of the shared brand table (the full context selects the API backend).
local function selector_button(items)
	local emoji = require("ai.engine.api.backend_brands").emoji("api")
	for _, item in ipairs(items or {}) do
		if type(item.title) == "string" and item.title:sub(1, #emoji) == emoji then return item end
		local nested = selector_button(item.menu)
		if nested then return nested end
	end
	return nil
end

helpers.describe("menu certification: actual API context reachability", function()

	helpers.it("reaches the genuine provider children without running mutation callbacks", function()
		local context = full_context()
		local mutations = 0
		context.llm.toggle = function() mutations = mutations + 1 end
		context.llm.set_backend = function() mutations = mutations + 1 end
		helpers.assert_eq(context.llm.get_backend(), "api")
		with_api_source(function(mb)
			local menu = mb.build(context)
			local remote = require("ai.engine.api.api_remote")
			local entries = require("ai.engine.settings.api_entries")
			-- model-selector-page: the tray holds the one button; the providers
			-- an entry is added for are the page's.
			helpers.assert_nil(find_item(menu, i18n.get("menu.llm.api_add_entry")), "the tray lists no API provider")
			helpers.assert_not_nil(selector_button(menu), "the complete context must reach the model selector button")
			local page = require("ai.ui.menu.backend_rows").api_page(context.llm,
				{ prompt = function() end, error = function() end, info = function() end, confirm = function() end },
				function() end, { paused = false, is_paused = function() return false end })
			local providers = remote.providers()
			helpers.assert_true(#providers >= 16, "the actual shipped cloud catalogue must be reached")
			helpers.assert_eq(#page.providers, #providers)
			for index, provider in ipairs(providers) do
				helpers.assert_eq(page.providers[index].label, provider.label)
				helpers.assert_type(page.providers[index].run, "function")
			end
			helpers.assert_eq(page.providers[1].label, "OpenAI")
			helpers.assert_eq(page.providers[2].label, "Anthropic")
			helpers.assert_eq(page.providers[3].label, "Google Gemini")
			helpers.assert_true(rawequal(remote, package.loaded["ai.engine.api.api_remote"]))
			helpers.assert_true(rawequal(entries, package.loaded["ai.engine.settings.api_entries"]))
			helpers.assert_eq(mutations, 0, "building the whole tray must not change the runtime backend")
		end)
	end)

	helpers.it("keeps the genuine unavailable branch separate from the complete API context", function()
		local context = full_context()
		context.llm = nil
		local menu = build_full_menu(context)
		helpers.assert_nil(find_item(menu, i18n.get("menu.llm.api_add_entry")))
		helpers.assert_not_nil(find_item(menu, i18n.get("menu.llm.unavailable")))
		helpers.assert_not_nil(find_item(menu, i18n.get("menu.llm.ollama_start_hint")))
	end)

end)


helpers.describe("menu certification: private API source lifecycle", function()

	helpers.it("restores absent, false and genuine previous owners after successful and raised builds", function()
		local original, actual = {}, {}
		for _, name in ipairs(API_SOURCE_MODULES) do
			original[name] = rawget(package.loaded, name)
			actual[name] = require(name)
		end
		local ok, detail = pcall(function()
			for _, mode in ipairs({ "absent", "false", "existing" }) do
				local expected = {}
				for _, name in ipairs(API_SOURCE_MODULES) do
					if mode == "false" then expected[name] = false end
					if mode == "existing" then expected[name] = actual[name] end
					rawset(package.loaded, name, expected[name])
				end
				local menu = build_full_menu(full_context())
				helpers.assert_not_nil(selector_button(menu))
				local private_path
				local succeeded, raised = pcall(function()
					with_api_source(function(builder, entries, path)
						private_path = path
						helpers.assert_eq(entries.path(), path)
						helpers.assert_eq(#entries.list(), 0)
						helpers.assert_not_nil(selector_button(builder.build(full_context())))
						error("private API scope sentinel")
					end)
				end)
				helpers.assert_eq(succeeded, false)
				helpers.assert_contains(raised, "private API scope sentinel")
				helpers.assert_not_nil(private_path)
				helpers.assert_nil(io.open(private_path, "rb"))
				helpers.assert_nil(io.open(private_path .. ".corrupt", "rb"))
				for _, name in ipairs(API_SOURCE_MODULES) do
					helpers.assert_true(rawequal(rawget(package.loaded, name), expected[name]), name .. "/" .. mode)
				end
			end
		end)
		for _, name in ipairs(API_SOURCE_MODULES) do rawset(package.loaded, name, original[name]) end
		if not ok then error(detail, 0) end
	end)

	helpers.it("restores the genuine previous cohort after builder construction refuses", function()
		local previous = {}
		for _, name in ipairs(API_SOURCE_MODULES) do previous[name] = rawget(package.loaded, name) end
		local name = "menu.ui.builder.builder"
		local preload = rawget(package.preload, name)
		local private_path
		rawset(package.preload, name, function()
			private_path = assert(rawget(package.loaded, "ai.engine.settings.api_entries")).path()
			error("private builder construction sentinel")
		end)
		local ok, detail = pcall(function() build_full_menu(full_context()) end)
		rawset(package.preload, name, preload)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(detail, "private builder construction sentinel")
		helpers.assert_not_nil(private_path)
		helpers.assert_nil(io.open(private_path, "rb"))
		helpers.assert_nil(io.open(private_path .. ".corrupt", "rb"))
		for _, module_name in ipairs(API_SOURCE_MODULES) do
			helpers.assert_true(rawequal(rawget(package.loaded, module_name), previous[module_name]), module_name)
		end
	end)

end)


-- Actual inert absent-module projections, preserving the original whole-tray prefix.
local function absent_module_corpus()
	local path = require("core.fs.engine.paths").shared("tests/corpus/menus/linux_absent_modules.json")
	local file = assert(io.open(path, "rb"))
	local bytes = assert(file:read("*a")); assert(file:close())
	return assert(require("core.text.engine.json").decode(bytes))
end

local function with_absent_current(scenario)
	local names = { "core.i18n.engine.i18n", "core.i18n.engine.locale", "core.i18n.engine.core", "menu.engine.manifest_menu" }
	local prior = {}; for _, name in ipairs(names) do prior[name] = rawget(package.loaded, name) end
	local native = require("core.i18n.engine.i18n")
	helpers.assert_true(rawequal(native, i18n), "the original caption reader is the genuine current cohort")
	helpers.assert_true(rawequal(require("menu.engine.manifest_menu"), ManifestMenu))
	local before = native.get_locale()
	local owner = { pending = function() return false end }
	assert(native.scope_acquire(owner))
	local receipt = assert(native.scope_capture(owner))
	local ok, result = xpcall(function()
		assert(native.scope_apply(owner, receipt, "en"))
		return scenario()
	end, debug.traceback)
	assert(native.scope_restore(owner, receipt))
	assert(native.scope_release(owner)); assert(native.scope_forget(owner, receipt))
	helpers.assert_eq(native.get_locale(), before, "the genuine predecessor locale is restored")
	for _, name in ipairs(names) do helpers.assert_true(rawequal(rawget(package.loaded, name), prior[name]), name) end
	if not ok then error(result, 0) end
	return result
end


-- Earlier suite cases can replace the backend under a cached caption reader.
-- Own a fresh, initialized native cohort for these new projections, then restore
-- the exact predecessor modules and file-local readers even if construction raises.
local function with_absent_english(scenario)
	local names = { "core.i18n.engine.i18n", "core.i18n.engine.locale", "core.i18n.engine.core", "menu.engine.manifest_menu" }
	local prior = {}; for _, name in ipairs(names) do prior[name] = rawget(package.loaded, name) end
	local prior_i18n, prior_manifest = i18n, ManifestMenu
	local ok, result = xpcall(function()
		for _, name in ipairs(names) do rawset(package.loaded, name, nil) end
		local native = require("core.i18n.engine.i18n")
		native.init()
		i18n = native
		ManifestMenu = require("menu.engine.manifest_menu")
		return with_absent_current(scenario)
	end, debug.traceback)
	i18n, ManifestMenu = prior_i18n, prior_manifest
	for _, name in ipairs(names) do rawset(package.loaded, name, prior[name]) end
	helpers.assert_true(rawequal(i18n, prior_i18n), "the original caption reader is restored")
	helpers.assert_true(rawequal(ManifestMenu, prior_manifest), "the original renderer is restored")
	for _, name in ipairs(names) do helpers.assert_true(rawequal(rawget(package.loaded, name), prior[name]), name) end
	if not ok then error(result, 0) end
	return result
end

local function absent_context()
	-- No data owner is constructed to manufacture absence. Native ctx fields are absent.
	return { _version = "9.9.9", on_menu_changed = function() error("inert status must not mutate") end }
end

helpers.describe("linux-absent-module templates: actual native branches", function()
	for _, vector in ipairs(absent_module_corpus().owners) do
		local contract = vector
		helpers.it(contract.owner .. " consumes its exact disabled declaration and refuses withdrawn status", function()
			with_absent_english(function()
				local root = ManifestMenu.get_root()
				local original = root[contract.section]
				helpers.assert_type(original, "table")
				local function inspect()
					return with_api_source(function(builder, entries, path)
						local function physical_source()
							local file = assert(io.open(path, "rb"))
							local bytes = assert(file:read("*a")); assert(file:close())
							return bytes
						end
						local before, changes = physical_source(), 0
						local context = absent_context()
						context.on_menu_changed = function() changes = changes + 1 end
						local menu = builder.build(context)
						helpers.assert_eq(changes, 0, "inert status construction cannot publish a native change")
						helpers.assert_eq(physical_source(), before, "the genuine private source is byte-exact")
						helpers.assert_nil(io.open(path .. ".corrupt", "rb"))
						helpers.assert_eq(entries.path(), path)
						return find_item(menu, i18n.get(contract.parent_key))
					end)
				end
				local row = assert(inspect())
				helpers.assert_eq(#row.menu, #contract.english)
				for index, caption in ipairs(contract.english) do
					helpers.assert_eq(row.menu[index].title, caption)
					helpers.assert_eq(row.menu[index].disabled, true)
					helpers.assert_nil(row.menu[index].fn)
				end
				local marker = { type = "label", id = "hand_absent_marker", i18n = "button.cancel", platforms = { "linux" }, unavailable = "hide" }
				local ok, detail = xpcall(function()
					root[contract.section] = { marker }
					local changed = assert(inspect())
					helpers.assert_eq(#changed.menu, 1)
					helpers.assert_eq(changed.menu[1].title, "Cancel")
					helpers.assert_eq(changed.menu[1].disabled, true)
					helpers.assert_nil(changed.menu[1].fn)
					root[contract.section] = nil
					helpers.assert_nil(inspect(), "withdrawn status must not be silently rebuilt in native source")
					root[contract.section] = { { type = "command", id = "hand_unbound_status", i18n = "button.cancel" } }
					helpers.assert_nil(inspect(), "unbound command cannot replace inert unavailable status")
				end, debug.traceback)
				root[contract.section] = original
				if not ok then error(detail, 0) end
				local repaired = assert(inspect())
				helpers.assert_eq(#repaired.menu, #contract.english)
				for index, caption in ipairs(contract.english) do
					helpers.assert_eq(repaired.menu[index].title, caption)
					helpers.assert_eq(repaired.menu[index].disabled, true)
					helpers.assert_nil(repaired.menu[index].fn)
				end
			end)
		end)
	end

	helpers.it("projects exactly the true Linux-only status role through the genuine shared renderer", function()
		with_absent_english(function()
			for _, platform in ipairs({ "ahk", "hs", "linux" }) do
				local renderer = assert(require("menu.engine.renderer").new({
					platform = platform,
					manifest_path = function() return require("core.fs.engine.paths").shared("menu/_generated/menu_manifest.json") end,
					json_decode = require("core.text.engine.json").decode,
					i18n = i18n,
					logger = require("core.logger.engine.shim"),
				}))
				for _, contract in ipairs(absent_module_corpus().owners) do
					local rows = assert(renderer.template_rows(contract.section, {}, {}, {}))
					helpers.assert_eq(#rows, platform == "linux" and #contract.english or 0)
					for index, row in ipairs(rows) do
						helpers.assert_eq(row.label, contract.english[index])
						helpers.assert_eq(row.disabled, true)
						helpers.assert_nil(row.action)
					end
				end
			end
		end)
	end)

	helpers.it("restores its genuine French/English caption cohort after an exception", function()
		local before = i18n.get_locale()
		local ok, detail = pcall(function()
			with_absent_english(function() error("absent locale sentinel") end)
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(detail, "absent locale sentinel")
		helpers.assert_eq(i18n.get_locale(), before)
	end)

	helpers.it("retains the empty whole-tray contract when the actual shared renderer cannot load", function()
		with_api_source(function(_, entries, path)
			-- The already constructed genuine backend retains its private source owner.
			-- Only the new builder's optional renderer admission is withdrawn.
			helpers.assert_eq(entries.path(), path)
			local name, builder_name = "menu.engine.manifest_menu", "menu.ui.builder.builder"
			local prior, preload = rawget(package.loaded, name), rawget(package.preload, name)
			local old_builder = rawget(package.loaded, builder_name)
			local ok, detail = xpcall(function()
				rawset(package.loaded, name, nil)
				rawset(package.preload, name, function() error("genuine renderer unavailable sentinel") end)
				rawset(package.loaded, builder_name, nil)
				local actual_builder = require(builder_name)
				helpers.assert_eq(#actual_builder.build(absent_context()), 0)
			end, debug.traceback)
			rawset(package.preload, name, preload); rawset(package.loaded, name, prior)
			rawset(package.loaded, builder_name, old_builder)
			helpers.assert_true(rawequal(rawget(package.loaded, name), prior))
			helpers.assert_true(rawequal(rawget(package.preload, name), preload))
			helpers.assert_true(rawequal(rawget(package.loaded, builder_name), old_builder))
			if not ok then error(detail, 0) end
		end)
	end)
end)


local function control_boundary_corpus()
	local file = assert(io.open(require("core.fs.engine.paths").shared("tests/corpus/menus/llm_control_boundaries.json"), "rb"))
	local bytes = assert(file:read("*a")); assert(file:close())
	return assert(require("core.text.engine.json").decode(bytes))
end

--- Reuses the existing physical-source sandbox with genuine native preference/settings owners.
local function with_control_trigger_source(scenario, source)
	local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
	Sandbox.with_config(source or ('# hand trigger source\n[llm]\nenabled = true\n[llm.models]\nselected = "api"\n'
		.. '[llm.trigger]\ndebounce_ms = 500\nfuture = "keep exact" # retained\n'), function(path)
		local names = { "ai.engine.preferences", "ai.engine.settings.trigger_settings" }
		local prior = {}; for _, name in ipairs(names) do prior[name] = rawget(package.loaded, name); rawset(package.loaded, name, nil) end
		local Paths = require("settings.engine.paths")
		local original = Paths.config
		Paths.config = function(relative) helpers.assert_eq(relative, "config.toml"); return path end
		local ok, detail = xpcall(function()
			local settings = require("ai.engine.settings.trigger_settings")
			scenario(settings, path, Sandbox)
		end, debug.traceback)
		Paths.config = original
		for _, name in ipairs(names) do rawset(package.loaded, name, prior[name]) end
		helpers.assert_true(rawequal(Paths.config, original))
		for _, name in ipairs(names) do helpers.assert_true(rawequal(rawget(package.loaded, name), prior[name]), name) end
		if not ok then error(detail, 0) end
	end)
end

helpers.describe("llm-control-boundaries: actual Linux trigger provider", function()
	helpers.it("retains the native debounce writer and shared privacy order around the boundary (llm-control-boundaries)", function()
		with_absent_english(function()
			with_control_trigger_source(function(settings, path, Sandbox)
				local expected = control_boundary_corpus()
				local boundary = expected.boundaries.trigger
				local root, original = ManifestMenu.get_root(), ManifestMenu.get_array(boundary.section)
				local context, changes = full_context(), 0
				context.on_menu_changed = function() changes = changes + 1 end
				context.paused, context.is_paused = false, function() return false end
				context.llm.streaming_revision = function() return 0 end
				local function build()
					return with_api_source(function(builder, entries, api_path)
						local source = Sandbox.read_bytes(api_path)
						local rows = builder.build(context)
						helpers.assert_eq(Sandbox.read_bytes(api_path), source)
						helpers.assert_nil(io.open(api_path .. ".corrupt", "rb"))
						helpers.assert_eq(entries.path(), api_path)
						return find_item(rows, i18n.get("menu.llm.trigger_menu_title"))
					end)
				end
				local row = assert(build())
				helpers.assert_eq(row.menu[1].title, expected.trigger_debounce_english)
				helpers.assert_eq(row.menu[2].title, expected.trigger_min_interval_english)
				helpers.assert_eq(row.menu[3].title, "-")
				helpers.assert_not_nil(find_item(row.menu, i18n.get("menu.llm.disable_url_bars")))
				helpers.assert_not_nil(find_item(row.menu, i18n.get("menu.llm.disable_password_fields")))
				local before = Sandbox.read_bytes(path)
				local ok, detail = xpcall(function()
					root[boundary.section] = { { type = "label", id = "hand_trigger_boundary", i18n = expected.marker_key,
						platforms = { "ahk", "linux" }, unavailable = "hide" } }
					row = assert(build()); helpers.assert_eq(row.menu[3].title, expected.marker_english)
					helpers.assert_eq(row.menu[3].disabled, true); helpers.assert_nil(row.menu[3].fn)
					helpers.assert_eq(changes, 0); helpers.assert_eq(Sandbox.read_bytes(path), before)
					local preset = assert(find_item(row.menu[1].menu, "50 ms"))
					helpers.assert_type(preset.fn, "function")
					helpers.assert_eq(preset.fn(), true, "the preset reports its committed write")
					helpers.assert_eq(settings.get("debounce_ms"), 50); helpers.assert_eq(changes, 1)
					helpers.assert_eq(Sandbox.read_bytes(path), before:gsub("debounce_ms = 500", "debounce_ms = 50"))
					root[boundary.section] = nil
					helpers.assert_nil(build(), "withdrawn boundary refuses the genuine native trigger child")
					root[boundary.section] = { { type = "command", id = "hand_unbound_trigger_boundary", i18n = expected.marker_key } }
					helpers.assert_nil(build())
					helpers.assert_eq(changes, 1)
					helpers.assert_eq(Sandbox.read_bytes(path), before:gsub("debounce_ms = 500", "debounce_ms = 50"))
				end, debug.traceback)
				root[boundary.section] = original
				if not ok then error(detail, 0) end
				row = assert(build()); helpers.assert_eq(row.menu[3].title, "-")
				helpers.assert_eq(changes, 1)
			end)
		end)
	end)

	-- Only user changes are stored, so at their shipped values neither filter nor
	-- the backend is in the file. The macOS rows greyed exactly there.
	helpers.it("keeps both privacy rows enabled over a sparse source and persists a click (shared-privacy-triggers)", function()
		local file = assert(io.open(require("core.fs.engine.paths").shared("tests/corpus/menus/privacy_trigger_controls.json"), "rb"))
		local corpus = assert(require("core.text.engine.json").decode(file:read("*a"))); assert(file:close())
		for _, expected in ipairs(corpus.rows) do
			with_absent_english(function()
				with_control_trigger_source(function(settings, path, Sandbox)
					local context = full_context()
					context.paused = false
					context.is_paused = function() return false end
					context.llm.get_backend = function() return "ollama" end
					context.llm.streaming_revision = function() return 0 end
					local row = assert(with_api_source(function(builder)
						return find_item(builder.build(context), i18n.get("menu.llm.trigger_menu_title"))
					end))
					local privacy = assert(find_item(row.menu, i18n.get(expected.i18n)))
					helpers.assert_eq(privacy.disabled or false, false, "a filter at its shipped value stays changeable")
					helpers.assert_eq(privacy.checked or false, expected.neutral)
					helpers.assert_eq(privacy.fn(), true)
					helpers.assert_eq(settings.get(expected.linux), not expected.neutral)
					local leaf = expected.path:match("[^.]+$")
					helpers.assert_true(Sandbox.read_bytes(path):find(leaf .. " = " .. tostring(not expected.neutral), 1, true) ~= nil,
						"the click reaches config.toml")
				end, '[llm]\nenabled = true\n')
			end)
		end
	end)

	helpers.it("projects independent platform boundaries using the actual initialized renderer (llm-control-boundaries)", function()
		with_absent_english(function()
			local expected = control_boundary_corpus()
			for _, platform in ipairs({ "ahk", "hs", "linux" }) do
				local renderer = assert(require("menu.engine.renderer").new({ platform = platform,
					manifest_path = function() return require("core.fs.engine.paths").shared("menu/_generated/menu_manifest.json") end,
					json_decode = require("core.text.engine.json").decode, i18n = i18n, logger = require("core.logger.engine.shim") }))
				for _, boundary in pairs(expected.boundaries) do
					helpers.assert_eq(renderer.template_rows(boundary.section, {}, {}, {}), boundary.projections[platform])
				end
			end
		end)
	end)

	helpers.it("restores original source-routing and module identities after raised native construction (llm-control-boundaries)", function()
		local names = { "ai.engine.preferences", "ai.engine.settings.trigger_settings" }
		local prior = {}; for _, name in ipairs(names) do prior[name] = rawget(package.loaded, name) end
		local Paths = require("settings.engine.paths"); local original = Paths.config
		local path
		local ok, detail = pcall(function()
			with_control_trigger_source(function(_, owned) path = owned; error("trigger boundary inverse sentinel") end)
		end)
		helpers.assert_eq(ok, false); helpers.assert_contains(detail, "trigger boundary inverse sentinel")
		helpers.assert_true(rawequal(Paths.config, original))
		for _, name in ipairs(names) do helpers.assert_true(rawequal(rawget(package.loaded, name), prior[name]), name) end
		helpers.assert_nil(io.open(path, "rb"))
	end)
end)


helpers.describe("selection boundary fragments in the complete native tray", function()
	local path = require("core.fs.engine.paths").shared("tests/corpus/menus/linux_selection_boundaries.json")
	local file = assert(io.open(path, "rb"))
	local bytes = assert(file:read("*a")); assert(file:close())
	local corpus = assert(require("core.text.engine.json").decode(bytes))

	helpers.it("keeps the independently declared nine-row selection order without invoking an action", function()
		with_absent_english(function()
			local context, changes = full_context(), 0
			context.on_menu_changed = function() changes = changes + 1 end
			local parent = assert(find_item(build_full_menu(context), i18n.get(corpus.parent_key)))
			local first
			for index, row in ipairs(parent.menu) do
				if row.title == corpus.selection_child_order[1].english then first = index; break end
			end
			helpers.assert_type(first, "number")
			for offset, expected in ipairs(corpus.selection_child_order) do
				local row = parent.menu[first + offset - 1]
				helpers.assert_type(row, "table")
				helpers.assert_eq(row.title, expected.separator and "-" or expected.english)
				if expected.separator then helpers.assert_nil(row.fn) end
			end
			helpers.assert_eq(changes, 0)
		end)
	end)

	helpers.it("follows both actual fragment captions at their exact whole-tray positions", function()
		with_absent_english(function()
			local root = ManifestMenu.get_root()
			local originals = { root.selection_case_boundary, root.selection_helper_boundary }
			local sections = { "selection_case_boundary", "selection_helper_boundary" }
			local ok, detail = xpcall(function()
				for _, section in ipairs(sections) do
					root[section] = { { type = "label", id = "selection_tray_marker",
						i18n = corpus.marker_key, platforms = { "linux" }, unavailable = "hide" } }
				end
				local parent = assert(find_item(build_full_menu(full_context()), i18n.get(corpus.parent_key)))
				local first
				for index, row in ipairs(parent.menu) do
					if row.title == corpus.selection_child_order[1].english then first = index; break end
				end
				helpers.assert_type(first, "number")
				for offset, expected in ipairs(corpus.selection_child_order) do
					local row = parent.menu[first + offset - 1]
					helpers.assert_eq(row.title, expected.separator and corpus.marker_english or expected.english)
					if expected.separator then
						helpers.assert_eq(row.disabled, true)
						helpers.assert_nil(row.fn)
					end
				end
			end, debug.traceback)
			for index, section in ipairs(sections) do root[section] = originals[index] end
			if not ok then error(detail, 0) end
		end)
	end)
end)


require("tests.lua.menu.native_child_rows").run(helpers, require("menu.engine.manifest_menu"))

require("tests.lua.menu.dynamic_caption_contract").register(helpers, "linux")

require("tests.lua.menu.caption_layout_contract").register(helpers, "linux")

require("tests.lua.menu.group_row_contract").register(helpers, "linux")

require("tests.lua.menu.command_group_affix_contract").register(helpers, "linux")


helpers.describe("Whole LLM tray genuine live owner scope", function()
	for _, prior_kind in ipairs({ "absent", "false", "existing" }) do
		for _, raises in ipairs({ false, true }) do
			helpers.it("restores " .. prior_kind .. " live owner modules after " .. (raises and "raise" or "success"), function()
				local originals = {}; for _, name in ipairs(LIVE_SOURCE_MODULES) do originals[name] = rawget(package.loaded, name) end
				local seeds = {}
				local context = full_context()
				local before_read, before_write = context.llm.get_live, context.llm.set_live
				local ok, detail = xpcall(function()
					for _, name in ipairs(LIVE_SOURCE_MODULES) do
						local value
						if prior_kind == "false" then value = false elseif prior_kind == "existing" then value = { sentinel = name } end
						seeds[name] = value; rawset(package.loaded, name, value)
					end
					local ran = false
					local survived, result = pcall(function()
						return with_live_source(context, function()
							ran = true
							local engine = assert(rawget(package.loaded, "ai.engine.prediction.engine"))
							helpers.assert_true(rawequal(context.llm.get_live, engine.get_live))
							helpers.assert_true(rawequal(context.llm.set_live, engine.set_live))
							helpers.assert_nil(context.llm.get_live())
							helpers.assert_eq(context.llm.set_live(nil), true)
							local values, source = require("ai.engine.preferences").get_many({ "llm.profiles.num_predictions" })
							helpers.assert_eq(source.content, AGENT_ON_SOURCE)
							helpers.assert_type(values["llm.profiles.num_predictions"], "number")
							if raises then error("actual live scope sentinel") end
							return "actual live scope result"
						end)
					end)
					helpers.assert_eq(ran, true)
					helpers.assert_eq(survived, not raises)
					if raises then helpers.assert_contains(result, "actual live scope sentinel")
					else helpers.assert_eq(result, "actual live scope result") end
					for _, name in ipairs(LIVE_SOURCE_MODULES) do helpers.assert_true(rawequal(rawget(package.loaded, name), seeds[name]), name) end
					helpers.assert_true(rawequal(context.llm.get_live, before_read))
					helpers.assert_true(rawequal(context.llm.set_live, before_write))
				end, debug.traceback)
				for _, name in ipairs(LIVE_SOURCE_MODULES) do rawset(package.loaded, name, originals[name]) end
				if not ok then error(detail, 0) end
			end)
		end
	end
end)

-- The actual initialized locale owner and root renderer, restored as one private cohort.
local function language_parent_native(language, scenario)
	local names = { "core.i18n.engine.i18n", "core.i18n.engine.locale", "core.i18n.engine.core", "menu.engine.manifest_menu" }
	local saved = {}; for _, name in ipairs(names) do saved[name] = rawget(package.loaded, name) end
	local previous_i18n, previous_manifest = i18n, ManifestMenu
	local ok, detail = xpcall(function()
		for _, name in ipairs(names) do rawset(package.loaded, name, nil) end
		i18n = require("core.i18n.engine.i18n"); i18n.init()
		local owner = { pending = function() return false end }
		assert(i18n.scope_acquire(owner))
		local receipt = assert(i18n.scope_capture(owner))
		assert(i18n.scope_apply(owner, receipt, language))
		assert(i18n.scope_release(owner)); assert(i18n.scope_forget(owner, receipt))
		ManifestMenu = require("menu.engine.manifest_menu")
		local path = require("core.fs.engine.paths").shared("tests/corpus/menus/language_parent.json")
		local file = assert(io.open(path, "rb")); local bytes = assert(file:read("*a")); assert(file:close())
		local corpus = assert(require("core.text.engine.json").decode(bytes))
		assert(i18n.get("menu.global.language") == corpus.parent[language], "genuine locale file is initialized")
		-- The controlled native renderer collaborators belong to this scenario's
		-- import cohort; acquire the actual builder only after they are installed.
		return scenario(i18n, ManifestMenu, corpus, function(changed)
			return with_api_source(function(builder)
				return builder.build({ _version = "9.9.9", on_menu_changed = changed })
			end)
		end)
	end, debug.traceback)
	i18n, ManifestMenu = previous_i18n, previous_manifest
	for _, name in ipairs(names) do rawset(package.loaded, name, saved[name]) end
	for _, name in ipairs(names) do helpers.assert_true(rawequal(rawget(package.loaded, name), saved[name]), name .. " restored") end
	if not ok then error(detail, 0) end
end

helpers.describe("complete declared Language parent (Linux)", function()
	for _, code in ipairs({ "en", "fr" }) do
		local language = code
		helpers.it("retains full original hierarchy and same finished child in " .. language, function()
			language_parent_native(language, function(native, renderer, corpus, build)
				local original_list, original_group, original_set = native.list_locales, renderer.group_row, native.set_locale
				local calls, choices, changes, finished, supplied = 0, 0, 0, nil, nil
				local original_render = renderer.render_rows
				local ok, detail = xpcall(function()
					native.list_locales = function() calls = calls + 1; return original_list() end
					renderer.group_row = function(key, id, child, getters)
						if key == "top_level" and id == "language" then finished = child end
						return original_group(key, id, child, getters)
					end
					renderer.render_rows = function(rows, key)
						if key == "language_menu" then supplied = rows end
						return original_render(rows, key)
					end
					native.set_locale = function(...) choices = choices + 1; return original_set(...) end
					local row = assert(find_item(build(function() changes = changes + 1 end), corpus.parent[language]))
					helpers.assert_eq(calls, 1, "actual complete locale collection captured once")
					helpers.assert_eq(choices, 0, "no action during construction")
					helpers.assert_true(rawequal(row.menu, finished), "GroupRow retains the actual completed child")
					helpers.assert_eq(#row.menu, #corpus.locales, "complete original hierarchy")
					local active
					for index, expected in ipairs(corpus.locales) do
						local child = row.menu[index]
						helpers.assert_eq(child.title, expected.linux, "handwritten physical order and caption")
						helpers.assert_eq(child.checked, expected.code == language, "original active/inactive check states")
						helpers.assert_type(child.fn, "function", "original native action retained")
						helpers.assert_true(rawequal(child.fn, supplied[index].action), "admitted original callback identity retained")
						if expected.code == language then active = child end
					end
					assert(active).fn()
					helpers.assert_eq(choices, 1, "actual original callback reaches the genuine setter")
					helpers.assert_eq(changes, 1, "unchanged successful choice preserves its original redraw")
					helpers.assert_eq(native.get_locale(), language, "current identity stays exact")
				end, debug.traceback)
				native.list_locales, renderer.group_row, native.set_locale = original_list, original_group, original_set
				renderer.render_rows = original_render
				if not ok then error(detail, 0) end
			end)
		end)
	end
	helpers.it("retains a declared parent for a genuine valid empty collection", function()
		language_parent_native("en", function(native, _, corpus, build)
			local original = native.list_locales
			local ok, detail = xpcall(function()
				native.list_locales = function() return {} end
				local row = assert(find_item(build(), corpus.parent.en))
				helpers.assert_type(row.menu, "table")
				helpers.assert_eq(#row.menu, 0, "valid empty is not a fabricated locale")
			end, debug.traceback)
			native.list_locales = original
			if not ok then error(detail, 0) end
		end)
	end)
	for _, variant in ipairs({ "nil", "scalar", "malformed", "sparse", "child-withdrawn", "parent-withdrawn", "parent-wrong-kind" }) do
		local name = variant
		helpers.it("refuses " .. name .. " without a Language parent", function()
			language_parent_native("en", function(native, renderer, corpus, build)
				local root, original = renderer.get_root(), native.list_locales
				local child, parent = root.language_menu, nil
				for _, row in ipairs(root.top_level) do if row.id == "language" then parent = row; break end end
				local kind, id = parent.type, parent.id
				local ok, detail = xpcall(function()
					if name == "nil" then native.list_locales = function() return nil end
					elseif name == "scalar" then native.list_locales = function() return false end
					elseif name == "malformed" then native.list_locales = function() return { false } end
					elseif name == "sparse" then native.list_locales = function() return { [2] = "en" } end
					elseif name == "child-withdrawn" then root.language_menu = {}
					elseif name == "parent-withdrawn" then parent.id = "withdrawn-language"
					else parent.type = "label" end
					local rows = build()
					helpers.assert_type(rows, "table", "unrelated real root survives refusal")
					helpers.assert_nil(find_item(rows, corpus.parent.en), "no undeclared/nil-to-empty success")
				end, debug.traceback)
				root.language_menu, parent.type, parent.id, native.list_locales = child, kind, id, original
				if not ok then error(detail, 0) end
			end)
		end)
	end
end)


helpers.describe("Language completed-child admission (linux)", function()
	for _, mode in ipairs({ "deep", "nil", "scalar" }) do
		local case = mode
		helpers.it("keeps finished deep identity and refuses incomplete native result: " .. case, function()
			language_parent_native("en", function(_, renderer, corpus, build)
				local original, finished = renderer.render_rows, nil
				local ok, detail = xpcall(function()
					renderer.render_rows = function(rows, key)
						local native = original(rows, key)
						if key ~= "language_menu" then return native end
						if case == "nil" then return nil end
						if case == "scalar" then return false end
						assert(type(native) == "table" and #native == 21)
						local leaf = { title = "finished-leaf", fn = native[1].fn }
						local subtree = { leaf }
						for _ = 1, 8 do subtree = { { title = "finished-level", menu = subtree } } end
						native[1].menu = subtree
						finished = native
						return native
					end
					local parent = find_item(build(), corpus.parent.en)
					if case == "deep" then
						helpers.assert_true(parent ~= nil, "finished genuine native result remains attachable")
						helpers.assert_true(rawequal(parent.menu, finished), "no secondary native-child depth walk or copy")
						local child = parent.menu[1].menu
						for _ = 1, 8 do child = child[1].menu end
						helpers.assert_eq(child[1].title, "finished-leaf", "all finished deep levels retained")
						helpers.assert_true(rawequal(child[1].fn, finished[1].fn), "finished callback identity retained")
					else
						helpers.assert_nil(parent, "failed native rendering never becomes a valid empty parent")
					end
				end, debug.traceback)
				renderer.render_rows = original
				if not ok then error(detail, 0) end
			end)
		end)
	end
end)

require("tests.lua.menu.command_literal_prefix_contract").register(helpers, "linux")

require("tests.lua.menu.disabled_reasons_contract").register(helpers, "linux")

helpers.describe("Complete-menu gesture status fixture owns its native cohort", function()
	helpers.it("rebuilds the native producer against current locale and manifest despite a stale loaded producer", function()
		local previous = rawget(package.loaded, "gestures.ui.conflicts")
		local stale = { rows = function() error("a stale gesture producer cannot own this fixture") end }
		rawset(package.loaded, "gestures.ui.conflicts", stale)
		local ok, rows = pcall(build_full_menu, full_context())
		helpers.assert_true(rawequal(rawget(package.loaded, "gestures.ui.conflicts"), stale), "the exact preceding module owner is restored")
		rawset(package.loaded, "gestures.ui.conflicts", previous)
		if not ok then error(rows, 0) end
		helpers.assert_not_nil(find_item(rows, i18n.get("gestures.system.unknown")), "the real native unknown-status parent survives the complete tray")
	end)
	helpers.it("provides the original reader ABI and genuine complete native defaults without starting input", function()
		local context = full_context()
		helpers.assert_eq(context.gestures.is_reading(), false)
		helpers.assert_true(rawequal(context.gestures.DEFAULT_GESTURES, require("gestures.engine.manager").DEFAULT_GESTURES),
			"the fixture uses the actual current native slot inventory")
		helpers.assert_true(next(context.gestures.DEFAULT_GESTURES) ~= nil, "a fabricated empty inventory cannot satisfy the fixture")
		local rows = build_full_menu(context)
		helpers.assert_not_nil(find_item(rows, i18n.get("gestures.system.unknown")))
		helpers.assert_true(#all_titles(rows) > 40, "the original whole-menu row-count floor remains meaningful")
	end)
end)

require("tests.lua.menu.layout_caption_values_contract").register(helpers, "linux")

require("tests.lua.menu.numbered_caption_contract").register(helpers, "linux")
require("tests.lua.menu.row_order_contract").register(helpers, 8)

-- Component coverage above uses the recorded declaration only during its build.
-- Current public policy is checked separately with the genuine prediction owner.
helpers.describe("menu certification: current disabled public Agent policy", function()
	for _, state in ipairs({ "present", "paused", "absent" }) do
		helpers.it("keeps current Agent unavailable with " .. state .. " engine state", function()
			with_agent_declaration(false, function(renderer, declaration)
				helpers.assert_eq(declaration.disabled, true, "the current public source explicitly disables Agent")
				helpers.assert_eq(declaration.i18n, "menu.agent.title")
				helpers.assert_eq(declaration.reason_key, "menu.agent.not_ready")
				for _, name in ipairs({ "ai.engine.prediction.engine", "ai.engine.settings.agent_settings",
					"menu.ui.builder.builder", "ai.ui.menu.agent_rows", "ai.ui.menu.parent" }) do
					package.loaded[name] = nil
				end
				require("tests.support.ai.preferences_fixture").with(function()
					local engine = require("ai.engine.prediction.engine")
					local context = { llm = engine, paused = state == "paused",
						on_quit = function() end, on_menu_changed = function() end }
					context.is_paused = function() return context.paused end
					engine.init({ is_paused = context.is_paused })
					if state == "absent" then context.llm = nil end
					local native_build, native_group = renderer.build, renderer.group_row
					local child_calls, available_groups = 0, 0
					renderer.build = function(key, ...)
						if key == "agent_menu" then child_calls = child_calls + 1 end
						return native_build(key, ...)
					end
					renderer.group_row = function(frame, id, ...)
						if id == "agent_parent_linux" then available_groups = available_groups + 1 end
						return native_group(frame, id, ...)
					end
					local caption = i18n.get("menu.agent.title")
					local found
					for _, row in ipairs(require("menu.ui.builder.builder").build(context)) do
						if type(row.title) == "string" and row.title:sub(1, #caption) == caption then
							helpers.assert_nil(found, "the actual public Agent row must be unique")
							found = row
						end
					end
					helpers.assert_type(found, "table", "the current unavailable Agent remains visible")
					helpers.assert_eq(found.title, caption .. " — " .. i18n.get("menu.agent.not_ready"),
						"the exact current translated reason survives rendering")
					helpers.assert_eq(found.disabled, true)
					helpers.assert_nil(found.menu, "the disabled public row cannot publish a component submenu")
					helpers.assert_nil(found.fn, "the disabled public row cannot expose a command")
					helpers.assert_eq(child_calls, 0, "current policy never builds the available Agent child")
					helpers.assert_eq(available_groups, 0, "current policy never projects an available Agent group")
					local retained
					for _, row in ipairs(renderer.get_root().top_level) do if row.id == "agent" then retained = row end end
					helpers.assert_true(rawequal(retained, declaration), "public tests cannot substitute historical availability")
				end)
			end)
		end)
	end

	helpers.it("restores exact public source, owners and cache after a throwing component scenario", with_uncached_ai_parent(function()
		local root, top = ManifestMenu.get_root(), ManifestMenu.get_root().top_level
		local public_agent; for _, row in ipairs(top) do if row.id == "agent" then public_agent = row end end
		local previous = {}; for name, value in pairs(package.loaded) do previous[name] = value end
		local build, group_row = ManifestMenu.build, ManifestMenu.group_row
		local original_getenv, original_i18n_safe = os.getenv, rawget(_G, "i18n_safe")
		local replaced = false
		local ok, err = pcall(function()
			with_agent_declaration(true, function(renderer, historical, actual)
				replaced = not rawequal(historical, actual)
				helpers.assert_true(replaced, "the recorded declaration really replaced the public row before refusal")
				helpers.assert_eq(historical.disabled, nil, "the component scenario really entered the historical scope")
				with_actual_ai_parent_probe(function() return build_full_menu(full_context()) end)
				package.loaded["menu.engine.manifest_menu"] = {}
				renderer.build = function() error("component renderer must not survive") end
				os.getenv = function() return nil end; rawset(_G, "i18n_safe", function() return "temporary" end)
				error("deliberate published component refusal")
			end)
		end)
		helpers.assert_eq(ok, false, "the component refusal must propagate")
		helpers.assert_true(tostring(err):find("deliberate published component refusal", 1, true) ~= nil)
		helpers.assert_true(replaced, "the failure occurred after the genuine historical substitution")
		helpers.assert_true(rawequal(root.top_level, top), "the original top-level array identity is restored")
		local restored; for _, row in ipairs(top) do if row.id == "agent" then restored = row end end
		helpers.assert_true(rawequal(restored, public_agent), "the exact current declaration identity is restored")
		helpers.assert_true(rawequal(ManifestMenu.build, build))
		helpers.assert_true(rawequal(ManifestMenu.group_row, group_row))
		helpers.assert_true(rawequal(os.getenv, original_getenv))
		helpers.assert_true(rawequal(rawget(_G, "i18n_safe"), original_i18n_safe))
		for name, value in pairs(previous) do
			helpers.assert_true(rawequal(rawget(package.loaded, name), value), "the exact previous cache entry is restored: " .. name)
		end
		for name in pairs(package.loaded) do
			helpers.assert_true(previous[name] ~= nil, "no component-only cache entry survives: " .. name)
		end
	end))
end)


-- Actual finished tray projections preserve old absence while canonical parent policy is withdrawn.
helpers.describe("fixed feature-parent family: actual Linux builder (fixed-feature-parent-native)", function()
	for _, vector in ipairs({
		{id = "keyboard_layout", key = "menu.layout.title"},
		{id = "hotstrings", key = "menu.hotstrings.title"},
		{id = "shortcuts", key = "menu.shortcuts.title"},
		{id = "tap_holds", key = "menu.tapholds.title"},
		{id = "gestures", key = "menu.gestures.title"},
	}) do
		local contract = vector
		helpers.it("refuses and explicitly repairs the actual " .. contract.id .. " parent before child construction (fixed-feature-parent-native)", function()
			with_absent_english(function()
				return with_api_source(function(builder, entries, path)
					local root = ManifestMenu.get_root()
					local parent
					for _, row in ipairs(root.top_level) do if row.id == contract.id then assert(not parent); parent = row end end
					assert(parent); local original_type, actual_template, actual_build = parent.type, ManifestMenu.template_rows, ManifestMenu.build
					local child_reads = 0
					ManifestMenu.template_rows = function(...) child_reads = child_reads + 1; return actual_template(...) end
					ManifestMenu.build = function(...) child_reads = child_reads + 1; return actual_build(...) end
					-- The actual new builder must capture its final observing collaborators.
					-- Header projections delegate genuinely, while this counter keeps its
					-- original feature-child meaning and exact zero-refusal assertion.
					local feature_template, header_reads, header_label = ManifestMenu.template_rows, 0, nil
					local oracle_file = assert(io.open(require("core.fs.engine.paths").shared("tests/corpus/menus/linux_tray_header_original.json"), "rb"))
					local oracle_bytes = assert(oracle_file:read("*a")); assert(oracle_file:close())
					local header_oracle = assert(require("core.text.engine.json").decode(oracle_bytes))
					ManifestMenu.template_rows = function(key, ...)
						if key == "linux_tray_active_header" or key == "linux_tray_paused_header" then
							header_reads = header_reads + 1
							local rows = actual_template(key, ...)
							header_label = type(rows) == "table" and type(rows[1]) == "table" and rows[1].label or nil
							return rows
						end
						return feature_template(key, ...)
					end
					builder = helpers.load_module("menu.ui.builder.builder")
					helpers.assert_true(rawequal(builder, require("menu.ui.builder.builder")), "the actual native builder captures the final genuine delegation spies")
					local source_file = assert(io.open(path, "rb")); local source = source_file:read("*a"); assert(source_file:close())
					local function parent_at_tray()
						return find_item(builder.build(absent_context()), i18n.get(contract.key))
					end
					local function actual_parent_builder()
						local name = contract.id == "keyboard_layout" and "_build_layouts" or "_build_" .. contract.id
						local found, matches, index = nil, 0, 1
						while true do
							local key, value = debug.getupvalue(builder.build, index)
							if key == nil then break end
							if key == name then found, matches = value, matches + 1 end
							index = index + 1
						end
						assert(matches == 1 and type(found) == "function", "the sole actual registered feature builder is required")
						return found
					end
					local owner = actual_parent_builder()
					local ok, detail = xpcall(function()
						local before = assert(parent_at_tray())
						helpers.assert_eq(header_reads, 1, "the genuine root delegates one actual header projection")
						helpers.assert_eq(header_label, header_oracle.active_brand .. header_oracle.joiner .. "v9.9.9",
							"the delegated header retains its independent original-source caption")
						helpers.assert_eq(before.title, i18n.get(contract.key))
						helpers.assert_nil(before.checked)
						if contract.id == "tap_holds" then
							helpers.assert_eq(before.disabled, true); helpers.assert_nil(before.menu); helpers.assert_nil(before.fn)
						else helpers.assert_type(before.menu, "table") end
						parent.type = "command"; child_reads = 0
						helpers.assert_nil(owner(absent_context()), "actual dispatch identity remains registered; wrong native parent policy must refuse")
						helpers.assert_eq(child_reads, 0, "actual child template/build owners are not called after structural parent refusal")
						helpers.assert_nil(parent_at_tray())
						parent.type = original_type
						local prior_header_reads = header_reads
						local repaired = assert(parent_at_tray())
						helpers.assert_eq(header_reads, prior_header_reads + 1, "explicit repair genuinely delegates the header again")
						helpers.assert_eq(repaired.title, before.title)
						helpers.assert_eq(repaired.checked, before.checked)
						if contract.id == "tap_holds" then helpers.assert_nil(repaired.menu); helpers.assert_eq(repaired.disabled, true)
						else helpers.assert_eq(#repaired.menu, #before.menu) end
					end, debug.traceback)
					parent.type, ManifestMenu.template_rows, ManifestMenu.build = original_type, actual_template, actual_build
					local current = assert(io.open(path, "rb")); helpers.assert_eq(current:read("*a"), source); assert(current:close())
					helpers.assert_eq(entries.path(), path)
					if not ok then error(detail, 0) end
				end)
			end)
		end)
	end
end)


helpers.describe("actual Linux top-level boundary facade custody (declared-top-level-separator-native)", function()
	local mutations = {
		["module withdrawn"] = function(_, hits) rawset(package.loaded, "menu.engine.manifest_menu", nil) end,
		["foreign module"] = function(_, hits)
			rawset(package.loaded, "menu.engine.manifest_menu", setmetatable({}, {__index = function() hits[1] = hits[1] + 1 end}))
		end,
		["factory withdrawn"] = function(renderer, hits)
			rawset(renderer, "top_level_separator_receiver", function() hits[1] = hits[1] + 1; return {} end)
		end,
	}
	for name, mutate in pairs(mutations) do
		for _, before_admission in ipairs({false, true}) do
			local subject, change, first = name, mutate, before_admission
			helpers.it((first and "actual header before admission" or "actual Metrics producer") .. " refuses " .. subject .. " (declared-top-level-separator-native)", function()
				local renderer, owner, modules = ManifestMenu, rawget(ManifestMenu, "top_level_separator_receiver"), package.loaded
				local prior, hits, calls, reads = rawget(modules, "menu.engine.manifest_menu"), {0}, 0, 0
				local ctx = full_context()
				local function withdraw()
					calls = calls + 1; change(renderer, hits)
				end
				if first then
					-- The real native header's existing tostring slot precedes admission.
					ctx._version = setmetatable({}, {__tostring = function() withdraw(); return "9.9.9" end})
				else
					local native_read = ctx.keystats.is_enabled
					ctx.keystats.is_enabled = function()
						reads = reads + 1; local value = native_read()
						if calls == 0 then withdraw() end
						return value
					end
				end
				local ok, detail = xpcall(function()
					local rows = build_full_menu(ctx)
					helpers.assert_eq(#rows, 0, "the actual native root refuses its completed rows")
					helpers.assert_eq(calls, 1, "the controlled actual native owner withdrawal occurred exactly once")
					if not first then helpers.assert_true(reads >= 1, "the real Metrics producer consumed its unchanged native state reader") end
					helpers.assert_eq(hits[1], 0, "neither replacement facade nor retained factory dispatches")
				end, debug.traceback)
				rawset(renderer, "top_level_separator_receiver", owner); rawset(modules, "menu.engine.manifest_menu", prior)
				if not ok then error(detail, 0) end
				helpers.assert_true(#build_full_menu(full_context()) > 2, "the original real native source builds after exact repair")
				helpers.assert_eq(hits[1], 0); helpers.assert_true(rawequal(rawget(renderer, "top_level_separator_receiver"), owner))
				helpers.assert_true(rawequal(rawget(modules, "menu.engine.manifest_menu"), prior))
			end)
		end
	end
end)

-- The recommended-defaults explanation was a group of menu rows: a whole
-- paragraph in the tray. The Gestures submenu now shows « Infos… », and the click
-- opens the existing zenity info dialog with the shared note and the Linux reason.
helpers.describe("Gestures Infos row opens the explanation in a dialog", function()
	helpers.it("shows no explanation row and opens the zenity info dialog on click", function()
		local note = i18n.get("menu.gestures.recommended_note")
		local reason = i18n.get("menu.gestures.recommended_reason_linux")
		local gestures = nil
		local label = i18n.get("menu.gestures.title")
		for _, item in ipairs(build_full_menu(full_context())) do
			if type(item.title) == "string" and item.title:find(label, 1, true) then gestures = item end
		end
		helpers.assert_true(gestures ~= nil and type(gestures.menu) == "table", "the Gestures submenu is built")
		for _, title in ipairs(all_titles(gestures.menu)) do
			helpers.assert_true(title ~= note and title ~= reason, "no menu row carries the explanation")
		end
		local info = find_item(gestures.menu, i18n.get("menu.gestures.recommended_info"))
		helpers.assert_true(info ~= nil, "the Infos row is rendered")
		helpers.assert_type(info.fn, "function")

		-- build_fixture_menu restores the global i18n_safe the builder defines once
		-- the tray is built; a click runs later, as in production, so it needs one.
		-- The dialog answers OK (exit 1, the default) first, then its settings
		-- button (exit 0), which runs the system gesture settings row's command.
		local commands, opened = {}, 0
		local conflicts = require("gestures.ui.conflicts")
		local real_execute, real_i18n_safe, real_open = os.execute, rawget(_G, "i18n_safe"), conflicts.open_settings
		local answer = nil
		os.execute = function(command)
			commands[#commands + 1] = command
			if answer == "ok" then return nil, "exit", 1 end
			return true
		end
		conflicts.open_settings = function() opened = opened + 1; return true end
		rawset(_G, "i18n_safe", function(key) return i18n.get(key) end)
		answer = "ok"
		local ok, err = pcall(info.fn)
		local after_ok = opened
		answer = "settings"
		local ok_settings, err_settings = pcall(info.fn)
		os.execute = real_execute
		conflicts.open_settings = real_open
		rawset(_G, "i18n_safe", real_i18n_safe)
		helpers.assert_true(ok, tostring(err))
		helpers.assert_true(ok_settings, tostring(err_settings))
		helpers.assert_eq(#commands, 2, "each click opens one dialog")
		helpers.assert_eq(after_ok, 0, "OK opens nothing")
		helpers.assert_eq(opened, 1, "the settings button opens the desktop's touchpad settings, as its row does")
		helpers.assert_true(commands[1]:find("dialog_host.lua' --question", 1, true) ~= nil, "a question with two buttons: " .. commands[1])
		-- shell_quote closes and reopens the quotes around an apostrophe.
		local unquoted = commands[1]:gsub("'\\''", "'")
		-- Titled after the Linux gestures, behind the product name, not the
		-- « Gestes » notification title; the shared note is split into paragraphs.
		local title = require("core.ui._generated.window_titles").compose(i18n.get("menu.gestures.info_title_linux"))
		for _, expected in ipairs({ note, reason, "--title='" .. title .. "'",
			"--ok-label='" .. i18n.get("menu.gestures.system_settings") .. "'",
			"--cancel-label='" .. i18n.get("button.ok") .. "'", "--default-cancel" }) do
			helpers.assert_true(unquoted:find(expected, 1, true) ~= nil, "the dialog shows: " .. expected)
		end
		helpers.assert_true(note:find("\n\n", 1, true) ~= nil, "the shared note is split into paragraphs")
	end)
end)

-- The tray root captures the facade it loaded with and builds nothing for any
-- other (menu/ui/builder/builder.lua, separator_facade_current). One cached
-- before this file still holds the facade replaced above, so it is forgotten:
-- the next require binds a fresh root to the facade later files read.
package.loaded["menu.ui.builder.builder"] = nil
