--- tests/unit/updater/engine/archive/test_artifact_backend.lua

--- ==============================================================================
--- MODULE: Native Artifact Backend Tests
--- DESCRIPTION:
--- The exact system calls behind the retained output, and the refusal of every
--- host that cannot give the fixed publication component with a proven clock.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.archive.artifact_world")

-- O_TMPFILE | O_RDWR | O_CLOEXEC | O_NOFOLLOW: anonymous and never inherited.
local OPEN_FLAGS = 4259840 + 2 + 524288 + 131072

--- Reserves and begins one lease of the public native backend.
local function native(world, owned)
	local factory = owned and owned() or world.Output.native()
	local lease, refusal = factory.reserve("/dir", {}, function() return true end, 100)
	return lease, refusal
end

local function bound(world)
	local lease = assert(native(world))
	local ticket = assert(lease:begin())
	assert(lease:bind(ticket, World.owner({ on_settled = nil }) and {
		is_settled = function() return false end, on_settled = function() return true end }))
	return lease, ticket
end

helpers.describe("Native archive output ports", function()
	helpers.it("opens an anonymous private file in the given directory", function()
		World.run(nil, function(world)
			assert(native(world))
			helpers.assert_eq(world.args.open, { "/dir", OPEN_FLAGS, 384 })
			helpers.assert_true(#world.cdefs > 0)
			helpers.assert_eq(world.armed, 100)
		end)
	end)

	helpers.it("accepts descriptor zero and refuses a negative one with its errno name", function()
		World.run(function(w) w.on.open = function() return 0 end end, function(world)
			helpers.assert_not_nil((native(world)))
		end)
		local names = { [1] = "EPERM", [13] = "EACCES", [28] = "ENOSPC", [30] = "EROFS", [122] = "EDQUOT" }
		for code, name in pairs(names) do
			World.run(function(w)
				w.on.open = function() return -1 end
				w.errno = code
			end, function(world)
				local lease, refusal = native(world)
				helpers.assert_nil(lease)
				helpers.assert_eq(refusal.native_errno, name)
				helpers.assert_eq(refusal.failure_provenance, "verified")
			end)
		end
		World.run(function(w)
			w.on.open = function() return -1 end
			w.errno = 2
		end, function(world)
			local _, refusal = native(world)
			helpers.assert_nil(refusal.native_errno)
			helpers.assert_eq(refusal.failure_provenance, "unknown")
		end)
	end)

	helpers.it("truncates the exact descriptor and fails when the system does", function()
		World.run(nil, function(world)
			local lease = assert(native(world))
			helpers.assert_not_nil(lease:begin())
			helpers.assert_eq(world.args.ftruncate, { 7, 0 })
		end)
		World.run(function(w) w.on.ftruncate = function() return -1 end end, function(world)
			local lease = assert(native(world))
			helpers.assert_nil(lease:begin())
			helpers.assert_eq(world.calls.close, 1)
		end)
	end)

	helpers.it("writes at the exact offset and names only a typed libuv error", function()
		local cases = { { "ENOSPC: no space left on device", "ENOSPC" }, { "EIO", "EIO" },
			{ "E2BIG: list", "E2BIG" }, { "no space: ENOSPC" }, { "enospc: low" }, { "EIO here" },
			{ { "EIO" } } }
		for _, case in ipairs(cases) do
			World.run(nil, function(world)
				local lease, ticket = bound(world)
				assert(lease:write(ticket, "abc", function() end))
				local write = world.writes[1]
				helpers.assert_eq({ write.fd, write.chunk, write.offset }, { 7, "abc", 0 })
				write.ack(case[1])
				helpers.assert_eq(lease:failure(ticket).native_errno, case[2])
			end)
		end
		World.run(nil, function(world)
			local lease, ticket = bound(world)
			assert(lease:write(ticket, "abc", function() end))
			world.writes[1].ack(nil, 3)
			helpers.assert_eq(lease:bytes(ticket), 3)
			helpers.assert_nil(lease:failure(ticket))
		end)
	end)

end)

helpers.describe("Native archive output closure and ownership", function()
	helpers.it("treats only a zero close as closed", function()
		for status, settled in pairs({ [0] = true, [-1] = false }) do
			World.run(function(w) w.on.close = function() return status end end, function(world)
				local lease = assert(native(world))
				lease:cancel()
				world.timer.ack()
				helpers.assert_eq(world.args.close, { 7 })
				helpers.assert_eq(lease:is_settled(), settled)
			end)
		end
	end)

	helpers.it("refuses another operating system", function()
		World.run(nil, function(world)
			world.ffi.os = "OSX"
			local ok, err = pcall(world.Output.native)
			helpers.assert_true(not ok and tostring(err):find("archive output requires Linux", 1, true) ~= nil)
		end)
	end)

	helpers.it("lets the registry own allocation only with both private ports", function()
		World.run(nil, function(world)
			local function open() return 33 end
			local function retain() return true end
			for _, pair in ipairs({ { nil, retain }, { open, nil }, { "open", retain } }) do
				local ok, err = pcall(world.Output.native_with_owned_open, pair[1], pair[2])
				helpers.assert_true(not ok and tostring(err):find(
					"private archive allocation and retention ports required", 1, true) ~= nil)
			end
			local retained
			local lease = native(world, function()
				return world.Output.native_with_owned_open(open, function(value) retained = value; return true end)
			end)
			helpers.assert_true(rawequal(lease, retained))
			helpers.assert_nil(world.calls.open)
			lease:begin()
			helpers.assert_eq(world.args.ftruncate, { 33, 0 })
		end)
	end)
end)

local function refused(configure, reason)
	World.run(configure, function(world)
		local factory, refusal = world.Output.native_artifact(World.BASENAME)
		helpers.assert_nil(factory)
		helpers.assert_eq(refusal, { cause = "unknown", message_key = "network.failure.unknown",
			capability_reason = reason or "native_archive_component_unavailable" })
	end)
end
local function available(configure)
	World.run(configure, function(world)
		helpers.assert_not_nil((world.Output.native_artifact(World.BASENAME)))
	end)
end

helpers.describe("Native artifact capability", function()
	helpers.it("loads only the installed library of this driver", function()
		World.run(nil, function(world)
			assert(world.Output.native_artifact(World.BASENAME))
			helpers.assert_eq(world.args.load, { "/driver/bin/libergopti_archive_publication.so" })
		end)
		refused(function(w) w.on.load = function() error("not installed") end end)
	end)

	helpers.it("requires Linux, the high resolution libuv clock and ABI one", function()
		World.run(nil, function(world)
			world.ffi.os = "OSX"
			helpers.assert_nil((world.Output.native_artifact(World.BASENAME)))
		end)
		World.run(nil, function(world)
			world.uv.hrtime = nil
			helpers.assert_nil((world.Output.native_artifact(World.BASENAME)))
		end)
		for _, name in ipairs({ "has_hires", "backend" }) do
			World.run(nil, function(world)
				world.monotonic[name] = nil
				helpers.assert_nil((world.Output.native_artifact(World.BASENAME)))
			end)
		end
		refused(function(w) w.on.has_hires = function() return false end end)
		refused(function(w) w.on.backend = function() return "os.time" end end)
		refused(function(w) w.on.abi_version = function() return 2 end end)
	end)

	helpers.it("requires every symbol, the disposition cleanup alone being optional", function()
		for _, name in ipairs({ "abi_version", "clock_ms", "create_directory", "allocate_output", "stage",
			"commit", "copy_display_path", "cleanup", "descriptors_closed", "named_remaining",
			"dispose_unpublished", "allocate_reader" }) do
			refused(function(w) w.missing[name] = "error" end)
		end
		available(function(w) w.missing.cleanup_with_disposition = "error" end)
		available(function(w) w.missing.cleanup_with_disposition = "nil" end)
	end)

	helpers.it("requires the native clock inside the surrounding libuv readings", function()
		local function clock(native_now, readings)
			return function(w)
				w.on.clock_ms = function() return native_now end
				local index = 0
				w.on.hrtime = function()
					index = index + 1
					return (readings[index] or readings[#readings]) * 1e6
				end
			end
		end
		available(clock(5, { 5, 5 }))
		available(clock(0, { 0, 0 }))
		refused(clock(4, { 5, 6 }))
		refused(clock(999999.5, { 1000000, 1000000 }))
		refused(clock(7, { 5, 6 }))
		refused(clock(-1, { -2, 6 }))
		refused(clock(0 / 0, { 5, 6 }))
		refused(clock(5, { 0 / 0, 6 }))
		refused(clock(5, { 4, 0 / 0 }))
		refused(clock(5, { 4, math.huge }))
		refused(clock(5, { -math.huge, 6 }))
	end)

end)

helpers.describe("Native artifact allocation parent and name", function()
	helpers.it("allocates under TMPDIR, /tmp by default, and only an absolute path", function()
		local Steps = require("tests.unit.updater.engine.archive.artifact_steps")
		for _, case in ipairs({ { nil, "/tmp" }, { "/var/private", "/var/private" } }) do
			World.run(function(w) w.env.TMPDIR = case[1] end, function(world)
				Steps.reserve(world)
				helpers.assert_eq(world.args.create_directory[1], case[2])
			end)
		end
		refused(function(w) w.env.TMPDIR = "relative/tmp" end)
		refused(function(w) w.env.TMPDIR = "" end)
		refused(function(w) w.env.TMPDIR = "/tmp\0x" end)
	end)

	helpers.it("accepts only a plain file name", function()
		World.run(nil, function(world)
			for _, name in ipairs({ 5, "", "a\0b", "\0a", "a/b", "/a", ".", ".." }) do
				local factory, refusal = world.Output.native_artifact(name)
				helpers.assert_nil(factory, tostring(name))
				helpers.assert_eq(refusal.capability_reason, "invalid_native_archive_name")
			end
			local factory, refusal = world.Output.native_artifact(nil)
			helpers.assert_nil(factory)
			helpers.assert_eq(refusal.capability_reason, "invalid_native_archive_name")
			helpers.assert_nil(world.calls.load)
			helpers.assert_not_nil((world.Output.native_artifact("...")))
		end)
	end)

	helpers.it("requires a target able to create and seal owned output", function()
		for _, name in ipairs({ "create", "seal_owned" }) do
			World.run(nil, function(world)
				package.loaded["core.network.engine.http_output_target"][name] = nil
				local factory, refusal = world.Output.native_artifact(World.BASENAME)
				helpers.assert_nil(factory)
				helpers.assert_eq(refusal.capability_reason, "owned_archive_sealing_unavailable")
			end)
		end
	end)
end)

helpers.describe("Pinned Ollama artifact identity", function()
	local Steps = require("tests.unit.updater.engine.archive.artifact_steps")
	local function asset(changes)
		local value = {}
		for key, item in pairs(Steps.ASSET) do value[key] = item end
		for key, item in pairs(changes) do value[key] = item or nil end
		return value
	end
	local function arm(changes)
		local value = asset({ key = "linux-arm64", name = "ollama-linux-arm64.tar.zst" })
		value.url = (value.url:gsub("amd64", "arm64"))
		for key, item in pairs(changes or {}) do value[key] = item end
		return value
	end

	helpers.it("accepts the two exact release assets", function()
		World.run(nil, function(world)
			helpers.assert_not_nil((world.Output.native_ollama_artifact(Steps.ASSET)))
			helpers.assert_not_nil((world.Output.native_ollama_artifact(arm())))
			helpers.assert_not_nil((world.Output.native_ollama_artifact(asset({ bytes = 9007199254740991 }))))
			helpers.assert_not_nil((world.Output.native_ollama_artifact(asset({ bytes = 1 }))))
		end)
	end)

	helpers.it("refuses every other identity before loading anything", function()
		World.run(nil, function(world)
			local refused = {
				asset({ key = "linux-386" }), asset({ name = "ollama-linux-arm64.tar.zst" }),
				asset({ key = false, name = false }), asset({ version = 123 }), asset({ version = "1.2" }),
				asset({ version = "v1.2.3" }), asset({ version = "1.2.3-rc" }),
				asset({ url = "https://evil.invalid/ollama-linux-amd64.tar.zst" }),
				asset({ sha256 = false }), asset({ sha256 = World.DIGEST:sub(2) }),
				asset({ sha256 = World.DIGEST:upper() }), asset({ sha256 = World.DIGEST:sub(2) .. "g" }),
				asset({ sha256 = "g" .. World.DIGEST:sub(2) }), asset({ bytes = "3" }), asset({ bytes = 0 }),
				asset({ bytes = -3 }), asset({ bytes = 1.5 }), asset({ bytes = math.huge }),
				asset({ bytes = 0 / 0 }), asset({ bytes = 9007199254740992 }),
			}
			for _, version in ipairs({ "1.2", "v1.2.3", "1.2.3-rc", "1.2.3.4" }) do
				local url = Steps.ASSET.url:gsub("v1%.2%.3", "v" .. version)
				refused[#refused + 1] = asset({ version = version, url = url })
			end
			for index, value in ipairs(refused) do
				local factory, refusal = world.Output.native_ollama_artifact(value)
				helpers.assert_nil(factory, "case " .. index)
				helpers.assert_eq(refusal.capability_reason, "invalid_pinned_ollama_asset", "case " .. index)
			end
			for _, value in ipairs({ "asset", 5 }) do
				local _, refusal = world.Output.native_ollama_artifact(value)
				helpers.assert_eq(refusal.capability_reason, "invalid_pinned_ollama_asset")
			end
			helpers.assert_nil(world.calls.load)
		end)
	end)
end)
