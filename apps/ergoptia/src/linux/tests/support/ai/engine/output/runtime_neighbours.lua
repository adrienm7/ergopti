--- tests/support/ai/engine/output/runtime_neighbours.lua

--- ==============================================================================
--- MODULE: Neighbours Of The Runtime World
--- DESCRIPTION:
--- The scripted owners around the prediction engine's runtime side: the managed
--- Ollama, the enable admission and its dialog, the discovered servers, the
--- model transfers and the notices. Each installer reads its answers from the
--- world, so a test changes a field instead of replacing a module.
--- ==============================================================================

local M = {}

--- Installs the enable admission and the refusal dialog.
--- @param world table
function M.install_admission(world)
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
end

--- Installs the discovered servers and the warmup.
--- @param world table
function M.install_servers(world)
	package.loaded["ai.engine.local_servers.local_servers"] = {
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
	package.loaded["ai.engine.local_servers.menu"] = { host_of = function(url) return "host(" .. url .. ")" end }
	package.loaded["ai.engine.local_servers.runtime_repair"] = { loopback_origin = function(origin)
		world.loopback_asked = origin
		return world.loopback == true
	end }
	package.loaded["ai.engine.local_servers.warmup"] = {
		schedule = function(reason) world.warmups[#world.warmups + 1] = reason end,
		stop = function() return world.warmup_stop end, status = function() return "warming" end,
	}
end

--- The managed runtime's controller.
--- @param world table
--- @return table controller
local function controller_of(world)
	return {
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
end

--- Installs the managed runtime's factory and the request its repair returns.
--- @param world table
function M.install_runtime(world)
	world.controller = controller_of(world)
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
end

--- Installs what tells the user about a repair.
--- @param world table
function M.install_notices(world)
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
end

--- Installs the model transfers.
--- @param world table
function M.install_transfers(world)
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
end

return M
