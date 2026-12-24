--- tests/unit/layouts/engine/registry/test_registry_conversion.lua

--- ==============================================================================
--- MODULE: Layout Registry, Conversion And Installer Children (Linux)
--- DESCRIPTION:
--- Between a verified .keylayout and a layout the session types stand the
--- conversion, the interpreter and the user installer. Each may refuse, and the
--- layout manager words the refusal from its code and its detail: these cases
--- break each step in turn and state both, with what was already written. The
--- composed layout's own install drives them, the shortest path through all.
--- ==============================================================================

local helpers = require("tests.helpers")
local Stage = require("tests.support.layouts.engine.registry.registry_stage")

local COPY = Stage.DIR .. "own.keylayout"
local WRITTEN = { "write " .. COPY, "write " .. Stage.DIR .. "own/own.xkb", "write " .. Stage.DIR .. "own/own.XCompose",
	"write " .. Stage.DIR .. "own/xkb_types.txt" }

--- Installs one composed layout on a fresh stage.
--- @param options table|nil Stage options.
--- @param change function|nil change(deps, stage) before the call.
--- @param entry table|nil
--- @return table outcome, table stage, table R, table deps
local function install(options, change, entry)
	local R, deps, stage = Stage.new(options)
	if change then change(deps, stage) end
	local outcome = Stage.ask(function(done) return R.install_local(entry or Stage.entry("own"), "text", done, deps) end)
	return outcome, stage, R, deps
end

--- Asserts one refusal: its code, its detail, and what had been written.
local function assert_refused(name, options, change, code, detail, written, message)
	local outcome, stage, R, deps = install(options, change)
	Stage.assert_answer(R, deps, outcome, { false, code, detail, message }, name)
	helpers.assert_eq(stage.trace, written, name)
	helpers.assert_eq(#stage.logged.error, 1, name .. ": reported once")
	helpers.assert_eq(Stage.recorded(stage), {}, name .. ": nothing is recorded")
end

local function conversion()
	helpers.it("hands the converter the shipped data and the entry's own choices", function()
		local outcome, stage = install()
		helpers.assert_eq({ outcome.dispatched, outcome.answers[1][1] }, { true, true })
		helpers.assert_eq(stage.digested, "text")
		helpers.assert_eq(stage.parsed, "text")
		helpers.assert_eq(stage.keycodes_asked, { { codes = 1 }, "iso" })
		helpers.assert_eq(stage.converted, { canonical = { parsed = true }, options = { keycodes = { codes = true },
			keysyms = { a = "a" }, locale_extended_prefixes = { "x" }, template = "template", layout_id = "own",
			display_name = "Layout own", hints = { hint = "own" } } })
		helpers.assert_eq({ stage.files[COPY], stage.files[Stage.DIR .. "own/own.xkb"], stage.files[Stage.DIR .. "own/own.XCompose"],
			stage.files[Stage.DIR .. "own/xkb_types.txt"] }, { "text", "symbols", "compose", "types|nil" })
		helpers.assert_nil(stage.target_read, "only the composed layout has a compiled target")
	end)

	helpers.it("names what the conversion could not read or carry", function()
		local function without(path) return function(_, stage) stage.files[path] = nil end end
		local COPIED = { WRITTEN[1] }
		for name, case in pairs({
			no_data = { nil, function(deps) deps.converter_data = nil end, "helpers_missing",
				"the XKB conversion data is not shipped with this driver" },
			unread = { nil, function(deps) local read = deps.read
				deps.read = function(path) return path ~= COPY and read(path) or nil end end, "conversion_failed",
				"the downloaded .keylayout cannot be read: " .. COPY },
			unparsed = { { canonical = { nil, "line 3" } }, nil, "conversion_failed", "line 3" },
			keycodes_missing = { nil, without("/shared/mac_keycodes.json"), "conversion_failed",
				"the conversion data /shared/mac_keycodes.json cannot be read" },
			keysyms_damaged = { { files = { ["/data/key_sym.json"] = "7" } }, nil, "conversion_failed",
				"the conversion data /data/key_sym.json cannot be read" },
			template = { nil, without("/data/xkb_symbols.txt"), "helpers_missing",
				"the XKB template or key types are not shipped with this driver" },
			types = { nil, without("/data/xkb_types.txt"), "helpers_missing",
				"the XKB template or key types are not shipped with this driver" },
			convention = { { keycodes = { nil, "unknown convention" } }, nil, "conversion_failed", "unknown convention" },
			refused = { { result = { nil, "no level" } }, nil, "conversion_failed", "no level" },
			types_refused = { { types_error = { keylayout_error = "no fifth level" } }, nil, "conversion_failed", "no fifth level" },
			types_raised = { { types_error = "bad types" }, nil, "conversion_failed", "bad types" },
		}) do
			assert_refused(name, case[1], case[2], case[3], case[4], COPIED)
		end
	end)
end

local function converted_files()
	helpers.it("stops at the first file it cannot write", function()
		for index, name in ipairs({ "own.keylayout", "own/own.xkb", "own/own.XCompose", "own/xkb_types.txt" }) do
			local written = {}
			for done = 1, index - 1 do written[done] = WRITTEN[done] end
			assert_refused(name, { refused_write = Stage.DIR .. name }, nil, "write_failed",
				"cannot write " .. Stage.DIR .. name .. ": ENOSPC", written)
		end
	end)

	helpers.it("names the folder it cannot create", function()
		assert_refused("no folder", nil, function(deps) deps.ensure_dir = function() return false end end, "write_failed",
			"cannot create /cfg/layouts", {})
		local called, problem = pcall(install, nil, function(deps) deps.local_dir = "" end)
		helpers.assert_eq(called, false, "a folder nobody resolved is a defect, not a refusal")
		helpers.assert_contains(tostring(problem), "absolute parent")
	end)

	helpers.it("warns of each kind of key it leaves out, and only of those", function()
		for _, lost in ipairs({ "unplaced", "conflicts", "unheld_states" }) do
			local result = { unplaced = {}, conflicts = {}, unheld_states = {}, symbols_text = "s", compose_text = "c" }
			result[lost] = { "k1" }
			local outcome, stage = install({ result = { result } })
			helpers.assert_eq(outcome.answers[1][1], true, lost)
			helpers.assert_eq(#stage.logged.warn, 1, lost)
			helpers.assert_contains(stage.logged.warn[1], "own", lost)
		end
		local _, stage = install()
		helpers.assert_eq(#stage.logged.warn, 0)
	end)

	helpers.it("converts a composed layout from the target its source compiled to", function()
		local composed = Stage.entry("composed")
		local outcome, stage = install({ target = { { canonical = { compiled = true }, level5 = "level5" } } }, nil, composed)
		helpers.assert_eq(outcome.answers[1][1], true)
		helpers.assert_eq(stage.target_read, { "composed", "/cfg/" })
		helpers.assert_eq({ stage.converted.canonical, stage.converted.options.level5 }, { { compiled = true }, "level5" })
		helpers.assert_nil(stage.parsed, "its .keylayout is not converted")
		helpers.assert_eq(stage.files[Stage.DIR .. "composed/xkb_types.txt"], "types|level5")
		outcome, stage = install(nil, nil, composed)
		helpers.assert_eq({ outcome.answers[1][1], stage.parsed }, { true, "text" }, "without a target the .keylayout is")
		_, stage = install(nil, function(deps) deps.config_dir = nil end, composed)
		helpers.assert_eq(stage.target_read, { "composed", "/home/cfg/" }, "the daemon's own configuration folder by default")
		outcome = install({ target = { nil, "the target is damaged" } }, nil, composed)
		helpers.assert_eq(outcome.answers[1], { false, "conversion_failed", "the target is damaged" })
	end)
end

local function interpreter()
	helpers.it("probes Ergopti's own Python, then runs the installer on it", function()
		local _, stage = install()
		helpers.assert_eq({ stage.python_asked, #stage.probes, #stage.runs }, { 1, 1, 1 })
		helpers.assert_eq({ stage.probes[1].program, stage.runs[1].program }, { Stage.PYTHON, Stage.PYTHON })
		helpers.assert_eq(stage.probes[1].args, { "-c", "import sys; sys.exit(0 if sys.version_info >= (3, 8) else 3)" })
		helpers.assert_eq({ stage.probes[1].options, stage.runs[1].options }, { { timeout_ms = 60000 }, { timeout_ms = 60000 } })
		helpers.assert_eq(stage.runs[1].args, { Stage.INSTALLER, "install", "--layout-id", "own", "--display-name",
			"Layout own", "--source-dir", Stage.DIR .. "own" })
	end)

	helpers.it("says why no interpreter can run the installer", function()
		local MESSAGE = "translated layouts.linux_needs_python"
		for name, case in pairs({
			declined = { { python = { false, "python_declined", "not accepted" } }, "python_declined: not accepted" },
			absent = { { probe = { exit_code = -1, not_found = true, error = "ENOENT" } }, Stage.PYTHON .. " is not Python 3.8 or newer" },
			old = { { probe = { exit_code = 3, error = "exit 3" } }, Stage.PYTHON .. " is not Python 3.8 or newer" },
			broken = { { probe = { exit_code = 127, error = "exit 127" } }, Stage.PYTHON .. " does not run: exit 127" },
		}) do
			assert_refused(name, case[1], nil, "python_missing", case[2], WRITTEN, MESSAGE)
		end
	end)
end

local function installer()
	--- What was written, then the installer that refused.
	local function ran() local trace = {}
		for index, entry in ipairs(WRITTEN) do trace[index] = entry end
		trace[#trace + 1] = "run install own"
		return trace
	end

	helpers.it("needs the installer the package ships", function()
		assert_refused("no installer", nil, function(deps) deps.installer = nil end, "helpers_missing",
			"the user XKB installer is not shipped with this driver", WRITTEN)
	end)

	helpers.it("reads the refusal from the last report the installer printed", function()
		for name, case in pairs({
			detail = { Stage.report({ ok = false, detail = "xkbcomp refused" }, { stderr = "trace" }), "installer_failed", "xkbcomp refused" },
			conflict = { Stage.report({ ok = false, code = "conflict", detail = "yours" }), "foreign_file", "yours" },
			xorg = { Stage.report({ ok = false, code = "xorg_session", detail = "Xorg" }), "xorg_session", "Xorg",
				"translated layouts.linux_xorg_session" },
			last_line = { { exit_code = 1, stderr = "", stdout = '{"ok": true}\nnoise\n  {"ok": false, "detail": "second"}\n' },
				"installer_failed", "second" },
			trailing = { { exit_code = 1, stderr = "trace", stdout = '{"ok": false, "detail": "first"}\nnoise\n' }, "installer_failed", "first" },
			unsure = { Stage.report({ ok = "yes", detail = "unsure" }, { exit_code = 0 }), "installer_failed", "unsure" },
			stderr = { { exit_code = 1, stdout = "Traceback", stderr = "ImportError", error = "exit 1" }, "installer_failed", "ImportError" },
			error = { { exit_code = 1, stdout = "", stderr = "", error = "timed out" }, "installer_failed", "timed out" },
			silent = { { exit_code = 1, stderr = "", error = "exit 1" }, "installer_failed", "exit 1" },
			damaged = { { exit_code = 1, stdout = "{not json", stderr = "", error = "exit 1" }, "installer_failed", "exit 1" },
			killed = { { exit_code = -1, stdout = '{"ok": true, "detail": "verified"}\n', stderr = "", error = "timed out" },
				"installer_failed", "verified" },
		}) do
			assert_refused(name, { answers = { case[1] } }, nil, case[2], case[3], ran(), case[4])
		end
	end)

	helpers.it("records the layout last, and hands on what the installer verified", function()
		for _, verified in ipairs({ true, false }) do
			local outcome, stage, R, deps = install({ installed = { "bepo" }, answers = { Stage.report({ ok = true, verified = verified }) } })
			Stage.assert_answer(R, deps, outcome, { true, { entry = Stage.entry("own"), source = "composer", verified = verified } })
			local trace = ran()
			trace[#trace + 1] = "write " .. Stage.RECORD
			helpers.assert_eq(stage.trace, trace)
			helpers.assert_eq(Stage.recorded(stage), { "bepo", "own" })
			helpers.assert_eq(#stage.logged.error, 0)
		end
	end)

	helpers.it("does not claim a layout it could not record", function()
		assert_refused("unwritten", { refused_write = Stage.RECORD }, nil, "record_failed",
			"cannot write " .. Stage.RECORD .. ": ENOSPC", ran())
		-- The record may be damaged while the installer runs.
		local R, deps, stage = Stage.new({ hold = true })
		local outcome = Stage.ask(function(done) return R.install_local(Stage.entry("own"), "text", done, deps) end)
		stage.files[Stage.RECORD] = "damaged"
		stage.runs[1].answer(Stage.OK)
		Stage.assert_answer(R, deps, outcome, { false, "record_failed", "the installed-layouts record is not valid JSON" })
		helpers.assert_eq(stage.files[Stage.RECORD], "damaged", "a record nobody could read is not replaced")
	end)
end

helpers.describe("layout registry: conversion", conversion)
helpers.describe("layout registry: converted files", converted_files)
helpers.describe("layout registry: interpreter", interpreter)
helpers.describe("layout registry: installer", installer)
