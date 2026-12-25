--- tests/support/layouts/registry_fixture.lua

--- ==============================================================================
--- MODULE: Layout Registry Fixture (macOS)
--- DESCRIPTION:
--- The layout registry over an in-memory Mac and a one-layout catalogue, for the
--- cases that change one collaborator at a time. Digests are a stand-in computed
--- from the text, so any text can be a verified layout.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Scope = require("tests.support.layouts.registry_engine_scope")

local M = {}

M.MODULE = "layouts.engine.registry.registry"
M.LOCAL, M.INSTALLED, M.SHIPPED = "/cfg/layouts/", "/home/Library/Keyboard Layouts/", "/app/registry/"
M.RECORD = M.LOCAL .. "installed.json"

--- A 64-digit stand-in digest that changes with the text.
function M.digest(text)
	local hash = 7
	for index = 1, #text do hash = (hash * 31 + text:byte(index)) % 4294967296 end
	return string.rep(string.format("%08x", hash), 8)
end

--- A registry entry describing a text.
--- @param text string
--- @param changes table|nil Fields to replace.
function M.entry(text, changes)
	local entry = { id = "demo", name = "Demo", family = "demo", keyboard_name = "Demo Keyboard", version = "1.0.0",
		file = "demo/demo.keylayout", sha256 = M.digest(text), size = #text, licence = "MIT", author = "A",
		homepage = "https://example.com", languages = { "fr" }, variants = {}, platforms = { "linux", "macos" },
		keycode_convention = "iso" }
	for key, value in pairs(changes or {}) do entry[key] = value end
	return entry
end

--- The collaborators over a mutable Mac.
local function collaborators(mac, settings)
	local deps
	deps = {
		settings = settings, local_dir = M.LOCAL, layouts_dir = M.INSTALLED, bundled_dir = M.SHIPPED, config_dir = "/cfg/",
		decode_json = Json.decode, encode_json = Json.encode, digest = M.digest,
		transport = {
			get = function(url, _, _, done)
				local body = mac.served[url:match("[^/]+$")]
				if body then done(200, body, nil, {}) else done(0, nil, "could not connect", {}, mac.report) end
			end,
			sha256 = function(text, done) done(M.digest(text), nil) end,
		},
		read = function(path) return mac.files[path] end,
		read_bounded = function(path) return mac.files[path], mac.files[path] and "ok" or "absent" end,
		read_status = function(path) return mac.files[path], mac.files[path] and "ok" or "absent" end,
		exists = function(path) return mac.files[path] ~= nil end,
		inspect_file = function(path)
			if mac.files[path] == nil then return nil, "absent" end
			return { mode = "file" }, "ok"
		end,
		write = function(path, text) mac.files[path] = text; return true end,
		create = function(path, text)
			if mac.files[path] ~= nil then return false, "exists" end
			mac.files[path] = text
			return true, "created"
		end,
		delete = function(path) mac.files[path] = nil; return true end,
		replace_exact = function(path, text, expected)
			if mac.files[path] ~= expected.content then return false, "source changed" end
			mac.files[path] = text
			return true
		end,
		remove_exact = function(path, expected)
			if mac.files[path] ~= expected.content then return false, "source changed" end
			mac.files[path] = nil
			return true
		end,
		prepare_parent = function() return true end,
		enable_source = function(path, label, done) mac.calls[#mac.calls + 1] = { "enable", path, label }; done(true, "OK"); return true end,
		disable_source = function(name, label, done) mac.calls[#mac.calls + 1] = { "disable", name, label }; done(true, "OK"); return true end,
		select_source = function(name, id, done) mac.calls[#mac.calls + 1] = { "select", name, id }; done(true, "0"); return true end,
		confirm_source = function(name, options, done)
			mac.calls[#mac.calls + 1] = { "confirm", name, options }
			done(true, { enabled = true, id = name })
			return true
		end,
		active_sources = function() return mac.active end,
		bundle_names = function() return mac.provided end,
		pending = {
			record = function(id, name) mac.pending[id] = name; return true end,
			forget = function(id) mac.pending[id] = nil; return true end,
			request_select = function() return false end,
		},
	}
	return deps
end

--- Runs a case over a fresh registry whose catalogue serves one layout.
--- @param options table { entry, text, installed = true to install it first, scope = replaced modules,
---   shipped = true to ship an index of another layout with the app }
--- @param body function body(registry, deps, mac, lines)
function M.run(options, body)
	local text = options.text or "<keyboard/>"
	local entry = options.entry or M.entry(text)
	local mac = { files = {}, calls = {}, pending = {}, active = {}, provided = {}, text = text, entry = entry,
		served = { ["index.json"] = Json.encode({ schema_version = 1, layouts = { entry } }), ["demo.keylayout"] = text } }
	if options.shipped then
		mac.files[M.SHIPPED .. "index.json"] = Json.encode({ schema_version = 1, layouts = { M.entry("<shipped/>",
			{ id = "shipped", name = "Shipped", family = "shipped", keyboard_name = "Shipped Keyboard", file = "shipped/shipped.keylayout" }) } })
	end
	Scope.run(M.MODULE, options.scope or {}, function(registry, lines)
		local settings = assert(registry.settings())
		local deps = collaborators(mac, settings)
		if options.installed then
			helpers.assert_eq(M.call(registry.install_local, entry, text, deps)[1], true, "the fixture installs")
			mac.calls = {}
			for index = #lines, 1, -1 do lines[index] = nil end
		end
		body(registry, deps, mac, lines)
	end)
end

--- Calls an operation and returns its only answer; `dispatched` is its returned value.
--- @param operation function One of the registry's, called with the arguments, on_done, then deps.
function M.call(operation, ...)
	local arguments = table.pack(...)
	local deps = arguments[arguments.n]
	local answers = {}
	arguments[arguments.n] = function(...) answers[#answers + 1] = table.pack(...) end
	arguments[arguments.n + 1] = deps
	local dispatched = operation(table.unpack(arguments, 1, arguments.n + 1))
	helpers.assert_eq(#answers, 1, "exactly one answer")
	answers[1].dispatched = dispatched
	return answers[1]
end

return M
