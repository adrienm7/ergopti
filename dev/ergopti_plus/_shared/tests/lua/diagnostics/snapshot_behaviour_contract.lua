--- _shared/tests/lua/diagnostics/snapshot_behaviour_contract.lua

--- ==============================================================================
--- TEST: Boot diagnostic snapshot, boundaries
--- DESCRIPTION:
--- The exact line, the home redaction edges, the git HEAD layouts and every
--- build stamp answer, over an in-memory file system.
--- ==============================================================================

local SHA = "0123456789abcdef0123456789abcdef01234567"
local SHORT = "012345678"

--- An in-memory file system over a path to text map.
local function fs(files)
	return { read = function(path) return files[path] end, exists = function(path) return files[path] ~= nil end }
end

--- The exact line and the home redaction.
local function formatting_cases(helpers, Snapshot)
	helpers.describe("boot snapshot: formatting", function()
		helpers.it("renders unknown, quoting and control characters", function()
			helpers.assert_eq(Snapshot.render_value(nil), "unknown")
			helpers.assert_eq(Snapshot.render_value(""), "unknown")
			helpers.assert_eq(Snapshot.render_value(false), "false")
			helpers.assert_eq(Snapshot.render_value(0), "0")
			helpers.assert_eq(Snapshot.render_value("a b"), '"a b"')
			helpers.assert_eq(Snapshot.render_value(" a"), '" a"')
			helpers.assert_eq(Snapshot.render_value("a\r\nb\tc"), '"a  b c"')
			helpers.assert_eq(Snapshot.render_value('say"x"'), "say'x'")
		end)

		helpers.it("lists every field in order, unknown when absent", function()
			local function line(values)
				local parts = {}
				for _, name in ipairs(Snapshot.FIELDS) do parts[#parts + 1] = name .. "=" .. (values[name] or "unknown") end
				return "Diagnostic snapshot (" .. table.concat(parts, " ") .. ")."
			end
			helpers.assert_eq(Snapshot.format({ driver = "linux", boot_ms = 5, extra = 1 }),
				line({ driver = "linux", boot_ms = "5" }))
			helpers.assert_eq(Snapshot.format(nil), line({}))
			helpers.assert_eq(#Snapshot.FIELDS, 18)
			helpers.assert_eq(Snapshot.MODULE, "Diagnostics")
		end)

		helpers.it("formats a ratio only from two numbers", function()
			helpers.assert_eq(Snapshot.features_ratio(0, 7), "0/7")
			helpers.assert_eq(Snapshot.features_ratio(nil, 7), nil)
			helpers.assert_eq(Snapshot.features_ratio(1, "7"), nil)
		end)

		helpers.it("replaces the home prefix only at a path boundary", function()
			helpers.assert_eq(Snapshot.redact_home("/home/u/x", "/home/u"), "~/x")
			helpers.assert_eq(Snapshot.redact_home("/home/u/x", "/home/u//"), "~/x")
			helpers.assert_eq(Snapshot.redact_home("/home/u", "/home/u"), "~")
			helpers.assert_eq(Snapshot.redact_home("/home/u2/x", "/home/u"), "/home/u2/x")
			helpers.assert_eq(Snapshot.redact_home("/opt/x", "/home/u"), "/opt/x")
			helpers.assert_eq(Snapshot.redact_home("/opt/x", "/"), "/opt/x")
			helpers.assert_eq(Snapshot.redact_home("/opt/x", ""), "/opt/x")
			helpers.assert_eq(Snapshot.redact_home("/opt/x", nil), "/opt/x")
			helpers.assert_eq(Snapshot.redact_home("", "/h"), nil)
			helpers.assert_eq(Snapshot.redact_home(5, "/h"), nil)
		end)
	end)
end

--- The git HEAD layouts.
local function head_cases(helpers, Snapshot)
	helpers.describe("boot snapshot: git HEAD", function()
		local function commit(files) return Snapshot.git_commit(fs(files), "/r/a/b") end

		helpers.it("reads a detached HEAD of at least nine digits", function()
			helpers.assert_eq(commit({ ["/r/.git/HEAD"] = "  " .. SHA .. "\n" }), SHORT)
			helpers.assert_eq(commit({ ["/r/.git/HEAD"] = SHORT }), SHORT)
			helpers.assert_eq(commit({ ["/r/.git/HEAD"] = "01234567" }), nil)
			helpers.assert_eq(commit({ ["/r/.git/HEAD"] = "garbage" }), nil)
			helpers.assert_eq(commit({ ["/r/.git/HEAD"] = "  \n" }), nil)
			helpers.assert_eq(commit({}), nil)
			helpers.assert_eq(Snapshot.git_commit(nil, "/r"), nil)
			helpers.assert_eq(Snapshot.git_commit({ exists = function() return true end }, "/r"), nil)
		end)

		helpers.it("follows a ref loose, then packed", function()
			local head = "ref: refs/heads/dev\n"
			helpers.assert_eq(commit({ ["/r/.git/HEAD"] = head, ["/r/.git/refs/heads/dev"] = SHA .. "\n" }), SHORT)
			local packed = "# pack-refs\n" .. string.rep("f", 40) .. " refs/heads/main\n" .. SHA .. " refs/heads/dev\n"
			helpers.assert_eq(commit({ ["/r/.git/HEAD"] = head, ["/r/.git/packed-refs"] = packed }), SHORT)
			helpers.assert_eq(commit({ ["/r/.git/HEAD"] = head, ["/r/.git/packed-refs"] = SHA .. " refs/heads/other\n" }), nil)
			helpers.assert_eq(commit({ ["/r/.git/HEAD"] = head, ["/r/.git/refs/heads/dev"] = "not-a-sha" }), nil)
			helpers.assert_eq(commit({ ["/r/.git/HEAD"] = head }), nil)
		end)

		helpers.it("finds a linked worktree's ref in its common directory, relative or absolute", function()
			local files = { ["/r/.git"] = "gitdir: /m/.git/worktrees/w\n", ["/m/.git/worktrees/w/HEAD"] = "ref: refs/heads/x\n" }
			files["/m/.git/worktrees/w/refs/heads/x"] = SHA
			helpers.assert_eq(commit(files), SHORT, "a ref the worktree holds itself")
			files["/m/.git/worktrees/w/refs/heads/x"] = nil
			files["/m/.git/worktrees/w/commondir"] = "../..\n"
			files["/m/.git/worktrees/w/../../refs/heads/x"] = SHA
			helpers.assert_eq(commit(files), SHORT)
			files["/m/.git/worktrees/w/../../refs/heads/x"] = nil
			files["/m/.git/worktrees/w/commondir"] = "/common\n"
			files["/common/packed-refs"] = SHA .. " refs/heads/x\n"
			helpers.assert_eq(commit(files), SHORT)
			files["/common/packed-refs"] = nil
			files["/common/refs/heads/x"] = SHA
			helpers.assert_eq(commit(files), SHORT)
		end)
	end)
end

--- Every build stamp answer.
local function stamp_cases(helpers, Snapshot)
	helpers.describe("boot snapshot: build stamp", function()
		helpers.it("parses the commit entry, spaces allowed", function()
			helpers.assert_eq({ Snapshot.parse_build_stamp("other=1\n  commit = " .. SHA .. "  \n") }, { SHORT })
			for _, text in ipairs({ "commit=" .. SHA:sub(2), "commit=" .. SHA .. "0", "commit=" .. SHA:sub(2) .. "g" }) do
				local commit, reason = Snapshot.parse_build_stamp(text)
				helpers.assert_eq(commit, nil, text)
				helpers.assert_contains(reason, "is not a full commit id")
			end
			helpers.assert_eq({ Snapshot.parse_build_stamp(nil) }, { nil, "the build stamp is not text" })
			helpers.assert_eq({ Snapshot.parse_build_stamp("") }, { nil, "the build stamp has no commit entry" })
		end)

		helpers.it("recognises only a checkout source", function()
			helpers.assert_eq(Snapshot.stamp_is_checkout("a=1\nsource=checkout\n"), true)
			helpers.assert_eq(Snapshot.stamp_is_checkout("source=release\nsource=checkout"), false)
			helpers.assert_eq(Snapshot.stamp_is_checkout("commit=x"), false)
			helpers.assert_eq(Snapshot.stamp_is_checkout(nil), false)
		end)

		helpers.it("answers build_commit for each input", function()
			helpers.assert_eq({ Snapshot.build_commit(nil, "/s") }, { nil, "no file reader", false })
			helpers.assert_eq({ Snapshot.build_commit({}, "/s") }, { nil, "no file reader", false })
			helpers.assert_eq({ Snapshot.build_commit(fs({}), "/s") }, { nil, nil, false })
			for _, root in ipairs({ "", 5 }) do
				helpers.assert_eq({ Snapshot.build_commit(fs({}), root) }, { nil, nil, false })
			end
			helpers.assert_eq({ Snapshot.build_commit(fs({ ["/s/build_stamp.txt"] = "commit=" .. SHA }), "/s/") },
				{ SHORT, nil, false })
			helpers.assert_eq({ Snapshot.build_commit(fs({ ["/s/build_stamp.txt"] = "commit=" .. SHA .. "\nsource=checkout" }), "/s") },
				{ SHORT, nil, true })
		end)

		helpers.it("parses a release version, dropping build metadata", function()
			for text, expected in pairs({ ["version=1.2.3"] = "1.2.3", ["version=1.2.3+77"] = "1.2.3",
				["a=1\nversion = 0.0.0-dev.12+b"] = "0.0.0-dev.12", ["version=1.2.3-rc-1.x"] = "1.2.3-rc-1.x" }) do
				helpers.assert_eq({ Snapshot.parse_build_version(text) }, { expected }, text)
			end
			for _, value in ipairs({ "1.2", "v1.2.3", "1.2.3-", "1.2.3rc", "1.2.3-a_b", "" }) do
				local version, reason = Snapshot.parse_build_version("version=" .. value)
				helpers.assert_eq(version, nil, value)
				helpers.assert_eq(reason, "the build stamp version '" .. value .. "' is not a release version")
			end
			helpers.assert_eq({ Snapshot.parse_build_version("commit=x") }, {})
			helpers.assert_eq({ Snapshot.parse_build_version(1) }, { nil, "the build stamp is not text" })
		end)

		helpers.it("answers build_version for each stamp", function()
			local function version(text) return { Snapshot.build_version(fs({ ["/s/build_stamp.txt"] = text }), "/s/") } end
			helpers.assert_eq(version("version=1.2.3"), { "1.2.3", nil, true })
			helpers.assert_eq(version("source=checkout"), { nil, nil, false })
			helpers.assert_eq(version("commit=" .. SHA), { nil,
				"the build stamp has no version entry: the package was not built by a release job", true })
			helpers.assert_eq(version("version=bad\nsource=checkout"),
				{ nil, "the build stamp version 'bad' is not a release version", true })
			helpers.assert_eq(version(nil), { nil, nil, false })
			helpers.assert_eq({ Snapshot.build_version({}, "/s") }, { nil, "no file reader", false })
			helpers.assert_eq({ Snapshot.build_version(fs({}), "") }, { nil, nil, false })
			helpers.assert_eq({ Snapshot.build_version(fs({}), nil) }, { nil, nil, false })
		end)

		helpers.it("resolves stamp, then checkout stamp as git, then HEAD, then unknown", function()
			local stamp = "/s/build_stamp.txt"
			local function resolve(files) return { Snapshot.resolve_commit(fs(files), "/s", "/r") } end
			helpers.assert_eq(resolve({ [stamp] = "commit=" .. SHA }), { SHORT, "build" })
			helpers.assert_eq(resolve({ [stamp] = "commit=" .. SHA .. "\nsource=checkout" }), { SHORT, "git" })
			helpers.assert_eq(resolve({ ["/r/.git/HEAD"] = SHA }), { SHORT, "git" })
			helpers.assert_eq(resolve({ [stamp] = "commit=1", ["/r/.git/HEAD"] = SHA }),
				{ "unknown", "unknown", "the build stamp commit '1' is not a full commit id" })
			helpers.assert_eq(resolve({}), { "unknown", "unknown",
				"no build_stamp.txt in the shared tree '/s' and '/r' is not inside a git checkout" })
		end)
	end)
end

return function(helpers)
	local Snapshot = require("diagnostics.engine.snapshot")

	formatting_cases(helpers, Snapshot)
	head_cases(helpers, Snapshot)
	stamp_cases(helpers, Snapshot)
end
