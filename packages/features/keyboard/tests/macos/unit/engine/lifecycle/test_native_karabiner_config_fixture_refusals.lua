--- tests/unit/keyboard/engine/lifecycle/test_native_karabiner_config_fixture_refusals.lua
--- The diagnostic supervises a proof on a real Mac: every doubt it can meet must
--- leave an incomplete receipt that names it, never a passed one.
local helpers = require("tests.helpers")
local SourceFile = require("tests.support.source_file")

local NONCE = "0123456789abcdef0123456789abcdef"
local SOURCE = "{\"foreign\":true}\n"
local FIXTURE = helpers.driver_root() .. require("core.text.engine.repo_root").id_from_tree("tools", "diagnostics/macos/hammerspoon/hs_karabiner_config_native.lua")
local STUBS = {
	"core.fs.adapters.json_codec", "core.logger.engine.logger", "keyboard.engine.runtime.config",
	"keyboard.engine.runtime.generator", "core.fs.adapters.file_system", "keyboard.adapters.karabiner.lease_controller",
}

local function write(path, content)
	local file = assert(io.open(path, "wb"))
	assert(file:write(content))
	assert(file:close())
end

local function exists(path)
	local file = io.open(path, "rb")
	if file then file:close() end
	return file ~= nil
end

--- Two equal values as an honest decoder returns them: nothing shared.
local function twins()
	return { left = { { options = { "first" } } }, right = { { options = { "first" } } } }
end

local function config_double()
	local function load() return {} end
	return {
		load_available_actions = load, load_tap_hold_keys = load, load_mod_combos = load,
		compute_non_canonical_combos = function() return {} end,
		build_default_state = function() return { preset = "default" } end,
		build_recommended_state = function() return { preset = "recommended" } end,
	}
end

local function generator_double(Codec, options, seen, receipt)
	return {
		build_karabiner_json = function()
			if options.build then return options.build() end
			seen.builds = seen.builds + 1
			local progress = io.open(receipt .. ".progress", "rb")
			seen.progress[seen.builds] = progress and progress:read("*a") or ""
			if progress then progress:close() end
			return { ordinal = seen.builds }
		end,
		merge_into_existing_config = function(config, path)
			if options.merge then return options.merge(config, path) end
			return config, nil, { status = "ok", content = SourceFile.read(path) }
		end,
		merge_and_deploy_config = function(config, path)
			seen.deployments = seen.deployments + 1
			if options.deploy then
				local answer = options.deploy(seen.deployments)
				if answer then return table.unpack(answer, 1, 3) end
			end
			local encoded = assert(Codec.encode(config))
			if SourceFile.read(path) == encoded then return true, "unchanged", 0 end
			write(path, encoded)
			return true, nil, 1
		end,
	}
end

--- Opens of the run that were never closed, so a leaked receipt handle shows.
local function tracking_open(open, live)
	return function(path, mode)
		local file, detail = open(path, mode)
		if not file then return file, detail end
		local handle = { path = path }
		live[handle] = true
		return setmetatable(handle, { __index = function(_, name)
			return function(_, ...)
				if name == "close" then live[handle] = nil end
				return file[name](file, ...)
			end
		end })
	end
end

local function run_diagnostic(options, receipt, destination, seen)
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	local clock = 0
	local Codec = helpers.load_with_stubs("core.fs.adapters.json_codec", {
		configdir = "/private/unrelated-hammerspoon-loader",
		processInfo = { processID = 7001, executablePath = "/private/test/Hammerspoon",
			bundleID = "org.hammerspoon.Hammerspoon", version = "1.1.1" },
	})
	hs.timer.absoluteTime = function() clock = clock + 5000000; return clock end
	local native = twins()
	if options.native_shared then native.right = native.left end
	local hs_decode = hs.json.decode
	local native_json = {}
	for key, value in pairs(hs.json) do native_json[key] = value end
	native_json.decode = function(raw, ...)
		if not raw:find("\"left\"", 1, true) then return hs_decode(raw, ...) end
		if options.native_error then error("independent native decoder refusal") end
		return native
	end
	hs.json = native_json
	local decode = Codec.decode
	local codec = { encode = Codec.encode, decode = function(raw)
		if raw:find("\"left\"", 1, true) and options.twins then return options.twins() end
		return decode(raw)
	end }
	package.loaded["core.fs.adapters.json_codec"] = codec
	package.loaded["keyboard.engine.runtime.config"] = config_double()
	package.loaded["keyboard.engine.runtime.generator"] = generator_double(codec, options, seen, receipt)
	package.loaded["core.fs.adapters.file_system"] = {
		write_if_unchanged = function(path, content, expected)
			if options.restore then return options.restore(path, content, expected) end
			if expected.status ~= "ok" or expected.content ~= SourceFile.read(path) then return false, "source changed" end
			write(path, content)
			return true
		end,
	}
	package.loaded["keyboard.adapters.karabiner.lease_controller"] = {
		is_initialized = function()
			seen.asked = seen.asked + 1
			return options.lease_after and seen.asked > 1 or false
		end,
	}
	local open = io.open
	io.open = tracking_open(open, seen.live)
	local diagnostic = assert(loadfile(FIXTURE))()
	local ran, returned = pcall(diagnostic.run, receipt, destination, NONCE)
	io.open = open
	assert(ran, returned)
	seen.returned = returned
	seen.raw = SourceFile.read(receipt)
	seen.receipt = assert(decode(seen.raw))
end

local function observe(options)
	local destination, receipt = os.tmpname(), os.tmpname()
	os.remove(receipt)
	write(destination, SOURCE)
	local seen = { builds = 0, deployments = 0, asked = 0, progress = {}, live = {} }
	local open = io.open
	local ok, failure = xpcall(function()
		helpers.with_stub_scope(STUBS, function() run_diagnostic(options or {}, receipt, destination, seen) end)
	end, debug.traceback)
	io.open = open
	seen.source = SourceFile.read(destination)
	seen.leftover = exists(receipt .. ".pending")
	for _, path in ipairs({ destination, receipt, receipt .. ".pending", receipt .. ".progress" }) do os.remove(path) end
	assert(ok, failure)
	return seen
end

--- The run refused: it stopped, restored the bytes and named the cause.
local function refused(options, fragment)
	local seen = observe(options)
	helpers.assert_eq(seen.receipt.complete, false)
	helpers.assert_true(seen.receipt.private_source_restored)
	helpers.assert_eq(seen.source, SOURCE)
	helpers.assert_true(seen.receipt.errors[1]:find(fragment, 1, true) ~= nil, tostring(seen.receipt.errors[1]))
	return seen
end

helpers.describe("native Karabiner diagnostic receipt", function()
	helpers.it("names the process, the scope and every finished variant", function()
		local seen = observe()
		local receipt = seen.receipt
		helpers.assert_eq(seen.returned, NONCE)
		helpers.assert_eq(receipt.schema_version, 1)
		helpers.assert_eq(receipt.contract, "karabiner.build-merge")
		helpers.assert_eq(receipt.publication_scope, "private-file-only")
		helpers.assert_eq(receipt.nonce, NONCE)
		helpers.assert_eq(receipt.pid, 7001)
		helpers.assert_eq(receipt.executable, "/private/test/Hammerspoon")
		helpers.assert_eq(receipt.bundle_id, "org.hammerspoon.Hammerspoon")
		helpers.assert_eq(receipt.version, "1.1.1")
		helpers.assert_eq(receipt.complete, true)
		helpers.assert_eq(receipt.lease_initialized, false)
		helpers.assert_eq(receipt.errors, {})
		helpers.assert_eq(receipt.variants[1].preset, "default")
		helpers.assert_eq(receipt.variants[8].preset, "recommended")
		for index, variant in ipairs(receipt.variants) do
			helpers.assert_eq(variant.tap_holds, (index - 1) % 4 >= 2)
			helpers.assert_eq(variant.combinations, index % 2 == 0)
			helpers.assert_eq(variant.exact_source_snapshot, true)
			helpers.assert_eq(variant.repeated_unchanged, true)
			helpers.assert_eq(variant.elapsed_ms, 5)
			helpers.assert_eq(variant.config.ordinal, index)
		end
		helpers.assert_eq(seen.raw:sub(-2), "}\n")
		helpers.assert_eq(seen.leftover, false)
		helpers.assert_eq(next(seen.live), nil, "A file handle was left open")
	end)

	helpers.it("has each variant's timing on disk before the next one starts", function()
		local seen = observe()
		local expected = ""
		for index = 1, 8 do
			helpers.assert_eq(seen.progress[index], expected)
			expected = expected .. "{\"variant\":" .. index .. ",\"elapsed_ms\":5}\n"
		end
	end)

	helpers.it("claims nothing when the native decoder fails first", function()
		local seen = refused({ native_error = true }, "independent native decoder refusal")
		helpers.assert_eq(seen.receipt.native_equal_values_shared, false)
		helpers.assert_eq(seen.receipt.codec_independent, false)
		helpers.assert_eq(seen.builds, 0)
	end)

	helpers.it("records whether the native decoder shares equal values", function()
		helpers.assert_eq(observe({ native_shared = true }).receipt.native_equal_values_shared, true)
		helpers.assert_eq(observe().receipt.native_equal_values_shared, false)
	end)

	helpers.it("refuses a completion once a real lease appeared during the run", function()
		local seen = observe({ lease_after = true })
		helpers.assert_eq(seen.receipt.lease_initialized, true)
		helpers.assert_eq(seen.receipt.complete, false)
	end)
end)

--- Decoders that return equal values which are not independent.
local BROKEN_DECODERS = {
	["one nested option list"] = function()
		local value = twins()
		value.right[1].options = value.left[1].options
		return value
	end,
	["one element"] = function()
		local value = twins()
		value.right[1] = value.left[1]
		return value
	end,
	["a second element already there"] = function()
		local value = twins()
		value.right[2] = { options = { "extra" } }
		return value
	end,
	["a list that grows with its twin"] = function()
		local value = twins()
		setmetatable(value.right, { __len = function() return rawlen(value.left) end })
		return value
	end,
	["one frozen value"] = function()
		local options = setmetatable({}, { __index = { "first" }, __newindex = function() end })
		local list = setmetatable({}, { __index = { { options = options } }, __newindex = function() end,
			__len = function() return 1 end })
		return { left = list, right = list }
	end,
	["one frozen element in two lists"] = function()
		local element = { options = setmetatable({}, { __index = { "first" }, __newindex = function() end }) }
		return { left = { element }, right = { element } }
	end,
}

helpers.describe("native Karabiner diagnostic refusals", function()
	helpers.it("refuses every decoder that shares equal values", function()
		for label, decoder in pairs(BROKEN_DECODERS) do
			local seen = observe({ twins = decoder })
			helpers.assert_eq(seen.receipt.complete, false, label)
			helpers.assert_eq(seen.receipt.codec_independent and not label:find("frozen", 1, true), false, label)
			helpers.assert_eq(seen.builds, 0, label)
			helpers.assert_true(#seen.receipt.errors == 1, label)
		end
		refused({ twins = BROKEN_DECODERS["one nested option list"] }, "did not become independent")
	end)

	helpers.it("refuses a merge that fails or answers for other bytes", function()
		refused({ merge = function() return nil, "independent merge refusal" end },
			"Native merge refused: independent merge refusal")
		refused({ merge = function(config, path)
			return config, nil, { status = "absent", content = SourceFile.read(path) }
		end }, "merge source receipt differs")
		refused({ merge = function(config)
			return config, nil, { status = "ok", content = "other bytes" }
		end }, "merge source receipt differs")
	end)

	helpers.it("refuses a publication that is not a literal success", function()
		local seen = refused({ deploy = function(call)
			if call == 1 then return { false, "independent publication refusal" } end
			return { true, "unchanged", 0 }
		end }, "Native publication refused: independent publication refusal")
		helpers.assert_eq(seen.deployments, 1)
	end)

	helpers.it("refuses a repeated publication that was not confirmed unchanged", function()
		for _, answer in ipairs({ { false, "unchanged", 0 }, { true, "written", 0 }, { true, "unchanged", 1 } }) do
			refused({ deploy = function(call)
				if call == 2 then return answer end
			end }, "not confirmed unchanged")
		end
	end)

	helpers.it("refuses a restoration that claims success without the bytes, or the reverse", function()
		for _, restore in ipairs({
			function() return true end,
			function(path, content)
				write(path, content)
				return false, "independent restoration refusal"
			end,
		}) do
			local seen = observe({ restore = restore })
			helpers.assert_eq(seen.receipt.complete, false)
			helpers.assert_eq(seen.receipt.private_source_restored, false)
			helpers.assert_eq(#seen.receipt.errors, 1)
			helpers.assert_true(seen.receipt.errors[1]:find("Owned source restoration refused: ", 1, true) ~= nil)
		end
	end)

	helpers.it("names the build stage that refused", function()
		refused({ build = function() return nil, "independent build refusal" end },
			"Native rule build refused: independent build refusal")
		refused({ merge = function() error("independent merge exception") end }, "independent merge exception")
	end)
end)
