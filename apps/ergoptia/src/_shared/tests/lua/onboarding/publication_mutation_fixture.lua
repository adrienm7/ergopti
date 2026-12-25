--- _shared/tests/lua/onboarding/publication_mutation_fixture.lua

--- ==============================================================================
--- MODULE: Wizard Publication Guard Fixture
--- DESCRIPTION:
--- The controlled inverse, the host double and the receivers the cases of the
--- wizard's publication guards share.
--- ==============================================================================

local INVERSE = "settings.engine.migration.file_inverse"
local WRITER = "core.text.engine.toml_codec.writer"
local PATH = "/virtual/config.toml"
local UNSETTLED = "the previous wizard publication remains unsettled"
local CANONICAL = "wizard inverse factory must come from its canonical constructor"
local COHORT = "wizard inverse must retain its actual current writer cohort"
local NEEDS = "wizard publication needs its actual native file and conditional batch owners"
local compile = loadstring or load

local FORGED = [==[
	local spec, Writer, INVERSE, WRITER = ...
	local Module = {}
	local function settle(file) return spec.settle(file) end
	local function restore(file, files) return spec.restore(file, files) end
	Module.settle_publication, Module.restore = settle, restore
	Module.for_current_writer = function()
		local inverse = { settle_publication = settle, restore = restore }
		spec.inverse, spec.module = inverse, Module
		if spec.forge then return spec.forge(inverse, Module, Writer) end
		return inverse, Writer
	end
	return Module
]==]

--- Installs the controlled inverse for one case and restores every module.
local function with_inverse(body)
	local real = require(INVERSE)
	local Writer = require(WRITER)
	local source = debug.getinfo(real.for_current_writer, "S").source
	local spec = { settled = {}, restored = {} }
	spec.settle = function(file)
		spec.settled[#spec.settled + 1] = file
		if spec.on_settle then return spec.on_settle(file) end
		return true
	end
	spec.restore = function(file, files)
		spec.restored[#spec.restored + 1] = { file, files }
		if spec.on_restore then return spec.on_restore(file, files) end
		return true
	end
	local forged = assert(compile(FORGED, source))(spec, Writer, INVERSE, WRITER)
	local saved_writer = {}
	for _, name in ipairs({ "retry_publication_cleanup", "read_classified", "publish_if_unchanged",
		"remove_if_unchanged" }) do saved_writer[name] = Writer[name] end
	local saved_inverse = package.loaded[INVERSE]
	package.loaded[INVERSE] = forged
	local ok, failure = xpcall(function() body(spec, forged, Writer) end, debug.traceback)
	package.loaded[INVERSE], package.loaded[WRITER] = saved_inverse, Writer
	for name, value in pairs(saved_writer) do Writer[name] = value end
	if not ok then error(failure, 0) end
end

local function host()
	local h = { writes = {}, admitted = true, content = "before", status = "ok" }
	h.files = {
		read_with_status = function(path)
			h.read_path = path
			if h.on_read then return h.on_read(path) end
			return h.content, h.status, h.detail
		end,
	}
	h.options = {
		files = h.files,
		current = function()
			if h.on_current then h.on_current() end
			return h.admitted
		end,
		write = function(...)
			h.writes[#h.writes + 1] = { ... }
			if h.on_write then return h.on_write(...) end
			return true, nil, "after"
		end,
	}
	return h
end

local function receiver(h)
	return require("onboarding.engine.publication").new(h.options)
end

--- The fixture bound to a driver's helpers.
--- @param helpers table Driver test API.
--- @return table fixture
return function(helpers)
	local function refused(fn, fragment)
		local err = tostring(helpers.assert_throws(fn, fragment))
		helpers.assert_eq(err:sub(-#fragment), fragment, "the refusal ends with its reason")
	end

	--- A receiver owing a file inverse after a receipt that is no callback.
	local function indebted()
		local h = host()
		h.on_write = function() return false, nil, nil, {}, "candidate" end
		local owner = receiver(h)
		helpers.assert_eq(owner.write(PATH, {}), false)
		return owner, h
	end

	--- The same with a retryable cleanup callback, so the inverse may restore.
	local function restorable()
		local h = host()
		h.on_write = function() return false, nil, nil, function() end, "candidate" end
		local owner = receiver(h)
		helpers.assert_eq(owner.write(PATH, {}), false)
		return owner, h
	end

	return {
		INVERSE = INVERSE, WRITER = WRITER, PATH = PATH, UNSETTLED = UNSETTLED, CANONICAL = CANONICAL,
		COHORT = COHORT, NEEDS = NEEDS, FORGED = FORGED, compile = compile, with_inverse = with_inverse,
		host = host, receiver = receiver, refused = refused, indebted = indebted, restorable = restorable,
	}
end
