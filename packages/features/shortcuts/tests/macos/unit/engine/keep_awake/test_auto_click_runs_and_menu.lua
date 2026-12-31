--- tests/unit/shortcuts/engine/keep_awake/test_auto_click_runs_and_menu.lua

--- ==============================================================================
--- MODULE: Auto-Clicker Owner Tests (macOS)
--- DESCRIPTION:
--- What the anti-sleep owner does with the active preset: the runs it starts and
--- ends with keep-awake, the clicks it counts in the menu, the problems it shows
--- as red rows and the presets document it reads and writes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")
local Json = require("core.text.engine.json")

local SUBJECT = "shortcuts.engine.actions.auto_click"
local REPLACED = {
	SUBJECT, "shortcuts.engine.actions.system", "core.logger.engine.shim", "settings.engine.paths",
	"core.fs.adapters.file_system", "core.events.timer_scheduler", "platform.system.vision.session",
	"platform.system.auto_click_ports", "core.ui.engine.notifications", "core.i18n.engine.i18n",
}

local CONFIG = "/tmp/ergopti_desk_config"
local DOCUMENT = CONFIG .. "/auto_click/presets.json"
local VSCODE = "com.microsoft.VSCode"

--- Ports of one run: a VS Code window whose scan shows one button.
local function fake_ports(desk)
	return {
		foreground = function() return { app_id = VSCODE, window = 7 } end,
		state = function() return {} end,
		scan = function(_, request, callback)
			desk.requests[#desk.requests + 1] = request
			callback({
				image = { width = 100, height = 100, scale = 1, frame = { x = 0, y = 0, w = 100, h = 100 } },
				hits = { { id = "allow", x = 10, y = 10, width = 20, height = 10 } },
			})
		end,
		click = function() return true end,
		now_ms = function() return desk.now_ms end,
		log = function() end,
		on_click = function(count, target) desk.observed[#desk.observed + 1] = count .. " " .. target end,
		languages = desk.languages,
	}
end

local function doubles(desk)
	local logger = {}
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(tag, format, ...)
			desk.logs[#desk.logs + 1] = level .. " " .. tag .. ": " .. string.format(format, ...)
		end
	end
	local files = {
		read = function(path)
			if path:sub(1, #CONFIG) == CONFIG then return desk.files[path] end
			local handle = io.open(path, "r")
			if not handle then return nil end
			local text = handle:read("*a")
			handle:close()
			return text
		end,
		write = function(path, text)
			if desk.write_answer ~= nil then return desk.write_answer end
			desk.files[path] = text
			return true
		end,
	}
	if desk.exists ~= false then
		files.exists = desk.exists or function(path) return desk.files[path] ~= nil end
	end
	return {
		["shortcuts.engine.actions.system"] = {
			is_awake_active = function() return desk.awake end,
			toggle_awake = function()
				desk.toggles = desk.toggles + 1
				if desk.toggle_refused then return false end
				desk.awake = not desk.awake
				return true
			end,
		},
		["core.logger.engine.shim"] = logger,
		["settings.engine.paths"] = {
			get_config_dir = function() return CONFIG .. "//" end,
			ensure_dir = function(path)
				desk.ensured[#desk.ensured + 1] = path
				if desk.refused_dir == path then return false end
			end,
		},
		["core.fs.adapters.file_system"] = files,
		["core.events.timer_scheduler"] = {
			every = function(seconds, fn)
				local handle = { seconds = seconds, fn = fn, live = true }
				desk.timers[#desk.timers + 1] = handle
				return handle
			end,
			cancel = function(handle) handle.live = false end,
		},
		["platform.system.vision.session"] = {
			on_availability = function(fn) desk.availability_listeners[#desk.availability_listeners + 1] = fn end,
			service = function()
				desk.service_reads = desk.service_reads + 1
				return { availability = function() return desk.availability end }
			end,
		},
		["platform.system.auto_click_ports"] = { ports = function(vision)
			desk.native_vision = vision
			desk.native_ports = desk.native_ports + 1
			return fake_ports(desk)
		end },
		["core.ui.engine.notifications"] = { notify = function(message, _, kind)
			desk.notices[#desk.notices + 1] = { message = message, kind = kind }
		end },
		["core.i18n.engine.i18n"] = { get = function(key)
			return key == "menu.keep_awake.click_count" and "clicks {1}" or "text:" .. key
		end },
	}
end

--- Loads a fresh owner over recording doubles and restores every module after.
local function with(options, body)
	local desk = {
		logs = {}, files = {}, ensured = {}, timers = {}, notices = {}, requests = {}, observed = {},
		availability_listeners = {}, service_reads = 0, native_ports = 0, toggles = 0, awake = false,
		now_ms = 0, availability = { capture = { ok = true }, ocr = { ok = true } },
	}
	for key, value in pairs(options) do desk[key] = value end
	local saved = {}
	for _, name in ipairs(REPLACED) do saved[name] = package.loaded[name] end
	local ok, err = xpcall(function()
		for name, double in pairs(doubles(desk)) do package.loaded[name] = double end
		package.loaded[SUBJECT] = nil
		body(require(SUBJECT), desk)
	end, debug.traceback)
	for _, name in ipairs(REPLACED) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

local function labels(rows)
	local out = {}
	for index, row in ipairs(rows) do out[index] = row.label end
	return out
end

local function tick(desk)
	desk.timers[#desk.timers].fn()
end

local function logged(desk, text)
	return table.concat(desk.logs, "\n"):find(text, 1, true) ~= nil
end

helpers.describe("auto-clicker menu and document", function()
	helpers.it("reads the starters, names them and keeps one library", function()
		with({}, function(Mode, desk)
			helpers.assert_eq(Mode.clicks(), 0)
			helpers.assert_true(Mode.library() == Mode.library())
			helpers.assert_eq(Mode.document().active, "simple")
			local rows = Mode.preset_rows()
			helpers.assert_eq(labels(rows), { "text:keepawake.preset.simple", "text:keepawake.preset.vscode" })
			helpers.assert_eq(Mode.switch_on("keep_awake"), true)
			helpers.assert_eq(Mode.switch_on("auto_click"), false)
			helpers.assert_eq(Mode.auto_click_available(), true)
			helpers.assert_eq(Mode.active_plan().keep_awake, true)
			helpers.assert_eq(labels(Mode.status_rows()), { "clicks 0" })
			helpers.assert_eq(desk.service_reads, 0, "drawing the menu starts no screen service")
		end)
	end)

	helpers.it("writes an edit under the configuration folder and tells the menu", function()
		with({}, function(Mode, desk)
			local changes = 0
			Mode.on_change(function() changes = changes + 1 end)
			helpers.assert_eq(Mode.toggle_switch("auto_click"), true)
			helpers.assert_eq(Mode.switch_on("auto_click"), true)
			helpers.assert_eq(changes, 1)
			helpers.assert_eq(desk.ensured, { CONFIG .. "/auto_click/", CONFIG .. "/auto_click/images/" })
			helpers.assert_eq(Json.decode(desk.files[DOCUMENT]).presets[1].auto_click, true)
		end)
	end)

	helpers.it("refuses an edit it cannot write", function()
		for name, options in pairs({
			folder = { refused_dir = CONFIG .. "/auto_click/" },
			images = { refused_dir = CONFIG .. "/auto_click/images/" },
			write = { write_answer = false },
			unsure = { write_answer = "maybe" },
		}) do
			with(options, function(Mode)
				local ok, reason = Mode.edit("set_active", "vscode")
				helpers.assert_eq(ok, false, name)
				helpers.assert_eq(reason, "presets_write_failed", name)
			end)
		end
	end)

	helpers.it("reads a saved document only when the file system says it exists", function()
		local saved
		with({}, function(Mode, desk)
			Mode.edit("set_active", "vscode")
			saved = desk.files[DOCUMENT]
		end)
		for name, case in pairs({
			found = { active = "vscode" },
			no_probe = { exists = false, active = "simple" },
			unsure = { exists = function() return "yes" end, active = "simple" },
		}) do
			with({ exists = case.exists, files = { [DOCUMENT] = saved } }, function(Mode)
				helpers.assert_eq(Mode.document().active, case.active, name)
			end)
		end
	end)
end)

helpers.describe("auto-clicker menu and document, part 2", function()
	helpers.it("shows why capture or text reading cannot run", function()
		for name, case in pairs({
			capture = { capture = { ok = false, reason = "screen_recording" }, ocr = { ok = false, reason = "no_ocr" },
				rows = { "clicks 0", "🔴 text:keepawake.reason.screen_recording" } },
			ocr = { capture = { ok = true, reason = "stale" }, ocr = { ok = false, reason = "no_ocr" },
				rows = { "clicks 0", "🔴 text:keepawake.reason.no_ocr" } },
			fine = { capture = { ok = true }, ocr = { ok = true, reason = "stale" }, rows = { "clicks 0" } },
			silent = { capture = { ok = false }, ocr = { ok = false }, rows = { "clicks 0" } },
			silent_ocr = { capture = { ok = true }, ocr = { ok = false }, rows = { "clicks 0" } },
		}) do
			with({ availability = { capture = case.capture, ocr = case.ocr } }, function(Mode)
				Mode.vision()
				helpers.assert_eq(labels(Mode.status_rows()), case.rows, name)
			end)
		end
	end)

	helpers.it("starts the screen service once and redraws when its answer changes", function()
		with({}, function(Mode, desk)
			helpers.assert_not_nil(Mode.vision().availability)
			Mode.vision()
			helpers.assert_eq(#desk.availability_listeners, 1)
			desk.availability_listeners[1]()
			local changes = 0
			Mode.on_change(function() changes = changes + 1 end)
			desk.availability_listeners[1]()
			helpers.assert_eq(changes, 1)
		end)
	end)
end)

--- A plan read from the VS Code starter.
local function vscode(Mode)
	Mode.edit("set_active", "vscode")
	return Mode.active_plan()
end

helpers.describe("auto-clicker runs", function()
	helpers.it("clicks on each tick, counting every click in the menu", function()
		with({}, function(Mode, desk)
			Mode._set_ports(fake_ports(desk))
			local plan = vscode(Mode)
			local changes = 0
			Mode.on_change(function() changes = changes + 1 end)
			helpers.assert_eq(Mode.start(plan, false), true)
			helpers.assert_eq(Mode.running(), true)
			helpers.assert_eq(desk.timers[1].seconds, Timings.sec("keep_awake", "auto_click_tick_ms"))
			helpers.assert_true(logged(desk, "info shortcuts.actions.auto_click: Auto-click started: 0 image(s), 1 text"))
			tick(desk)
			desk.now_ms = Timings.ms("keep_awake", "auto_click_cooldown_ms") - 1
			tick(desk)
			helpers.assert_eq(Mode.clicks(), 1, "the clicked button waits its cooldown")
			desk.now_ms = desk.now_ms + 1
			tick(desk)
			helpers.assert_eq(Mode.clicks(), 2)
			helpers.assert_eq(changes, 2)
			helpers.assert_eq(desk.observed, { "1 allow", "2 allow" })
			helpers.assert_eq(labels(Mode.status_rows()), { "clicks 2" })
			helpers.assert_eq(desk.requests[1].ocr, { layout = "sparse", languages = {} })
			helpers.assert_eq(desk.native_ports, 0)
		end)
	end)

	helpers.it("uses the native ports with the user's languages, and a click needs no observer", function()
		with({ languages = function() return { "fr-FR" } end }, function(Mode, desk)
			local plan = vscode(Mode)
			Mode.start(plan, false)
			helpers.assert_eq(desk.native_ports, 1)
			helpers.assert_true(desk.native_vision == Mode.vision)
			tick(desk)
			helpers.assert_eq(desk.requests[1].ocr.languages, { "fr-FR" })
		end)
		with({}, function(Mode, desk)
			local ports = fake_ports(desk)
			ports.on_click = nil
			Mode._set_ports(ports)
			Mode.start(vscode(Mode), false)
			tick(desk)
			helpers.assert_eq(Mode.clicks(), 1)
		end)
	end)

	helpers.it("starts one run, and none for a preset without auto-click", function()
		with({}, function(Mode, desk)
			helpers.assert_eq(Mode.start(Mode.active_plan(), false), false)
			helpers.assert_eq(Mode.running(), false)
			local plan = vscode(Mode)
			helpers.assert_eq(Mode.start(plan, false), true)
			helpers.assert_eq(Mode.start(plan, false), true)
			helpers.assert_eq(#desk.timers, 1)
		end)
	end)
end)

helpers.describe("auto-clicker runs, part 2", function()
	helpers.it("ends a coupled run with the keep-awake session, not an uncoupled one", function()
		for _, coupled in ipairs({ true, false }) do
			with({ awake = true }, function(Mode, desk)
				Mode.start(vscode(Mode), coupled)
				tick(desk)
				helpers.assert_eq(Mode.clicks(), 1)
				desk.awake = false
				desk.now_ms = 10 * Timings.ms("keep_awake", "auto_click_cooldown_ms")
				tick(desk)
				helpers.assert_eq(Mode.running(), not coupled)
				helpers.assert_eq(Mode.clicks(), coupled and 1 or 2)
				helpers.assert_eq(desk.timers[1].live, not coupled)
				helpers.assert_eq(logged(desk, "The keep-awake session ended"), coupled)
			end)
		end
	end)

	helpers.it("resets an owner that never read anything", function()
		with({}, function(Mode)
			Mode._reset()
			helpers.assert_eq(Mode.running(), false)
			helpers.assert_eq(Mode.document().active, "simple")
		end)
	end)

	helpers.it("forgets the run, the count, the ports and the document on reset", function()
		with({}, function(Mode, desk)
			Mode._set_ports(fake_ports(desk))
			Mode.start(vscode(Mode), false)
			tick(desk)
			local changes = 0
			Mode.on_change(function() changes = changes + 1 end)
			Mode._reset()
			helpers.assert_eq(Mode.running(), false)
			helpers.assert_eq(desk.timers[1].live, false)
			helpers.assert_eq(Mode.clicks(), 0)
			desk.files = {}
			helpers.assert_eq(Mode.document().active, "simple")
			Mode.start(vscode(Mode), false)
			helpers.assert_eq(changes, 0, "old subscribers are forgotten")
			helpers.assert_eq(desk.native_ports, 1, "the bound ports are forgotten")
		end)
	end)
end)

helpers.describe("auto-clicker toggle", function()
	helpers.it("warns and starts nothing for a preset that does nothing", function()
		with({}, function(Mode, desk)
			Mode.edit("set_switch", "simple", "keep_awake", false)
			helpers.assert_eq(Mode.toggle_mode(), false)
			helpers.assert_eq(desk.toggles, 0)
			helpers.assert_eq(desk.notices, { { message = "text:keepawake.preset_empty", kind = "warning" } })
			helpers.assert_true(logged(desk, "warn shortcuts.actions.auto_click: The active anti-sleep preset"))
		end)
	end)

	helpers.it("runs a click-only preset without keep-awake and stops it alone", function()
		with({}, function(Mode, desk)
			Mode.edit("set_active", "vscode")
			Mode.toggle_switch("keep_awake")
			helpers.assert_eq(Mode.toggle_mode(), true)
			helpers.assert_eq(desk.toggles, 0)
			tick(desk)
			helpers.assert_eq(Mode.running(), true, "nothing couples it to keep-awake")
			helpers.assert_eq(#desk.availability_listeners, 1, "the screen service is started")
			helpers.assert_eq(Mode.toggle_mode(), true)
			helpers.assert_eq(Mode.running(), false)
			helpers.assert_eq(desk.toggles, 0)
		end)
	end)

	helpers.it("leaves the screen service alone when test ports are bound", function()
		with({}, function(Mode, desk)
			Mode._set_ports(fake_ports(desk))
			Mode.edit("set_active", "vscode")
			helpers.assert_eq(Mode.toggle_mode(), true)
			helpers.assert_eq(#desk.availability_listeners, 0)
		end)
	end)

	helpers.it("answers refused when keep-awake refuses to start or stop", function()
		for _, preset in ipairs({ "simple", "vscode" }) do
			with({ toggle_refused = true }, function(Mode)
				Mode.edit("set_active", preset)
				helpers.assert_eq(Mode.toggle_mode(), false, preset)
			end)
		end
		with({ awake = true, toggle_refused = true }, function(Mode)
			helpers.assert_eq(Mode.toggle_mode(), false)
		end)
		with({ awake = true }, function(Mode, desk)
			helpers.assert_eq(Mode.toggle_mode(), true)
			helpers.assert_eq(desk.awake, false, "a running keep-awake is ended, whatever the preset")
		end)
	end)
end)

helpers.describe("anti-sleep mode: what the library tells the log", function()
	helpers.it("says that a damaged presets document is left aside, and that an edit is not saved", function()
		with({ files = { [DOCUMENT] = "{ damaged" }, write_answer = false }, function(Mode, desk)
			helpers.assert_eq(Mode.edit("set_active", "vscode"), false)
			helpers.assert_eq(desk.files[DOCUMENT], "{ damaged", "the user's file is not replaced")
			helpers.assert_eq(desk.logs, {
				"error shortcuts.actions.auto_click: The presets document is invalid (presets_document_invalid); "
					.. "the starter presets run until it is fixed.",
				"error shortcuts.actions.auto_click: The presets document could not be written.",
			})
		end)
	end)
end)

return true
