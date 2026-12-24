--- tests/unit/ai/engine/prediction/test_engine_b_runtime.lua

--- ==============================================================================
--- MODULE: Backend, Runtime And Configuration Ownership Of The Engine
--- DESCRIPTION:
--- The real prediction engine over scripted owners: the enable admission, the
--- refusal dialog, the managed Ollama runtime, the discovered servers, the
--- profiles, the API entries, the model transfers and the preferences. Covers
--- who may switch the AI, the backend and the model, what an answer of a
--- retired owner may still do (nothing), and what each refusal leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = require("tests.fakes")
local PreferencesFixture = require("tests.support.ai.preferences_fixture")

local ENGINE = "ai.engine.prediction.engine"
local RELOADED = {
	ENGINE, "ai.engine.settings.settings", "ai.engine.settings.trigger_settings", "ai.engine.settings.display_settings",
	"ai.engine.settings.profile_settings", "ai.engine.settings.navigation_settings",
}
local FAKED = {
	"ai.engine.preferences", "core.logger.engine.shim", "core.i18n.engine.i18n", "ai.engine.settings.profiles",
	"ai.engine.api.api_ollama", "ai.engine.api.api_remote", "ai.engine.settings.api_entries",
	"platform.focus.secure_field_detector", "ai.engine.local_servers.warmup", "ai.engine.settings.enable_admission",
	"ai.ui.enable_refusal", "ai.engine.local_servers.local_servers", "ai.engine.local_servers.menu",
	"ai.engine.local_servers.runtime_repair", "ai.engine.local_servers.runtime_factory", "ai.engine.ollama.install_state",
	"ai.engine.ollama.install_error_messages", "platform.system.notifier", "platform.focus.application_notifier",
	"ai.engine.local_servers.model_download", "ai.engine.local_servers.model_delete", "settings.engine.paths",
	"settings.engine.migration.outdated", "ai.engine.prediction.vision_request",
}
local BACKEND, MODEL, ENABLED = "llm.models.selected", "llm.models.ollama", "llm.enabled"

--- @return table owner A settled configuration owner.
local function settled_owner() return { pending = function() return false end } end

--- Runs body with a fresh engine over scripted neighbours.
--- @param opts table|nil { enabled?, prefs?, init? (extra or false init options) }
--- @param body function Receives the world.
local function with_engine(opts, body)
	opts = opts or {}
	local names = {}
	for _, list in ipairs({ RELOADED, FAKED }) do for _, name in ipairs(list) do names[#names + 1] = name end end
	local restore = helpers.keep_loaded(names)
	local world = { logs = {}, notices = {}, paused = false, warmups = {}, warmup_stop = true, model = "m1",
		base_url = "http://ollama", chats = {}, cancels = { ollama = 0, remote = 0 }, backend_cancel = {}, admissions = 0,
		admission_cancels = 0, shows = {}, repairs = {}, sent = {}, app_sent = {}, downloads = {}, deletes = {},
		outdated = {}, stops = 0, debt = false, stop_result = true, starts = {}, owners = 0, resolved = { status = "other" },
		handle = { origin = "http://ollama" }, diagnostic = true, enabled = opts.enabled ~= false, path = "/cfg/config.toml",
		inventory_cancel = true, inventory_pending = false, shutdowns = 0, transfers = true, delete_cancels = 0,
		captures = 0, response_ok = true, hides = 0, refreshed = 0 }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(_, format, ...)
			local ok, text = pcall(string.format, format, ...)
			world.logs[#world.logs + 1] = level .. ": " .. (ok and text or "UNFORMATTABLE " .. format)
		end
	end
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["core.i18n.engine.i18n"] = { get_locale = function() return "fr" end, get = function(key)
		if key == "llm.unreachable.use_server" then return "use {1} {2} {3} {4}" end
		if key == "ollama.model_repair" then return "repair %s" end
		return "<" .. key .. ">"
	end }
	local stored = { [BACKEND] = "ollama", [MODEL] = "m1", [ENABLED] = opts.enabled ~= false }
	for key, value in pairs(opts.prefs or {}) do stored[key] = value end
	local preferences = PreferencesFixture.new({ initial = stored })
	world.preferences = preferences
	package.loaded["ai.engine.preferences"] = preferences
	local profiles = {
		init = function() return true end, is_enabled = function() return world.enabled end,
		get_current_model = function() return world.model end, get_base_url = function() return world.base_url end,
		cancel_model_inventory = function() return world.inventory_cancel end,
		model_inventory_pending = function() return world.inventory_pending end,
		enable = function(source, admit)
			world.enabled_with = { source = source, admit = admit }
			if world.on_enable_write then world.on_enable_write() end
			return world.enable_result ~= false
		end,
		disable = function() world.disabled = (world.disabled or 0) + 1; return world.disable_result ~= false end,
		set_model = function(name, source, current)
			world.set = { name = name, source = source, current = current() }
			if world.on_set_model then world.on_set_model() end
			return world.set_result ~= false
		end,
		refresh_models = function() return "refreshed" end,
		refresh_models_after_mutation = function()
			world.refreshed = world.refreshed + 1
			if world.on_refresh then world.on_refresh() end
		end,
		get_models = function() return { "m1", "m2" } end,
		get_cached_models = function() return { "m1" } end,
		get_cached_models_status = function() return { "m1" }, true, "identity" end,
	}
	world.profiles = profiles
	package.loaded["ai.engine.settings.profiles"] = profiles
	local function backend(name)
		return {
			chat = function(target, model, _, _, _, on_done)
				world.chats[#world.chats + 1] = { name = name, target = target, model = model, on_done = on_done }
			end,
			cancel = function() world.cancels[name] = world.cancels[name] + 1; return world.backend_cancel[name] ~= false end,
		}
	end
	world.ollama, world.remote = backend("ollama"), backend("remote")
	world.ollama.warmup = function(origin, model, receipt, on_done)
		world.warmed = { origin = origin, model = model, receipt = receipt, on_done = on_done }
		return "operation"
	end
	world.remote.provider = function(id) return world.provider ~= false and { id = id, default_model = world.default_model } or nil end
	world.remote.serves = function(id, use) world.served = { id = id, use = use }; return world.serves ~= false end
	package.loaded["ai.engine.api.api_ollama"], package.loaded["ai.engine.api.api_remote"] = world.ollama, world.remote
	package.loaded["ai.engine.settings.api_entries"] = {
		active = function() return world.entry end,
		capture_source = function() return world.entry_source end,
		source_is_current = function(source) return source == world.entry_source and world.entry_current ~= false end,
	}
	package.loaded["platform.focus.secure_field_detector"] = { isSecureField = function() return false end,
		isSecureApp = function() return false end, isUrlBar = function() return false end }
	package.loaded["ai.engine.local_servers.warmup"] = {
		schedule = function(reason) world.warmups[#world.warmups + 1] = reason end,
		stop = function() return world.warmup_stop end, status = function() return "warming" end,
	}
	package.loaded["ai.engine.settings.enable_admission"] = { new = function(context)
		world.admissions, world.context = world.admissions + 1, context
		return {
			enable = function() if world.on_enable then return world.on_enable(context) end return world.dispatched == true end,
			cancel = function()
				world.admission_cancels = world.admission_cancels + 1
				if world.on_admission_cancel then world.on_admission_cancel() end
				return world.admission_cancel ~= false
			end,
			pending = function() return world.admission_pending == true end,
		}
	end }
	package.loaded["ai.ui.enable_refusal"] = { show = function(origin, replacements, observer, note)
		world.shows[#world.shows + 1] = { origin = origin, replacements = replacements, observer = observer, note = note }
		if world.on_show then return world.on_show(replacements, observer) end
		return true
	end }
	world.servers = {
		is_stale = function() return world.stale == true end, is_sweeping = function() return world.sweeping == true end,
		detected = function() return { "lm", "dead" } end,
		result = function(id) return id == "lm" and (world.verdict or { status = "up", models = { "typed" },
			base_url = "http://127.0.0.1:1234/v1" }) or nil end,
		servers = function() return world.server_list or { lm = { label = "LM Studio" }, dead = { label = "Dead" } } end,
		capture = function(id) return not world.no_receipt and id .. "-receipt" or nil end,
		is_current = function(receipt, model) return receipt == "lm-receipt" and model == "typed" and not world.view_changed end,
		apply = function(receipt, fields, current)
			world.applied = { receipt = receipt, model = fields.model, current = current() }
			if world.on_apply then world.on_apply() end
			if world.apply_result ~= nil then return world.apply_result or nil end
			world.entry_source = "entries"
			world.entry = { id = "local-entry", model = "typed", provider = "lm" }
			return { saved = true, entry = { id = "local-entry" } }
		end,
	}
	package.loaded["ai.engine.local_servers.local_servers"] = world.servers
	package.loaded["ai.engine.local_servers.menu"] = { host_of = function(url) return "host(" .. url .. ")" end }
	package.loaded["ai.engine.local_servers.runtime_repair"] = { loopback_origin = function(origin)
		world.loopback_asked = origin
		return world.loopback == true
	end }
	world.controller = {
		has_debt = function() return world.debt end,
		stop_app = function()
			world.stops = world.stops + 1
			if world.on_stop then world.on_stop() end
			return world.stop_result
		end,
		capture_response = function(self)
			world.captures = world.captures + 1
			world.capture_self = self
			if world.on_capture then return world.on_capture() end
			return { app = true }
		end,
		response_current = function(self, app, origin)
			world.response = { self = self, app = app, origin = origin }
			if world.on_response then return world.on_response() end
			return world.response_ok
		end,
		start = function(self, handle, action, explicit, on_done)
			world.starts[#world.starts + 1] = { self = self, handle = handle, action = action, explicit = explicit, on_done = on_done }
			if world.on_start then return world.on_start() end
			return world.request
		end,
	}
	package.loaded["ai.engine.local_servers.runtime_factory"] = { new = function(engine_ports, given)
		world.owners = world.owners + 1
		world.ports, world.owner_profiles = engine_ports, given
		if world.on_new then return world.on_new() end
		world.owner = { controller = world.controller, resolve = function()
			if world.on_resolve then world.on_resolve() end
			return world.resolved
		end, source = { capture = function()
			if world.on_handle then world.on_handle() end
			return world.handle
		end, diagnostic_current = function(handle) world.diagnosed = handle; return world.diagnostic end } }
		return world.owner
	end }
	world.request = { cancelled = 0, settled = true, retired = true }
	function world.request:cancel() self.cancelled = self.cancelled + 1; return self.retired end
	function world.request:is_settled() return self.settled end
	function world.request:on_result(observer) self.observer = observer end
	package.loaded["ai.engine.ollama.install_state"] = { note_repair = function(result)
		world.repairs[#world.repairs + 1] = result
	end }
	package.loaded["ai.engine.ollama.install_error_messages"] = { repair_notice = function(result)
		world.noticed = result
		return { key = "ollama.failed", class = "disk", cause = "none", level = world.notice_level or "error" }
	end }
	package.loaded["platform.system.notifier"] = { send = function(text, options)
		world.sent[#world.sent + 1] = { text = text, title = options.title, level = options.level }
		return world.sent_result ~= false
	end }
	package.loaded["platform.focus.application_notifier"] = { send = function(text, options)
		world.app_sent[#world.app_sent + 1] = { text = text, title = options.title, level = options.level }
		return world.app_sent_result ~= false
	end }
	package.loaded["ai.engine.local_servers.model_download"] = {
		start = function(base_url, tag, label, on_done, current)
			world.downloads[#world.downloads + 1] = { base_url = base_url, tag = tag, label = label, on_done = on_done, current = current }
			return world.download_result ~= false
		end,
		shutdown = function() world.shutdowns = world.shutdowns + 1; return world.transfers end,
	}
	package.loaded["ai.engine.local_servers.model_delete"] = {
		start = function(base_url, tag, on_done, current)
			world.deletes[#world.deletes + 1] = { base_url = base_url, tag = tag, on_done = on_done, current = current }
			return world.delete_result ~= false
		end,
		cancel = function() world.delete_cancels = world.delete_cancels + 1; return world.delete_cancel ~= false end,
	}
	local real_paths = package.loaded["settings.engine.paths"]
	package.loaded["settings.engine.paths"] = setmetatable({ config = function(name)
		world.path_asked = name
		if world.on_path then world.on_path() end
		return world.path
	end }, { __index = real_paths })
	package.loaded["settings.engine.migration.outdated"] = { REFUSED = "refused", report = function(key, reason, given)
		world.outdated[#world.outdated + 1] = { key = key, reason = reason, logger = given == logger }
	end }
	package.loaded["ai.engine.prediction.vision_request"] = { cancel = function() return true end }
	for _, name in ipairs(RELOADED) do package.loaded[name] = nil end
	local scheduler = Fakes.timer_scheduler()
	world.scheduler = scheduler
	local options = {
		scheduler = scheduler, clock_ms = function() return scheduler.now * 1000 end,
		is_paused = function()
			if world.on_pause_check then world.on_pause_check() end
			return world.paused
		end,
		engine = { reset = function() world.resets = (world.resets or 0) + 1 end },
		context = { text = function() return "" end, replaced = function() end },
		notify = function(text) world.notices[#world.notices + 1] = text; return true end,
		focus_id = function() return "win-1" end,
		read_selection = function(_, _, callback) callback(true, "Hallo", nil, "receipt"); return true end,
		replace_selection = function() return true end,
		cancel_selection = function()
			world.selection_cancels = (world.selection_cancels or 0) + 1
			if world.on_selection_cancel then world.on_selection_cancel() end
			return world.selection_cancel ~= false
		end,
		overlay = { show = function(candidates) world.shown = candidates; return true end,
			hide = function() world.hides = world.hides + 1; world.shown = nil; return world.hide_result ~= false end },
	}
	for key, value in pairs(opts.init or {}) do options[key] = value or nil end
	world.options = options
	world.engine = require(ENGINE)
	world.engine.init(options)
	world.admission_cancels, world.selection_cancels = 0, 0

	--- Whether one log line contains every given text.
	function world.logged(...)
		for _, line in ipairs(world.logs) do
			local found = true
			for _, text in ipairs({ ... }) do if not line:find(text, 1, true) then found = false end end
			if found then return true end
		end
		return false
	end

	--- Refuses the enable probe, as the admission owner does.
	--- @param on_changed function|nil The menu's refresh.
	--- @return any choice What the engine answers the admission owner.
	function world.refuse(on_changed, cleanup_only)
		world.engine.enable(on_changed)
		local captured = world.context.snapshot()
		return world.context.reject("http://ollama", "unreachable", nil, captured,
			function() return world.source_changed ~= true end, cleanup_only)
	end

	--- Builds the managed runtime owner through a refused enable.
	function world.build_owner()
		world.loopback = true
		world.refuse()
		world.loopback = false
		helpers.assert_eq(world.owners, 1)
	end

	--- Starts a repair the user chose in the refusal dialog.
	--- @param on_changed function|nil
	function world.start_repair(on_changed)
		world.loopback, world.resolved = true, { status = "installed" }
		world.stale = true
		world.on_show = function(replacements) return true, false, replacements[1].value end
		return world.refuse(on_changed)
	end

	local ok, err = pcall(body, world)
	restore()
	if not ok then error(err, 0) end
end

--- The events that end every request's authority.
local CLOSINGS = {
	function(world) world.engine.acquire_configuration(settled_owner()) end,
	function(world) world.engine.shutdown_runtime() end,
}





-- ==============================================
-- ==============================================
-- =========== 1/ The managed runtime ===========
-- ==============================================
-- ==============================================

helpers.describe("engine runtime: response receipts", function()
	helpers.it("without a managed runtime, a receipt lasts until the app's runtime stops", function()
		with_engine(nil, function(world)
			local receipt = world.engine.capture_runtime_response()
			helpers.assert_eq(type(receipt), "table")
			helpers.assert_eq(world.engine.runtime_response_current(receipt, "http://ollama"), true)
			helpers.assert_eq(world.engine.runtime_response_current({}, "http://ollama"), false, "a forged receipt")
			world.engine.stop_runtime()
			helpers.assert_eq(world.engine.runtime_response_current(receipt, "http://ollama"), false)
			receipt = world.engine.capture_runtime_response()
			world.engine.acquire_configuration(settled_owner())
			helpers.assert_nil(world.engine.capture_runtime_response())
			helpers.assert_eq(world.engine.runtime_response_current(receipt, "http://ollama"), false)
		end)
		with_engine(nil, function(world)
			local receipt = world.engine.capture_runtime_response()
			world.engine.shutdown_runtime()
			helpers.assert_nil(world.engine.capture_runtime_response())
			helpers.assert_eq(world.engine.runtime_response_current(receipt, "http://ollama"), false)
		end)
	end)

	helpers.it("a managed runtime answers for its own capture", function()
		with_engine({ enabled = false }, function(world)
			local before = world.engine.capture_runtime_response()
			world.build_owner()
			helpers.assert_eq(world.engine.runtime_response_current(before, "o"), false, "made before the owner")
			local app = {}
			world.on_capture = function() return app end
			local receipt = world.engine.capture_runtime_response()
			helpers.assert_eq(world.capture_self, world.controller)
			helpers.assert_eq(world.engine.runtime_response_current(receipt, "origin"), true)
			helpers.assert_eq(world.response.self, world.controller)
			helpers.assert_eq(world.response.app, app)
			helpers.assert_eq(world.response.origin, "origin")
			for _, answer in ipairs({ false, "yes" }) do
				world.response_ok = answer
				helpers.assert_eq(world.engine.runtime_response_current(receipt, "origin"), false)
			end
			world.on_response = function() error("closed") end
			helpers.assert_eq(world.engine.runtime_response_current(receipt, "origin"), false)
		end)
	end)

	helpers.it("a capture that fails, is malformed or loses its owner gives no receipt", function()
		for index, capture in ipairs({
			function() error("closed") end, function() return nil end, function() return "app" end,
		}) do
			with_engine({ enabled = false }, function(world)
				world.build_owner()
				world.on_capture = capture
				helpers.assert_nil(world.engine.capture_runtime_response(), "case " .. index)
			end)
		end
		for index, close in ipairs(CLOSINGS) do
			with_engine({ enabled = false }, function(world)
				world.build_owner()
				close(world)
				local captures = world.captures
				helpers.assert_nil(world.engine.capture_runtime_response(), "closing " .. index)
				helpers.assert_eq(world.captures, captures, "a closed engine asks its controller nothing")
			end)
		end
		for index, lose in ipairs({ CLOSINGS[1], CLOSINGS[2], function(world) world.engine.stop_runtime() end,
			function(world) world.engine.init(world.options) end }) do
			with_engine({ enabled = false }, function(world)
				world.build_owner()
				world.on_capture = function() lose(world); return {} end
				helpers.assert_nil(world.engine.capture_runtime_response(), "loss " .. index)
			end)
		end
	end)

	helpers.it("a controller whose methods or identity changed is not trusted", function()
		local changes = {
			function(world) world.controller.capture_response = function() return {} end end,
			function(world) world.controller.response_current = function() return true end end,
			function(world) world.owner.controller = setmetatable({}, { __index = world.controller }) end,
		}
		for index, change in ipairs(changes) do
			with_engine({ enabled = false }, function(world)
				world.build_owner()
				local receipt = world.engine.capture_runtime_response()
				change(world)
				world.response = nil
				helpers.assert_nil(world.engine.capture_runtime_response(), "case " .. index)
				helpers.assert_eq(world.engine.runtime_response_current(receipt, "o"), false, "case " .. index)
				helpers.assert_nil(world.response, "it is not even asked")
			end)
			with_engine({ enabled = false }, function(world)
				world.build_owner()
				local receipt = world.engine.capture_runtime_response()
				world.on_response = function() change(world); return true end
				helpers.assert_eq(world.engine.runtime_response_current(receipt, "o"), false, "during, case " .. index)
			end)
		end
		for index, lose in ipairs({ CLOSINGS[1], CLOSINGS[2], function(world) world.engine.stop_runtime() end }) do
			with_engine({ enabled = false }, function(world)
				world.build_owner()
				local receipt = world.engine.capture_runtime_response()
				world.on_response = function() lose(world); return true end
				helpers.assert_eq(world.engine.runtime_response_current(receipt, "o"), false, "loss " .. index)
			end)
		end
		for _, method in ipairs({ "capture_response", "response_current" }) do
			with_engine({ enabled = false }, function(world)
				world.controller[method] = nil
				world.build_owner()
				helpers.assert_nil(world.engine.capture_runtime_response(), method)
			end)
		end
	end)
end)

helpers.describe("engine runtime: stopping and shutting down", function()
	helpers.it("a stop is acknowledged only when every owner has stopped", function()
		with_engine({ enabled = false }, function(world)
			helpers.assert_eq(world.engine.stop_runtime(), true, "nothing is running")
			world.build_owner()
			helpers.assert_eq(world.engine.stop_runtime(), true)
			helpers.assert_eq(world.stops, 1)
			for name, value in pairs({ inventory_cancel = false, warmup_stop = false, stop_result = false, debt = true }) do
				local good = world[name]
				world[name] = value
				helpers.assert_eq(world.engine.stop_runtime(), false, name)
				world[name] = good
			end
			helpers.assert_eq(world.engine.stop_runtime(), true)
			world.on_stop = function() world.on_stop = nil; world.engine.init(world.options) end
			helpers.assert_eq(world.engine.stop_runtime(), false, "the owner was replaced meanwhile")
		end)
	end)

	helpers.it("a model inventory whose owner was replaced is never taken as stopped", function()
		local changes = {
			function() package.loaded["ai.engine.settings.profiles"] = {} end,
			function(world) world.profiles.cancel_model_inventory = function() return true end end,
		}
		for index, change in ipairs(changes) do
			with_engine(nil, function(world)
				helpers.assert_eq(world.engine.stop_runtime(), true)
				change(world)
				helpers.assert_eq(world.engine.stop_runtime(), false, "case " .. index)
			end)
		end
		with_engine(nil, function(world)
			helpers.assert_eq(world.engine.runtime_pending(), false)
			world.inventory_pending = true
			helpers.assert_eq(world.engine.runtime_pending(), true)
			world.inventory_pending = nil
			helpers.assert_eq(world.engine.runtime_pending(), true, "an unknown state is pending")
			world.inventory_pending = false
			world.profiles.model_inventory_pending = function() return false end
			helpers.assert_eq(world.engine.runtime_pending(), true)
		end)
		with_engine(nil, function(world)
			package.loaded["ai.engine.settings.profiles"] = {}
			helpers.assert_eq(world.engine.runtime_pending(), true)
		end)
	end)

	helpers.it("profiles without an inventory cannot acknowledge a stop", function()
		with_engine(nil, function(world)
			world.profiles.cancel_model_inventory, world.profiles.model_inventory_pending = nil, nil
			world.engine.init(world.options)
			helpers.assert_eq(world.engine.stop_runtime(), false)
			helpers.assert_eq(world.engine.runtime_pending(), true)
		end)
	end)

	helpers.it("the owner's cleanup debt stays pending", function()
		with_engine({ enabled = false }, function(world)
			world.build_owner()
			helpers.assert_eq(world.engine.runtime_pending(), false)
			world.debt = true
			helpers.assert_eq(world.engine.runtime_pending(), true)
			helpers.assert_eq(world.engine.enable(), false, "and nothing is enabled over it")
		end)
	end)

	helpers.it("a shutdown stops everything and acknowledges only a complete stop", function()
		with_engine({ enabled = false }, function(world)
			world.build_owner()
			local revision = world.engine.streaming_revision()
			world.admission_cancels = 0
			helpers.assert_eq(world.engine.shutdown_runtime(), true)
			helpers.assert_eq(world.engine.streaming_revision(), revision + 1)
			helpers.assert_eq(world.stops, 1)
			helpers.assert_eq(world.shutdowns, 1)
			helpers.assert_eq(world.delete_cancels, 1)
			helpers.assert_eq(world.admission_cancels, 1)
			helpers.assert_eq(world.selection_cancels, 1)
			helpers.assert_eq(world.engine.init(world.options), false, "a closed engine never restarts")
		end)
		for name, value in pairs({ admission_cancel = false, transfers = false, delete_cancel = false, stop_result = false,
			selection_cancel = false }) do
			with_engine({ enabled = false }, function(world)
				world.build_owner()
				world[name] = value
				helpers.assert_eq(world.engine.shutdown_runtime(), false, name)
				world[name] = true
				helpers.assert_eq(world.engine.shutdown_runtime(), true, name .. " retried")
			end)
		end
		with_engine(nil, function(world)
			world.on_selection_cancel = function() error("gone") end
			helpers.assert_eq(world.engine.shutdown_runtime(), false)
		end)
		with_engine({ init = { cancel_selection = false } }, function(world)
			helpers.assert_eq(world.engine.shutdown_runtime(), true, "no selection reader, no admission")
		end)
	end)

	helpers.it("a shutdown cancels the timers, and one that cannot be cancelled is not acknowledged", function()
		with_engine({ prefs = { ["llm.trigger.debounce_ms"] = 500 } }, function(world)
			world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			helpers.assert_eq(world.engine.shutdown_runtime(), true)
			helpers.assert_eq(world.scheduler.activeCount(), 0)
		end)
		with_engine({ prefs = { ["llm.trigger.debounce_ms"] = 500 } }, function(world)
			world.scheduler.cancel = function() return false end
			world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
			helpers.assert_eq(world.engine.shutdown_runtime(), false)
			helpers.assert_eq(world.engine.runtime_pending(), true)
		end)
		with_engine({ prefs = { ["llm.trigger.min_request_interval_ms"] = 5000 } }, function(world)
			world.engine.predict("Bonjour ")
			local sent = #world.chats
			world.engine.dismiss()
			world.engine.predict("Bonjour ")
			helpers.assert_eq(world.scheduler.activeCount(), 1, "a request waiting its interval")
			world.engine.shutdown_runtime()
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			world.scheduler.test.advance(10)
			helpers.assert_eq(#world.chats, sent)
		end)
	end)

	helpers.it("a pause stops the runtime, a resume warms the model again", function()
		with_engine({ enabled = false }, function(world)
			world.build_owner()
			helpers.assert_eq(world.engine.on_pause_change(true), true)
			helpers.assert_eq(world.stops, 1)
			helpers.assert_eq(#world.warmups, 0)
			helpers.assert_eq(world.engine.on_pause_change(false), true)
			helpers.assert_eq(world.stops, 1)
			helpers.assert_eq(world.warmups[1], "resume")
		end)
	end)
end)

helpers.describe("engine runtime: the ports the managed runtime drives the engine with", function()
	helpers.it("reports the engine's live state", function()
		with_engine({ enabled = false }, function(world)
			world.build_owner()
			helpers.assert_eq(world.owner_profiles, world.profiles)
			helpers.assert_eq(world.ports.backend_key, BACKEND)
			local state = world.ports.state()
			helpers.assert_eq(state.backend, "ollama")
			helpers.assert_eq(state.model, "m1")
			helpers.assert_eq(state.origin, "http://ollama")
			helpers.assert_eq(state.revision, world.engine.streaming_revision())
			helpers.assert_eq(state.enabled, false)
			helpers.assert_eq(state.paused, false)
			helpers.assert_eq(state.blocked, false)
			world.paused = true
			helpers.assert_eq(world.ports.state().paused, true)
			world.engine.stop_runtime()
			helpers.assert_eq(world.ports.state().app_epoch, state.app_epoch + 1)
			local owner = settled_owner()
			world.engine.acquire_configuration(owner)
			helpers.assert_eq(world.ports.state().blocked, true)
			helpers.assert_eq(world.ports.state().app_epoch, state.app_epoch + 2)
			world.engine.release_configuration(owner)
			helpers.assert_eq(world.ports.state().blocked, false)
			world.engine.shutdown_runtime()
			helpers.assert_eq(world.ports.state().blocked, true)
		end)
	end)

	helpers.it("a write, an enable and its compensation need the originating revision and app", function()
		with_engine({ enabled = false }, function(world)
			world.build_owner()
			local ports = world.ports
			local function now() local state = ports.state(); return state.revision, state.app_epoch end
			local function observed() return true end
			local revision, epoch = now()
			helpers.assert_eq(ports.admit_write(revision, epoch, false, observed), true)
			helpers.assert_eq(ports.admit_write(revision + 1, epoch, false, observed), false)
			helpers.assert_eq(ports.admit_write(revision, epoch + 1, false, observed), false)
			helpers.assert_eq(ports.admit_write(revision, epoch, true, observed), false)
			helpers.assert_eq(ports.admit_write(revision, epoch, false, nil), false)
			helpers.assert_eq(ports.admit_write(revision, epoch, false, function() return "yes" end), false)
			helpers.assert_eq(ports.publish_enabled(revision + 1, epoch), false)
			helpers.assert_eq(ports.publish_enabled(revision, epoch + 1), false)
			world.paused = true
			helpers.assert_eq(ports.admit_write(revision, epoch, false, observed), false)
			helpers.assert_eq(ports.publish_enabled(revision, epoch), false)
			world.paused = false
			helpers.assert_eq(world.engine.is_enabled(), false)
			helpers.assert_eq(#world.warmups, 0)
			helpers.assert_eq(ports.publish_enabled(revision, epoch), true)
			helpers.assert_eq(world.engine.is_enabled(), true)
			helpers.assert_eq(world.warmups[1], "local runtime")
			helpers.assert_eq(ports.publish_enabled(revision, epoch), false, "published once")
			helpers.assert_eq(ports.restore_disabled(revision + 1, epoch), false)
			helpers.assert_eq(ports.restore_disabled(revision, epoch + 1), false)
			world.paused = true
			helpers.assert_eq(ports.restore_disabled(revision, epoch), false)
			world.paused = false
			helpers.assert_eq(world.engine.is_enabled(), true)
			helpers.assert_eq(ports.restore_disabled(revision, epoch), true)
			helpers.assert_eq(world.engine.is_enabled(), false)
		end)
	end)

	helpers.it("a closed engine admits none of them, even at its live revision", function()
		for index, close in ipairs(CLOSINGS) do
			with_engine({ enabled = false }, function(world)
				world.build_owner()
				close(world)
				local state = world.ports.state()
				helpers.assert_eq(world.ports.admit_write(state.revision, state.app_epoch, false, function() return true end),
					false, "case " .. index)
				helpers.assert_eq(world.ports.publish_enabled(state.revision, state.app_epoch), false)
				helpers.assert_eq(world.ports.restore_disabled(state.revision, state.app_epoch), false)
				helpers.assert_eq(world.engine.is_enabled(), false)
			end)
		end
	end)
end)





-- ==============================================
-- ==============================================
-- =========== 2/ Switching the AI on ===========
-- ==============================================
-- ==============================================

helpers.describe("engine runtime: enabling", function()
	helpers.it("asks the admission owner only when nothing else holds the engine", function()
		with_engine(nil, function(world)
			helpers.assert_eq(world.engine.enable(), true, "already on")
			helpers.assert_eq(world.admissions, 0)
		end)
		with_engine({ enabled = false }, function(world)
			local function refresh() end
			helpers.assert_eq(world.engine.enable(refresh), false, "not dispatched")
			helpers.assert_eq(world.admissions, 1)
			helpers.assert_eq(world.context.changed, refresh)
			world.dispatched = true
			helpers.assert_eq(world.engine.enable(), true)
			world.admission_pending = true
			helpers.assert_eq(world.engine.enable(), false, "one probe at a time")
			helpers.assert_eq(world.admissions, 2)
			world.on_enable = function(context) context.commit("source"); return false end
			world.admission_pending = false
			helpers.assert_eq(world.engine.enable(), true, "enabled while the dialog was open")
		end)
		for index, close in ipairs(CLOSINGS) do
			with_engine({ enabled = false }, function(world)
				world.dispatched = true
				close(world)
				helpers.assert_eq(world.engine.enable(), false, "case " .. index)
				helpers.assert_eq(world.admissions, 0)
			end)
		end
	end)

	helpers.it("gives it a snapshot of the source it admits", function()
		with_engine({ enabled = false }, function(world)
			world.engine.enable()
			local snapshot = world.context.snapshot()
			helpers.assert_eq(snapshot.backend, "ollama")
			helpers.assert_eq(snapshot.model, "m1")
			helpers.assert_eq(snapshot.origin, "http://ollama")
			helpers.assert_eq(snapshot.enabled, false)
			helpers.assert_eq(snapshot.paused, false)
			helpers.assert_eq(snapshot.blocked, false)
			helpers.assert_eq(snapshot.source.status, "ok")
			local generation = snapshot.generation
			helpers.assert_eq(generation, world.preferences.generation() + world.engine.streaming_revision())
			world.preferences.set("llm.trigger.debounce_ms", 700)
			helpers.assert_eq(world.context.snapshot().generation, generation + 1)
			world.model = "m2"
			helpers.assert_eq(world.context.snapshot().blocked, true, "the profiles run another model")
			world.model = "m1"
			world.preferences.admit = function() return false end
			helpers.assert_eq(world.context.snapshot().blocked, true, "the preferences refuse writes")
			world.preferences.admit = function() return true end
			world.preferences.set(ENABLED, true)
			helpers.assert_eq(world.context.snapshot().blocked, true, "the file already says enabled")
		end)
		with_engine({ enabled = false, prefs = { [BACKEND] = "api" } }, function(world)
			world.engine.enable()
			world.model = "m2"
			helpers.assert_eq(world.context.snapshot().blocked, false, "the API does not depend on the local model")
		end)
		for index, close in ipairs(CLOSINGS) do
			with_engine({ enabled = false }, function(world)
				world.engine.enable()
				close(world)
				helpers.assert_eq(world.context.snapshot().blocked, true, "case " .. index)
			end)
		end
	end)

	helpers.it("commits through the profiles, then warms the model", function()
		with_engine({ enabled = false }, function(world)
			world.engine.enable()
			helpers.assert_eq(world.context.commit("source"), true)
			helpers.assert_eq(world.enabled_with.source, "source")
			helpers.assert_eq(world.engine.is_enabled(), true)
			helpers.assert_eq(table.concat(world.warmups, "|"), "enable")
			helpers.assert_eq(world.enabled_with.admit(), false, "the write's admission ends with it")
		end)
		with_engine({ enabled = false }, function(world)
			world.engine.enable()
			world.on_enable_write = function() world.admitted = world.enabled_with.admit() end
			world.enable_result = false
			helpers.assert_eq(world.context.commit("source"), false)
			helpers.assert_eq(world.admitted, true)
			helpers.assert_eq(world.engine.is_enabled(), false)
			helpers.assert_eq(#world.warmups, 0)
			helpers.assert_true(world.logged("error: Prediction engine enable was not persisted"))
		end)
		local interruptions = { CLOSINGS[1], CLOSINGS[2], function(world) world.engine.stop_runtime() end,
			function(world) world.engine.cancel() end }
		for index, interrupt in ipairs(interruptions) do
			with_engine({ enabled = false }, function(world)
				world.engine.enable()
				world.on_enable_write = function() interrupt(world); world.admitted = world.enabled_with.admit() end
				helpers.assert_eq(world.context.commit("source"), false, "case " .. index)
				helpers.assert_eq(world.admitted, false, "case " .. index)
				helpers.assert_eq(world.engine.is_enabled(), false)
			end)
		end
		for index, close in ipairs(CLOSINGS) do
			with_engine({ enabled = false }, function(world)
				world.engine.enable()
				close(world)
				helpers.assert_eq(world.context.commit("source"), false, "case " .. index)
				helpers.assert_nil(world.enabled_with, "nothing is written")
			end)
		end
		with_engine({ enabled = false }, function(world)
			world.engine.enable()
			world.profiles.enable = nil
			helpers.assert_eq(world.context.commit("source"), false)
		end)
	end)
end)

helpers.describe("engine runtime: a refused enable offers what answers", function()
	helpers.it("lists the discovered server with its model and address", function()
		with_engine({ enabled = false }, function(world)
			helpers.assert_nil(world.refuse())
			local show = world.shows[1]
			helpers.assert_eq(show.origin, "http://ollama")
			helpers.assert_eq(#show.replacements, 1, "a server without a verdict is not offered")
			helpers.assert_eq(show.replacements[1].label, "use LM Studio typed host(http://127.0.0.1:1234/v1) ")
			helpers.assert_eq(show.replacements[1].value.id, "lm")
			helpers.assert_eq(show.replacements[1].value.model, "typed")
			helpers.assert_eq(show.replacements[1].value.receipt, "lm-receipt")
			helpers.assert_nil(show.note)
			helpers.assert_eq(world.loopback_asked, "http://ollama")
			helpers.assert_eq(world.owners, 0, "a remote Ollama is never repaired here")
		end)
	end)

	helpers.it("offers nothing from a stale, moving or incomplete view", function()
		for name, value in pairs({ stale = true, sweeping = true, source_changed = true, no_receipt = true, view_changed = true,
			verdict = { status = "down", models = { "typed" }, base_url = "u" }, server_list = {} }) do
			with_engine({ enabled = false }, function(world)
				world[name] = value
				world.refuse()
				helpers.assert_eq(#world.shows[1].replacements, 0, name)
			end)
		end
		for _, verdict in ipairs({ { status = "up", base_url = "u" }, { status = "up", models = {}, base_url = "u" } }) do
			with_engine({ enabled = false }, function(world)
				world.verdict = verdict
				world.refuse()
				helpers.assert_eq(#world.shows[1].replacements, 0)
			end)
		end
		with_engine({ enabled = false }, function(world)
			world.loopback = true
			world.refuse(nil, true)
			helpers.assert_eq(#world.shows[1].replacements, 0, "only a cleanup is left")
			helpers.assert_eq(world.owners, 0)
		end)
	end)

	helpers.it("offers to start an installed Ollama or to download a missing one", function()
		local cases = {
			{ status = "installed", label = "<ollama.runtime_start>" },
			{ status = "missing", label = "<ollama.offer_download>", note = "<ollama.offer_body>" },
			{ status = "broken" },
		}
		for _, case in ipairs(cases) do
			with_engine({ enabled = false }, function(world)
				world.stale, world.loopback, world.resolved = true, true, { status = case.status }
				world.refuse()
				local show = world.shows[1]
				helpers.assert_eq(#show.replacements, case.label and 1 or 0, case.status)
				if case.label then helpers.assert_eq(show.replacements[1].label, case.label) end
				helpers.assert_eq(show.note, case.note)
			end)
		end
		with_engine({ enabled = false }, function(world)
			world.loopback, world.resolved = true, { status = "installed" }
			world.refuse()
			helpers.assert_eq(#world.shows[1].replacements, 2, "after the discovered server")
			helpers.assert_eq(world.shows[1].replacements[2].label, "<ollama.runtime_start>")
			world.source_changed = true
			world.refuse()
			helpers.assert_eq(world.owners, 1, "a changed source resolves nothing")
			helpers.assert_eq(#world.shows[2].replacements, 0)
		end)
		for index, resolve in ipairs({ function(world) world.source_changed = true end, function() error("no tool") end,
			function(world) world.resolved = "text" end }) do
			with_engine({ enabled = false }, function(world)
				world.stale, world.loopback, world.resolved = true, true, { status = "installed" }
				world.on_resolve = function() resolve(world) end
				world.refuse()
				helpers.assert_eq(#world.shows[1].replacements, 0, "case " .. index)
			end)
		end
	end)

	helpers.it("a runtime that cannot be built is told in the dialog", function()
		for index, build in ipairs({ function() error("no namespace") end, function() return nil, "no namespace" end }) do
			with_engine({ enabled = false }, function(world)
				world.stale, world.loopback, world.on_new = true, true, build
				world.refuse()
				helpers.assert_eq(#world.shows[1].replacements, 0)
				helpers.assert_eq(world.shows[1].note, "<ollama.runtime_repair_failed>", "case " .. index)
				helpers.assert_true(world.logged("error: Local Ollama runtime construction refused", "no namespace"))
				world.on_new = nil
				world.refuse()
				helpers.assert_eq(world.owners, 2, "and is tried again")
				world.refuse()
				helpers.assert_eq(world.owners, 2, "then kept")
			end)
		end
		for index, close in ipairs(CLOSINGS) do
			with_engine({ enabled = false }, function(world)
				world.stale, world.loopback, world.resolved = true, true, { status = "installed" }
				world.on_new = function()
					world.on_new = nil
					close(world)
					return { controller = world.controller, resolve = function() return world.resolved end }
				end
				world.refuse()
				helpers.assert_eq(#world.shows[1].replacements, 0, "case " .. index)
				helpers.assert_eq(world.logged("construction refused"), false)
				helpers.assert_eq(world.engine.runtime_pending(), false, "the late owner is not adopted")
			end)
		end
	end)

	helpers.it("passes a retry on, and survives a dialog that fails", function()
		with_engine({ enabled = false }, function(world)
			world.on_show = function() return true, true end
			helpers.assert_eq(world.refuse(), "retry")
			world.on_show = function() return true, "yes" end
			helpers.assert_nil(world.refuse())
			world.on_show = function() error("no dialog host") end
			helpers.assert_nil(world.refuse())
			helpers.assert_true(world.logged("error: The local AI refusal dialog failed", "no dialog host"))
		end)
	end)

	helpers.it("the dialog's own focus reset keeps the admission, once and only once", function()
		with_engine({ enabled = false }, function(world)
			world.dispatched = true
			local steps = {}
			world.on_show = function(_, observer)
				steps[1] = observer("before", { ok = true })
				local before = world.context.snapshot().generation
				world.engine.cancel()
				steps[2] = world.context.snapshot().generation - before
				world.engine.cancel()
				steps[3] = world.context.snapshot().generation - before
				steps[4] = observer("after", { ok = true })
				world.engine.cancel()
				steps[5] = world.context.snapshot().generation - before
				steps[6] = observer("other")
				return true
			end
			world.refuse()
			helpers.assert_eq(steps[1], true)
			helpers.assert_eq(steps[2], 0, "the bracketed reset is not a cancellation")
			helpers.assert_eq(steps[3], 1, "a second one is")
			helpers.assert_eq(steps[4], true)
			helpers.assert_eq(steps[5], 2, "nor is one after the dialog")
			helpers.assert_eq(steps[6], true)
		end)
		with_engine({ enabled = false }, function(world)
			local verdicts = {}
			world.on_show = function(_, observer)
				verdicts[1] = observer("before", nil)
				verdicts[2] = observer("before", { ok = false })
				local before = world.context.snapshot().generation
				world.engine.cancel()
				verdicts[3] = world.context.snapshot().generation - before
				observer("before", { ok = true })
				verdicts[4] = observer("after", { ok = false })
				verdicts[5] = observer("after", nil)
				observer("before", { ok = true })
				verdicts[6] = observer("refused", { ok = true })
				before = world.context.snapshot().generation
				world.engine.cancel()
				verdicts[7] = world.context.snapshot().generation - before
				world.source_changed = true
				verdicts[8] = observer("before", { ok = true })
				verdicts[9] = observer("after", { ok = true })
				return true
			end
			world.refuse()
			for index, expected in ipairs({ false, false, 1, false, false, false, 1, false, false }) do
				helpers.assert_eq(verdicts[index], expected, "step " .. index)
			end
		end)
		with_engine({ enabled = false }, function(world)
			world.on_show = function(_, observer)
				observer("before", { ok = true })
				world.source_changed = true
				local before = world.context.snapshot().generation
				world.engine.cancel()
				world.moved = world.context.snapshot().generation - before
				return true
			end
			world.refuse()
			helpers.assert_eq(world.moved, 1, "a changed source has nothing to keep")
			world.source_changed = false
			world.on_show = function(_, observer) observer("before", { ok = true }); return true end
			world.refuse()
			local before = world.context.snapshot().generation
			world.engine.cancel()
			helpers.assert_eq(world.context.snapshot().generation - before, 1, "a closed dialog keeps nothing")
		end)
	end)
end)

helpers.describe("engine runtime: the repair chosen in the dialog", function()
	helpers.it("starts the managed runtime and refreshes the menu when it runs", function()
		with_engine({ enabled = false }, function(world)
			local changes = 0
			helpers.assert_nil(world.start_repair(function() changes = changes + 1 end))
			helpers.assert_eq(#world.starts, 1)
			local start = world.starts[1]
			helpers.assert_eq(start.self, world.controller)
			helpers.assert_eq(start.handle, world.handle)
			helpers.assert_eq(start.action, "start")
			helpers.assert_eq(start.explicit, true)
			helpers.assert_eq(world.admission_cancels, 1, "the refused probe is retired first")
			start.on_done("text")
			start.on_done({ ok = false })
			helpers.assert_eq(changes, 0)
			start.on_done({ ok = true })
			helpers.assert_eq(changes, 1)
			world.request.observer({ ok = true })
			helpers.assert_eq(world.repairs[1].ok, true)
			helpers.assert_eq(#world.sent, 0, "a success needs no notice")
			helpers.assert_eq(changes, 1)
			world.start_repair()
			world.starts[2].on_done({ ok = true })
		end)
		with_engine({ enabled = false }, function(world)
			world.loopback, world.stale, world.resolved = true, true, { status = "missing" }
			world.on_show = function(replacements) return true, false, replacements[1].value end
			world.refuse()
			helpers.assert_eq(world.starts[1].action, "download")
		end)
	end)

	helpers.it("a failure is told once, with its class, and the menu is redrawn", function()
		with_engine({ enabled = false }, function(world)
			local changes = 0
			world.start_repair(function() changes = changes + 1 end)
			local result = { ok = false, error = "disk_full", install_failure = "disk" }
			world.request.observer(result)
			helpers.assert_eq(world.noticed, result)
			helpers.assert_eq(changes, 1)
			helpers.assert_eq(#world.sent, 1)
			helpers.assert_eq(world.sent[1].text, "<ollama.failed>")
			helpers.assert_eq(world.sent[1].title, "<ollama.fail_title>")
			helpers.assert_eq(world.sent[1].level, "error")
			helpers.assert_true(world.logged("error: Local Ollama repair refused", "disk_full", "install class disk: disk"))
			helpers.assert_eq(world.diagnosed, world.handle)
			helpers.assert_eq(world.logged("after its source changed"), false)
			helpers.assert_eq(world.logged("was not delivered"), false)
			world.diagnostic, world.sent_result, world.notice_level = false, false, "info"
			world.request.observer(result)
			helpers.assert_true(world.logged("info: Local Ollama repair refused"))
			helpers.assert_true(world.logged("after its source changed"))
			helpers.assert_true(world.logged("warn: The local Ollama failure notice was not delivered."))
			for _, quiet in ipairs({ { ok = false, error = "runtime_cancelled" }, "text", { ok = nil } }) do
				world.request.observer(quiet)
			end
			helpers.assert_eq(#world.sent, 2, "a cancelled repair is no failure")
			helpers.assert_eq(#world.repairs, 5)
		end)
	end)

	helpers.it("a repair that lost its owner tells the failure but redraws nothing", function()
		local losses = {
			function(world) world.engine.stop_runtime() end, CLOSINGS[2],
			function(world) world.request.settled = false; world.engine.stop_runtime() end,
			CLOSINGS[1],
		}
		for index, lose in ipairs(losses) do
			with_engine({ enabled = false }, function(world)
				local changes = 0
				world.start_repair(function() changes = changes + 1 end)
				lose(world)
				world.starts[1].on_done({ ok = true })
				world.request.observer({ ok = false, error = "disk_full" })
				helpers.assert_eq(changes, 0, "case " .. index)
				helpers.assert_eq(#world.sent, 1)
			end)
		end
	end)

	helpers.it("a repair that ended without a menu to redraw raises nothing", function()
		with_engine({ enabled = false }, function(world)
			world.start_repair()
			world.starts[1].on_done({ ok = true })
			world.request.observer({ ok = false, error = "disk_full" })
			helpers.assert_eq(#world.sent, 1)
		end)
	end)

	helpers.it("starts nothing when the choice outlived its source or its probe", function()
		local cases = {
			function(world) world.admission_cancel = false end,
			function(world) world.handle = nil end,
			function(world) world.on_admission_cancel = function() world.source_changed = true end end,
			function(world) world.on_handle = function() world.source_changed = true end end,
		}
		for index, change in ipairs(cases) do
			with_engine({ enabled = false }, function(world)
				change(world)
				helpers.assert_nil(world.start_repair())
				helpers.assert_eq(#world.starts, 0, "case " .. index)
				world.source_changed = false
				helpers.assert_eq(world.engine.runtime_pending(), false, "nothing is owned")
			end)
		end
		with_engine({ enabled = false }, function(world)
			world.loopback, world.stale, world.resolved = true, true, { status = "installed" }
			world.on_show = function(replacements) world.source_changed = true; return true, false, replacements[1].value end
			world.refuse()
			helpers.assert_eq(#world.starts + world.admission_cancels, 0)
		end)
	end)

	helpers.it("the request it starts must settle before anything else runs", function()
		with_engine({ enabled = false }, function(world)
			world.request.settled, world.request.retired = false, false
			world.start_repair()
			helpers.assert_eq(world.engine.runtime_pending(), true)
			helpers.assert_eq(world.engine.enable(), false)
			for _, name in ipairs({ "disable", "stop_runtime", "cancel" }) do
				helpers.assert_eq(world.engine[name](), false, name)
			end
			helpers.assert_eq(world.engine.set_model("m2"), false)
			helpers.assert_eq(world.engine.set_backend("api"), false)
			helpers.assert_eq(world.engine.set_backend("ollama"), false)
			helpers.assert_eq(world.request.cancelled, 6)
			helpers.assert_nil(world.set)
			helpers.assert_eq(world.engine.get_backend(), "ollama")
			world.request.retired = true
			helpers.assert_eq(world.engine.stop_runtime(), false, "retired but not settled")
			helpers.assert_eq(world.engine.runtime_pending(), true)
			world.request.settled = true
			helpers.assert_eq(world.engine.runtime_pending(), false)
			helpers.assert_eq(world.engine.stop_runtime(), true)
			local cancelled = world.request.cancelled
			helpers.assert_eq(world.engine.stop_runtime(), true)
			helpers.assert_eq(world.request.cancelled, cancelled, "a retired request is forgotten")
		end)
		for index, broken in ipairs({ function() error("gone") end, function() return "yes" end }) do
			with_engine({ enabled = false }, function(world)
				world.start_repair()
				world.request.is_settled = nil
				helpers.assert_eq(world.engine.runtime_pending(), false, "the captured method is kept")
			end)
			with_engine({ enabled = false }, function(world)
				world.request.is_settled = broken
				world.start_repair()
				helpers.assert_eq(world.engine.runtime_pending(), true, "case " .. index)
				helpers.assert_eq(world.engine.stop_runtime(), false)
			end)
			with_engine({ enabled = false }, function(world)
				world.request.cancel = broken
				world.start_repair()
				helpers.assert_eq(world.engine.stop_runtime(), false, "case " .. index)
			end)
		end
	end)

	helpers.it("a constructor that fails or answers without its methods stays owned", function()
		local function incomplete(missing)
			return function(world)
				local request = { cancel = world.request.cancel, is_settled = world.request.is_settled,
					on_result = world.request.on_result, settled = true, retired = true, cancelled = 0 }
				request[missing] = nil
				return request
			end
		end
		for index, start in ipairs({ function() error("half built") end, function() return nil end, function() return "x" end,
			incomplete("cancel"), incomplete("is_settled"), incomplete("on_result") }) do
			with_engine({ enabled = false }, function(world)
				world.on_start = function() return start(world) end
				helpers.assert_nil(world.start_repair())
				helpers.assert_true(world.logged("error: Local Ollama repair construction is unknown"), "case " .. index)
				helpers.assert_eq(world.engine.runtime_pending(), true)
				helpers.assert_eq(world.engine.stop_runtime(), false)
			end)
		end
	end)

	helpers.it("a stop received while it is being built cancels it as soon as it exists", function()
		with_engine({ enabled = false }, function(world)
			world.on_start = function()
				helpers.assert_eq(world.engine.runtime_pending(), true)
				helpers.assert_eq(world.engine.stop_runtime(), false, "an unfinished construction cannot acknowledge")
				return world.request
			end
			world.start_repair()
			helpers.assert_eq(world.request.cancelled, 1)
		end)
		with_engine({ enabled = false }, function(world)
			world.start_repair()
			helpers.assert_eq(world.request.cancelled, 0)
		end)
		with_engine({ enabled = false }, function(world)
			world.on_start = function()
				world.engine.acquire_configuration(settled_owner())
				return world.request
			end
			world.start_repair()
			helpers.assert_eq(world.request.cancelled, 1, "the app epoch moved")
		end)
	end)
end)

helpers.describe("engine runtime: the replacement server chosen in the dialog", function()
	--- Chooses the discovered server in the refusal dialog.
	local function choose(world, on_changed)
		world.on_show = function(replacements) return true, false, replacements[1].value end
		return world.refuse(on_changed)
	end

	helpers.it("saves it, selects the API backend and enables the AI", function()
		with_engine({ enabled = false }, function(world)
			local changes, contexts = 0, 0
			world.on_enable = function(context)
				contexts = contexts + 1
				return contexts > 1 and context.commit("source")
			end
			helpers.assert_nil(choose(world, function() changes = changes + 1 end))
			helpers.assert_eq(world.applied.receipt, "lm-receipt")
			helpers.assert_eq(world.applied.model, "typed")
			helpers.assert_eq(world.applied.current, true)
			helpers.assert_eq(world.engine.get_backend(), "api")
			helpers.assert_eq(world.engine.is_enabled(), true)
			helpers.assert_eq(changes, 1)
			helpers.assert_eq(world.logged("AI enable was refused"), false)
			helpers.assert_eq(world.logged("backend selection was refused"), false)
		end)
		with_engine({ enabled = false }, function(world)
			choose(world)
			helpers.assert_eq(world.engine.get_backend(), "api")
			helpers.assert_true(world.logged("warn: The replacement backend was selected; AI enable was refused."))
		end)
	end)

	helpers.it("saves nothing from a view that changed, and selects nothing it could not save", function()
		with_engine({ enabled = false }, function(world)
			world.on_show = function(replacements) world.stale = true; return true, false, replacements[1].value end
			world.refuse()
			helpers.assert_nil(world.applied)
		end)
		for index, result in ipairs({ false, { saved = false, entry = { id = "x" } }, { saved = true } }) do
			with_engine({ enabled = false }, function(world)
				world.apply_result = result
				local changes = 0
				helpers.assert_nil(choose(world, function() changes = changes + 1 end))
				helpers.assert_eq(world.engine.get_backend(), "ollama", "case " .. index)
				helpers.assert_eq(changes, 0)
				helpers.assert_eq(world.logged("replacement"), false)
			end)
		end
	end)

	helpers.it("a source that changed while it was saved keeps the backend", function()
		local changes = {
			paused = function(world) world.paused = true end,
			closed = CLOSINGS[2], reconfigured = CLOSINGS[1],
			cancelled = function(world) world.engine.cancel() end,
			rewritten = function(world) world.preferences.set("llm.trigger.debounce_ms", 900) end,
			model = function(world)
				local many = world.preferences.get_many
				world.preferences.get_many = function(paths)
					local values, source = many(paths)
					values[MODEL] = "m2"
					return values, source
				end
			end,
			enabled = function(world)
				local many = world.preferences.get_many
				world.preferences.get_many = function(paths)
					local values, source = many(paths)
					values[ENABLED] = true
					return values, source
				end
			end,
			backend = function(world)
				local many = world.preferences.get_many
				world.preferences.get_many = function(paths)
					local values, source = many(paths)
					values[BACKEND] = "api"
					return values, source
				end
			end,
			status = function(world)
				local many = world.preferences.get_many
				world.preferences.get_many = function(paths)
					local values, source = many(paths)
					return values, { status = "absent", content = source.content }
				end
			end,
			content = function(world)
				local many = world.preferences.get_many
				world.preferences.get_many = function(paths)
					local values, source = many(paths)
					return values, { status = source.status, content = "other" }
				end
			end,
			entries = function(world) world.entry_current = false end,
		}
		for name, change in pairs(changes) do
			with_engine({ enabled = false }, function(world)
				world.on_apply = function() change(world) end
				local redraws = 0
				choose(world, function() redraws = redraws + 1 end)
				helpers.assert_eq(world.engine.get_backend(), "ollama", name)
				helpers.assert_true(world.logged("warn: The replacement server was saved; its backend selection was refused."), name)
				helpers.assert_eq(redraws, 1, "the saved server is shown")
				helpers.assert_eq(world.engine.is_enabled(), false)
			end)
		end
		for name, entry in pairs({ none = false, other = { id = "other", model = "typed" }, model = { id = "local-entry", model = "x" } }) do
			with_engine({ enabled = false }, function(world)
				world.apply_result = { saved = true, entry = { id = "local-entry" } }
				world.entry_source, world.entry = "entries", entry or nil
				choose(world)
				helpers.assert_eq(world.engine.get_backend(), "ollama", name)
			end)
		end
		with_engine({ enabled = false }, function(world)
			world.apply_result = { saved = true, entry = { id = "local-entry" } }
			world.entry = { id = "local-entry", model = "typed" }
			choose(world)
			helpers.assert_eq(world.engine.get_backend(), "ollama", "an entries file that could not be read")
		end)
	end)
end)

helpers.describe("engine runtime: switching the AI off", function()
	helpers.it("persists, cancels the work and stops what the app started", function()
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			local sent = #world.chats
			local revision = world.engine.streaming_revision()
			world.shutdowns, world.delete_cancels = 0, 0
			helpers.assert_eq(world.engine.disable(), true)
			helpers.assert_eq(world.engine.is_enabled(), false)
			helpers.assert_eq(world.disabled, 1)
			helpers.assert_eq(world.cancels.ollama, sent)
			helpers.assert_eq(world.resets, 1)
			helpers.assert_eq(world.shutdowns, 1)
			helpers.assert_eq(world.delete_cancels, 1)
			helpers.assert_true(world.engine.streaming_revision() > revision)
			helpers.assert_eq(world.logged("AI switched off but"), false)
			local reasons = {}
			world.engine.stop_live = function(reason, notice) reasons[#reasons + 1] = reason .. ":" .. tostring(notice) end
			world.engine.disable()
			helpers.assert_eq(reasons[1], "AI switched off:false")
		end)
	end)

	helpers.it("a stop that is refused is an error, not a refusal", function()
		for name, text in pairs({ warmup_stop = "Ollama service", transfers = "model download", delete_cancel = "model deletion" }) do
			with_engine(nil, function(world)
				world[name] = false
				helpers.assert_eq(world.engine.disable(), true, name)
				helpers.assert_true(world.logged("error: AI switched off but the", text), name)
				for other, unexpected in pairs({ warmup_stop = "Ollama service", transfers = "model download",
					delete_cancel = "model deletion" }) do
					if other ~= name then helpers.assert_eq(world.logged("AI switched off but", unexpected), false) end
				end
			end)
		end
	end)

	helpers.it("keeps the current state when it cannot be written or a probe cannot be retired", function()
		with_engine(nil, function(world)
			world.disable_result = false
			helpers.assert_eq(world.engine.disable(), false)
			helpers.assert_eq(world.engine.is_enabled(), true)
			helpers.assert_true(world.logged("error: Prediction engine disable was not persisted"))
			world.profiles.disable = nil
			helpers.assert_eq(world.engine.disable(), false)
			helpers.assert_eq(world.engine.is_enabled(), true)
		end)
		with_engine({ enabled = false }, function(world)
			world.engine.enable()
			world.admission_cancel = false
			helpers.assert_eq(world.engine.disable(), false)
			helpers.assert_nil(world.disabled, "nothing is written")
			world.admission_cancel = true
			helpers.assert_eq(world.engine.disable(), true)
		end)
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				close(world)
				helpers.assert_eq(world.engine.disable(), false, "case " .. index)
				helpers.assert_nil(world.disabled)
			end)
		end
	end)

	helpers.it("the toggle switches off what is on or being switched on", function()
		with_engine({ enabled = false }, function(world)
			local function refresh() end
			world.dispatched = true
			helpers.assert_eq(world.engine.toggle(refresh), true)
			helpers.assert_eq(world.context.changed, refresh)
			helpers.assert_nil(world.disabled)
			world.admission_pending = true
			helpers.assert_eq(world.engine.toggle(), true)
			helpers.assert_eq(world.disabled, 1)
			world.admission_pending = false
			world.engine.toggle()
			helpers.assert_eq(world.disabled, 1)
			world.context.commit("source")
			helpers.assert_eq(world.engine.toggle(), true)
			helpers.assert_eq(world.disabled, 2)
		end)
	end)
end)





-- ================================================
-- ================================================
-- ============= 3/ Backend and model =============
-- ================================================
-- ================================================

helpers.describe("engine runtime: the selected backend", function()
	helpers.it("reads the stored one, and the shipped one in place of an unknown value", function()
		with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
			helpers.assert_eq(world.engine.get_backend(), "api")
			helpers.assert_eq(#world.outdated, 0)
			local shipped = require("menu.engine.manifest_reader").default_for(BACKEND)
			world.preferences.get = function() return "retired" end
			helpers.assert_eq(world.engine.get_backend(), shipped)
			helpers.assert_eq(world.outdated[1].key, BACKEND)
			helpers.assert_eq(world.outdated[1].reason, "refused")
			helpers.assert_eq(world.outdated[1].logger, true)
			world.preferences.get = function() return nil end
			helpers.assert_eq(world.engine.get_backend(), shipped)
			helpers.assert_eq(#world.outdated, 1, "an absent value is not outdated")
			helpers.assert_eq(world.engine.is_backend("api"), true)
			helpers.assert_eq(world.engine.is_backend("ollama"), true)
			helpers.assert_eq(world.engine.is_backend("mlx"), false)
		end)
	end)

	helpers.it("a shipped default this build does not run is an error", function()
		with_engine(nil, function(world)
			local Manifest = require("menu.engine.manifest_reader")
			local original = Manifest.default_for
			world.preferences.get = function() return nil end
			Manifest.default_for = function() return "mlx" end
			local ok, err = pcall(world.engine.get_backend)
			Manifest.default_for = original
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), ": the manifest default prediction backend is not one this build runs")
		end)
	end)

	helpers.it("selecting one persists it, moves the revision and warms its model", function()
		with_engine(nil, function(world)
			local revision = world.engine.streaming_revision()
			world.engine.translate_selection("de")
			local before = #world.chats
			helpers.assert_eq(world.engine.set_backend("api"), true)
			helpers.assert_eq(world.engine.get_backend(), "api")
			helpers.assert_eq(world.engine.streaming_revision(), revision + 1)
			helpers.assert_eq(world.warmups[1], "backend selected")
			helpers.assert_eq(world.cancels.ollama, before, "the request in flight is withdrawn")
			helpers.assert_eq(world.engine.set_backend("mlx"), false)
			helpers.assert_eq(world.engine.get_backend(), "api")
			helpers.assert_eq(world.engine.streaming_revision(), revision + 1)
		end)
	end)

	helpers.it("leaving Ollama stops the app's service, staying on it does not", function()
		with_engine({ enabled = false }, function(world)
			world.build_owner()
			helpers.assert_eq(world.engine.set_backend("ollama"), true)
			helpers.assert_eq(world.stops, 0)
			world.stop_result = false
			helpers.assert_eq(world.engine.set_backend("api"), false)
			helpers.assert_eq(world.stops, 1)
			helpers.assert_eq(world.engine.get_backend(), "ollama")
			world.stop_result = true
			world.admission_cancel = false
			helpers.assert_eq(world.engine.set_backend("api"), false, "a probe that cannot be retired")
			world.admission_cancel = true
			helpers.assert_eq(world.engine.set_backend("api"), true)
		end)
	end)

	helpers.it("asks its caller before and after the revision moves", function()
		with_engine(nil, function(world)
			local phases = {}
			local revision = world.engine.streaming_revision()
			helpers.assert_eq(world.engine.set_backend("api", function(phase)
				phases[#phases + 1] = phase .. (world.engine.streaming_revision() - revision)
				return true
			end), true)
			helpers.assert_eq(table.concat(phases, "|"), "before0|after1")
			helpers.assert_eq(world.engine.set_backend("ollama", "x"), false)
			for _, refused in ipairs({ "before", "after" }) do
				helpers.assert_eq(world.engine.set_backend("ollama", function(phase) return phase ~= refused end), false)
				helpers.assert_eq(world.engine.set_backend("ollama", function(phase)
					if phase == refused then error("changed") end
					return true
				end), false)
				helpers.assert_eq(world.engine.set_backend("ollama", function(phase) return phase ~= refused or "yes" end), false)
			end
			helpers.assert_eq(world.engine.get_backend(), "api")
		end)
	end)

	helpers.it("a change during either question or the write refuses the selection", function()
		local interruptions = { CLOSINGS[1], CLOSINGS[2], function(world) world.engine.cancel() end,
			function(world) world.engine.stop_runtime() end }
		for index, interrupt in ipairs(interruptions) do
			for _, moment in ipairs({ "before", "after" }) do
				with_engine(nil, function(world)
					local revision
					local answer = world.engine.set_backend("api", function(phase)
						if phase == moment then interrupt(world); revision = world.engine.streaming_revision() end
						return true
					end)
					helpers.assert_eq(answer, false, moment .. index)
					helpers.assert_eq(world.engine.get_backend(), "ollama")
					helpers.assert_eq(world.engine.streaming_revision(), revision, "nothing follows the change")
					helpers.assert_eq(#world.warmups, 0)
				end)
			end
			with_engine(nil, function(world)
				local write = world.preferences.set_many
				world.preferences.set_many = function(values, source, current)
					world.admitted_before = current()
					interrupt(world)
					world.admitted_after = current()
					return write(values, source)
				end
				helpers.assert_eq(world.engine.set_backend("api"), false, "write " .. index)
				helpers.assert_eq(world.admitted_before, true)
				helpers.assert_eq(world.admitted_after, false, "write " .. index)
				helpers.assert_eq(#world.warmups, 0)
			end)
		end
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				close(world)
				local asked = 0
				helpers.assert_eq(world.engine.set_backend("api", function() asked = asked + 1; return true end), false)
				helpers.assert_eq(asked, 0, "case " .. index)
				helpers.assert_eq(world.engine.can_configure_local_servers(), false)
			end)
		end
		with_engine(nil, function(world)
			world.preferences.set_many = function() return false end
			helpers.assert_eq(world.engine.set_backend("api"), false)
			helpers.assert_eq(#world.warmups, 0)
			helpers.assert_eq(world.engine.can_configure_local_servers(), true)
		end)
	end)
end)

helpers.describe("engine runtime: where a prediction is sent", function()
	helpers.it("the API backend sends to the active entry and its model, or its provider's", function()
		with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
			world.entry = { id = "e1", provider = "acme", model = "own" }
			local module, entry, model = world.engine.resolve_backend()
			helpers.assert_eq(module, world.remote)
			helpers.assert_eq(entry, world.entry)
			helpers.assert_eq(model, "own")
			helpers.assert_eq(world.served.id, "acme")
			helpers.assert_eq(world.served.use, "chat")
			world.entry.model, world.default_model = "", "shipped"
			helpers.assert_eq(world.engine.get_prediction_model(), "shipped")
			world.default_model = ""
			local logs = #world.logs
			helpers.assert_nil(world.engine.get_prediction_model())
			helpers.assert_eq(#world.logs, logs, "the menu's question logs nothing")
			helpers.assert_nil(world.engine.resolve_backend())
			helpers.assert_true(world.logged("warn: predict(): API entry 'e1' names no model."))
			world.default_model = nil
			helpers.assert_nil(world.engine.get_prediction_model())
			world.provider = false
			helpers.assert_nil(world.engine.get_prediction_model(), "an unknown provider has no default")
			world.entry.model = "own"
			helpers.assert_eq(world.engine.get_prediction_model(), "own")
			world.provider, world.serves = nil, false
			helpers.assert_nil(world.engine.resolve_backend())
			helpers.assert_true(world.logged("warn: predict(): API entry 'e1' is no chat model"))
			world.entry = nil
			helpers.assert_nil(world.engine.resolve_backend())
			helpers.assert_true(world.logged("warn: predict(): the API backend is selected but no API entry is"))
		end)
		for _, name in ipairs({ "ai.engine.settings.api_entries" }) do
			with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
				package.loaded[name] = nil
				package.preload[name] = function() error("missing") end
				local ok, module = pcall(world.engine.resolve_backend)
				package.preload[name] = nil
				helpers.assert_eq(ok, true)
				helpers.assert_nil(module)
			end)
		end
	end)

	helpers.it("Ollama's request goes to the profile's address with a runtime receipt", function()
		with_engine(nil, function(world)
			local module, origin, model, receipt = world.engine.resolve_backend()
			helpers.assert_eq(module, world.ollama)
			helpers.assert_eq(origin, "http://ollama")
			helpers.assert_eq(model, "m1")
			helpers.assert_eq(world.engine.runtime_response_current(receipt, origin), true)
			world.base_url = nil
			local _, fallback = world.engine.resolve_backend()
			helpers.assert_eq(fallback, require("ai.engine.bridge").resolve_base_url() or "")
			world.model = nil
			helpers.assert_nil(world.engine.resolve_backend())
			helpers.assert_true(world.logged("warn: predict(): No model selected"))
			world.model = "m1"
			world.profiles.get_base_url = function() world.engine.stop_runtime(); return "http://ollama" end
			helpers.assert_nil(world.engine.resolve_backend())
			helpers.assert_true(world.logged("warn: predict(): originating managed runtime changed."))
		end)
		with_engine(nil, function(world)
			package.loaded["ai.engine.api.api_ollama"] = nil
			package.preload["ai.engine.api.api_ollama"] = function() error("missing") end
			local ok, module = pcall(world.engine.resolve_backend)
			local operation = world.engine.warmup_request({}, function() end)
			package.preload["ai.engine.api.api_ollama"] = nil
			helpers.assert_eq(ok, true)
			helpers.assert_nil(module)
			helpers.assert_nil(operation)
			helpers.assert_true(world.logged("warn: predict(): Ollama API not available."))
		end)
	end)

	helpers.it("a warmup loads the selected local model only while it could answer", function()
		with_engine(nil, function(world)
			local target = world.engine.warmup_target()
			helpers.assert_eq(target.origin, "http://ollama")
			helpers.assert_eq(target.model, "m1")
			helpers.assert_eq(world.engine.runtime_response_current(target.receipt, target.origin), true)
			local function on_done() end
			helpers.assert_eq(world.engine.warmup_request(target, on_done), "operation")
			helpers.assert_eq(world.warmed.origin, "http://ollama")
			helpers.assert_eq(world.warmed.model, "m1")
			helpers.assert_eq(world.warmed.receipt, target.receipt)
			helpers.assert_eq(world.warmed.on_done, on_done)
			for _, model in ipairs({ "", 7 }) do
				world.model = model
				helpers.assert_nil(world.engine.warmup_target())
			end
			world.model = "m1"
			for _, origin in ipairs({ "", 7 }) do
				world.base_url = origin
				helpers.assert_nil(world.engine.warmup_target())
			end
			world.base_url, world.paused = "http://ollama", true
			helpers.assert_nil(world.engine.warmup_target())
			world.paused = false
			world.engine.set_backend("api")
			world.entry = { id = "e", provider = "acme", model = "own" }
			helpers.assert_nil(world.engine.warmup_target())
			world.engine.set_backend("ollama")
			helpers.assert_not_nil(world.engine.warmup_target())
			world.engine.disable()
			helpers.assert_nil(world.engine.warmup_target())
			helpers.assert_eq(world.engine.health_status(), "warming")
		end)
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				close(world)
				helpers.assert_nil(world.engine.warmup_target(), "case " .. index)
			end)
		end
	end)
end)

helpers.describe("engine runtime: the local models", function()
	helpers.it("reads the profiles, and nothing from profiles without the reader", function()
		with_engine(nil, function(world)
			helpers.assert_eq(#world.engine.get_models(), 2)
			helpers.assert_eq(#world.engine.get_cached_models(), 1)
			local models, known, identity = world.engine.get_cached_models_status()
			helpers.assert_eq(#models, 1)
			helpers.assert_eq(known, true)
			helpers.assert_eq(identity, "identity")
			helpers.assert_eq(world.engine.get_current_model(), "m1")
			helpers.assert_eq(world.engine.get_base_url(), "http://ollama")
			helpers.assert_eq(world.engine.refresh_models(), "refreshed")
			for _, name in ipairs({ "get_models", "get_cached_models", "get_cached_models_status", "get_current_model",
				"get_base_url", "refresh_models" }) do
				world.profiles[name] = nil
			end
			helpers.assert_eq(#world.engine.get_models(), 0)
			helpers.assert_eq(#world.engine.get_cached_models(), 0)
			models, known = world.engine.get_cached_models_status()
			helpers.assert_eq(#models, 0)
			helpers.assert_eq(known, false)
			helpers.assert_nil(world.engine.get_current_model())
			helpers.assert_nil(world.engine.get_base_url())
			helpers.assert_nil(world.engine.refresh_models())
		end)
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				close(world)
				helpers.assert_eq(world.engine.refresh_models(), false, "case " .. index)
				helpers.assert_eq(world.engine.set_model("m2"), false)
				helpers.assert_eq(world.engine.download_model("m2", "M2"), false)
				helpers.assert_eq(world.engine.delete_model("m2", function() end), false)
				helpers.assert_nil(world.set)
				helpers.assert_eq(#world.downloads + #world.deletes, 0)
			end)
		end
	end)

	helpers.it("selecting a model writes it with its source, then warms it", function()
		with_engine(nil, function(world)
			local revision = world.engine.streaming_revision()
			world.engine.translate_selection("de")
			local sent = #world.chats
			helpers.assert_eq(world.engine.set_model("m2"), true)
			helpers.assert_eq(world.set.name, "m2")
			helpers.assert_eq(world.set.source.status, "ok")
			helpers.assert_eq(world.set.current, true)
			helpers.assert_eq(world.engine.streaming_revision(), revision + 1)
			helpers.assert_eq(world.cancels.ollama, sent)
			helpers.assert_eq(world.warmups[1], "model selected")
			world.set_result = false
			helpers.assert_eq(world.engine.set_model("m3"), false)
			helpers.assert_eq(#world.warmups, 1)
			world.profiles.set_model = nil
			helpers.assert_eq(world.engine.set_model("m3"), false)
		end)
		for index, interrupt in ipairs({ CLOSINGS[1], CLOSINGS[2], function(world) world.engine.cancel() end,
			function(world) world.engine.stop_runtime() end }) do
			with_engine(nil, function(world)
				world.on_set_model = function() interrupt(world) end
				helpers.assert_eq(world.engine.set_model("m2"), false, "case " .. index)
				helpers.assert_eq(#world.warmups, 0)
			end)
			with_engine(nil, function(world)
				local many = world.preferences.get_many
				world.preferences.get_many = function(paths) interrupt(world); return many(paths) end
				helpers.assert_eq(world.engine.set_model("m2"), false, "case " .. index)
				helpers.assert_nil(world.set, "nothing is written once interrupted")
			end)
		end
		with_engine({ enabled = false }, function(world)
			world.engine.enable()
			world.admission_cancel = false
			helpers.assert_eq(world.engine.set_model("m2"), false)
			helpers.assert_nil(world.set)
		end)
	end)

	helpers.it("a finished download lists the models again and selects the installed tag", function()
		with_engine(nil, function(world)
			local done = {}
			helpers.assert_eq(world.engine.download_model("m2", "M2", function(...) done[#done + 1] = { ... } end), true)
			local download = world.downloads[1]
			helpers.assert_eq(download.base_url, "http://ollama")
			helpers.assert_eq(download.tag, "m2")
			helpers.assert_eq(download.label, "M2")
			helpers.assert_eq(download.current(), true)
			download.on_done(true, "m2:latest")
			helpers.assert_eq(world.refreshed, 1)
			helpers.assert_eq(world.set.name, "m2:latest")
			helpers.assert_eq(#done, 1)
			helpers.assert_eq(done[1][1], true)
			helpers.assert_eq(done[1][2], "m2:latest")
			download.on_done(true, "m2:latest")
			helpers.assert_eq(#done, 1, "its own selection retired the download")
		end)
		local failures = {
			{ function() end, succeeded = false, refreshed = 0 },
			{ function(world) world.set_result = false end, succeeded = true, refreshed = 1 },
			{ function(world) world.profiles.refresh_models_after_mutation = nil end, succeeded = true, refreshed = 0 },
		}
		for index, case in ipairs(failures) do
			with_engine(nil, function(world)
				local done = {}
				world.engine.download_model("m2", "M2", function(...) done[#done + 1] = { ... } end)
				case[1](world)
				world.downloads[1].on_done(case.succeeded, "m2")
				helpers.assert_eq(done[1][1], false, "case " .. index)
				helpers.assert_eq(world.refreshed, case.refreshed)
			end)
		end
		with_engine(nil, function(world)
			world.engine.download_model("m2", "M2")
			world.downloads[1].on_done(true, "m2")
			helpers.assert_eq(world.set.name, "m2", "without a callback")
			world.download_result = false
			helpers.assert_eq(world.engine.download_model("m2", "M2"), false)
			world.base_url = nil
			helpers.assert_eq(world.engine.download_model("m2", "M2"), false)
			helpers.assert_eq(#world.downloads, 2)
			world.base_url = "http://ollama"
			package.loaded["ai.engine.local_servers.model_download"].start = nil
			helpers.assert_eq(world.engine.download_model("m2", "M2"), false)
		end)
	end)

	helpers.it("a transfer that outlived its engine state changes nothing", function()
		for index, interrupt in ipairs({ CLOSINGS[1], CLOSINGS[2], function(world) world.engine.cancel() end,
			function(world) world.engine.stop_runtime() end }) do
			with_engine(nil, function(world)
				local done = 0
				world.engine.download_model("m2", "M2", function() done = done + 1 end)
				world.engine.delete_model("m1", function() done = done + 1 end)
				interrupt(world)
				helpers.assert_eq(world.downloads[1].current(), false, "case " .. index)
				helpers.assert_eq(world.deletes[1].current(), false)
				world.downloads[1].on_done(true, "m2")
				world.downloads[1].on_done(false, "m2")
				world.deletes[1].on_done(true, "m1")
				helpers.assert_eq(done + world.refreshed, 0, "case " .. index)
				helpers.assert_nil(world.set)
			end)
			with_engine(nil, function(world)
				local done = 0
				world.engine.download_model("m2", "M2", function() done = done + 1 end)
				world.on_refresh = function() interrupt(world) end
				world.downloads[1].on_done(true, "m2")
				helpers.assert_nil(world.set, "case " .. index)
				helpers.assert_eq(done, 0)
			end)
			with_engine(nil, function(world)
				local done = 0
				world.engine.delete_model("m1", function() done = done + 1 end)
				world.on_refresh = function() interrupt(world) end
				world.deletes[1].on_done(true, "m1")
				helpers.assert_eq(done, 0, "case " .. index)
			end)
		end
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				local done = 0
				world.engine.download_model("m2", "M2", function() done = done + 1 end)
				world.on_set_model = function() close(world) end
				world.downloads[1].on_done(true, "m2")
				helpers.assert_eq(done, 0, "case " .. index)
			end)
			with_engine(nil, function(world)
				world.profiles.get_base_url = function() close(world); return "http://ollama" end
				helpers.assert_eq(world.engine.download_model("m2", "M2"), false, "case " .. index)
				helpers.assert_eq(#world.downloads, 0)
			end)
		end
	end)

	helpers.it("a removal lists the models again and reports Ollama's answer", function()
		with_engine(nil, function(world)
			local done = {}
			local function on_done(...) done[#done + 1] = { ... } end
			helpers.assert_eq(world.engine.delete_model("m1", on_done), true)
			local removal = world.deletes[1]
			helpers.assert_eq(removal.base_url, "http://ollama")
			helpers.assert_eq(removal.tag, "m1")
			helpers.assert_eq(removal.current(), true)
			removal.on_done(false, "m1", "in use")
			helpers.assert_eq(world.refreshed, 0)
			helpers.assert_eq(done[1][1], false)
			helpers.assert_eq(done[1][2], "m1")
			helpers.assert_eq(done[1][3], "in use")
			removal.on_done(true, "m1")
			helpers.assert_eq(world.refreshed, 1)
			helpers.assert_eq(done[2][1], true)
			helpers.assert_nil(world.set, "the selection is left alone")
			world.profiles.refresh_models_after_mutation = nil
			removal.on_done(true, "m1")
			helpers.assert_eq(#done, 3)
			world.delete_result = false
			helpers.assert_eq(world.engine.delete_model("m1", on_done), false)
			helpers.assert_eq(world.engine.delete_model("m1"), false, "an answer nobody waits for")
			world.base_url = nil
			helpers.assert_eq(world.engine.delete_model("m1", on_done), false)
			helpers.assert_eq(#world.deletes, 2)
		end)
	end)

	helpers.it("cancels its transfers through their owners", function()
		with_engine(nil, function(world)
			helpers.assert_eq(world.engine.cancel_model_download(), true)
			helpers.assert_eq(world.engine.cancel_model_delete(), true)
			world.transfers, world.delete_cancel = "later", false
			helpers.assert_eq(world.engine.cancel_model_download(), false)
			helpers.assert_eq(world.engine.cancel_model_delete(), false)
			package.loaded["ai.engine.local_servers.model_download"].shutdown = nil
			helpers.assert_eq(world.engine.cancel_model_download(), true, "an owner without a transfer")
			package.loaded["ai.engine.local_servers.model_download"] = nil
			package.preload["ai.engine.local_servers.model_download"] = function() error("missing") end
			local cancelled = world.engine.cancel_model_download()
			local started = world.engine.download_model("m2", "M2")
			package.preload["ai.engine.local_servers.model_download"] = nil
			helpers.assert_eq(cancelled, true)
			helpers.assert_eq(started, false)
		end)
	end)

	helpers.it("a model that could not be loaded is pulled again, once told", function()
		local failure = { reason = "model_load_failed", model = "m1", base_url = "http://ollama" }
		with_engine(nil, function(world)
			helpers.assert_eq(world.engine.repair_model({ reason = "model_missing", model = "m1", base_url = "u" }), false)
			helpers.assert_eq(#world.app_sent, 0)
			helpers.assert_eq(world.engine.repair_model(failure), true)
			helpers.assert_eq(world.app_sent[1].text, "repair m1")
			helpers.assert_eq(world.app_sent[1].title, "<ollama.model_repair_title>")
			helpers.assert_eq(world.app_sent[1].level, "info")
			helpers.assert_eq(world.logged("repair notice was not shown"), false)
			helpers.assert_eq(world.downloads[1].tag, "m1")
			helpers.assert_eq(world.downloads[1].label, "m1")
			world.downloads[1].on_done(false, "m1")
			helpers.assert_true(world.logged("error: The repair pull"))
			world.downloads[1].on_done(true, "m1")
			helpers.assert_true(world.logged("info: The model Ollama could not load was pulled again."))
			world.app_sent_result, world.download_result = false, false
			helpers.assert_eq(world.engine.repair_model(failure), false)
			helpers.assert_true(world.logged("warn: The model repair notice was not shown."))
		end)
		with_engine(nil, function(world)
			package.loaded["platform.focus.application_notifier"].send = function() error("no bus") end
			helpers.assert_eq(world.engine.repair_model(failure), true, "the repair does not depend on its notice")
			helpers.assert_true(world.logged("warn: The model repair notice was not shown."))
		end)
	end)
end)

helpers.describe("engine runtime: small settings", function()
	helpers.it("keeps the triggers it can use", function()
		with_engine(nil, function(world)
			local before = world.engine.get_triggers()
			for _, refused in ipairs({ "//", {}, { "", 4 } }) do
				helpers.assert_eq(world.engine.set_triggers(refused), false)
			end
			helpers.assert_eq(world.engine.get_triggers(), before)
			helpers.assert_eq(world.engine.set_triggers({ "??", "", 7, "!!" }), true)
			helpers.assert_eq(table.concat(world.engine.get_triggers(), "|"), "??|!!")
			for _, close in ipairs(CLOSINGS) do
				close(world)
				helpers.assert_eq(world.engine.set_triggers({ "x" }), false)
				helpers.assert_eq(#world.engine.get_triggers(), 2)
			end
		end)
	end)

	helpers.it("limits the tokens to a whole positive number", function()
		with_engine(nil, function(world)
			helpers.assert_eq(world.engine.get_max_tokens(), require("ai.engine.prediction.prompt_builder_core").DEFAULT_MAX_TOKENS)
			for _, refused in ipairs({ "x", 0, 0.9, -4, math.huge, 0 / 0 }) do
				helpers.assert_eq(world.engine.set_max_tokens(refused), false)
			end
			helpers.assert_eq(world.engine.set_max_tokens(1), true)
			helpers.assert_eq(world.engine.get_max_tokens(), 1)
			helpers.assert_eq(world.engine.set_max_tokens("20.7"), true)
			helpers.assert_eq(world.engine.get_max_tokens(), 20)
		end)
	end)

	helpers.it("reads and writes the generation settings through their owners", function()
		with_engine(nil, function(world)
			helpers.assert_eq(world.engine.set_temperature("0.4"), true)
			helpers.assert_eq(world.engine.get_temperature(), 0.4)
			helpers.assert_eq(world.engine.set_max_context(400), true)
			helpers.assert_eq(world.engine.get_max_context(), 400)
			helpers.assert_eq(world.engine.set_trigger_setting("debounce_ms", 700), true)
			helpers.assert_eq(world.engine.get_trigger_setting("debounce_ms"), 700)
			helpers.assert_eq(#world.engine.get_stop_sequences(), 0)
			helpers.assert_eq(world.engine.is_auto_inject(), false)
			local Settings = require("ai.engine.settings.settings")
			Settings.get = function() return nil end
			helpers.assert_eq(world.engine.get_temperature(), require("ai.engine.bridge").DEFAULT_TEMPERATURE)
		end)
	end)

	helpers.it("a pending trigger counts as predicting", function()
		with_engine({ prefs = { ["llm.trigger.debounce_ms"] = 500 } }, function(world)
			helpers.assert_eq(world.engine.is_predicting(), false)
			world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
			helpers.assert_eq(world.engine.is_predicting(), true)
			world.engine.dismiss()
			helpers.assert_eq(world.engine.is_predicting(), true, "dismissing leaves the trigger armed")
			world.engine.withdraw()
			helpers.assert_eq(world.engine.is_predicting(), false)
		end)
	end)
end)





-- ============================================
-- ============================================
-- ========= 4/ Choosing an API entry =========
-- ============================================
-- ============================================

helpers.describe("engine runtime: admitting an API entry selection", function()
	helpers.it("holds the configuration until the entry is committed", function()
		with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
			local revision = world.engine.streaming_revision()
			local receipt = world.engine.begin_api_selection()
			helpers.assert_eq(type(receipt), "table")
			helpers.assert_eq(world.path_asked, "config.toml")
			helpers.assert_eq(world.engine.streaming_revision(), revision + 2)
			helpers.assert_eq(world.engine.can_configure_local_servers(), false)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt), true)
			helpers.assert_nil(world.engine.begin_api_selection(), "one at a time")
			for _, call in ipairs({ { {}, true, true }, { "x", true, true }, { receipt, true, false }, { receipt, true, "yes" },
				{ receipt, "yes", true } }) do
				helpers.assert_eq(world.engine.finish_api_selection(call[1], call[2], call[3]), false)
			end
			helpers.assert_eq(world.engine.can_configure_local_servers(), false)
			helpers.assert_eq(world.engine.finish_api_selection(receipt, true, true), true)
			helpers.assert_eq(world.engine.can_configure_local_servers(), true)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt), true, "a published selection stays current")
			helpers.assert_eq(world.engine.finish_api_selection(receipt, true, true), false)
			world.engine.cancel()
			helpers.assert_eq(world.engine.api_selection_is_current(receipt), false)
		end)
		with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
			local receipt = world.engine.begin_api_selection()
			helpers.assert_eq(world.engine.finish_api_selection(receipt, false, true), true)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt), false, "a rolled back one is forgotten")
			helpers.assert_eq(world.engine.can_configure_local_servers(), true)
			local second = world.engine.begin_api_selection()
			helpers.assert_eq(world.engine.finish_api_selection(receipt, false, true), false)
			helpers.assert_eq(world.engine.finish_api_selection(second, false, true), true)
		end)
	end)

	helpers.it("a release that is refused keeps the selection to be finished again", function()
		with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
			local receipt = world.engine.begin_api_selection()
			local release = world.engine.release_configuration
			local seen
			world.engine.release_configuration = function(owner) seen = owner; return false end
			helpers.assert_eq(world.engine.finish_api_selection(receipt, true, true), false)
			helpers.assert_eq(seen.pending(), true)
			world.engine.release_configuration = release
			helpers.assert_eq(release(seen), false, "an unsettled owner is not released")
			helpers.assert_eq(world.engine.finish_api_selection(receipt, true, true), true)
		end)
	end)

	helpers.it("a selection is current only for the file, the backend and the source it saw", function()
		local changes = {
			path = function(world) world.path = "/other/config.toml" end,
			moved = function(world)
				local reads = 0
				world.on_path = function() reads = reads + 1; if reads == 2 then world.path = "/other/config.toml" end end
			end,
			unreadable = function(world) world.on_path = function() error("no home") end end,
			paused = function(world) world.paused = true end,
			unknown = function(world) world.on_pause_check = function() error("no state") end end,
			rewritten = function(world) world.preferences.set("llm.trigger.debounce_ms", 900) end,
			failing = function(world) world.preferences.get_many = function() error("no file") end end,
			empty = function(world) world.preferences.get_many = function() return nil, { status = "ok" } end end,
			sourceless = function(world)
				local many = world.preferences.get_many
				world.preferences.get_many = function(paths) return (many(paths)) end
			end,
			status = function(world)
				local many = world.preferences.get_many
				world.preferences.get_many = function(paths)
					local values, source = many(paths)
					return values, { status = "absent", content = source.content }
				end
			end,
			backend = function(world)
				local many = world.preferences.get_many
				world.preferences.get_many = function(paths)
					local values, source = many(paths)
					values[BACKEND] = "ollama"
					return values, source
				end
			end,
			closed = CLOSINGS[2],
			stopped = function(world) world.engine.stop_runtime() end,
			-- A change dispatched by the last reader before the verdict
			late = function(world) world.on_path = function() world.engine.stop_runtime() end end,
			shut = function(world) world.on_path = function() world.engine.shutdown_runtime() end end,
		}
		for name, change in pairs(changes) do
			with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
				local receipt = world.engine.begin_api_selection()
				helpers.assert_eq(world.engine.api_selection_is_current(receipt), true, name)
				change(world)
				helpers.assert_eq(world.engine.api_selection_is_current(receipt), false, name)
			end)
		end
		with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
			local receipt = world.engine.begin_api_selection()
			helpers.assert_eq(world.engine.api_selection_is_current("x"), false)
			helpers.assert_eq(world.engine.api_selection_is_current({}), false)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt, function() return true end), true)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt, function() return "yes" end), false)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt, function() error("gone") end), false)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt, "x"), false)
			helpers.assert_eq(world.engine.api_selection_is_current(receipt, function()
				world.engine.finish_api_selection(receipt, false, true)
				return true
			end), false, "forgotten while its source was checked")
		end)
		with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
			local receipt = world.engine.begin_api_selection()
			world.engine.finish_api_selection(receipt, true, true)
			world.engine.acquire_configuration(settled_owner())
			helpers.assert_eq(world.engine.api_selection_is_current(receipt), false, "another owner holds the engine")
		end)
	end)

	helpers.it("is refused while paused, unreadable, on Ollama or closed", function()
		local refusals = {
			paused = function(world) world.paused = true end,
			unknown = function(world) world.on_pause_check = function() error("no state") end end,
			path = function(world) world.on_path = function() error("no home") end end,
			failing = function(world) world.preferences.get_many = function() error("no file") end end,
			empty = function(world) world.preferences.get_many = function() return nil, { status = "ok" } end end,
			sourceless = function(world)
				local many = world.preferences.get_many
				world.preferences.get_many = function(paths) return (many(paths)) end
			end,
			ollama = function(world) world.engine.set_backend("ollama") end,
			reconfigured = CLOSINGS[1], closed = CLOSINGS[2],
			stopped = function(world) world.on_path = function() world.on_path = nil; world.engine.stop_runtime() end end,
			revised = function(world) world.on_path = function() world.on_path = nil; world.engine.cancel() end end,
			taken = function(world) world.on_path = function() world.on_path = nil; CLOSINGS[1](world) end end,
			shut = function(world) world.on_path = function() world.on_path = nil; CLOSINGS[2](world) end end,
		}
		for name, refuse in pairs(refusals) do
			with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
				refuse(world)
				helpers.assert_nil(world.engine.begin_api_selection(), name)
			end)
		end
	end)

	helpers.it("retires the probe and withdraws the work first, and stops at any change", function()
		with_engine({ enabled = false, prefs = { [BACKEND] = "api" } }, function(world)
			world.engine.enable()
			world.admission_cancel = false
			helpers.assert_nil(world.engine.begin_api_selection())
			world.admission_cancel = true
			world.admission_cancels = 0
			local receipt = world.engine.begin_api_selection()
			helpers.assert_not_nil(receipt)
			helpers.assert_eq(world.admission_cancels, 1)
			world.engine.finish_api_selection(receipt, false, true)
			world.on_admission_cancel = function() world.on_admission_cancel = nil; world.engine.stop_runtime() end
			local withdrawn = 0
			local withdraw = world.engine.withdraw
			world.engine.withdraw = function(...) withdrawn = withdrawn + 1; return withdraw(...) end
			helpers.assert_nil(world.engine.begin_api_selection())
			helpers.assert_eq(withdrawn, 0)
			world.engine.withdraw = function(...) withdrawn = withdrawn + 1; world.engine.stop_runtime(); return withdraw(...) end
			helpers.assert_nil(world.engine.begin_api_selection())
			helpers.assert_eq(withdrawn, 1)
			helpers.assert_eq(world.engine.can_configure_local_servers(), true, "nothing is held")
		end)
		with_engine({ prefs = { [BACKEND] = "api" } }, function(world)
			local acquire = world.engine.acquire_configuration
			world.engine.acquire_configuration = function(owner)
				local acquired = acquire(owner)
				world.path = "/other/config.toml"
				return acquired
			end
			helpers.assert_nil(world.engine.begin_api_selection(), "stale before it was handed out")
			helpers.assert_eq(world.engine.can_configure_local_servers(), true, "and released")
			world.engine.acquire_configuration = function() return false end
			helpers.assert_nil(world.engine.begin_api_selection())
		end)
	end)
end)





-- ============================================
-- ============================================
-- ========= 5/ Configuration changes =========
-- ============================================
-- ============================================

helpers.describe("engine runtime: a configuration change owns the engine", function()
	helpers.it("one owner at a time, released only once settled", function()
		with_engine(nil, function(world)
			local pending = true
			local owner = { pending = function() return pending end }
			local revision = world.engine.streaming_revision()
			local receipt = world.engine.capture_runtime_response()
			helpers.assert_eq(world.engine.acquire_configuration("x"), false)
			helpers.assert_eq(world.engine.acquire_configuration(owner), true)
			helpers.assert_eq(world.engine.streaming_revision(), revision + 1)
			helpers.assert_eq(world.engine.acquire_configuration(settled_owner()), false)
			helpers.assert_eq(world.engine.release_configuration(settled_owner()), false)
			helpers.assert_eq(world.engine.release_configuration(owner), false, "still pending")
			pending = false
			helpers.assert_eq(world.engine.release_configuration(owner), true)
			helpers.assert_eq(world.engine.runtime_response_current(receipt, "o"), false, "requests before it are over")
			world.engine.shutdown_runtime()
			helpers.assert_eq(world.engine.acquire_configuration(owner), false)
		end)
	end)

	helpers.it("quiescing cancels every kind of work", function()
		with_engine({ enabled = true, prefs = { ["llm.trigger.debounce_ms"] = 500 } }, function(world)
			local owner = settled_owner()
			helpers.assert_eq(world.engine.quiesce_configuration(owner), false, "an owner that holds nothing")
			world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
			world.engine.translate_selection("de")
			world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
			helpers.assert_eq(world.scheduler.activeCount(), 1)
			helpers.assert_true(world.engine.acquire_configuration(owner))
			helpers.assert_nil(world.engine.configuration_snapshot(owner), "a timer is armed")
			world.cancels.ollama, world.selection_cancels = 0, 0
			local reasons = {}
			world.engine.drop_vision = function(reason) reasons[#reasons + 1] = "vision:" .. reason end
			world.engine.drop_agent_triage = function(reason) reasons[#reasons + 1] = "triage:" .. reason end
			local hides = world.hides
			helpers.assert_eq(world.engine.quiesce_configuration(owner), true)
			helpers.assert_eq(table.concat(reasons, "|"), "vision:configuration change|triage:configuration change")
			helpers.assert_eq(world.scheduler.activeCount(), 0)
			helpers.assert_eq(world.cancels.ollama, 1)
			helpers.assert_eq(world.cancels.remote, 1)
			helpers.assert_eq(world.selection_cancels, 1)
			helpers.assert_eq(world.hides, hides + 1)
			helpers.assert_eq(world.engine.is_predicting(), false)
			helpers.assert_eq(world.engine.configuration_snapshot(owner).enabled, true)
			helpers.assert_nil(world.engine.configuration_snapshot(settled_owner()))
		end)
	end)

	helpers.it("quiescing a request in flight leaves its late answer nothing to show", function()
		with_engine(nil, function(world)
			local owner = settled_owner()
			world.engine.predict("Bonjour ")
			local request = world.chats[1]
			world.engine.acquire_configuration(owner)
			helpers.assert_nil(world.engine.configuration_snapshot(owner), "a request is in flight")
			helpers.assert_eq(world.engine.quiesce_configuration(owner), true)
			helpers.assert_not_nil(world.engine.configuration_snapshot(owner))
			world.engine.release_configuration(owner)
			request.on_done(" est bien faite")
			helpers.assert_eq(world.engine.has_suggestions(), false)
		end)
		with_engine({ prefs = { ["llm.profiles.num_predictions"] = 1, ["llm.trigger.min_request_interval_ms"] = 5000 } },
			function(world)
				local owner = settled_owner()
				world.engine.predict("Bonjour ")
				world.chats[1].on_done(" est bien faite")
				helpers.assert_eq(world.engine.has_suggestions(), true)
				world.engine.acquire_configuration(owner)
				helpers.assert_eq(world.engine.quiesce_configuration(owner), true)
				helpers.assert_eq(world.engine.has_suggestions(), false, "the offer is gone")
				world.engine.release_configuration(owner)
				world.engine.predict("Bonjour ")
				helpers.assert_eq(world.scheduler.activeCount(), 1, "a request waiting its interval")
				world.engine.acquire_configuration(owner)
				helpers.assert_eq(world.engine.quiesce_configuration(owner), true)
				helpers.assert_eq(world.scheduler.activeCount(), 0)
				helpers.assert_not_nil(world.engine.configuration_snapshot(owner))
			end)
	end)

	helpers.it("any part that does not stop leaves the change waiting", function()
		local refusals = {
			selection = function(world) world.selection_cancel = false end,
			reader = function(world) world.on_selection_cancel = function() error("gone") end end,
			runtime = function(world) world.warmup_stop = false end,
			probe = function(world) world.admission_cancel = false end,
			ollama = function(world) world.backend_cancel.ollama = false end,
			remote = function(world) world.backend_cancel.remote = false end,
			tooltip = function(world) world.hide_result = false end,
		}
		for name, refuse in pairs(refusals) do
			with_engine({ enabled = false }, function(world)
				local owner = settled_owner()
				world.engine.enable()
				world.engine.acquire_configuration(owner)
				refuse(world)
				helpers.assert_eq(world.engine.quiesce_configuration(owner), false, name)
				helpers.assert_eq(world.engine.apply_configuration(owner, { enabled = true }), false, name)
				helpers.assert_eq(world.engine.is_enabled(), false, name)
			end)
		end
		with_engine(nil, function(world)
			local owner = settled_owner()
			world.engine.acquire_configuration(owner)
			world.on_selection_cancel = function() world.engine.release_configuration(owner) end
			helpers.assert_eq(world.engine.quiesce_configuration(owner), false, "released meanwhile")
		end)
		for _, armed in ipairs({ "debounce", "interval" }) do
			with_engine({ prefs = { ["llm.trigger.debounce_ms"] = 500, ["llm.trigger.min_request_interval_ms"] = 5000 } },
				function(world)
					local owner, refused = settled_owner(), true
					local cancel = world.scheduler.cancel
					world.scheduler.cancel = function(timer) if refused then return false end return cancel(timer) end
					if armed == "debounce" then world.engine.on_char(" ", "Bonjour ", { focus = "win-1" })
					else
						world.engine.predict("Bonjour ")
						world.engine.dismiss()
						world.engine.predict("Bonjour ")
					end
					helpers.assert_eq(world.scheduler.activeCount(), 1)
					world.engine.acquire_configuration(owner)
					helpers.assert_eq(world.engine.quiesce_configuration(owner), false, armed)
					helpers.assert_eq(world.engine.quiesce_configuration(owner), false, armed .. " again")
					helpers.assert_nil(world.engine.configuration_snapshot(owner))
					refused = false
					helpers.assert_eq(world.engine.quiesce_configuration(owner), true, armed)
					helpers.assert_eq(world.scheduler.activeCount(), 0)
				end)
		end
		with_engine({ init = { cancel_selection = false, overlay = false } }, function(world)
			local owner = settled_owner()
			world.engine.acquire_configuration(owner)
			helpers.assert_eq(world.engine.quiesce_configuration(owner), true, "no reader, no tooltip, no probe")
		end)
	end)

	helpers.it("a snapshot waits for a pending probe and the runtime's debt", function()
		with_engine({ enabled = false }, function(world)
			local owner = settled_owner()
			world.build_owner()
			world.engine.acquire_configuration(owner)
			helpers.assert_eq(world.engine.configuration_snapshot(owner).enabled, false)
			world.admission_pending = true
			helpers.assert_nil(world.engine.configuration_snapshot(owner))
			world.admission_pending = false
			world.debt = true
			helpers.assert_nil(world.engine.configuration_snapshot(owner))
		end)
	end)

	helpers.it("applies the wanted state once quiet, live mode ending with the AI", function()
		with_engine(nil, function(world)
			local owner = settled_owner()
			local reasons = {}
			world.engine.stop_live = function(reason, notice) reasons[#reasons + 1] = reason .. ":" .. tostring(notice) end
			helpers.assert_eq(world.engine.apply_configuration(owner, { enabled = false }), false, "not the owner")
			world.engine.acquire_configuration(owner)
			helpers.assert_eq(world.engine.apply_configuration(owner, { enabled = "no" }), false)
			helpers.assert_eq(world.engine.is_enabled(), true)
			helpers.assert_eq(world.engine.apply_configuration(owner, { enabled = false }), true)
			helpers.assert_eq(world.engine.is_enabled(), false)
			helpers.assert_eq(table.concat(reasons, "|"), "AI switched off:false")
			helpers.assert_eq(world.engine.apply_configuration(owner, { enabled = true }), true)
			helpers.assert_eq(world.engine.is_enabled(), true)
			helpers.assert_eq(#reasons, 1)
			world.engine.shutdown_runtime()
			helpers.assert_eq(world.engine.apply_configuration(owner, { enabled = false }), false)
			helpers.assert_eq(world.engine.is_enabled(), true)
		end)
	end)
end)
