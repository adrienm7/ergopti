--- tests/unit/ai/engine/streaming/test_stream_payload_cleanup_receipts.lua

--- ==============================================================================
--- MODULE: Streaming Payload Cleanup Receipts
--- DESCRIPTION:
--- Pins the admission rules of the payload cleanup owner: the ports it needs, the
--- identity a file must still have before its unlink, the release of a refused
--- unlink, and which refusals are reported while the exact debt is retained.
--- ==============================================================================

local helpers = require("tests.helpers")
local Cleanup = require("ai.engine.api.stream_payload_cleanup")

local eq = helpers.assert_eq
local PATH = "/owned/payload"

--- Runs a scenario over a controllable file port and a recording logger.
--- @param callback function Receives the state table.
local function with_files(callback)
	helpers.with_fresh_modules({ "core.fs.adapters.file_system" }, function()
		local s = { errors = {}, debug = {}, classified = {}, removals = {}, attributes = { mode = "file", dev = 1, ino = 2 } }
		package.loaded["core.fs.adapters.file_system"] = {
			classify_no_follow = function(path)
				s.classified[#s.classified + 1] = path
				if s.classify then return s.classify(#s.classified) end
				if s.attributes then return s.attributes, "ok" end
				return nil, "absent"
			end,
			remove_if_unchanged = function(path, expected, owner, admission)
				s.removals[#s.removals + 1] = { path = path, expected = expected, owner = owner }
				if s.before_admission then s.before_admission() end
				s.admitted = admission()
				if s.remove then return s.remove() end
				if not s.admitted then return false end
				s.attributes = nil
				return true
			end,
		}
		s.logger = {
			error = function(tag, message, ...)
				s.errors[#s.errors + 1] = tag .. ": " .. string.format(message, ...)
				if s.on_error then s.on_error() end
			end,
			debug = function(tag, message, ...)
				s.debug[#s.debug + 1] = tag .. ": " .. string.format(message, ...)
				if s.on_debug then s.on_debug() end
			end,
		}
		s.registry = Cleanup.new(s.logger, "fixture")
		function s.capture(identity, content, provider)
			return s.registry.capture(PATH, provider or function() return nil end,
				identity or { dev = 1, ino = 2 }, content or "payload")
		end
		callback(s)
	end)
end

--- Renders the one line the owner may log for a refusal category.
local function refusal(category)
	return "fixture: Streaming payload " .. category .. "; exact cleanup is retained for retry."
end

helpers.describe("stream payload cleanup: required ports", function()
	local function noop() end
	for _, case in ipairs({
		{ name = "a logger table", logger = "logger", needs = "canonical logger" },
		{ name = "logger.error", logger = { debug = noop }, needs = "canonical logger" },
		{ name = "logger.debug", logger = { error = noop }, needs = "canonical logger" },
		{ name = "a textual log identity", log = 5, needs = "backend log identity" },
		{ name = "a non-empty log identity", log = "", needs = "backend log identity" },
		{ name = "remove_if_unchanged", files = { classify_no_follow = noop }, needs = "exact file cleanup ports" },
		{ name = "classify_no_follow", files = { remove_if_unchanged = noop }, needs = "exact file cleanup ports" },
	}) do
		helpers.it("refuses to start without " .. case.name, function()
			helpers.with_fresh_modules({ "core.fs.adapters.file_system" }, function()
				package.loaded["core.fs.adapters.file_system"] = case.files
					or { classify_no_follow = noop, remove_if_unchanged = noop }
				local ok, detail = pcall(Cleanup.new, case.logger or { error = noop, debug = noop }, case.log or "fixture")
				eq(ok, false)
				helpers.assert_contains(tostring(detail), case.needs)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "a foreign path", path = 5, provider = noop, needs = "needs a pathname" },
		{ name = "an empty path", path = "", provider = noop, needs = "needs a pathname" },
		{ name = "a missing task provider", path = PATH, needs = "exact task provider" },
	}) do
		helpers.it("refuses to capture " .. case.name, function()
			with_files(function(s)
				local ok, detail = pcall(s.registry.capture, case.path, case.provider, { dev = 1, ino = 2 }, "payload")
				eq(ok, false)
				helpers.assert_contains(tostring(detail), case.needs)
			end)
		end)
	end
end)

helpers.describe("stream payload cleanup: the exact unlink", function()
	helpers.it("hands the admitted bytes and identity to the file port", function()
		with_files(function(s)
			local cleanup = s.capture()
			eq(cleanup(), true)
			eq(cleanup(), true, "a consumed receipt stays settled")
			eq(#s.removals, 1)
			eq(s.removals[1].path, PATH)
			eq(helpers.deep_equal(s.removals[1].expected, { status = "ok", content = "payload" }), true)
			eq(type(s.removals[1].owner), "function")
			eq(s.admitted, true)
			eq(#s.classified, 2)
			eq(s.classified[1], PATH)
			eq(s.classified[2], PATH)
			eq(#s.errors + #s.debug, 0, "an ordinary cleanup is silent")
			eq(s.registry.settle_pending(), true)
		end)
	end)

	helpers.it("keeps the identity it captured", function()
		with_files(function(s)
			local identity = { dev = 1, ino = 2 }
			local cleanup = s.capture(identity)
			identity.dev, identity.ino = 8, 9
			eq(cleanup(), true)
		end)
	end)

	for _, case in ipairs({
		{ name = "a directory", attributes = { mode = "directory", dev = 1, ino = 2 } },
		{ name = "another device", attributes = { mode = "file", dev = 5, ino = 2 } },
		{ name = "another inode", attributes = { mode = "file", dev = 1, ino = 5 } },
		{ name = "unreadable attributes", attributes = "foreign" },
		{ name = "a foreign identity", identity = "identity" },
		{ name = "an identity without device", identity = { ino = 2 }, attributes = { mode = "file", ino = 2 } },
		{ name = "an identity without inode", identity = { dev = 1 }, attributes = { mode = "file", dev = 1 } },
		{ name = "a textual device", identity = { dev = "1", ino = 2 }, attributes = { mode = "file", dev = "1", ino = 2 } },
		{ name = "a textual inode", identity = { dev = 1, ino = "2" }, attributes = { mode = "file", dev = 1, ino = "2" } },
		{ name = "a fractional device", identity = { dev = 1.5, ino = 2 }, attributes = { mode = "file", dev = 1.5, ino = 2 } },
		{ name = "a fractional inode", identity = { dev = 1, ino = 2.5 }, attributes = { mode = "file", dev = 1, ino = 2.5 } },
		{ name = "foreign admitted bytes", content = 5 },
	}) do
		helpers.it("never unlinks over " .. case.name, function()
			with_files(function(s)
				s.attributes = case.attributes or s.attributes
				eq(s.capture(case.identity, case.content)(), false)
				eq(#s.removals, 0)
				eq(#s.errors, 1)
				eq(s.errors[1], refusal("source identity unavailable or changed"))
			end)
		end)
	end

end)

helpers.describe("stream payload cleanup: inspection and admission of the unlink", function()
	for _, case in ipairs({
		{ name = "a raising inspection", classify = function() error("PRIVATE") end },
		{ name = "a contradictory absence", classify = function() return { mode = "file", dev = 1, ino = 2 }, "absent" end },
		{ name = "an unproven absence", classify = function() return nil, "error" end },
		{ name = "an unreadable status", classify = function() return { mode = "file", dev = 1, ino = 2 }, "error" end },
	}) do
		helpers.it("never unlinks after " .. case.name, function()
			with_files(function(s)
				s.classify = case.classify
				eq(s.capture()(), false)
				eq(#s.removals, 0)
				eq(s.errors[1], refusal("source identity unavailable or changed"))
				s.classify = nil
				eq(s.registry.settle_pending(), true)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "device", now = { mode = "file", dev = 5, ino = 2 } },
		{ name = "inode", now = { mode = "file", dev = 1, ino = 5 } },
		{ name = "kind", now = { mode = "directory", dev = 1, ino = 2 } },
		{ name = "attributes", now = "foreign" },
		{ name = "status", now = { mode = "file", dev = 1, ino = 2 }, status = "error" },
		{ name = "readability", raise = true },
	}) do
		helpers.it("refuses admission when the " .. case.name .. " changed before the unlink", function()
			with_files(function(s)
				s.before_admission = function()
					s.classify = function()
						if case.raise then error("PRIVATE") end
						return case.now, case.status or "ok"
					end
				end
				eq(s.capture()(), false)
				eq(s.admitted, false)
				eq(s.errors[1], refusal("unlink refused"))
			end)
		end)
	end
end)

helpers.describe("stream payload cleanup: a refused unlink with a release", function()
	helpers.it("settles through the release when the file is already gone", function()
		with_files(function(s)
			local releases = 0
			s.remove = function()
				return false, "directory sync refused", { removed = true }, function()
					releases = releases + 1
					return true
				end
			end
			local cleanup = s.capture()
			eq(cleanup(), false)
			eq(s.errors[1], refusal("unlink refused"))
			eq(releases, 0)
			eq(cleanup(), true)
			eq(releases, 1)
			eq(#s.removals, 1, "a file reported removed must not be unlinked again")
			eq(#s.classified, 2)
			eq(#s.debug, 1)
			eq(s.debug[1], "fixture: Retained streaming payload cleanup settled.")
			eq(s.registry.settle_pending(), true)
			eq(releases, 1)
		end)
	end)

	for _, case in ipairs({
		{ name = "a file still present", physical = { removed = false } },
		{ name = "a truthy but foreign receipt", physical = { removed = "yes" } },
		{ name = "no physical receipt", physical = "removed" },
	}) do
		helpers.it("unlinks again after the release with " .. case.name, function()
			with_files(function(s)
				local releases = 0
				s.remove = function()
					return false, "refused", case.physical, function() releases = releases + 1; return true end
				end
				local cleanup = s.capture()
				eq(cleanup(), false)
				s.remove = nil
				eq(cleanup(), true)
				eq(releases, 1)
				eq(#s.removals, 2)
				eq(s.attributes, nil)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "refused", release = function() return false end },
		{ name = "answered without a receipt", release = function() return "released" end },
		{ name = "raised", release = function() error("PRIVATE") end },
	}) do
		helpers.it("retains the release when it is " .. case.name, function()
			with_files(function(s)
				local release = case.release
				s.remove = function()
					return false, "refused", { removed = true }, function() return release() end
				end
				local cleanup = s.capture()
				eq(cleanup(), false)
				eq(cleanup(), false)
				eq(cleanup(), false)
				eq(#s.removals, 1)
				eq(#s.errors, 2, "each kind of refusal is reported once")
				eq(s.errors[2], refusal("cleanup release refused"))
				release = function() return true end
				eq(s.registry.settle_pending(), true)
				eq(#s.removals, 1)
			end)
		end)
	end

end)

helpers.describe("stream payload cleanup: a release already spent or unusable", function()
	helpers.it("spends the release once although the next unlink is refused too", function()
		with_files(function(s)
			local releases = 0
			s.remove = function()
				return false, "refused", { removed = false }, function() releases = releases + 1; return true end
			end
			local cleanup = s.capture()
			eq(cleanup(), false)
			s.remove = function() return false, "refused" end
			eq(cleanup(), false)
			eq(cleanup(), false)
			eq(releases, 1)
			eq(#s.removals, 3)
		end)
	end)

	helpers.it("ignores a release that cannot be called", function()
		with_files(function(s)
			s.remove = function() return false, "refused", { removed = true }, "release" end
			local cleanup = s.capture()
			eq(cleanup(), false)
			s.remove = nil
			eq(cleanup(), true)
			eq(#s.removals, 2)
		end)
	end)
end)

helpers.describe("stream payload cleanup: an unknown unlink outcome", function()
	for _, answer in ipairs({ "nothing", "a foreign receipt" }) do
		helpers.it("quarantines an unlink answering " .. answer, function()
			with_files(function(s)
				s.remove = function() if answer == "a foreign receipt" then return "removed" end end
				local cleanup = s.capture()
				eq(cleanup(), false)
				eq(s.errors[1], refusal("unlink outcome unknown"))
				eq(cleanup(), false)
				eq(#s.removals, 1)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "a present file", classify = function() return { mode = "file", dev = 1, ino = 2 }, "ok" end },
		{ name = "a contradictory absence", classify = function() return { mode = "file" }, "absent" end },
		{ name = "an unclassified absence", classify = function() return nil, "error" end },
		{ name = "a raising inspection", classify = function() error("PRIVATE") end },
	}) do
		helpers.it("stays quarantined over " .. case.name, function()
			with_files(function(s)
				s.remove = function() error("PRIVATE") end
				local cleanup = s.capture()
				eq(cleanup(), false)
				s.remove, s.classify = nil, case.classify
				eq(cleanup(), false)
				eq(#s.removals, 1, "an unlink of unknown effect is never repeated")
				eq(#s.errors, 1)
				eq(s.errors[1], refusal("unlink outcome unknown"))
				s.classify = function() return nil, "absent" end
				eq(cleanup(), true)
				eq(#s.debug, 1)
			end)
		end)
	end
end)

helpers.describe("stream payload cleanup: the task reading the payload", function()
	for _, case in ipairs({
		{ name = "a raising provider", provider = function() error("PRIVATE") end },
		{ name = "a provider raising without detail", provider = function() error(nil) end },
		{ name = "a task without settlement", provider = function() return {} end },
		{ name = "a foreign settlement", provider = function() return { isSettled = function() return "yes" end } end },
	}) do
		helpers.it("reports " .. case.name, function()
			with_files(function(s)
				local provider = case.provider
				local cleanup = s.capture(nil, nil, function() return provider() end)
				eq(cleanup(), false)
				eq(#s.classified, 0)
				eq(s.errors[1], refusal("settlement inspection refused"))
				provider = function() return nil end
				eq(s.registry.settle_pending(), true)
			end)
		end)
	end

	helpers.it("cannot be reentered while it unlinks", function()
		with_files(function(s)
			local cleanup, nested
			s.before_admission = function()
				s.before_admission = nil
				nested = cleanup()
			end
			cleanup = s.capture()
			eq(cleanup(), true)
			eq(nested, false)
			eq(#s.removals, 1)
		end)
	end)

	helpers.it("raises the failure of the diagnostic unchanged and stays retryable", function()
		with_files(function(s)
			s.remove = function() return false end
			s.on_error = function() error("diagnostic broke", 0) end
			local cleanup = s.capture()
			local ok, detail = pcall(cleanup)
			eq(ok, false)
			eq(detail, "diagnostic broke")
			s.remove = nil
			eq(cleanup(), true)
		end)
	end)

	helpers.it("waits silently for a running task and settles silently", function()
		with_files(function(s)
			local settled = false
			local cleanup = s.capture(nil, nil, function() return { isSettled = function() return settled end } end)
			eq(cleanup(), false)
			eq(s.registry.settle_pending(), false)
			settled = true
			eq(s.registry.settle_pending(), true)
			eq(#s.errors + #s.debug, 0)
		end)
	end)
end)

helpers.describe("stream payload cleanup: settling every retained payload", function()
	helpers.it("is settled when nothing is retained, captured or not", function()
		with_files(function(s)
			eq(s.registry.settle_pending(), true)
			s.capture()
			eq(s.registry.settle_pending(), true)
			eq(#s.classified, 0, "a payload whose cleanup never ran is still in use")
		end)
	end)

	helpers.it("needs every receipt to settle", function()
		with_files(function(s)
			local running = {}
			local function provider(name)
				return function() return { isSettled = function() return not running[name] end } end
			end
			running.first, running.second = true, true
			eq(s.capture(nil, nil, provider("first"))(), false)
			eq(s.capture(nil, nil, provider("second"))(), false)
			running.first = false
			eq(s.registry.settle_pending(), false)
			running.second = false
			eq(s.registry.settle_pending(), true)
		end)
	end)

	helpers.it("refuses a nested settlement and recovers after a raising one", function()
		with_files(function(s)
			local mode = "running"
			local nested
			local cleanup = s.capture(nil, nil, function()
				if mode == "nested" then nested = s.registry.settle_pending() end
				if mode == "refused" then error("PRIVATE") end
				return { isSettled = function() return mode == "settled" end }
			end)
			eq(cleanup(), false)
			mode = "nested"
			eq(s.registry.settle_pending(), false)
			eq(nested, false)
			mode = "refused"
			s.on_error = function() error("diagnostic broke", 0) end
			local ok, detail = pcall(s.registry.settle_pending)
			eq(ok, false)
			eq(tostring(detail):match("^[^\n]*"), "diagnostic broke")
			mode, s.on_error = "settled", nil
			eq(s.registry.settle_pending(), true)
		end)
	end)

	helpers.it("answers a settlement nested in its own report with a refusal", function()
		with_files(function(s)
			local nested
			s.remove = function() return false end
			local cleanup = s.capture()
			eq(cleanup(), false)
			s.remove = nil
			s.on_debug = function() nested = s.registry.settle_pending() end
			eq(s.registry.settle_pending(), true)
			eq(nested, false, "the outer settlement has not finished yet")
			eq(s.registry.settle_pending(), true)
		end)
	end)
end)
