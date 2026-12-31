--- tests/e2e/boot/boot_scenarios.lua

--- ==============================================================================
--- MODULE: Installed-Application Boot Scenarios
--- DESCRIPTION:
--- Boots the REAL init.lua of an installed Ergoptia.app copy, one child
--- process per boot (boot_child.lua), over the user states that decide what a
--- boot does: a fresh install, the neutral defaults, the recommended preset
--- imported through the menu, and configuration files written by older
--- versions. Every boot must log no ERROR, show no dialog, never exit, and
--- neither write nor look up user data inside the application bundle.
---
--- FEATURES & RATIONALE:
--- 1. hardening-a-startup-zero-error: a startup ERROR reached users while CI
---    stayed green, because no suite booted the driver past the first-run
---    wizard. Each scenario judges the whole boot plus a virtual minute of its
---    deferred work.
--- 2. hardening-b-installed-layout: the driver runs from a copy staged as the
---    app bundle (Contents/Resources/apps), its configuration elsewhere.
---    The apps dashboard read its categories from hs.configdir/data, inside the
---    bundle, and showed nothing (982f2b801).
--- 3. hardening-e-presets: the recommended preset is imported by clicking the
---    real « Restore recommended values » row, then booted: the navigation
---    layer must be non-empty and entered by a key (db71c39bf).
--- 4. Both processors (boot-arch-ollama-default): every scenario boots on an
---    Apple silicon Mac and on an Intel Mac, and two scenarios run at once. The default AI backend
---    follows the processor, and an Intel Mac booting an older config.toml
---    started the Ollama it never installed, with the AI off, and logged an
---    ERROR that arm64 boots could not show. A boot that turns the AI on
---    without its runtime must tell the user so, naming that runtime.
--- 5. The boot's Karabiner lease (layout-name-forms): an Ergopti layout, whose
---    localised and HIToolbox names differ, made the first layout poll report a
---    change that fenced the boot's RESUME in flight, logged « prepared lease
---    RESUME failed: lease-stopping » and opened the error window. The boot of
---    that layout keeps its one lease worker. A real layout switch or a reload
---    while that RESUME is in flight supersedes the activation without an ERROR
---    (lease-stop-supersedes-activation).
--- 6. hardening-h-no-rosetta: on Apple silicon no started process may lack an
---    arm64 slice. dev.155 opened, on a Mac migrated from an Intel one, macOS's
---    "support for Intel-based apps is ending" notice about Python: the boot's
---    input-source probe ran /usr/bin/python3, whose xcode-select shim runs the
---    active developer folder's python3, and that copy was x86_64 only. The
---    migrated Mac keeps those Intel Pythons (and an Intel Homebrew in
---    /usr/local); a Python helper started after the boot must pick the arm64 one.
--- 7. init-boot-logger: a boot WARNING used {1} and {2} as placeholders, which
---    string.format never replaces, so the paths it named never reached the
---    log. No boot line may keep a {N} placeholder.
--- 8. init-boot-mlx: the boot ran its MLX port cleanup (lsof, a curl probe of up
---    to 1 s, ps) on every boot, the AI off included; it only serves the AI
---    warmup. An AI-off boot runs no such shell, and a boot whose AI is on,
---    from config.toml or this Mac's preferences, runs it once. Only the AI-off boot
---    skips the LLM backend bootstrap, and logs that it did.
--- ==============================================================================

local M = {}

local AppDirs = require("core.fs._generated.app_dirs")

-- The configuration folder, relative to HOME, the boots read their files from.
local CONFIG_REL = AppDirs.config.macos_relative

local ON_WINDOWS = package.config:sub(1, 1) == "\\"

-- How many scenarios run at once, one child for each processor: a boot keeps one
-- core busy, and the CI machine of this suite has four.
local SCENARIOS_AT_ONCE = 2

-- The line each boot must reach: the wizard of a fresh install, or the end of
-- a configured boot.
local WIZARD_MARKER = "Onboarding wizard opened."
local BOOTED_MARKER = "Hammerspoon boot SUCCESSFUL."
-- The INFO line init.lua logs when an AI-off boot skips the LLM backend bootstrap.
local LLM_SKIPPED_MARKER = "LLM boot disabled at startup"





-- ==================================
-- ==================================
-- ======= 1/ Staging ===============
-- ==================================
-- ==================================

--- Quotes one value for /bin/sh.
--- @param value string
--- @return string
local function q(value)
	return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

--- Runs one POSIX command and raises on failure.
--- @param command string
local function run(command)
	local result = os.execute(command)
	if not (result == true or result == 0) then error("boot scenarios: command failed: " .. command, 2) end
end

--- Reads one whole file.
--- @param path string
--- @return string|nil
local function read(path)
	local fh = io.open(path, "rb")
	if not fh then return nil end
	local content = fh:read("*a")
	fh:close()
	return content
end

--- Stages Ergoptia.app under `root` from the repository, once for every
--- scenario (a boot must leave it as it found it), with the layout
--- {tools.build}/macos/macos-bundle-manifest.json declares: the driver and the shared
--- tree without tests, launcher sources or documentation (the menu logos are
--- in its tray/data folder), the newest keyboard-layout bundle, the layout
--- registry and a build stamp.
--- @param repo string Repository root.
--- @param root string Scenario root.
local function stage_app(repo, root)
	-- Contents/Resources mirrors the repository root: the app folder and the
	-- registry keep their manifest paths below it (layouts/engine/registry/registry.lua).
	local ids = require("core.text._generated.repo_paths").ids
	local resources = root .. "/Ergoptia.app/Contents/Resources/"
	local app = resources .. ids["ergoptia.shared"]:match("^(.*)/[^/]+$")
	local static = resources .. ids["ergoptia"]:match("^(.*)/[^/]+$")
	local registry = ids["layouts.registry"]
	local registry_parent = static .. "/../" .. registry:match("^(.*)/[^/]+$")
	run("mkdir -p " .. q(app) .. " "
		.. q(registry_parent) .. " " .. q(static .. "/ergopti/macos/bundles") .. " "
		.. q(root .. "/Ergoptia.app/Contents/MacOS"))
	run("cp -R " .. q(repo .. "/" .. require("core.text._generated.repo_paths").ids["ergoptia.macos"]) .. " " .. q(repo .. "/" .. require("core.text._generated.repo_paths").ids["ergoptia.shared"])
		.. " " .. q(app .. "/"))
	run("rm -rf " .. q(app .. "/macos/tests") .. " " .. q(app .. "/macos/launcher")
		.. " " .. q(app .. "/common/tests") .. " " .. q(app .. "/common/tests/lua"))
	run("find " .. q(app) .. " -name '*.md' -type f -exec rm -f {} +")
	run("cp -R " .. q(repo .. "/" .. registry) .. " " .. q(registry_parent .. "/"))
	local newest = nil
	local bundles = repo .. "/" .. require("core.text._generated.repo_paths").ids["layouts.macos_bundles"]
	local listing = io.popen("ls " .. q(bundles))
	for name in listing:lines() do
		if name:match("^Ergopti_v[%d.]+%.bundle$") and (newest == nil or name > newest) then newest = name end
	end
	listing:close()
	run("cp -R " .. q(bundles .. "/" .. assert(newest, "no keyboard-layout bundle"))
		.. " " .. q(static .. "/ergopti/macos/bundles/"))
	local stamp = assert(io.open(app .. "/common/build_stamp.txt", "w"))
	stamp:write("commit=0000000000000000000000000000000000e2e000\n")
	stamp:close()
	local helper = assert(io.open(root .. "/Ergoptia.app/Contents/MacOS/Ergoptia", "w"))
	helper:write("#!/bin/sh\nexit 0\n")
	helper:close()
	run("chmod 755 " .. q(root .. "/Ergoptia.app/Contents/MacOS/Ergoptia"))
end

--- Lists every file of the bundle, to compare before and after the boots.
--- @param root string Scenario root.
--- @return table set Path -> size.
local function bundle_files(root)
	local files = {}
	local listing = io.popen("cd " .. q(root) .. " && find Ergoptia.app -type f")
	for path in listing:lines() do files[path] = true end
	listing:close()
	return files
end





-- =====================================
-- =====================================
-- ======= 2/ User states ==============
-- =====================================
-- =====================================

--- Writes one file under the scenario's HOME.
--- @param home string
--- @param relative string
--- @param content string
local function write_home(home, relative, content)
	local path = home .. "/" .. relative
	run("mkdir -p " .. q(path:match("^(.*)/[^/]+$")))
	local fh = assert(io.open(path, "wb"))
	fh:write(content)
	fh:close()
end

--- The first-run wizard completed with the neutral defaults on a Mac where
--- Karabiner-Elements is set up.
--- @param ctx table Scenario context.
local function neutral_defaults(ctx)
	-- Stamped at the oldest version, so the boot climbs the chain as a release file does.
	local registry = assert(read(ctx.repo .. "/" .. require("core.text._generated.repo_paths").ids["ergoptia.shared"] .. "/settings/data/config_schema/migrations.toml"),
		"migration registry missing")
	local version = assert(registry:match("\noldest_version = (%d+)"), "registry has no oldest version")
	write_home(ctx.home, CONFIG_REL .. "/hammerspoon/config.toml",
		"[_meta]\nschema_version = " .. version .. "\n\n"
		.. assert(read(ctx.driver .. "/_generated/config_template.toml"), "config template missing"))
	ctx.world.install_karabiner(ctx.root .. "/machine", ctx.home)
end

--- The neutral defaults on a Mac that keeps Karabiner-Elements by hand
--- (`[karabiner] runtime = "shared"`): the scenarios about the shared lease and
--- the rules merged into the user's own karabiner.json. The app's own runtime is
--- the default, and the E2E Mac has none installed.
--- @param ctx table Scenario context.
local function kept_shared_runtime(ctx)
	neutral_defaults(ctx)
	write_home(ctx.home, CONFIG_REL .. "/hammerspoon/config_karabiner.toml",
		'[karabiner]\nruntime = "shared"\n')
end

--- Every feature that owns an event tap switched on, on the shared remap engine.
--- @param ctx table Scenario context.
local function tap_features_on(ctx)
	kept_shared_runtime(ctx)
	local relative = CONFIG_REL .. "/hammerspoon/config.toml"
	local toml = assert(read(ctx.home .. "/" .. relative), "config.toml missing")
	for _, section in ipairs({ "hotstrings", "shortcuts", "gestures", "metrics" }) do
		local replaced
		toml, replaced = toml:gsub("(\n%[" .. section .. "%]\nenabled = )false\n", "%1true\n", 1)
		assert(replaced == 1, "the config template no longer opens [" .. section .. "] with enabled = false")
	end
	write_home(ctx.home, relative, toml)
end

--- The neutral defaults with the AI turned on in config.toml only: no value in
--- this Mac's preferences, as after a copied or restored configuration.
--- @param ctx table Scenario context.
local function ai_on_in_config(ctx)
	neutral_defaults(ctx)
	local path = ctx.home .. "/" .. CONFIG_REL .. "/hammerspoon/config.toml"
	local toml, replaced = assert(read(path), "config.toml missing"):gsub("\n%[llm%]\nenabled = false\n",
		"\n[llm]\nenabled = true\n", 1)
	assert(replaced == 1, "the config template no longer opens [llm] with enabled = false")
	write_home(ctx.home, CONFIG_REL .. "/hammerspoon/config.toml", toml)
end

--- The AI turned on in config.toml and in this Mac's preferences.
--- @param ctx table Scenario context.
local function ai_consented(ctx)
	ai_on_in_config(ctx)
	ctx.settings = { ["ergopti.llm.enabled"] = true }
end

--- A saved widget position whose X coordinate survived but whose Y did not.
--- Metrics starts through the configured boot; real key events make it visible.
--- @param ctx table Scenario context.
local function partial_wpm_position(ctx)
	neutral_defaults(ctx)
	local relative = CONFIG_REL .. "/hammerspoon/config.toml"
	local config = assert(read(ctx.home .. "/" .. relative))
	local enabled, enabled_count = config:gsub("%[metrics%]\nenabled = false", "[metrics]\nenabled = true")
	assert(enabled_count == 1, "the metrics configuration section must be present exactly once")
	-- The shipped widget is hidden and shows its graph (decision of 2026-11-03): the
	-- scenario shows it and turns the graph off, so the child finds the compact pill.
	local shown, shown_count = enabled:gsub("wpm_widget_visible = false", "wpm_widget_visible = true")
	assert(shown_count == 1, "the widget visibility configuration must be present exactly once")
	local compact, graph_count = shown:gsub("wpm_widget_graph = true", "wpm_widget_graph = false")
	assert(graph_count == 1, "the shipped widget must show its graph exactly once in the configuration")
	write_home(ctx.home, relative, compact)
	ctx.settings = { ["ergopti.wpm_widget.pos_x"] = 120 }
	-- An existing Metrics user already owns its device identity and folders.
	-- The world has no hardware UUID probe, so the saved identity uses its
	-- documented host-name fallback, without replacing the production resolver.
	write_home(ctx.home, CONFIG_REL .. "/metrics/by_device/e2e-wpm/device.json",
		'{"device_id":"e2e-wpm","name":"E2E Mac","os":"darwin",'
		.. '"host_signature":"fallback:unknown","created_at":"2024-01-01"}\n')
	-- The SQLite mirror lives in the persistent cache folder since L64.
	run("mkdir -p " .. q(ctx.home .. "/" .. AppDirs.macos.cache_relative .. "/metrics/e2e-wpm"))
end

--- A configuration folder an older release left, with its config.toml from the
--- shared migration corpus (a file that version wrote).
--- @param case string Case directory under common/tests/corpus/config_migrations.
--- @param extra function|nil Adds more of that release's state.
--- @return function setup
local function older_release(case, extra)
	return function(ctx)
		local input = ctx.repo .. "/" .. require("core.text._generated.repo_paths").ids["ergoptia.shared"] .. "/tests/corpus/config_migrations/" .. case .. "/input.toml"
		write_home(ctx.home, CONFIG_REL .. "/hammerspoon/config.toml", assert(read(input), "missing " .. input))
		write_home(ctx.home, CONFIG_REL .. "/wrap_symbols.toml", "")
		ctx.world.install_karabiner(ctx.root .. "/machine", ctx.home)
		if extra then extra(ctx) end
	end
end

--- A Mac migrated from an Intel one: the Command Line Tools and the Homebrew
--- it brought along are x86_64 only, beside an Apple silicon Homebrew.
--- @param ctx table Scenario context.
local function migrated_from_intel(ctx)
	neutral_defaults(ctx)
	local machine = ctx.root .. "/machine"
	ctx.world.write_macho(machine .. "/Library/Developer/CommandLineTools/usr/bin/python3", { "x86_64" })
	ctx.world.write_macho(machine .. "/usr/local/bin/python3", { "x86_64" })
	ctx.world.write_macho(machine .. "/opt/homebrew/bin/python3", { "arm64" })
end

--- The same migrated Mac without any arm64 Python: nothing at boot needs one,
--- so the boot neither starts an Intel Python nor asks for a native one.
--- @param ctx table Scenario context.
local function migrated_from_intel_without_native_python(ctx)
	neutral_defaults(ctx)
	local machine = ctx.root .. "/machine"
	ctx.world.write_macho(machine .. "/Library/Developer/CommandLineTools/usr/bin/python3", { "x86_64" })
	ctx.world.write_macho(machine .. "/usr/local/bin/python3", { "x86_64" })
end

--- The preference keys and the tilde paths.toml of releases before the
--- namespaced settings ({tools}/diagnostics/macos/launch/macos_launch_gate.py: upgraded,
--- tilde_paths).
--- @param ctx table
local function legacy_settings_and_tilde_paths(ctx)
	ctx.settings = {
		i18n_locale = "fr",
		["llm.enabled"] = false,
		llm_backend = "mlx",
		llm_max_words = 20,
		magickey_repeat_enabled = true,
		ergopti_menubar_logo_variant = "default",
	}
	write_home(ctx.home, AppDirs.config.macos_paths_file,
		"# Custom paths — auto-generated by ErgoptiPlus.\n\nConfigDirPath = \"~/" .. CONFIG_REL .. "/\"\n")
end

-- The config.toml files older macOS releases wrote: every shipped case of the
-- shared migration corpus, found by name so a new case boots without an edit
-- here. An unstamped one predates the namespaced settings, and its release
-- also left their preference keys and a tilde paths.toml.
local CORPUS_REL = "/" .. require("core.text._generated.repo_paths").ids["ergoptia.shared"] .. "/tests/corpus/config_migrations"

--- Reads one key of one table of a flat config.toml (headers, then
--- `key = value` lines), the shape every corpus input has.
--- @param toml string File content.
--- @param section string Table header without brackets, e.g. "llm".
--- @param key string
--- @return string|nil value Raw value text.
local function toml_value(toml, section, key)
	local current = nil
	for line in toml:gmatch("[^\n]+") do
		local header = line:match("^%s*%[([^%]]+)%]%s*$")
		if header then
			current = header
		elseif current == section then
			local value = line:match("^%s*" .. key .. "%s*=%s*(.-)%s*$")
			if value then return value end
		end
	end
	return nil
end

--- The runtime a boot that turns the AI on must name when it is missing, as
--- the product defines it: the selected backend, else the platform default
--- (MLX on Apple silicon, Ollama on Intel). The E2E Mac installs neither.
--- @param case table { enables_ai, selected } from older_release_cases.
--- @param arch string
--- @return string|nil runtime Product name, or nil when the AI stays off.
local function missing_ai_runtime(case, arch)
	if not case.enables_ai then return nil end
	local selected = case.selected or (arch == "arm64" and "mlx" or "ollama")
	return ({ mlx = "MLX", ollama = "Ollama" })[selected]
end

--- The shipped corpus cases of macOS, sorted, each with its schema version
--- and what its config.toml says about the AI.
--- @param repo string Repository root.
--- @return table cases { name, stamped, enables_ai, selected }
local function older_release_cases(repo)
	local cases = {}
	local listing = io.popen("ls " .. q(repo .. CORPUS_REL))
	for name in listing:lines() do
		if name:match("^shipped_.+_on_macos$") then
			local input = assert(read(repo .. CORPUS_REL .. "/" .. name .. "/input.toml"), "missing input of " .. name)
			cases[#cases + 1] = {
				name = name,
				stamped = input:find("schema_version%s*=") ~= nil,
				enables_ai = toml_value(input, "llm", "enabled") == "true",
				selected = (toml_value(input, "llm.models", "selected") or ""):match('^"(%w+)"$'),
			}
		end
	end
	listing:close()
	table.sort(cases, function(a, b) return a.name < b.name end)
	return cases
end

--- Every scenario: the fixed user states, then one per older release.
--- @param repo string Repository root.
--- @return table scenarios
local function scenarios(repo)
	local list = {
		{ name = "a fresh install opens the first-run wizard", steps = { "boot" }, marker = WIZARD_MARKER },
		{ name = "the neutral defaults boot", setup = neutral_defaults, steps = { "boot" }, marker = BOOTED_MARKER,
			ai_enabled = false },
		-- One refused event tap used to roll back the whole boot, which waited for
		-- the grant with a few menu rows: everything else must start at once.
		{ name = "a Mac without the Accessibility permission boots, then follows its grant (boot-without-accessibility)",
			setup = tap_features_on, steps = { "grant_accessibility" }, marker = BOOTED_MARKER,
			machine = "without_accessibility", facts = {
				missing_live_taps = "0", missing_refused_starts = "0", missing_menu_names_it = "true",
				missing_remap_on = "true", missing_features_on = "true", missing_signal_rules = "0",
				granted_taps_run = "true", granted_refused_starts = "0", granted_menu_names_it = "false",
				granted_key_reaches_taps = "true", granted_signal_rules = "true", removed_live_taps = "0", removed_menu_names_it = "true",
				granted_again_same_taps = "true", native_reloads_seen = "0", lease_phase = "active" } },
		{ name = "the AI turned on and consented boots its MLX port cleanup (init-boot-mlx)", setup = ai_consented,
			steps = { "boot" }, marker = BOOTED_MARKER, ai_enabled = true },
		-- The cleanup gate read the preferences alone while the AI bootstrap fell
		-- back to config.toml: this boot started the AI with no cleanup.
		{ name = "the AI turned on in config.toml alone boots its MLX port cleanup (init-boot-mlx-config)",
			setup = ai_on_in_config, steps = { "boot" }, marker = BOOTED_MARKER, ai_enabled = true },
		{ name = "the layout menu selects French through its native fallback (native-layout-selection)",
			setup = neutral_defaults, steps = { "select_layout_natively" }, marker = BOOTED_MARKER,
			machine = "native_layout_selection", facts = { layout_set_attempts = "1", layout_native_selections = "1",
				layout_native_environment = "true", layout_native_result = "0",
				layout_native_role = "--select-input-source-by-name",
				layout_selected_source = "com.apple.keylayout.French",
				layout_french_checked = "true", layout_missing_refused = "true", layout_missing_unchanged = "true",
				layout_missing_native_result = "MISS" } },
		{ name = "the layout menu preserves ABC when Carbon refuses selection (native-layout-selection-refused)",
			setup = neutral_defaults, steps = { "select_layout_natively" }, marker = BOOTED_MARKER,
			machine = "native_layout_selection_refused", facts = { layout_set_attempts = "1", layout_native_selections = "0",
				layout_native_environment = "true", layout_native_result = "-50",
				layout_native_role = "--select-input-source-by-name",
				layout_selected_source = "com.apple.keylayout.ABC",
				layout_french_checked = "false", layout_missing_refused = "true", layout_missing_unchanged = "true",
				layout_missing_native_result = "MISS" } },
		{ name = "the layout menu refuses ambiguous native names (native-layout-selection-ambiguous)",
			setup = neutral_defaults, steps = { "select_layout_natively" }, marker = BOOTED_MARKER,
			machine = "native_layout_selection_ambiguous", facts = { layout_set_attempts = "1", layout_native_selections = "0",
				layout_native_environment = "true", layout_native_result = "ambiguous",
				layout_native_role = "--select-input-source-by-name", layout_selected_source = "com.apple.keylayout.ABC",
				layout_french_checked = "false", layout_missing_refused = "true", layout_missing_unchanged = "true",
				layout_missing_native_result = "MISS" } },
		{ name = "a partial saved WPM position recovers after typing (wpm-partial-position)",
			setup = partial_wpm_position, steps = { "type_for_wpm" }, marker = BOOTED_MARKER,
			facts = { wpm_input_counted = "true", wpm_canvas_visible = "1", wpm_position_recovered = "true" } },
		-- Booted over the recommended preset, it then opens every window and file the
		-- action catalogue can open, which the recommended shortcuts admit.
		-- The navigation layer it deploys is read back from the user's karabiner.json.
		{ name = "the recommended preset imported from the menu boots and opens its windows",
			setup = kept_shared_runtime, steps = { "restore_recommended", "open_windows" }, marker = BOOTED_MARKER,
			recommended = true },
		-- The default: the app's own runtime, absent from this Mac. The edit is saved for the
		-- runtime's admission, with no error, dialog or reverted setting.
		{ name = "the recommended preset imported without the app's own runtime installed boots and saves",
			setup = neutral_defaults, steps = { "restore_recommended" }, marker = BOOTED_MARKER },
		-- macOS keeps a three-finger tap it runs itself: the slot is held and
		-- greyed, and the boot shows no dialog, since only macOS would react.
		{ name = "a native three-finger conflict is held without a boot dialog (gesture-conflict-boot)",
			setup = neutral_defaults, steps = { "restore_recommended", "gesture_conflict" }, marker = BOOTED_MARKER,
			machine = "gesture_conflict", held_gesture_conflict = true },
		-- world.MACHINES: the machine each boot runs on, and the lease facts it ends with.
		{ name = "an Ergopti layout boots while the lease worker answers late, on one lease worker",
			setup = kept_shared_runtime, steps = { "boot" }, marker = BOOTED_MARKER,
			machine = "ergopti_layout_slow_worker", facts = { lease_workers = "1", lease_phase = "active" } },
		{ name = "a layout switch while the boot's RESUME is in flight activates a fresh lease",
			setup = kept_shared_runtime, steps = { "boot" }, marker = BOOTED_MARKER,
			machine = "layout_switch_during_resume", facts = { lease_workers = "2", lease_phase = "active" } },
		{ name = "a reload while the boot's RESUME is in flight fences the lease before reloading",
			setup = kept_shared_runtime, steps = { "boot" }, marker = BOOTED_MARKER,
			machine = "reload_during_resume", facts = { native_reloads = "1", lease_phase = "idle" } },
		-- hardening-h-no-rosetta: the recommended shortcuts, then a Python helper
		-- (the display-mirror shortcut), which must pick the arm64 Homebrew.
		{ name = "a Mac migrated from Intel boots and runs a Python helper without Rosetta",
			setup = migrated_from_intel, steps = { "restore_recommended", "python_helper" }, marker = BOOTED_MARKER },
		{ name = "a Mac migrated from Intel without an arm64 Python boots without Rosetta",
			setup = migrated_from_intel_without_native_python, steps = { "boot" }, marker = BOOTED_MARKER },
	}
	for _, case in ipairs(older_release_cases(repo)) do
		list[#list + 1] = {
			name = "an older release's config.toml boots (" .. case.name
				.. (case.stamped and ")" or ", unstamped, with legacy settings and a tilde paths.toml)"),
			setup = older_release(case.name, not case.stamped and legacy_settings_and_tilde_paths or nil),
			steps = { "boot" }, marker = BOOTED_MARKER,
			-- The legacy preference keys of an unstamped release turn the AI off
			ai_runtime = case.stamped and function(arch) return missing_ai_runtime(case, arch) end or nil,
		}
		list[#list].ai_enabled = case.stamped and case.enables_ai
	end
	if #list < 6 then error("boot scenarios: the migration corpus holds fewer than three macOS releases") end
	local turns_ai_on = false
	for _, scenario in ipairs(list) do
		turns_ai_on = turns_ai_on or (scenario.ai_runtime ~= nil and scenario.ai_runtime("x86_64") ~= nil)
	end
	if not turns_ai_on then
		error("boot scenarios: no stamped macOS release of the migration corpus turns the AI on")
	end
	return list
end





-- ===================================
-- ===================================
-- ======= 3/ Running and judging ====
-- ===================================
-- ===================================

--- The shell command of one child, its settings file written.
--- @param ctx table Scenario context of one architecture.
--- @param action string boot_child action.
--- @return string command
local function child_command(ctx, action)
	local machine = ctx.machine or "standard"
	local settings_file = ctx.root .. "/settings.lua"
	-- Kept settings are written by the scenario's first boot, then by each child.
	if not (ctx.keep_settings and read(settings_file)) then
		local fh = assert(io.open(settings_file, "w"))
		fh:write("return {\n")
		for key, value in pairs(ctx.settings or {}) do
			fh:write(string.format("\t[%q] = %s,\n", key, type(value) == "string" and string.format("%q", value)
				or tostring(value)))
		end
		fh:write("}\n")
		fh:close()
	end
	return table.concat({
		"cd " .. q(ctx.root) .. " &&",
		"HOME=" .. q(ctx.home), "TMPDIR=" .. q(ctx.root .. "/tmp"),
		"ERGOPTI_BOOT_KEEP_SETTINGS=" .. (ctx.keep_settings and "1" or ""), "XDG_CONFIG_HOME=", "XDG_STATE_HOME=", "XDG_DATA_HOME=", "XDG_CACHE_HOME=",
		q(ctx.interpreter), q(ctx.driver .. "/tests/e2e/boot/boot_child.lua"),
		q(ctx.driver), q(ctx.app_root), q(ctx.root .. "/machine"), q(ctx.home), q(action), q(ctx.arch),
		q(settings_file), q(machine),
	}, " ")
end

--- Runs children at once, so that a second processor or scenario costs no
--- second wait.
--- @param jobs table { ctx, action } entries, each scenario context at most once.
local function run_children(jobs)
	local commands = {}
	for index, job in ipairs(jobs) do
		job.output_path = job.ctx.root .. "/" .. job.action .. ".out"
		commands[index] = "(" .. child_command(job.ctx, job.action) .. ") > " .. q(job.output_path) .. " 2>&1 &"
	end
	commands[#commands + 1] = "wait"
	-- Each child's output is judged, not this shell's status
	os.execute(table.concat(commands, " "))
	for _, job in ipairs(jobs) do job.output = read(job.output_path) or "" end
end

--- What one boot showed the user or did to the bundle, as failure lines.
--- @param output string Child output.
--- @param action string
--- @param marker string|nil Line the boot must reach.
--- @return table problems
local function judge(output, action, marker)
	local problems = {}
	for line in output:gmatch("[^\n]+") do
		if line:find("%[ERROR%]") or line:find("%[FATAL%]") then
			problems[#problems + 1] = "logged " .. line:gsub("^%S+ %S+ ", "")
		elseif line:find("^%d%d%d%d%-") and line:find("{%d+}") then
			-- init-boot-logger: the logger formats with string.format, so a {1}
			-- placeholder reaches the file as is and hides its value.
			problems[#problems + 1] = "logged an unformatted placeholder: " .. line:gsub("^%S+ %S+ ", "")
		else
			local kind = line:match("^E2E_([%u_]+) ")
			if kind == "DIALOG" or kind == "EXIT" or kind == "BUNDLE_WRITE" or kind == "BUNDLE_READ_MISSING"
				or kind == "OPEN_MISSING" or kind == "ROSETTA"
				or kind == "TIMER_RAISED" or kind == "TAP_RAISED" or kind == "BOOT_RAISED"
				or kind == "SCENARIO_FAILED" then
				problems[#problems + 1] = line
			end
		end
	end
	if not output:find("E2E_DONE " .. action, 1, true) then
		problems[#problems + 1] = "the " .. action .. " child never finished: " .. output:sub(-400)
	end
	if marker and not output:find(marker, 1, true) then
		problems[#problems + 1] = "the boot never logged « " .. marker .. " »"
	end
	return problems
end

--- What one boot's facts contradict of the facts its scenario expects, as
--- failure lines; the last E2E_FACT line of a key wins.
--- @param output string Child output.
--- @param expected table|nil key -> value.
--- @return table problems
local function judge_facts(output, expected)
	local problems = {}
	local actual = {}
	for key, value in output:gmatch("E2E_FACT ([%w_]+)=([^\n]*)") do actual[key] = value end
	local keys = {}
	for key in pairs(expected or {}) do keys[#keys + 1] = key end
	table.sort(keys)
	for _, key in ipairs(keys) do
		if actual[key] ~= expected[key] then
			problems[#problems + 1] = string.format("fact %s is %s, expected %s", key, tostring(actual[key]),
				expected[key])
		end
	end
	return problems
end

--- The navigation layer the recommended preset deployed: Karabiner
--- manipulators that need the layer, and those that enter it.
--- @param home string
--- @param json table The shared JSON codec.
--- @return integer layer_rows, integer entering_rows
local function navigation_layer(home, json)
	local decoded = json.decode(read(home .. "/.config/karabiner/karabiner.json") or "{}")
	local layer_rows, entering = 0, 0
	local function is_layer(name) return type(name) == "string" and name:find("^ergopti_layer_active") ~= nil end
	local function walk(node, in_manipulator)
		if type(node) ~= "table" then return end
		if type(node.set_variable) == "table" and is_layer(node.set_variable.name) and node.set_variable.value == 1 then
			entering = entering + 1
		end
		if node.type == "variable_if" and is_layer(node.name) and node.value == 1 and in_manipulator then
			layer_rows = layer_rows + 1
		end
		for _, child in pairs(node) do walk(child, in_manipulator or node.from ~= nil) end
	end
	walk(decoded, false)
	return layer_rows, entering
end

--- The keys the shipped recommended layer binds on one OS: its `all` table
--- and that OS's table (common/layouts/data/layers.recommended.toml).
--- @param shared string The common folder.
--- @param os_name string "macos" or "linux".
--- @return integer keys
local function recommended_layer_keys(shared, os_name)
	local fh = assert(io.open(shared .. "/layouts/data/layers.recommended.toml", "rb"), "the shipped layer preset is missing")
	local keys, count, scope = {}, 0, nil
	for line in fh:lines() do
		local header = line:match("^%[layers%.[%w_]+%.([%w_]+)%]")
		if header then
			scope = header
		elseif line:match("^%[") then
			scope = nil
		elseif scope == "all" or scope == os_name then
			local key = line:match('^"([^"]+)"%s*=')
			if key and not keys[key] then
				keys[key] = true
				count = count + 1
			end
		end
	end
	fh:close()
	return count
end

--- The Pythons a child started, as the world recorded them, split between its
--- boot and its action (boot_child records E2E_PHASE between the two).
--- @param output string Child output.
--- @return table boot, table action E2E_SPAWN_ARCH lines of Python executables.
local function started_pythons(output)
	local boot, action = {}, {}
	local current = boot
	for line in output:gmatch("[^\n]+") do
		if line:match("^E2E_PHASE ") then current = action end
		local executable = line:match("^E2E_SPAWN_ARCH (%S+)")
		if executable and executable:match("/python[%d.]*$") then current[#current + 1] = line end
	end
	return boot, action
end

--- Whether a child's boot, before its action, logged a line holding `marker`.
--- @param output string Child output.
--- @param marker string Plain text.
--- @return boolean logged
local function boot_logged(output, marker)
	for line in output:gmatch("[^\n]+") do
		if line:match("^E2E_PHASE ") then return false end
		if line:find(marker, 1, true) then return true end
	end
	return false
end

--- How many MLX port cleanup shells a child started during its boot: the
--- world records each task start, and the cleanup is the one that lists the
--- port's listeners (ai/engine/bootstrap/boot_cleanup.lua).
--- @param output string Child output.
--- @return integer count E2E_TASK lines before E2E_PHASE that run lsof on a port.
local function boot_port_cleanups(output)
	local count = 0
	for line in output:gmatch("[^\n]+") do
		if line:match("^E2E_PHASE ") then break end
		if line:match("^E2E_TASK ") and line:find("lsof -nP -iTCP:", 1, true) then count = count + 1 end
	end
	return count
end

--- Whether a boot told the user that the AI runtime it needs is missing: a
--- notification naming that runtime (a product name, never translated).
--- @param output string Child output.
--- @param runtime string "MLX" or "Ollama".
--- @return boolean told
local function notified_missing_runtime(output, runtime)
	for line in output:gmatch("[^\n]+") do
		if line:match("^E2E_NOTIFY ") and line:find(runtime, 1, true) then return true end
	end
	return false
end

--- Prepares one scenario's Mac for each architecture.
--- @param scenario table
--- @param index integer Its place among the selected ones, which names its folder.
--- @param shared table What every context holds, and the architectures.
--- @return table contexts
local function open_scenario(scenario, index, shared)
	local contexts = {}
	for _, arch in ipairs(shared.architectures) do
		local root = shared.scratch .. "/" .. index .. "-" .. arch
		local ctx = {
			root = root, home = root .. "/home", repo = shared.repo, driver = shared.driver, app_root = shared.app_root,
			interpreter = shared.interpreter, world = shared.world, arch = arch, problems = {},
			machine = scenario.machine, keep_settings = shared.keep_settings,
		}
		run("mkdir -p " .. q(ctx.home) .. " " .. q(root .. "/tmp"))
		if scenario.setup then scenario.setup(ctx) end
		contexts[#contexts + 1] = ctx
	end
	return contexts
end

--- init-boot-mlx: the port cleanup belongs to an AI-on boot only, and only an
--- AI-off boot skips the LLM backend bootstrap, and says so.
--- @param output string Child output.
--- @param ai_enabled boolean
--- @return table problems
local function judge_ai_boot(output, ai_enabled)
	local problems = {}
	local cleanups = boot_port_cleanups(output)
	if ai_enabled and cleanups ~= 1 then
		problems[#problems + 1] = "the AI-on boot ran " .. cleanups .. " MLX port cleanup(s), expected 1"
	elseif not ai_enabled and cleanups ~= 0 then
		problems[#problems + 1] = "the AI-off boot ran the MLX port cleanup"
	end
	if boot_logged(output, LLM_SKIPPED_MARKER) == ai_enabled then
		problems[#problems + 1] = ai_enabled and "the AI-on boot skipped the LLM backend bootstrap"
			or "the AI-off boot never skipped the LLM backend bootstrap"
	end
	return problems
end

--- What one child contradicts of its scenario, added to its context.
--- @param scenario table
--- @param job table { ctx, action, output }
local function judge_step(scenario, job)
	local ctx, action, output = job.ctx, job.action, job.output
	local function add(problems)
		for _, problem in ipairs(problems) do ctx.problems[#ctx.problems + 1] = action .. ": " .. problem end
	end
	add(judge(output, action, action ~= "restore_recommended" and scenario.marker or nil))
	add(judge_facts(output, scenario.facts))
	if scenario.held_gesture_conflict and action == "gesture_conflict" then
		add(judge_facts(output, { system_tap_3_state = "taken" }))
	end
	-- hardening-h: the boot starts no Python at all; the helper starts one,
	-- which the ROSETTA judgment above then covers.
	local boot_pythons, action_pythons = started_pythons(output)
	if #boot_pythons > 0 then add({ "the boot started a Python: " .. boot_pythons[1] }) end
	if action == "python_helper" and #action_pythons == 0 then add({ "the Python helper started no Python" }) end
	if action ~= "boot" then return end
	if scenario.ai_enabled ~= nil then add(judge_ai_boot(output, scenario.ai_enabled)) end
	local runtime = scenario.ai_runtime and scenario.ai_runtime(ctx.arch) or nil
	if runtime and not notified_missing_runtime(output, runtime) then
		add({ "the AI is on without " .. runtime .. ", and no notification names it" })
	end
end

--- Runs the steps of several scenarios side by side: the first step of each,
--- then the second ones.
--- @param group table { scenario, contexts } entries.
--- @param options table The options of M.run.
local function run_steps(group, options)
	local position = 0
	while true do
		position = position + 1
		local jobs = {}
		for _, member in ipairs(group) do
			local action = (options.steps or member.scenario.steps)[position]
			for _, ctx in ipairs(action and member.contexts or {}) do
				jobs[#jobs + 1] = { ctx = ctx, action = action, scenario = member.scenario }
			end
		end
		if #jobs == 0 then return end
		run_children(jobs)
		for _, job in ipairs(jobs) do
			if options.on_output then options.on_output(job.action, job.ctx.arch, job.output) end
			judge_step(job.scenario, job)
		end
	end
end

--- hardening-b: the bundle a boot leaves is the bundle it found.
--- @param before table Files of the bundle, as a set.
--- @param after table
--- @return table problems
local function bundle_changes(before, after)
	local problems = {}
	for path in pairs(after) do
		if not before[path] then problems[#problems + 1] = "created inside the bundle: " .. path end
	end
	for path in pairs(before) do
		if not after[path] then problems[#problems + 1] = "deleted from the bundle: " .. path end
	end
	return problems
end

--- Every key the preset binds on macOS has at least one manipulator gated on
--- the layer; the layer was empty before db71c39bf.
--- @param check table
--- @param ctx table
--- @param json table The shared JSON codec.
local function check_recommended_layer(check, ctx, json)
	local layer_rows, entering = navigation_layer(ctx.home, json)
	local preset_keys = recommended_layer_keys(ctx.repo .. "/" .. require("core.text._generated.repo_paths").ids["ergoptia.shared"], "macos")
	if layer_rows >= preset_keys and preset_keys > 0 and entering > 0 then
		check.pass(string.format("hardening-e-presets (%s): the recommended navigation layer is deployed "
			.. "(%d rows for %d preset keys) and a key enters it (%d)", ctx.arch, layer_rows, preset_keys, entering))
	else
		check.fail("hardening-e-presets (" .. ctx.arch .. "): the recommended navigation layer is "
			.. "deployed and entered", string.format("at least %d rows and an entering key", preset_keys),
			string.format("%d rows, %d entering", layer_rows, entering))
	end
end

--- Gives a scenario's verdict for one architecture, then drops its Mac.
--- @param check table
--- @param scenario table
--- @param ctx table
--- @param json table The shared JSON codec.
local function close_scenario(check, scenario, ctx, json)
	local label = "hardening-a/b boot (" .. ctx.arch .. "): " .. scenario.name
	if #ctx.problems == 0 then
		check.pass(label)
	else
		check.fail(label, "no ERROR, dialog or bundle write, any missing AI runtime named, and its facts",
			table.concat(ctx.problems, "\n        ", 1, math.min(#ctx.problems, 12)))
	end
	if scenario.recommended then check_recommended_layer(check, ctx, json) end
	run("rm -rf " .. q(ctx.root))
end

--- Runs every scenario through `check`, on every architecture.
--- @param check table { pass(label), fail(label, expected, actual), skip(label) }
--- @param options table { driver, interpreter, scenario?, source_repo?, steps?,
---        architectures?, on_output?, keep_settings? }: `steps` replaces the selected scenarios' own
---        steps and `on_output(action, arch, output)` receives each child's output
---        (the benchmarks, tests/bench); `keep_settings` hands each boot the
---        preferences the previous one stored.
function M.run(check, options)
	if ON_WINDOWS then
		check.skip("installed-application boot scenarios need a POSIX shell, cp, ls and find")
		return
	end
	local world = dofile(options.driver .. "/tests/e2e/boot/world.lua")
	-- Loaded by path: the scenarios make no assumption on the caller's package.path.
	local json = dofile(options.driver .. "/../common/core/text/engine/json.lua")
	-- A source checkout may differ from the harness for a safe red/green replay.
	-- Normal E2E stages the same checkout that supplies its test support.
	local repo = options.source_repo or options.driver:gsub("/" .. require("core.text._generated.repo_paths").ids["ergoptia.macos"] .. "/?$", "")
	local selected = {}
	for _, scenario in ipairs(scenarios(repo)) do
		if options.scenario == nil or scenario.name:find(options.scenario, 1, true) then
			selected[#selected + 1] = scenario
		end
	end
	assert(#selected > 0, "no installed-application boot scenario matched the requested selection")
	local scratch = os.tmpname()
	os.remove(scratch)
	local app_root = scratch .. "/app"
	stage_app(repo, app_root)
	local before = bundle_files(app_root)
	local shared = {
		scratch = scratch, repo = repo, driver = options.driver, app_root = app_root, world = world,
		interpreter = options.interpreter, keep_settings = options.keep_settings,
		architectures = options.architectures or world.ARCHITECTURES,
	}
	for first = 1, #selected, SCENARIOS_AT_ONCE do
		local group = {}
		for index = first, math.min(first + SCENARIOS_AT_ONCE - 1, #selected) do
			group[#group + 1] = { scenario = selected[index], contexts = open_scenario(selected[index], index, shared) }
		end
		run_steps(group, options)
		local after = bundle_files(app_root)
		local changes = bundle_changes(before, after)
		before = after
		for _, member in ipairs(group) do
			for _, ctx in ipairs(member.contexts) do
				-- The boots of one group run at once: any of them may have written it
				for _, problem in ipairs(changes) do ctx.problems[#ctx.problems + 1] = problem end
				close_scenario(check, member.scenario, ctx, json)
			end
		end
	end
	run("rm -rf " .. q(scratch))
end

return M
