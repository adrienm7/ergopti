--- tests/unit/metrics/engine/storage/test_ledger_publication_steps.lua

--- ==============================================================================
--- MODULE: Each Step Of Putting A Regenerated Ledger In Place
--- DESCRIPTION:
--- What the publication answers at every step, and why it gives up: a flush, a
--- read back or a rename that refuses keeps the old ledger. The file ports and
--- the digest are stand-ins; the flush itself runs against a real file and
--- against a system that refuses it.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "metrics.engine.journal.ledger_publication"

--- A digest stream whose digest is the text it was fed.
local function stream(refusals)
	local fed = {}
	return {
		update = function(text)
			if refusals and refusals.update then return false end
			fed[#fed + 1] = text
			return true
		end,
		digest = function()
			if refusals and refusals.digest then return nil end
			return table.concat(fed)
		end,
	}
end

--- A publication of `text` over stand-in ports.
--- @param text string The bytes of the new file.
--- @param case table|nil What refuses or waits.
local function publication(text, case)
	case = case or {}
	local Publication = helpers.fresh_module(MODULE)
	Publication.VERIFY_BYTES_PER_STEP = 4
	local seen = { reads = {}, syncs = {}, renames = {}, done = {} }
	local made = 0
	local self = assert(Publication.new({
		source = "new", destination = "ledger", folder = "dir",
		digest_stream = function()
			made = made + 1
			return stream(made == 2 and case.read_back or nil)
		end,
		fs = {
			sync = function(path, done)
				seen.syncs[#seen.syncs + 1] = path
				seen.done[path] = done
				if not (case.wait and case.wait[path]) then done(not (case.refused and case.refused[path])) end
			end,
			read_range = function(_, offset, length)
				seen.reads[#seen.reads + 1] = { offset, length }
				if case.read then return case.read(offset, length) end
				return text:sub(offset + 1, offset + length)
			end,
			rename = function(source, destination)
				seen.renames[#seen.renames + 1] = { source, destination }
				return not case.no_rename
			end,
		},
	}))
	assert(self.append(text))
	return self, seen
end

--- Steps until the publication stops answering "more".
local function finish(self, size)
	for _ = 1, 20 do
		local status, reason = self.step(size)
		if status ~= "more" then return status, reason end
	end
	return "more"
end

helpers.describe("ledger publication: opening one", function()
	helpers.it("is refused, with the digest's reason, without two streaming digests", function()
		local Publication = helpers.fresh_module(MODULE)
		for _, refused_call in ipairs({ 1, 2 }) do
			for _, case in ipairs({ { "no sha256 here", "no sha256 here" }, { false, "no streaming digest" } }) do
				local calls = 0
				local self, reason = Publication.new({ fs = {}, digest_stream = function()
					calls = calls + 1
					if calls == refused_call then return nil, case[1] or nil end
					return stream()
				end })
				helpers.assert_nil(self)
				helpers.assert_eq(reason, case[2])
			end
		end
	end)
end)

helpers.describe("ledger publication: what each step answers", function()
	helpers.it("reads the flushed file back in slices, renames it and flushes the folder", function()
		local self, seen = publication("abcdefghi")
		helpers.assert_eq(self.step(9), "more")
		helpers.assert_eq(self.step(9), "more")
		helpers.assert_eq(seen.renames, {})
		helpers.assert_eq(self.step(9), "done")
		helpers.assert_eq(seen.reads, { { 0, 4 }, { 4, 4 }, { 8, 1 } })
		helpers.assert_eq(seen.renames, { { "new", "ledger" } })
		helpers.assert_eq(seen.syncs, { "new", "dir" })
		helpers.assert_eq(self.step(9), "done", "a later step changes nothing")
		helpers.assert_eq(#seen.renames, 1)
	end)

	helpers.it("reads nothing of an empty file", function()
		local self, seen = publication("")
		helpers.assert_eq(self.step(0), "done")
		helpers.assert_eq(seen.reads, {})
	end)

	helpers.it("waits for the flush of the new file before reading it", function()
		local self, seen = publication("abc", { wait = { new = true } })
		helpers.assert_eq(self.step(3), "more")
		helpers.assert_eq(self.step(3), "more")
		helpers.assert_eq(seen.reads, {})
		helpers.assert_eq(seen.syncs, { "new" }, "one flush is asked")
		seen.done.new(true)
		helpers.assert_eq(self.step(3), "done")
	end)

	helpers.it("waits for the folder flush, and takes a refused one as done", function()
		local self, seen = publication("abc", { wait = { dir = true } })
		helpers.assert_eq(self.step(3), "more")
		helpers.assert_eq(self.step(3), "more")
		seen.done.dir(false)
		helpers.assert_eq(self.step(3), "done")
	end)

	local REFUSALS = {
		{ "a refused flush", { refused = { new = true } }, "the regenerated ledger could not be flushed to disk" },
		{ "a slice that cannot be read", { read = function() return nil end } },
		{ "a slice read short", { read = function() return "ab" end } },
		{ "a slice the digest refuses", { read_back = { update = true } } },
		{ "a digest that cannot be taken", { read_back = { digest = true } } },
		{ "bytes that changed", { read = function(_, length) return string.rep("z", length) end } },
		{ "a refused rename", { no_rename = true }, "cannot publish the regenerated ledger" },
	}
	for _, refusal in ipairs(REFUSALS) do
		helpers.it("gives up on " .. refusal[1] .. " and says why", function()
			local self, seen = publication("abcdefghi", refusal[2])
			local status, reason = finish(self, 9)
			helpers.assert_eq(status, "failed")
			helpers.assert_eq(reason, refusal[3] or "the regenerated ledger is not what was written")
			helpers.assert_eq(#seen.renames, refusal[2].no_rename and 1 or 0)
		end)
	end
end)

helpers.describe("ledger publication: flushing to disk", function()
	--- Every answer a flush gives over a stand-in system, and what it closed.
	local function flushed(uv)
		local Publication = helpers.fresh_module(MODULE)
		local saved = package.loaded.luv
		local answers, closed = {}, {}
		uv.fs_close = uv.fs_close or function(descriptor)
			closed[#closed + 1] = descriptor
			return true
		end
		local close = uv.fs_close
		uv.fs_close = function(descriptor)
			local result = close(descriptor)
			if closed[#closed] ~= descriptor then closed[#closed + 1] = descriptor end
			return result
		end
		package.loaded.luv = uv
		local ok, reason = pcall(Publication.sync, "file", function(flag) answers[#answers + 1] = flag end)
		package.loaded.luv = saved
		assert(ok, reason)
		return answers, closed
	end

	helpers.it("flushes a real file and answers no for a file that is not there", function()
		local Publication = helpers.fresh_module(MODULE)
		local path = os.tmpname()
		local answers = {}
		Publication.sync(path, function(flag) answers[#answers + 1] = flag end)
		require("luv").run()
		os.remove(path)
		Publication.sync(path, function(flag) answers[#answers + 1] = flag end)
		helpers.assert_eq(answers, { true, false })
	end)

	helpers.it("answers no once when the file cannot be opened", function()
		for _, open in ipairs({ function() return nil end, function() error("too many files") end }) do
			local asked = false
			local answers = flushed({ fs_open = open, fs_fsync = function() asked = true return true end })
			helpers.assert_eq(answers, { false })
			helpers.assert_eq(asked, false, "nothing is flushed")
		end
	end)

	helpers.it("answers no once and closes the file when the flush cannot start", function()
		for _, fsync in ipairs({ function() return nil end, function() error("refused") end }) do
			local answers, closed = flushed({ fs_open = function() return 7 end, fs_fsync = fsync })
			helpers.assert_eq(answers, { false })
			helpers.assert_eq(closed, { 7 })
		end
	end)

	helpers.it("answers yes only when the flush and the close both succeeded", function()
		local cases = { { nil, true, true }, { "EIO", true, false }, { nil, false, false } }
		for _, case in ipairs(cases) do
			local answers = flushed({
				fs_open = function() return 7 end,
				fs_fsync = function(_, done) done(case[1]) return {} end,
				fs_close = function() return case[2] end,
			})
			helpers.assert_eq(answers, { case[3] })
		end
	end)
end)
