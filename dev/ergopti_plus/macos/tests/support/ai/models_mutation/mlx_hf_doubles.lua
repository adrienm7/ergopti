--- tests/support/ai/models_mutation/mlx_hf_doubles.lua

--- ==============================================================================
--- MODULE: MLX HuggingFace Recording Doubles
--- DESCRIPTION:
--- Recording collaborators of manager_mlx_hf: logger, scheduler, native tasks,
--- window builder, provenance and `hs`.
---
--- FEATURES & RATIONALE:
--- 1. One journal: every collaborator appends to fx.events, so ordering between
---    them is assertable.
--- 2. Faithful scheduler: after() returns a handle and a commitment, onSettled()
---    runs at once on a settled handle, cancel() settles before observers.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}





-- ================================
-- ================================
-- ======= 1/ Collaborators =======
-- ================================
-- ================================

--- Returns the hook's values when it returned any, else the defaults.
--- @param hook table|nil `{ function, arguments... }`.
local function hooked(hook, ...)
	if hook then
		local result = table.pack(hook[1](table.unpack(hook, 2)))
		if result.n > 0 then return table.unpack(result, 1, result.n) end
	end
	return ...
end

local function install_logger(fx)
	local logger = helpers.make_logger_stub()
	logger.error = function(module_name, fmt, ...)
		fx.errors[#fx.errors + 1] = { module = module_name, text = string.format(fmt, ...) }
		fx.event("error", string.format(fmt, ...))
		if fx.error_hook then fx.error_hook(string.format(fmt, ...)) end
	end
	logger.callback = function(module_name, label, fn, ...)
		fx.event("callback", module_name, label, ...)
		return xpcall(fn, debug.traceback, ...)
	end
	package.loaded["core.logger.engine.logger"] = logger
end

local function settle(handle)
	local observers = handle.observers
	handle.observers = {}
	handle.timer = nil
	for _, observer in ipairs(observers) do observer() end
end

local function new_after(fx)
	return function(delay, fn)
		local handle = { timer = {}, observers = {} }
		local timer = { delay = delay, fn = fn, handle = handle, cancels = 0 }
		-- A native one-shot delivery: stop proven first, user callback next
		function timer.fire()
			settle(handle)
			fn()
		end
		function timer.settle() settle(handle) end
		fx.timers[#fx.timers + 1] = timer
		handle.record = timer
		fx.event("after", delay)
		return hooked(fx.after_hook and { fx.after_hook, timer, #fx.timers }, handle, true)
	end
end

local function install_scheduler(fx)
	local scheduler = { after = new_after(fx) }
	function scheduler.onSettled(handle, observer)
		fx.event("onSettled")
		if fx.observe_hook then
			local result = table.pack(fx.observe_hook(handle, observer))
			if result.n > 0 then return table.unpack(result, 1, result.n) end
		end
		if type(handle) ~= "table" then return false end
		if handle.timer == nil then
			observer()
		else
			handle.observers[#handle.observers + 1] = observer
		end
		return true
	end
	function scheduler.cancel(handle)
		fx.event("cancel")
		if type(handle) ~= "table" then return true end
		if handle.record then handle.record.cancels = handle.record.cancels + 1 end
		if fx.cancel_hook then
			local result = table.pack(fx.cancel_hook(handle))
			if result.n > 0 then return table.unpack(result, 1, result.n) end
		end
		settle(handle)
		return true
	end
	package.loaded["core.events.timer_scheduler"] = scheduler
end

local function new_task(fx, label, executable, done, stream, args)
	local task = {
		label = label, executable = executable, done = done, stream = stream,
		args = args, running = false, inputs = {},
	}
	function task:setInput(data)
		self.inputs[#self.inputs + 1] = data
		fx.event("setInput", data)
		return hooked(fx.input_hook and { fx.input_hook, self }, self)
	end
	function task:isRunning() return self.running end
	function task:complete(code)
		self.running = false
		self.done(code)
	end
	return task
end

local function install_tasks(fx)
	local lifecycle = {}
	function lifecycle.native(label, executable, done, stream, args)
		fx.event("native", label, executable)
		local task = new_task(fx, label, executable, done, stream, args)
		if fx.native_hook then
			local result = table.pack(fx.native_hook(task))
			if result.n > 0 then return table.unpack(result, 1, result.n) end
		end
		fx.tasks[#fx.tasks + 1] = task
		return task
	end
	function lifecycle.start(task, label)
		fx.event("start", label)
		task.running = true
		return hooked(fx.start_hook and { fx.start_hook, task }, true)
	end
	function lifecycle.terminate(task, label)
		fx.event("terminate", label)
		return hooked(fx.terminate_hook and { fx.terminate_hook, task }, true)
	end
	package.loaded["core.process.adapters.task_lifecycle"] = lifecycle
end

local function install_webview_builder(fx)
	local builder = {}
	function builder.prepare_app_window_title(app_id, presentation_id)
		fx.event("title", app_id, presentation_id)
		return fx.title_receipt
	end
	function builder.show_webview(opts)
		fx.event("show_webview")
		fx.options = opts
		if fx.show_hook then
			local result = table.pack(fx.show_hook(opts))
			if result.n > 0 then return table.unpack(result, 1, result.n) end
		end
		local webview = M.new_webview(fx, opts)
		if opts.on_webview_created(webview) ~= true then return nil end
		return webview
	end
	package.loaded["core.ui.ui.builder"] = builder
end

--- Builds one webview whose delete() closes it, unless fx.delete_hook decides.
--- @param fx table Fixture.
--- @param opts table Options given to show_webview.
--- @return table webview
function M.new_webview(fx, opts)
	local webview = setmetatable({ deletes = 0 }, {})
	webview.delete = function(self)
		self.deletes = self.deletes + 1
		fx.event("delete")
		if fx.delete_hook then
			local result = table.pack(fx.delete_hook(self, opts))
			if result.n > 0 then return table.unpack(result, 1, result.n) end
		end
		opts.on_close()
		return self
	end
	fx.webview = webview
	return webview
end

local function install_provenance(fx)
	fx.lifecycle = {}
	function fx.lifecycle.adopt(child, pause, label)
		fx.event("adopt", label)
		fx.child, fx.pause_join = child, pause
		return hooked(fx.adopt_hook and { fx.adopt_hook, child, pause }, true)
	end
	function fx.lifecycle.settle(child)
		fx.event("settle")
		fx.settled_child = child
		if fx.settle_hook then
			local result = table.pack(fx.settle_hook(child))
			if result.n > 0 then return table.unpack(result, 1, result.n) end
		end
		fx.settles = fx.settles + 1
		return true
	end
	function fx.is_authorized()
		fx.authorization_reads = fx.authorization_reads + 1
		if fx.authorized_hook then return fx.authorized_hook(fx.authorization_reads) end
		return fx.authorized
	end
	fx.provenance = { owner = {}, lifecycle = fx.lifecycle, is_authorized = fx.is_authorized }
end

--- Builds one direct-operation capability that records its terminals.
--- @param fx table Fixture.
--- @return table operation
function M.direct_operation(fx)
	local operation = { lifecycle = fx.lifecycle, is_authorized = fx.is_authorized }
	function operation.finish(callback, label, result)
		fx.event("finish", label, result, callback ~= nil)
		fx.finishes[#fx.finishes + 1] = { callback = callback, label = label, result = result }
		if fx.finish_hook then fx.finish_hook() end
		if callback then callback(result) end
		return true
	end
	return operation
end

local function webview_namespace(fx, ucc)
	return { usercontent = { new = function(name)
		fx.event("usercontent", name)
		return hooked(fx.ucc_hook and { fx.ucc_hook }, ucc)
	end } }
end

local function build_hs(fx)
	local ucc = {}
	function ucc:setCallback(fn)
		fx.event("setCallback", fn == nil and "nil" or "function")
		if fn ~= nil then fx.bridge = fn end
		return hooked(fx.set_callback_hook and { fx.set_callback_hook, self, fn }, self)
	end
	fx.ucc = ucc
	return {
		pasteboard = { getContents = function()
			fx.event("pasteboard")
			if fx.clipboard_hook then return fx.clipboard_hook() end
			return fx.clipboard
		end },
		urlevent = { openURL = function(url)
			fx.event("openURL", url)
			return hooked(fx.open_url_hook and { fx.open_url_hook, url }, true)
		end },
		webview = webview_namespace(fx, ucc),
		screen = { mainScreen = function()
			if fx.screen_hook then return fx.screen_hook() end
			return { frame = function() return { x = 100, y = 50, w = 2001, h = 1001 } end }
		end },
	}
end

--- Installs every recording collaborator of one fixture.
--- @param fx table Fixture state with its `event` journal.
function M.install(fx)
	install_logger(fx)
	install_scheduler(fx)
	install_tasks(fx)
	install_webview_builder(fx)
	install_provenance(fx)
end

--- Builds the `hs` namespaces the module reads.
--- @param fx table Fixture.
--- @return table hs
function M.build_hs(fx)
	return build_hs(fx)
end

return M
