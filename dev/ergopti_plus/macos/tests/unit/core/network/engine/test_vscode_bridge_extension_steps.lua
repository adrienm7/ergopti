--- tests/unit/core/network/engine/test_vscode_bridge_extension_steps.lua

--- ==============================================================================
--- MODULE: VS Code Extension Installation Steps
--- DESCRIPTION:
--- Pins every file operation of the extension installer, in order: the nominal
--- installs, the exact clean-up after each operation is refused, and the replay of
--- an interrupted install from the journal it left on disk.
---
--- WHY:
--- The transaction suite proves the final bytes. It does not see a sidecar removed
--- twice, a flush skipped after a refused write, an orphan sweep that stops at its
--- first failure, or a journal deleted before the backups it protects were used.
--- ==============================================================================

local helpers = require("tests.helpers")
local Disk = require("tests.support.core.network.vscode_extension_disk_fixture")

local MKDIR = Disk.MKDIR
local OLD_PACKAGE = Disk.OLD_PACKAGE
local OLD_EXTENSION = Disk.OLD_EXTENSION
local ORPHANS = Disk.ORPHANS
local START = Disk.START
local PUBLICATION = Disk.PUBLICATION
local UPDATE = Disk.UPDATE
local UP_TO_DATE = Disk.UP_TO_DATE
local case = Disk.case
local load_rig = Disk.load_rig
local joined = Disk.joined
local reads = Disk.reads
local writes = Disk.writes
local removes = Disk.removes
local restores = Disk.restores
local installed_files = Disk.installed_files
local through = Disk.through
local assert_logged = Disk.assert_logged





-- =====================================
-- =====================================
-- ======= 1/ Nominal Installs =========
-- =====================================
-- =====================================

helpers.describe("vscode_bridge extension install steps", function()
	case("a first install writes both files, then finds them up to date", function()
		local rig = load_rig()
		local result, steps = rig.install()
		helpers.assert_eq(result, true)
		helpers.assert_eq(steps, joined(START, "open rb package", "open rb script",
			writes("package.stage"), writes("script.stage"), PUBLICATION))
		helpers.assert_eq(rig.lines, { "debug vscode_bridge", "info vscode_bridge" })
		helpers.assert_eq(rig.notices, 1)
		helpers.assert_contains(rig.files.package, '"hs-caret-bridge"')
		helpers.assert_contains(rig.files.script, "module.exports")
		local written = { package = rig.files.package, script = rig.files.script }
		helpers.assert_eq(rig.files, written, "no sidecar may survive")

		result, steps = rig.install()
		helpers.assert_eq(result, false, "nothing changed, so VS Code needs no reload")
		helpers.assert_eq(steps, joined(START, UP_TO_DATE))
		helpers.assert_eq(rig.files, written)
		helpers.assert_eq(rig.lines, { "debug vscode_bridge", "info vscode_bridge" })
		helpers.assert_eq(rig.notices, 1)
	end)

	case("one outdated or missing file is enough to replace the pair", function()
		local current = installed_files()
		for _, sample in ipairs({
			{ label = "both old", package = OLD_PACKAGE, script = OLD_EXTENSION, steps = UPDATE },
			{ label = "old package", package = OLD_PACKAGE, script = current.script, steps = UPDATE },
			{ label = "old script", package = current.package, script = OLD_EXTENSION, steps = UPDATE },
			{ label = "missing script", package = current.package,
				steps = joined(reads("package"), "open rb script", writes("package.stage"),
					writes("script.stage"), writes("package.backup"), PUBLICATION, "remove package.backup") },
			{ label = "missing package", script = current.script,
				steps = joined("open rb package", reads("script"), writes("package.stage"),
					writes("script.stage"), writes("script.backup"), PUBLICATION, "remove script.backup") },
		}) do
			local rig = load_rig({ package = sample.package, script = sample.script })
			local result, steps = rig.install()
			helpers.assert_eq(result, true, sample.label)
			helpers.assert_eq(steps, joined(START, sample.steps), sample.label)
			helpers.assert_eq(rig.files, current, sample.label)
			helpers.assert_eq(rig.levels, {}, sample.label)
		end
	end)

	case("sidecars left without a journal are swept before the install", function()
		local current = installed_files()
		local rig = load_rig({ ["package.stage"] = "a", ["package.backup"] = "b",
			["package.restore"] = "c", ["script.stage"] = "d", ["script.backup"] = "e",
			["script.restore"] = "f", ["journal.stage"] = "g",
			package = current.package, script = current.script })
		local result, steps = rig.install()
		helpers.assert_eq(result, false)
		helpers.assert_eq(steps, joined(START, UP_TO_DATE))
		helpers.assert_eq(rig.files, current)
		helpers.assert_eq(rig.levels, {})
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Refused Operations =======
-- =====================================
-- =====================================

-- What each refusal must lead to: `tail`, the steps that follow it; `retry`, the
-- steps of the next install; `levels`, its log lines. By default the old pair is
-- untouched, the install answers false and the next one starts over.
local RESTART = joined(START, UPDATE)
local BACKED_UP = { "package.stage", "package.backup", "script.stage", "script.backup" }
local REFUSALS = {
	{ step = "open rb journal", levels = { "error" } },
	{ step = "read *a package", tail = { "close package" }, levels = { "error" } },
	{ step = "close package", levels = { "error" } },
	{ step = "open rb script", levels = { "error" } },
	{ step = "read *a script", tail = { "close script" }, levels = { "error" } },
	{ step = "close script", levels = { "error" } },
	{ step = "open rb package", levels = { "error" } },
	{ step = "open wb package.stage", levels = { "error" } },
	{ step = "open wb script.stage", tail = removes("package.stage"), levels = { "error" } },
	{ step = "open wb package.backup", tail = removes("package.stage", "script.stage"),
		levels = { "error" } },
	{ step = "open wb script.backup", tail = removes("package.stage", "package.backup", "script.stage"),
		levels = { "error" } },
	{ step = "open wb journal.stage", tail = removes(table.unpack(BACKED_UP)), levels = { "error" } },
	{ step = "rename journal.stage journal",
		tail = joined(removes(table.unpack(BACKED_UP)), "remove journal.stage"),
		levels = { "error", "error" } },
	{ step = "rename script.stage script",
		tail = joined(restores("script"), restores("package"), "remove journal",
			removes(table.unpack(BACKED_UP))),
		levels = { "error", "error" } },
	{ step = "rename package.stage package",
		tail = joined(restores("script"), restores("package"), "remove journal",
			removes("package.stage", "package.backup", "script.backup")),
		levels = { "error", "error" } },
	{ step = "remove journal", levels = { "error", "error" }, published = true, result = false,
		retry = joined(MKDIR, "remove journal", removes("package.backup", "script.backup"), UP_TO_DATE) },
	{ step = "remove package.backup", occurrence = 2, tail = { "remove script.backup" },
		levels = { "error", "warn" }, published = true, result = true,
		retry = joined(MKDIR, "remove package.backup", UP_TO_DATE) },
	{ step = "remove script.backup", occurrence = 2, levels = { "error", "warn" },
		published = true, result = true,
		retry = joined(MKDIR, "remove script.backup", UP_TO_DATE) },
}
for index, name in ipairs({ "package.stage", "package.backup", "package.restore",
	"script.stage", "script.backup", "script.restore", "journal.stage" }) do
	-- The sweep goes on: one stuck file must not keep the others on disk
	REFUSALS[#REFUSALS + 1] = { step = "remove " .. name,
		tail = { table.unpack(ORPHANS, index + 1) }, levels = { "error", "error" } }
end
for _, owned in ipairs({
	{ "package.stage" },
	{ "package.stage", "script.stage" },
	{ "package.stage", "package.backup", "script.stage", written = "package.backup" },
	{ "package.stage", "package.backup", "script.stage", "script.backup" },
	{ "package.stage", "package.backup", "script.stage", "script.backup", "journal.stage" },
}) do
	local name = owned.written or owned[#owned]
	local cleanup = removes(table.unpack(owned))
	REFUSALS[#REFUSALS + 1] = { step = "write " .. name, levels = { "error" },
		tail = joined("close " .. name, cleanup) }
	REFUSALS[#REFUSALS + 1] = { step = "flush " .. name, levels = { "error" },
		tail = joined("close " .. name, cleanup) }
	REFUSALS[#REFUSALS + 1] = { step = "close " .. name, levels = { "error", "error" }, tail = cleanup }
end

helpers.describe("vscode_bridge extension refused operations", function()
	case("each refusal is cleaned up exactly, logged and retried", function()
		local current = installed_files()
		for _, refusal in ipairs(REFUSALS) do
			for _, mode in ipairs({
				{ label = "native error", reply = { nil, "disk refused", 13, n = 3 }, detail = "disk refused" },
				{ label = "throw", reply = { throws = "disk refused" }, detail = "disk refused" },
				-- `false` is what a wrapper answers instead of raising: not a handle,
				-- not bytes, not a success
				{ label = "false", reply = { false, n = 1 }, detail = " refused" },
				{ label = "truthy but inexact", reply = { 1, n = 1 }, detail = "1",
					skipped = refusal.step:find("^open") ~= nil },
			}) do
				local label = refusal.step .. ", " .. mode.label
				if not mode.skipped then
					local rig = load_rig({ package = OLD_PACKAGE, script = OLD_EXTENSION })
					if refusal.occurrence == 2 then rig.refuse(refusal.step, { true, n = 1 }) end
					rig.refuse(refusal.step, mode.reply)
					local result, steps, returned = rig.install()
					helpers.assert_eq(returned, true, label .. ": " .. tostring(result))
					helpers.assert_eq(result, refusal.result or false, label)
					local head = through(joined(START, UPDATE), refusal.step)
					if refusal.occurrence == 2 then
						head = joined(START, through(UPDATE, refusal.step))
					end
					helpers.assert_eq(steps, joined(head, refusal.tail or {}), label)
					helpers.assert_eq(rig.levels, refusal.levels, label)
					helpers.assert_contains(table.concat(rig.messages, "\n"), mode.detail, label)
					local expected = refusal.published and current
						or { package = OLD_PACKAGE, script = OLD_EXTENSION }
					helpers.assert_eq(rig.files.package, expected.package, label)
					helpers.assert_eq(rig.files.script, expected.script, label)
					helpers.assert_eq(rig.notices, refusal.result and 1 or 0, label)

					result, steps = rig.install()
					helpers.assert_eq(result, not refusal.published, label .. " retried")
					helpers.assert_eq(steps, refusal.retry or RESTART, label .. " retried")
					helpers.assert_eq(rig.levels, {}, label .. " retried")
					helpers.assert_eq(rig.files, current, label .. " retried")

					result, steps = rig.install()
					helpers.assert_eq(result, false, label .. " settled")
					helpers.assert_eq(steps, joined(START, UP_TO_DATE), label .. " settled")
				end
			end
		end
	end)
end)

helpers.describe("vscode_bridge extension refusal reasons", function()
	case("the log names the stage that failed and why", function()
		-- A support log is read without the disk: "which of the twenty operations"
		-- is the whole diagnosis
		for _, sample in ipairs({
			{ "remove package.stage", "orphan cleanup could" },
			{ "write package.stage", "install staging failed" },
			{ "open wb script.stage", "install staging failed" },
			{ "write package.backup", "install backup staging failed" },
			{ "flush journal.stage", "install journal staging failed" },
			{ "rename journal.stage journal", "Extension journal publication rename", "install journal publication failed" },
			{ "rename script.stage script", "Extension publication 1 rename", "install publication failed" },
			{ "rename package.stage package", "Extension publication 2 rename", "install publication failed" },
			{ "remove journal", "Extension commit journal could" },
		}) do
			local rig = load_rig({ package = OLD_PACKAGE, script = OLD_EXTENSION })
			rig.refuse(sample[1], { nil, "disk refused", 13, n = 3 })
			helpers.assert_eq(rig.install(), false, sample[1])
			assert_logged(rig, { table.unpack(sample, 2) }, sample[1])
			helpers.assert_contains(rig.messages[1], "disk refused", sample[1])
			if sample[1]:find("^rename") then
				helpers.assert_contains(rig.messages[2], "disk refused",
					sample[1] .. ": the abort repeats the reason")
			end
		end
	end)

	case("a file that cannot be closed is named by its handle and by the abort", function()
		local rig = load_rig({ package = OLD_PACKAGE, script = OLD_EXTENSION })
		rig.refuse("close package.stage", { nil, "disk refused", 13, n = 3 })
		helpers.assert_eq(rig.install(), false)
		assert_logged(rig, { "Extension staging could" }, "handle")
		helpers.assert_contains(rig.messages[1], "disk refused")
		helpers.assert_contains(rig.messages[2], "close refused")
	end)

	case("a refusal without a native reason still names the refused operation", function()
		for _, step in ipairs({ "open rb package", "close package", "remove package.stage",
			"open wb package.stage", "write package.stage", "flush package.stage",
			"close package.stage", "rename script.stage script" }) do
			local rig = load_rig({ package = OLD_PACKAGE, script = OLD_EXTENSION })
			rig.refuse(step, { nil, n = 1 })
			helpers.assert_eq(rig.install(), false, step)
			helpers.assert_contains(table.concat(rig.messages, "\n"),
				step:match("^%a+") .. " refused", step)
		end
	end)

	case("a read and a close refused together both reach the log", function()
		local rig = load_rig({ package = OLD_PACKAGE, script = OLD_EXTENSION })
		rig.refuse("read *a package", { nil, "bad sector", 5, n = 3 })
		rig.refuse("close package", { throws = "bad handle" })
		helpers.assert_eq(rig.install(), false)
		helpers.assert_contains(rig.messages[1], "read: bad sector; close: bad handle")
	end)

	case("one refused half is reported alone, never with the bytes of the user's file", function()
		for step, absent in pairs({ ["read *a package"] = "close: ", ["close package"] = "read: " }) do
			local rig = load_rig({ package = OLD_PACKAGE, script = OLD_EXTENSION })
			rig.refuse(step, { nil, "disk refused", 13, n = 3 })
			helpers.assert_eq(rig.install(), false, step)
			helpers.assert_contains(rig.messages[1], step:match("^%a+") .. ": disk refused", step)
			helpers.assert_nil(rig.messages[1]:find(absent, 1, true), step)
			helpers.assert_nil(rig.messages[1]:find(OLD_PACKAGE, 1, true), step)
		end
	end)
end)

helpers.describe("vscode_bridge extension retained clean-up", function()
	case("a cleanup refused after an abort is finished by the next install", function()
		local rig = load_rig({ package = OLD_PACKAGE, script = OLD_EXTENSION })
		rig.refuse("remove script.stage", { true, n = 1 })
		rig.refuse("remove script.stage", { nil, "busy", 16, n = 3 })
		rig.refuse("remove script.stage", { nil, "busy", 16, n = 3 })
		rig.refuse("flush package.backup", { nil, "disk full", 28, n = 3 })
		helpers.assert_eq(rig.install(), false)
		helpers.assert_eq(rig.levels, { "error", "error", "error" })
		assert_logged(rig, { "pre-journal abort cleanup could", "after backup staging failure" }, "abort")
		helpers.assert_eq(rig.files, { package = OLD_PACKAGE, script = OLD_EXTENSION,
			["script.stage"] = installed_files().script })

		local result, steps = rig.install()
		helpers.assert_eq(result, false, "the leftover still blocks a new install")
		helpers.assert_eq(steps, { MKDIR, "remove script.stage" })
		assert_logged(rig, { "orphan cleanup retry could" }, "retry")
		helpers.assert_eq(rig.levels, { "error", "error" })
		result, steps = rig.install()
		helpers.assert_eq(result, true)
		helpers.assert_eq(steps, joined(MKDIR, "remove script.stage", UPDATE))
	end)

	case("a commit settled late still blocks while its clean-up is refused", function()
		local rig = load_rig({ package = OLD_PACKAGE, script = OLD_EXTENSION })
		rig.refuse("remove journal", { nil, "busy", 16, n = 3 })
		rig.refuse("remove package.backup", { true, n = 1 })
		rig.refuse("remove package.backup", { nil, "busy", 16, n = 3 })
		helpers.assert_eq(rig.install(), false)
		local result, steps = rig.install()
		helpers.assert_eq(result, false)
		helpers.assert_eq(steps, joined(MKDIR, removes("journal", "package.backup", "script.backup")))
		helpers.assert_eq(rig.levels, { "error", "warn", "error" })
		assert_logged(rig, { "post-commit cleanup could" }, "commit")
		result, steps = rig.install()
		helpers.assert_eq(result, false, "the pair is already the current one")
		helpers.assert_eq(steps, joined(MKDIR, "remove package.backup", UP_TO_DATE))
	end)

	case("files staged before an unexpected raise stay owned by the next install", function()
		local rig = load_rig({ package = OLD_PACKAGE, script = OLD_EXTENSION })
		rig.refuse("open wb script.stage", { nil, "disk full", 28, n = 3 })
		rig.log_throws = true
		local result, _, returned = rig.install()
		helpers.assert_eq(returned, false)
		helpers.assert_eq(result, "log sink lost")
		helpers.assert_not_nil(rig.files["package.stage"], "the raise happened before any cleanup")
		local steps
		rig.refuse("remove package.stage", { nil, "busy", 16, n = 3 })
		result, steps = rig.install()
		helpers.assert_eq(result, false)
		helpers.assert_eq(steps, { MKDIR, "remove package.stage" })
		result, steps = rig.install()
		helpers.assert_eq(result, true)
		helpers.assert_eq(steps, joined(MKDIR, "remove package.stage", UPDATE))
		helpers.assert_eq(rig.files, installed_files())
	end)
end)

return true
