--- tests/unit/diagnostics/ui/test_native_pool_observers.lua

--- ==============================================================================
--- MODULE: Native Pool Observer Refusal Controls
--- DESCRIPTION:
--- The layout manager and permission dialog observers feed a proof run on a real
--- Mac: they must refuse any owner, lease, route or dispatch frame that is not the
--- exact live one, and say why. The userdata here are closed Lua files standing
--- for native objects; nothing below is native evidence.
--- ==============================================================================

local helpers = require("tests.helpers")
local driver = helpers.driver_root():gsub("[/\\]$", "")
local ids = require("core.text._generated.repo_paths").ids
local repo = driver:sub(1, #driver - #ids["ergoptia.macos"] - 1)
local diagnostics = repo .. "/" .. ids.tools .. "/diagnostics/macos/windows/"
local ROOT = "/pure-controls/driver"
local POOL_SOURCE = "@" .. ROOT .. "/macos/core/ui/ui/webview_controller_pool.lua"

local SPECS = {
	{
		label = "layout manager",
		observer = assert(dofile(diagnostics .. "macos_layout_manager_pool_observer.lua")),
		host_source = "@" .. ROOT .. "/macos/layouts/ui/layout_manager/init.lua",
		foreign = "foreign LayoutManager owner",
		method = "open",
		bridge = "layout_manager_bridge",
	},
	{
		label = "permission dialog",
		observer = assert(dofile(diagnostics .. "macos_permission_dialog_pool_observer.lua")),
		host_source = "@" .. ROOT .. "/macos/onboarding/ui/permission_dialog/init.lua",
		foreign = "foreign PermissionDialog owner",
		method = "show",
		bridge = "permission_dialog_bridge",
	},
}

--- Creates a userdata type control with its own metatable and no open file.
--- @param metatable table|nil Metatable, or false for none.
--- @return userdata value Closed file userdata.
local function userdata_value(metatable)
	local value = assert(io.tmpfile()); assert(value:close())
	if metatable == false then metatable = nil else metatable = metatable or {} end
	debug.setmetatable(value, metatable)
	return value
end

--- Loads a chunk under a chosen source name and runs it with the given values.
local function chunk(source, code, ...)
	return assert(load(code, source))(...)
end

--- Builds the pool `bind` function that closes over the given leases.
local function bind_over(source, leases)
	return chunk(source, "local leases = ... return function() return leases end", leases)
end

--- Builds a consistent live owner graph; `change` corrupts it before the host is built.
--- @param spec table Observer under test.
--- @param change function|nil Receives the mutable parts of the graph.
--- @return table parts Host and every private object behind it.
local function graph(spec, change)
	local view, controller, token = userdata_value(), userdata_value(), {}
	local parts = { view = view, controller = controller, token = token, leases = {} }
	parts.receiver = function() error("an observer never invokes the receiver") end
	parts.routes = {}
	parts.entry = { controller = controller, routes = parts.routes }
	parts.lease = { token = token, view = view, receiver = parts.receiver, entry = parts.entry, committed = true }
	parts.leases[token], parts.routes[view] = parts.lease, parts.lease
	parts.pool = { bind = bind_over(POOL_SOURCE, parts.leases) }
	if spec.method == "open" then
		parts.domain = { on_message = chunk(spec.host_source, "local ready = ... return function() return ready end", false) }
		parts.upvalues = { view, controller, parts.domain, token, parts.pool }
	else
		parts.open_settings = function() end
		parts.session = { webview = view, usercontent = controller, controller_lease = token,
			open_settings = parts.open_settings }
		parts.upvalues = { parts.session, parts.pool }
	end
	if change then change(parts) end
	local names = spec.method == "open"
		and "_webview, _usercontent, _controller, _controller_lease, ControllerPool"
		or "_session, ControllerPool"
	local code = "local " .. names .. " = ... return function() return " .. names .. " end"
	parts.host = { [spec.method] = chunk(spec.host_source, code, table.unpack(parts.upvalues, 1, 5)) }
	return parts
end

--- Sets one private owner value by position in the source-owned upvalues.
local function upvalue_of(spec, name)
	local layout = { view = 1, controller = 2, domain = 3, pool = 5 }
	if spec.method == "show" then layout = { session = 1, pool = 2 } end
	return layout[name]
end

--- Requires a refusal that names the expected reason.
local function refuses(callback, reason)
	local accepted, detail = pcall(callback)
	helpers.assert_eq(accepted, false, "expected a refusal: " .. reason)
	helpers.assert_true(tostring(detail):find(reason, 1, true) ~= nil,
		"refusal must say '" .. reason .. "', said " .. tostring(detail))
end

--- Replaces the view or the controller wherever the source-owned owner holds it.
local function replace_native(spec, parts, field, value)
	if spec.method == "open" then
		parts.upvalues[upvalue_of(spec, field)] = value
	else
		parts.session[field == "view" and "webview" or "usercontent"] = value
	end
end

--- Corruptions of the lease, route and pool that both observers must refuse.
local function shared_cases(spec)
	local function pool_value(value) return function(p) p.upvalues[upvalue_of(spec, "pool")] = value(p) end end
	return {
		{ "actual native view", function(p) replace_native(spec, p, "view", setmetatable({}, {})) end },
		{ "actual native view", function(p) replace_native(spec, p, "view", userdata_value(false)) end },
		{ "actual native UCC", function(p) replace_native(spec, p, "controller", setmetatable({}, {})) end },
		{ "actual native UCC", function(p) replace_native(spec, p, "controller", userdata_value(false)) end },
		{ "actual pool unavailable", pool_value(function(p) return userdata_value({ __index = p.pool }) end) },
		{ "actual pool unavailable", pool_value(function() return { bind = "bind" } end) },
		{ "foreign ControllerPool owner", pool_value(function(p)
			return { bind = bind_over(POOL_SOURCE .. ".copy", p.leases) }
		end) },
		{ "actual pool leases unavailable", pool_value(function() return { bind = bind_over(POOL_SOURCE, 7) } end) },
		{ "current lease is not admitted", function(p) p.leases[p.token] = nil end },
		{ "current lease is not admitted", function(p) p.leases[p.token] = userdata_value() end },
		{ "current lease is not admitted", function(p) p.lease.committed = 1 end },
		{ "current lease is not admitted", function(p) p.lease.revoked = true end },
		{ "current lease is not admitted", function(p) p.lease.released = true end },
		{ "current lease identity differs", function(p) p.lease.token = {} end },
		{ "current lease identity differs", function(p) p.lease.view = userdata_value() end },
		{ "current native route differs", function(p) p.lease.entry = nil end },
		{ "current native route differs", function(p) p.lease.entry = userdata_value() end },
		{ "current native route differs", function(p) p.lease.receiver = "receiver" end },
		{ "current native route differs", function(p) p.entry.controller = userdata_value() end },
		{ "current view route differs", function(p) p.entry.routes = userdata_value() end },
		{ "current view route differs", function(p) p.routes[p.view] = {} end },
	}
end

--- Corruptions specific to the owner that each observer reads.
local function owner_cases(spec)
	if spec.method == "show" then
		local cases = {
			{ "current session is not admitted", function(p) p.upvalues[1] = userdata_value({ __index = p.session }) end },
			{ "settings callback unavailable", function(p) p.session.open_settings = nil end },
		}
		for _, flag in ipairs({ "opening", "closing", "closed", "releasing" }) do
			cases[#cases + 1] = { "current session is not admitted", function(p) p.session[flag] = true end }
		end
		return cases
	end
	return {
		{ "actual domain owner unavailable", function(p) p.upvalues[3] = userdata_value({ __index = p.domain }) end },
		{ "actual domain owner unavailable", function(p) p.domain.on_message = "on_message" end },
	}
end

--- Builds a dispatcher whose live frame the observer reads.
--- @param source string|nil Chunk source; the pool's by default.
--- @param code string|nil Dispatcher body variant.
--- @return function dispatch Calls `port` while `message` is on its frame.
local function dispatcher(source, code)
	return chunk(source or POOL_SOURCE,
		code or "return function(port, message) local answer = port() return answer end")
end

--- Runs native_message from inside the live dispatch frame.
local function read_in_dispatch(spec, parts, message, dispatch)
	dispatch = dispatch or dispatcher()
	parts.entry.dispatch = dispatch
	local seen
	-- The observer is the direct callee of the dispatcher frame.
	dispatch(function()
		seen = spec.observer.native_message(parts.host, ROOT)
	end, message)
	return seen
end

for _, spec in ipairs(SPECS) do
	helpers.describe(spec.label .. " pool observer snapshot", function()
		helpers.it("returns only native identities and weak business references", function()
			local parts = graph(spec)
			local seen = spec.observer.snapshot(parts.host, ROOT)
			local keys = {}
			for key in pairs(seen) do keys[#keys + 1] = key end
			table.sort(keys)
			helpers.assert_eq(table.concat(keys, ","),
				spec.method == "open" and "controller,ready,view,weak" or "controller,view,weak")
			helpers.assert_true(rawequal(seen.view, parts.view) and rawequal(seen.controller, parts.controller))
			helpers.assert_true(rawequal(seen.weak.receiver, parts.receiver))
			if spec.method == "open" then
				helpers.assert_eq(seen.ready, false)
				helpers.assert_true(rawequal(seen.weak.domain, parts.domain))
			else
				helpers.assert_true(rawequal(seen.weak.callback, parts.open_settings))
			end
			helpers.assert_eq(getmetatable(seen.weak).__mode, "v", "business references must not be pinned")
			helpers.assert_true(parts.leases[parts.token] == parts.lease and parts.routes[parts.view] == parts.lease)
		end)

		helpers.it("refuses a host that is not the exact source-loaded owner", function()
			local parts = graph(spec)
			refuses(function() spec.observer.snapshot(userdata_value({ __index = parts.host }), ROOT) end, "")
			refuses(function() spec.observer.snapshot({ [spec.method] = "open" }, ROOT) end, "")
			refuses(function() spec.observer.snapshot(parts.host, ROOT .. "/other") end, spec.foreign)
		end)

		helpers.it("refuses a missing or ambiguous private owner by name", function()
			local parts = graph(spec)
			local name = spec.method == "open" and "_webview" or "_session"
			parts.host[spec.method] = chunk(spec.host_source, "local other = 1 return function() return other end")
			refuses(function() spec.observer.snapshot(parts.host, ROOT) end,
				"exact private owner is unavailable: " .. name)
			parts.host[spec.method] = chunk(spec.host_source, "local " .. name .. " = 1 local first = " .. name
				.. " local function read() return " .. name .. " end local " .. name
				.. " = 2 return function() return read, first, " .. name .. " end")
			helpers.assert_eq(pcall(spec.observer.snapshot, parts.host, ROOT), false)
		end)

		helpers.it("refuses every corrupted owner, lease, route and pool with its reason", function()
			local cases = shared_cases(spec)
			for _, case in ipairs(owner_cases(spec)) do cases[#cases + 1] = case end
			for _, case in ipairs(cases) do
				local parts = graph(spec, case[2])
				refuses(function() spec.observer.snapshot(parts.host, ROOT) end, case[1])
			end
		end)

		if spec.method == "open" then
			helpers.it("refuses a domain whose readiness is not a boolean", function()
				for _, value in ipairs({ "true", 1 }) do
					local parts = graph(spec, function(p)
						p.domain.on_message = chunk(spec.host_source,
							"local ready = ... return function() return ready end", value)
					end)
					refuses(function() spec.observer.snapshot(parts.host, ROOT) end,
						"actual domain readiness unavailable")
				end
			end)
		end
	end)

	helpers.describe(spec.label .. " pool observer native message", function()
		local function message_for(parts) return { name = spec.bridge, webView = parts.view } end

		helpers.it("reads the raw channel and identity from the one live dispatch frame", function()
			local parts = graph(spec)
			local seen = read_in_dispatch(spec, parts, message_for(parts))
			helpers.assert_eq(seen.name, spec.bridge)
			helpers.assert_eq(seen.webview_type, "userdata")
			helpers.assert_eq(seen.webview_exact, true)
			helpers.assert_eq(seen.dispatcher_exact, true)
			helpers.assert_eq(seen.message_parameter_observed, true)
		end)

		helpers.it("reads a message held first by a dispatcher that calls the observer itself", function()
			local parts = graph(spec)
			local dispatch = dispatcher(nil,
				"return function(message, port, host, root) local answer = port(host, root) return answer end")
			parts.entry.dispatch = dispatch
			local seen = dispatch(message_for(parts), spec.observer.native_message, parts.host, ROOT)
			helpers.assert_eq(seen.name, spec.bridge)
			helpers.assert_eq(seen.message_parameter_observed, true)
		end)

		helpers.it("refuses a foreign channel, a foreign view and a message that is no table", function()
			local parts = graph(spec)
			for _, message in ipairs({ { name = "foreign", webView = parts.view },
				{ name = spec.bridge, webView = userdata_value() }, { name = spec.bridge } }) do
				refuses(function() read_in_dispatch(spec, parts, message) end, "actual native message identity differs")
			end
			refuses(function() read_in_dispatch(spec, parts, userdata_value({ __index = message_for(parts) })) end,
				"unique live native dispatch frame unavailable")
		end)

		helpers.it("refuses a missing, foreign or idle dispatcher", function()
			local parts = graph(spec)
			refuses(function() spec.observer.native_message(parts.host, ROOT) end, "foreign native dispatcher")
			parts.entry.dispatch = dispatcher(POOL_SOURCE .. ".copy")
			refuses(function() spec.observer.native_message(parts.host, ROOT) end, "foreign native dispatcher")
			parts.entry.dispatch = dispatcher()
			refuses(function() spec.observer.native_message(parts.host, ROOT) end,
				"unique live native dispatch frame unavailable")
		end)

		helpers.it("refuses a frame without exactly one message and a re-entered dispatcher", function()
			local parts = graph(spec)
			for _, code in ipairs({
				"return function(port, packet) local answer = port() return answer end",
				"return function(port, message) local answer do local message = message answer = port() end return answer end",
			}) do
				refuses(function() read_in_dispatch(spec, parts, message_for(parts), dispatcher(nil, code)) end,
					"unique native dispatcher message unavailable")
			end
			local dispatch = dispatcher()
			parts.entry.dispatch = dispatch
			refuses(function()
				dispatch(function()
					local answer = dispatch(function()
						local seen = spec.observer.native_message(parts.host, ROOT)
						return seen
					end, message_for(parts))
					return answer
				end, message_for(parts))
			end, "unique live native dispatch frame unavailable")
		end)

		helpers.it("refuses a revoked lease even while the dispatcher runs", function()
			local parts = graph(spec)
			parts.lease.revoked = true
			refuses(function() read_in_dispatch(spec, parts, message_for(parts)) end, "current lease is not admitted")
		end)
	end)
end
