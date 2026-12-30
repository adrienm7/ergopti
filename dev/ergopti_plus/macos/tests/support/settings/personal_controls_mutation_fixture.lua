--- tests/support/settings/personal_controls_mutation_fixture.lua

--- ==============================================================================
--- MODULE: Personal Metadata Controller Mutation Fixture
--- DESCRIPTION:
--- A fresh controller per case over in-memory files and recorded owners whose
--- writes can be refused, raised, raced or answered with a native receipt.
--- ==============================================================================

local helpers = require("tests.helpers")
local Files = require("hotstrings.engine.catalogue.personal_files")

local M = {}

local TARGET = "settings.engine.preferences.personal_file_controls"
local OWNED = {
	TARGET, "hotstrings.engine.catalogue.personal_hotstrings", "hotstrings.engine.catalogue.config",
	"core.fs.adapters.file_system", "settings.engine.paths", "hotstrings.engine.expander", "core.logger.engine.logger",
}
local ROOT = "/cfg/hotstrings"
local SOURCE, OVERRIDES = ROOT .. "/sub/alpha.toml", ROOT .. "/_overrides.toml"
local ID = Files.describe({ "sub", "alpha.toml" }).id

local WRITE_SOURCE, WRITE_OVERRIDES = "write " .. SOURCE, "write " .. OVERRIDES
local RELEASE = { "native release", "config release" }

--- Joins several call lists into one.
local function calls(...)
	local result = {}
	for _, list in ipairs({ ... }) do
		for _, call in ipairs(type(list) == "table" and list or { list }) do result[#result + 1] = call end
	end
	return result
end

--- Records one call, runs its hook once and answers its script.
local function recorder(f)
	return function(name, default)
		f.log[#f.log + 1] = name
		local hook = f.hooks[name]
		if hook then
			f.hooks[name] = nil
			hook()
		end
		local answer = f.answers[name]
		if answer == nil then return default end
		if answer == "none" then return nil end
		return answer
	end
end

local function install_logger(f)
	local logger = helpers.make_logger_stub()
	logger.error = function(tag, message, ...) f.lines[#f.lines + 1] = tag .. " " .. string.format(message, ...) end
	package.loaded["core.logger.engine.logger"] = logger
end

local function install_personal(f, step)
	f.record = { owner = ID, path = SOURCE, source = Files.describe({ "sub", "alpha.toml" }), admitted = true, content = "old source" }
	f.binding_native = { current = function() return f.registry_live == nil and true or f.registry_live end }
	package.loaded["hotstrings.engine.catalogue.personal_hotstrings"] = {
		adoption = function(id)
			helpers.assert_eq(id, ID)
			return f.adoption_gone ~= true and f.record or nil
		end,
		adoption_current = function(record)
			if f.on_adoption_current then f.on_adoption_current() end
			if f.stale_adoption then return f.stale_adoption(record) end
			return record.content == f.files[SOURCE]
		end,
		publication_current = function(record, content)
			f.publication_checks = (f.publication_checks or 0) + 1
			if f.on_publication_current then f.on_publication_current(f.publication_checks) end
			if f.stale_publication and f.stale_publication(f.publication_checks) then return "current" end
			return record ~= nil and content == f.files[SOURCE]
		end,
		adopt_published_source = function(record, content)
			helpers.assert_eq({ record.owner, record.path }, { ID, SOURCE })
			local adopted = step("adopt " .. content, true)
			if adopted == true then
				f.record = { owner = ID, path = SOURCE, source = record.source, admitted = true, content = content }
			end
			return adopted
		end,
	}
end

local function install_config(f, step)
	f.plan = { content = "new source", override_path = OVERRIDES,
		override_source = { status = "ok", content = "old overrides" },
		override_target = { status = "ok", content = "new overrides" } }
	package.loaded["hotstrings.engine.catalogue.config"] = {
		acquire = function(owner)
			f.owner = owner
			return step("config acquire", true)
		end,
		release = function(owner)
			helpers.assert_true(rawequal(owner, f.owner))
			return step("config release", true)
		end,
		capture_scope_owner = function(owner)
			helpers.assert_true(rawequal(owner, f.owner))
			return step("scope capture", function() return f.scope end)
		end,
		prepare_personal_metadata = function(owner, record, section, field, value)
			helpers.assert_true(rawequal(owner, f.owner) and rawequal(record, f.record))
			f.prepared = { section, field, value }
			return step("prepare", f.plan)
		end,
		adopt_scope_source = function(owner, target, body_)
			helpers.assert_true(rawequal(owner, f.owner) and rawequal(target, f.plan.override_target))
			return body_()
		end,
		personal_catalogue_effective = function(record, section)
			helpers.assert_true(rawequal(record, f.record))
			f.effective_section = section
			return f.effective
		end,
	}
	f.effective = { delay = 0.5 }
end

local function install_native(f, step)
	f.native_owner = {
		run = function(body_)
			local committed = body_()
			if f.run_answer ~= nil then return f.run_answer end
			return committed
		end,
		current = function()
			if f.on_held then f.on_held() end
			return f.native_live
		end,
		capture_current = function() return step("native capture", true) end,
		release = function() return step("native release", true) end,
		retry_inverse = function() return step("native inverse", true) end,
	}
	package.loaded["hotstrings.engine.expander"] = {
		personal_file_scope_binding = function(id)
			helpers.assert_eq(id, ID)
			return f.binding_native
		end,
		capture_publication_owner = function() return step("native owner", f.native_owner) end,
		replace_personal_source = function(owner, path, content, commit, plan)
			helpers.assert_eq({ owner, path, content }, { ID, SOURCE, "new source" })
			helpers.assert_true(rawequal(plan, f.plan))
			f.log[#f.log + 1] = "replace"
			local committed = commit()
			if f.replace_answer ~= nil then return f.replace_answer end
			return committed
		end,
	}
	package.loaded["settings.engine.paths"] = { get = function(key)
		helpers.assert_eq(key, "PersonalHotstringsDir")
		return f.root
	end }
end

local function install_adapter(f, options)
	local adapter = {
		read_with_status = function(path)
			f.reads = (f.reads or 0) + 1
			if f.on_read then f.on_read(f.reads) end
			if f.unreadable == path then return nil, "error" end
			if f.files[path] == nil then return nil, "absent" end
			return f.files[path], "ok"
		end,
		write_if_unchanged = function(path, content, expected, on_error)
			f.writes[#f.writes + 1] = { path = path, content = content, expected = { status = expected.status, content = expected.content } }
			f.log[#f.log + 1] = "write " .. path
			local answer = table.remove(f.script or {}, 1)
			if answer then return answer(path, content, on_error) end
			if expected.content ~= f.files[path] then return false, "source changed" end
			f.files[path] = content
			return true
		end,
	}
	if options and options.receipts then
		adapter.publication_receipt_view = function(native, path, expected, candidate)
			if f.on_view then f.on_view(native) end
			if native.blind then return nil end
			local source = { status = f.files[path] ~= nil and "ok" or "absent", content = f.files[path] }
			helpers.assert_eq({ expected.status, type(candidate) }, { "ok", "string" })
			return { published = native.published, source = source }
		end
	end
	package.loaded["core.fs.adapters.file_system"] = adapter
	f.adapter = adapter
end

local function add_receipts(f)
	--- A native receipt: `published` as the view reports it, `settled` lock release.
	function f.receipt(published, settled, overrides)
		local native = { published = published, settled = settled, releases = true }
		native.matches_source = function() return native.mismatched ~= true end
		native.is_settled = function() return native.settled end
		native.retry = function()
			if native.releases then native.settled = true end
			return native.releases
		end
		for key, value in pairs(overrides or {}) do native[key] = value end
		return native
	end
	--- A write that lands and answers a receipt.
	function f.lands(native, acknowledged)
		return function(path, content)
			f.files[path] = content
			return acknowledged ~= false, nil, native
		end
	end
end

local function add_driving(f)
	f.controller = require(TARGET)
	function f.apply(section, value)
		f.log, f.writes = {}, {}
		if value == nil then value = 0.5 end
		return f.controller.apply(f.binding, section, "delay", value ~= "clear" and value or nil)
	end
	--- Retries the retained cleanup with a fresh call list.
	function f.retry()
		f.log, f.writes = {}, {}
		return f.controller.retry_cleanup()
	end
	--- Whether an inverse is still owed: a new capture is then refused.
	function f.owed()
		local live = { f.stale_adoption, f.registry_live, f.adoption_gone }
		f.stale_adoption, f.registry_live, f.adoption_gone = function() return true end, nil, nil
		local captured = f.controller.capture(ID)
		f.stale_adoption, f.registry_live, f.adoption_gone = live[1], live[2], live[3]
		return captured == nil
	end
end

--- Runs one case over recorded owners.
--- @param options table|nil { receipts = true } gives the adapter its receipt view.
--- @param body function Receives the context.
function M.with_controller(options, body)
	helpers.with_fresh_modules(OWNED, function()
		local f = {
			root = ROOT .. "/", log = {}, lines = {}, files = { [SOURCE] = "old source", [OVERRIDES] = "old overrides" },
			writes = {}, scope = true, native_live = true, answers = {}, hooks = {},
		}
		local step = recorder(f)
		install_logger(f)
		install_personal(f, step)
		install_config(f, step)
		install_native(f, step)
		install_adapter(f, options)
		add_receipts(f)
		add_driving(f)
		f.binding = assert(f.controller.capture(ID))
		body(f)
	end)
end

local OPEN = { "config acquire", "native owner", "scope capture", "prepare", "replace", "native capture" }
local ORIGINAL = { [SOURCE] = "old source", [OVERRIDES] = "old overrides" }
local PUBLISHED = { [SOURCE] = "new source", [OVERRIDES] = "new overrides" }

--- A write the adapter refuses without touching the file.
local function refuse() return false, "refused" end

M.ROOT, M.SOURCE, M.OVERRIDES, M.ID = ROOT, SOURCE, OVERRIDES, ID
M.WRITE_SOURCE, M.WRITE_OVERRIDES, M.RELEASE, M.OPEN = WRITE_SOURCE, WRITE_OVERRIDES, RELEASE, OPEN
M.ORIGINAL, M.PUBLISHED, M.calls, M.refuse = ORIGINAL, PUBLISHED, calls, refuse

return M
