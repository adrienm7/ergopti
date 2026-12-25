--- tests/unit/layouts/engine/registry/test_registry_operations.lua

--- ==============================================================================
--- MODULE: Layout Registry Operations (Linux)
--- DESCRIPTION:
--- Install, uninstall, select and the live number-row options: what each asks
--- the installer for, what it leaves on disk, and the one answer it gives. An
--- operation that is refused leaves the slot free and the machine as it was.
--- The conversion and the installer's reports have their own cases in
--- test_registry_conversion.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Stage = require("tests.support.layouts.engine.registry.registry_stage")

local DIR = Stage.DIR
local REFUSED = Stage.report({ ok = false, detail = "refused" })
local DAMAGED = "the installed-layouts record is not valid JSON"

--- The arguments of the installer's nth run, without the script.
local function asked(stage, index)
	local args = {}
	for position = 2, #stage.runs[index or 1].args do args[#args + 1] = stage.runs[index or 1].args[position] end
	return args
end

--- Runs one operation on a fresh stage and asserts its one answer.
--- @param options table|nil Stage options.
--- @param call function call(R, done, deps)
--- @param expected table
--- @param name string|nil
--- @return table stage, table R, table deps
local function answered(options, call, expected, name)
	local R, deps, stage = Stage.new(options)
	if options and options.change then options.change(deps, stage) end
	local outcome = Stage.ask(function(done) return call(R, done, deps) end)
	Stage.assert_answer(R, deps, outcome, expected, name)
	stage.dispatched = outcome.dispatched
	if expected[1] then
		helpers.assert_true(#stage.logged.start > 0, "the operation says it started")
		helpers.assert_eq(#stage.logged.success, #stage.logged.start, "and each start its end")
	end
	return stage, R, deps
end

local function installing(id) return function(R, done, deps) return R.install(id or "ergol", done, deps) end end

local function installs()
	helpers.it("installs a layout with its languages and records it", function()
		local stage, R, deps = answered(nil, installing(), { true, { entry = Stage.entry("ergol"), source = "network", verified = true } })
		helpers.assert_eq(stage.dispatched, true)
		helpers.assert_eq(asked(stage), { "install", "--layout-id", "ergol", "--display-name", "Layout ergol", "--source-dir",
			DIR .. "ergol", "--language", "fr", "--language", "en" })
		helpers.assert_eq(stage.files[DIR .. "ergol.keylayout"], "text")
		helpers.assert_eq(Stage.recorded(stage), { "ergol" })
		helpers.assert_eq(R.snapshot(deps).installed.ergol.version, "1.2.3")
		helpers.assert_nil(stage.staged, "this layout has no extension")
		local ports = stage.acquired.ports
		stage.files["/shipped/ergol/ergol.keylayout"] = "shipped"
		helpers.assert_eq(ports.read_bundled("ergol/ergol.keylayout"), "shipped")
		helpers.assert_true(stage.acquired.settings == deps.settings and ports.bundled_index == deps.bundled_index)
	end)

	helpers.it("installs a layout that names no language, and reads no shipped copy it lacks", function()
		local stage = answered({ change = function(deps)
			deps.bundled_index, deps.bundled_dir = { layouts = { Stage.entry("ergol", { languages = false }) } }, nil
		end }, installing(), { true, { entry = Stage.entry("ergol", { languages = false }), source = "network", verified = true } })
		helpers.assert_eq(#asked(stage), 7)
		helpers.assert_nil(stage.acquired.ports.read_bundled("ergol/ergol.keylayout"))
	end)

	helpers.it("stages the extension before the layout", function()
		local entry = Stage.entry("ergol", { extension = { id = "ergol", files = {} } })
		local function with_extension(deps) deps.bundled_index = { layouts = { entry } } end
		local content = { ["a.toml"] = "x" }
		local acquire = { true, { text = "text", source = "network", content = content } }
		local R, deps, stage = Stage.new({ acquire = acquire, hold = true })
		with_extension(deps)
		R.install("ergol", function() end, deps)
		helpers.assert_eq({ stage.staged.dir, stage.staged.id, stage.staged.content }, { DIR, "ergol", content })
		stage.files["/x"] = "kept"
		helpers.assert_eq(stage.staged.ports.read("/x"), "kept")
		helpers.assert_eq({ stage.staged.ports.write("/cfg/ext/a.toml", "x") }, { true })
		helpers.assert_eq(stage.files["/cfg/ext/a.toml"], "x")
		answered({ acquire = acquire, change = with_extension }, installing(),
			{ true, { entry = entry, source = "network", verified = true } })
		local refused = answered({ acquire = acquire, extension = { false, "content changed" }, change = with_extension },
			installing(), { false, "write_failed", "content changed" })
		helpers.assert_eq(refused.trace, {}, "the layout is not written without its extension")
	end)
end

local function install_refusals()
	helpers.it("says why a layout cannot be installed, before it writes anything", function()
		for name, case in pairs({
			bad_id = { "../x", nil, "unknown_layout", "'../x' is not a registry layout id", false },
			unknown = { "qwertz", nil, "unknown_layout", "the layout 'qwertz' is not in the registry index", true },
			other_os = { "ergol", { change = function(deps)
				deps.bundled_index = { layouts = { Stage.entry("ergol", { platforms = { "macos", "windows" } }) } } end },
				"unsupported_platform", "the layout 'ergol' is not published for Linux", true },
			no_os = { "ergol", { change = function(deps)
				deps.bundled_index = { layouts = { Stage.entry("ergol", { platforms = false }) } } end },
				"unsupported_platform", "the layout 'ergol' is not published for Linux", true },
			no_index = { "ergol", { change = function(deps) deps.bundled_index = false end }, "download_failed", "HTTP 404", true },
			acquire = { "ergol", { acquire = { false, "checksum" } }, "download_failed", "checksum", true },
			damaged = { "ergol", { files = { [Stage.RECORD] = "damaged" } }, "record_failed", DAMAGED, false },
		}) do
			local stage = answered(case[2], installing(case[1]), { false, case[3], case[4] }, name)
			helpers.assert_eq({ stage.dispatched, stage.trace }, { case[5], {} }, name)
		end
	end)

	helpers.it("takes a machine without a network for no fault", function()
		for _, case in ipairs({ { { kind = "offline" }, 0 }, { { kind = "tls" }, 1 }, { nil, 1 } }) do
			local stage = answered({ acquire = { false, "unreachable", case[1] } }, installing(), { false, "download_failed", "unreachable" })
			helpers.assert_eq(#stage.logged.error, case[2])
		end
	end)

	helpers.it("reports the step that failed after the download", function()
		answered({ refused_write = DIR .. "ergol.keylayout" }, installing(),
			{ false, "write_failed", "cannot write " .. DIR .. "ergol.keylayout: ENOSPC" })
		answered({ canonical = { nil, "line 3" } }, installing(), { false, "conversion_failed", "line 3" })
		local stage = answered({ answers = { REFUSED } }, installing(), { false, "installer_failed", "refused" })
		helpers.assert_eq(Stage.recorded(stage), {})
		answered({ refused_write = Stage.RECORD }, installing(), { false, "record_failed", "cannot write " .. Stage.RECORD .. ": ENOSPC" })
		answered({ python = { false, "declined", "no" } }, installing(),
			{ false, "python_missing", "declined: no", "translated layouts.linux_needs_python" })
		local R, deps, held = Stage.new({ hold = true })
		local outcome = Stage.ask(function(done) return R.install("ergol", done, deps) end)
		held.files[Stage.RECORD] = "damaged"
		held.runs[1].answer(Stage.OK)
		Stage.assert_answer(R, deps, outcome, { false, "record_failed", DAMAGED })
	end)

	helpers.it("asks the Xorg permission on X11 only", function()
		for _, case in ipairs({ { "x11", "--allow-xorg" }, { "wayland", "en" }, { "tty", "en" } }) do
			local stage = answered({ session = case[1] }, installing(), { true, { entry = Stage.entry("ergol"), source = "network", verified = true } })
			local args = asked(stage)
			helpers.assert_eq(args[#args], case[2], case[1])
		end
	end)
end

local function composed()
	helpers.it("refuses a composed layout it cannot name, verify or record", function()
		local function local_install(entry, text) return function(R, done, deps) return R.install_local(entry, text or "text", done, deps) end end
		helpers.assert_eq(answered(nil, local_install("own"), { false, "unknown_layout", "'nil' is not a layout id" }).dispatched, false)
		answered(nil, local_install(Stage.entry("own", { id = "Own!" })), { false, "unknown_layout", "'Own!' is not a layout id" })
		local stage = answered(nil, local_install(Stage.entry("own"), "longer"), { false, "invalid", "the layout 'own' has 6 bytes instead of 4" })
		helpers.assert_eq({ stage.dispatched, stage.trace }, { true, {} })
		stage = answered({ files = { [Stage.RECORD] = "damaged" } }, local_install(Stage.entry("own")), { false, "record_failed", DAMAGED })
		helpers.assert_eq({ stage.dispatched, stage.trace, stage.digested }, { false, {} })
		stage = answered({ session = "x11" }, local_install(Stage.entry("own")),
			{ true, { entry = Stage.entry("own"), source = "composer", verified = true } })
		helpers.assert_eq(asked(stage)[8], "--allow-xorg")
	end)
end

local function uninstalls()
	local function uninstall(id) return function(R, done, deps) return R.uninstall(id or "ergol", done, deps) end end
	local GONE = { "run uninstall ergol", "delete " .. DIR .. "ergol.keylayout", "delete " .. DIR .. "ergol/ergol.xkb",
		"delete " .. DIR .. "ergol/ergol.XCompose", "delete " .. DIR .. "ergol/xkb_types.txt", "write " .. Stage.RECORD }

	helpers.it("removes the layout, its files, then its record", function()
		local stage = answered({ installed = { "ergol", "bepo" } }, uninstall(), { true, { id = "ergol" } })
		helpers.assert_eq({ stage.dispatched, asked(stage) }, { true, { "uninstall", "--layout-id", "ergol" } })
		helpers.assert_eq(stage.trace, GONE)
		helpers.assert_eq(Stage.recorded(stage), { "bepo" })
		helpers.assert_eq({ #stage.logged.warn, #stage.logged.error }, { 0, 0 })
		stage = answered({ installed = { "ergol" }, refused_delete = DIR .. "ergol.keylayout" }, uninstall(), { true, { id = "ergol" } })
		helpers.assert_eq({ stage.trace, #stage.logged.warn }, { GONE, 1 }, "a file that stays is named, the rest goes")
	end)

	helpers.it("refuses what is not installed, or what it cannot remove", function()
		for _, id in ipairs({ "bepo", "../x" }) do
			local stage = answered({ installed = { "ergol" } }, uninstall(id), { false, "not_installed", "the layout '" .. id .. "' was not installed here" })
			helpers.assert_eq({ stage.dispatched, stage.trace }, { false, {} })
		end
		local stage = answered({ files = { [Stage.RECORD] = "damaged" } }, uninstall(), { false, "record_failed", DAMAGED })
		helpers.assert_eq({ stage.dispatched, stage.trace }, { false, {} })
		stage = answered({ installed = { "ergol" }, answers = { REFUSED } }, uninstall(), { false, "installer_failed", "refused" })
		helpers.assert_eq({ Stage.recorded(stage), #stage.trace, #stage.logged.error }, { { "ergol" }, 1, 1 })
		answered({ installed = { "ergol" }, python = { false, "declined", "no" } }, uninstall(),
			{ false, "python_missing", "declined: no", "translated layouts.linux_needs_python" })
	end)

	helpers.it("says so when the layout is gone and its record is not", function()
		local stage = answered({ installed = { "ergol" }, refused_write = Stage.RECORD }, uninstall(),
			{ false, "record_failed", "cannot write " .. Stage.RECORD .. ": ENOSPC" })
		helpers.assert_eq(#stage.logged.error, 1)
		local R, deps, held = Stage.new({ installed = { "ergol" }, hold = true })
		local outcome = Stage.ask(function(done) return R.uninstall("ergol", done, deps) end)
		held.files[Stage.RECORD] = "damaged"
		held.runs[1].answer(Stage.OK)
		Stage.assert_answer(R, deps, outcome, { false, "record_failed", DAMAGED })
	end)

	helpers.it("forgets the layout it removed as the active and the recorded one, and no other", function()
		for _, case in ipairs({ { "ergol", "" }, { "bepo", "bepo" } }) do
			local R, deps, stage = Stage.new({ installed = { "ergol", "bepo" }, session = "x11" })
			R.select(case[1], function() end, deps)
			helpers.assert_eq({ R.snapshot(deps).active, stage.files[Stage.SELECTION] }, { case[1], case[1] .. "\n" })
			R.uninstall("ergol", function() end, deps)
			helpers.assert_eq(R.snapshot(deps).active, case[2])
			helpers.assert_eq(stage.files[Stage.SELECTION], case[1] == "bepo" and "bepo\n" or nil)
		end
		local stage = answered({ installed = { "ergol" }, files = { [Stage.SELECTION] = "ergol\n" }, refused_delete = Stage.SELECTION },
			uninstall(), { true, { id = "ergol" } })
		helpers.assert_eq(#stage.logged.warn, 1)
	end)
end

local function selects()
	local function select(id) return function(R, done, deps) return R.select(id or "ergol", done, deps) end end

	helpers.it("selects through the desktop, or loads into the X server and keeps it there", function()
		local WROTE, KEPT = "write " .. Stage.SELECTION, "keep ergol"
		for name, case in pairs({
			gnome = { { desktop = "gnome" }, "activate", { "run activate ergol" } },
			hyprland = { { desktop = "hyprland" }, "activate", { "run activate ergol", WROTE } },
			unknown = { { session = "", desktop = "hyprland" }, "activate", { "run activate ergol" } },
			x11 = { { session = "x11", desktop = "hyprland" }, "apply-x11", { "run apply-x11 ergol", WROTE, KEPT } },
		}) do
			case[1].installed = { "ergol" }
			local stage, R, deps = answered(case[1], select(), { true, { id = "ergol" } }, name)
			helpers.assert_eq({ stage.dispatched, asked(stage) }, { true, { case[2], "--layout-id", "ergol" } }, name)
			helpers.assert_eq(stage.trace, case[3], name)
			helpers.assert_eq({ #stage.logged.warn, #stage.logged.error }, { 0, 0 }, name)
			helpers.assert_eq(R.snapshot(deps).active, "ergol", name)
		end
		answered({ installed = { "ergol" }, session = "x11", change = function(deps) deps.keep_x11_layout = nil end },
			select(), { true, { id = "ergol" } })
		local stage = answered({ installed = { "ergol" }, session = "x11", refused_write = Stage.SELECTION }, select(), { true, { id = "ergol" } })
		helpers.assert_eq(#stage.logged.warn, 1, "selected, not remembered")
	end)

	helpers.it("answers why a layout was not selected, and keeps the active one", function()
		for _, id in ipairs({ "bepo", "../x" }) do
			local stage = answered({ installed = { "ergol" } }, select(id), { false, "not_installed", "the layout '" .. id .. "' is not installed" })
			helpers.assert_eq({ stage.dispatched, #stage.runs }, { false, 0 })
		end
		answered({ files = { [Stage.RECORD] = "damaged" } }, select(), { false, "not_installed", "the layout 'ergol' is not installed" })
		for name, case in pairs({
			refused = { REFUSED, { false, "select_failed", "refused" } },
			session = { Stage.report({ ok = false, code = "session_unsupported", detail = "Sway" }), { false, "session_unsupported", "Sway" } },
			xorg = { Stage.report({ ok = false, code = "xorg_session", detail = "Xorg" }),
				{ false, "select_failed", "Xorg", "translated layouts.linux_xorg_session" } },
		}) do
			local stage, R, deps = answered({ installed = { "ergol" }, session = "x11", answers = { case[1] } }, select(), case[2], name)
			helpers.assert_eq({ R.snapshot(deps).active, #stage.trace, #stage.logged.error }, { "", 1, 1 }, name)
		end
	end)
end

-- The rows chosen, what the conversion reports of them, and the call that applies them.
local CHOICE = { order = "digits", edges = true }
local ROWS_REPORT = { order = "digits" }
local function converted_rows() return { { unplaced = {}, conflicts = {}, unheld_states = {}, symbols_text = "s", compose_text = "c", rows = ROWS_REPORT } } end
local function applying(id) return function(R, done, deps) return R.apply_rows(id, CHOICE, done, deps) end end

local function rows()
	helpers.it("loads the converted rows through the desktop, with the layout's languages", function()
		for _, case in ipairs({ { "gnome", false }, { "hyprland", true } }) do
			local stage, R, deps = answered({ installed = { "ergol" }, desktop = case[1], result = converted_rows(),
				answers = { Stage.report({ ok = true, slot = "live_b" }) } }, applying("ergol"),
				{ true, { id = "ergol", rows = ROWS_REPORT, slot = "live_b" } }, case[1])
			helpers.assert_eq({ stage.dispatched, stage.converted.options.rows }, { true, CHOICE })
			helpers.assert_eq(asked(stage), { "apply-wayland", "--layout-id", "ergol", "--display-name", "Layout ergol", "--source-dir",
				DIR .. "ergol", "--language", "fr", "--language", "en" })
			helpers.assert_eq({ R.snapshot(deps).active, stage.files[Stage.SELECTION] ~= nil }, { "ergol", case[2] }, case[1])
		end
	end)

	helpers.it("installs, loads, remembers and keeps the converted rows on X11", function()
		local stage, R, deps = answered({ installed = { "ergol" }, session = "x11", result = converted_rows() }, applying("ergol"),
			{ true, { id = "ergol", rows = ROWS_REPORT } })
		helpers.assert_eq(asked(stage, 1), { "install", "--layout-id", "ergol", "--display-name", "Layout ergol", "--source-dir",
			DIR .. "ergol", "--allow-xorg" })
		helpers.assert_eq(asked(stage, 2), { "apply-x11", "--layout-id", "ergol" })
		helpers.assert_eq({ stage.trace[6], stage.trace[7], #stage.trace }, { "write " .. Stage.SELECTION, "keep ergol", 7 })
		helpers.assert_eq(R.snapshot(deps).active, "ergol")
		answered({ installed = { "ergol" }, session = "x11", result = converted_rows(), change = function(deps) deps.keep_x11_layout = nil end },
			applying("ergol"), { true, { id = "ergol", rows = ROWS_REPORT } })
	end)

	helpers.it("applies to the layout named, else the active one, else the only one", function()
		local function applied(R, deps, id)
			local outcome = Stage.ask(function(done) return R.apply_rows(id, CHOICE, done, deps) end)
			return outcome.answers[1][1] and outcome.answers[1][2].id or outcome.answers[1][2]
		end
		local R, deps, stage = Stage.new({ installed = { "ergol", "bepo" }, result = converted_rows() })
		helpers.assert_eq(applied(R, deps, nil), "no_source_layout", "two layouts, none active")
		R.select("bepo", function() end, deps)
		helpers.assert_eq({ applied(R, deps, nil), applied(R, deps, "ergol") }, { "bepo", "ergol" })
		-- An active layout someone removed from the record is no source.
		stage.files[Stage.RECORD] = Json.encode({ schema_version = 1, layouts = { bepo = Stage.entry("bepo") } })
		helpers.assert_eq(applied(R, deps, nil), "bepo")
		R, deps = Stage.new({ installed = { "ergol" }, result = converted_rows() })
		helpers.assert_eq(applied(R, deps, nil), "ergol")
	end)
end

local function row_refusals()
	helpers.it("refuses before it converts what it cannot load", function()
		for name, case in pairs({
			sway = { { installed = { "ergol" }, desktop = "sway" }, "ergol", { false, "session_unsupported", "wayland" } },
			tty = { { installed = { "ergol" }, session = "" }, "ergol", { false, "session_unsupported", "" } },
			damaged = { { files = { [Stage.RECORD] = "damaged" } }, "ergol", { false, "record_failed", DAMAGED } },
			none = { nil, nil, { false, "no_source_layout", "no Ergopti layout is installed or selected" } },
			absent = { { installed = { "ergol" } }, "bepo", { false, "not_installed", "the layout 'bepo' is not installed" } },
		}) do
			local stage = answered(case[1], applying(case[2]), case[3], name)
			helpers.assert_eq({ stage.dispatched, stage.trace, stage.converted }, { false, {} }, name)
			local session = case[3][2] == "session_unsupported" and (case[3][3] == "" and "'unknown'" or "'" .. case[3][3] .. "'")
			helpers.assert_eq(#stage.logged.warn, session and 1 or 0, name)
			if session then helpers.assert_contains(stage.logged.warn[1], session, name) end
		end
	end)

	helpers.it("names the live code of a load the session refused", function()
		local function report(code) return Stage.report({ ok = false, code = code, detail = "why" }) end
		for name, case in pairs({
			conversion = { { canonical = { nil, "line 3" } }, { false, "conversion_failed", "line 3" } },
			live = { { answers = { report("select_refused") } }, { false, "live_apply_failed", "why", nil, "select_refused" } },
			session = { { answers = { report("session_unsupported") } }, { false, "session_unsupported", "why", nil, "session_unsupported" } },
			foreign = { { answers = { report("conflict") } }, { false, "foreign_file", "why", nil, "conflict" } },
			x11_install = { { session = "x11", answers = { report("conflict") } }, { false, "foreign_file", "why" } },
			x11_load = { { session = "x11", answers = { Stage.OK, report("stale_keymap") } },
				{ false, "live_apply_failed", "why", nil, "stale_keymap" } },
			python = { { python = { false, "declined", "no" } },
				{ false, "python_missing", "declined: no", "translated layouts.linux_needs_python" } },
		}) do
			case[1].installed = { "ergol" }
			local stage, R, deps = answered(case[1], applying("ergol"), case[2], name)
			helpers.assert_eq({ R.snapshot(deps).active, stage.files[Stage.SELECTION], #stage.logged.error }, { "", nil, 1 }, name)
		end
	end)
end

helpers.describe("layout registry operations: install", installs)
helpers.describe("layout registry operations: refused install", install_refusals)
helpers.describe("layout registry operations: composed install", composed)
helpers.describe("layout registry operations: uninstall", uninstalls)
helpers.describe("layout registry operations: select", selects)
helpers.describe("layout registry operations: number-row options", rows)
helpers.describe("layout registry operations: refused number-row options", row_refusals)
