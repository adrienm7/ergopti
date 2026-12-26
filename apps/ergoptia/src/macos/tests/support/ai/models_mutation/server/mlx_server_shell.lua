--- tests/support/ai/models_mutation/server/mlx_server_shell.lua

--- ==============================================================================
--- MODULE: MLX Server Shell Sandbox
--- DESCRIPTION:
--- Runs the shell commands the MLX server lifecycle emits, for real, inside one
--- throwaway folder. Only the programs that would read or signal the host are
--- replaced: ps, lsof, sleep, kill, date and the Python interpreter.
---
--- FEATURES & RATIONALE:
--- 1. Absolute paths stay the contract: the fakes are swapped in by rewriting
---    those paths in a copy of the command, never through PATH.
--- 2. No host signal: `kill` is a recording function; it reaches one process
---    only, the fake Python child the command itself started.
--- 3. Diagnostics: ps, lsof -ti and kill write to stderr, as they do for a process
---    that is gone, so a command that stops silencing them shows in its output.
--- 4. Stable names: the shell, its parent and the child are recorded as SELF,
---    PARENT and PYTHON, so a call log compares whole.
--- 5. Default signals: the command runs through libuv, which resets the signal
---    dispositions, so a suite started under nohup still delivers a hangup.
--- ==============================================================================

local M = {}

M.POSIX = package.config:sub(1, 1) == "/"

-- Processes of the default world: the wrapper, Hammerspoon, and an isolated child.
local GROUPS = {
	["-o pgid= -p SELF"] = "  700", ["-o pgid= -p PARENT"] = "  600", ["-o pgid= -p PYTHON"] = "  800",
}

-- Milliseconds after which a command that never stops is ended and reported.
local DEADLINE_MS = 30000

local PRELUDE = [==[
unset HF_HUB_DISABLE_XET HF_HUB_OFFLINE TRANSFORMERS_OFFLINE PYTHONUNBUFFERED
LOG="$ROOT/calls"
UNSCRIPTED=1
name() {
	local IFS=' '; local text=" $* "
	text=${text// $$ / SELF }; text=${text// $PPID / PARENT }
	if [ -n "$MLX_PID" ]; then text=${text// $MLX_PID / PYTHON }; fi
	text=${text# }; printf '%s' "${text% }"
}
record() { printf '%s\n' "$1" >> "$LOG"; }
answer() {
	local index=0 file
	while [ -f "$ROOT/answers/$index.key" ]; do
		if [ "$(/bin/cat "$ROOT/answers/$index.key")" = "$1" ]; then
			file="$ROOT/answers/$index.out"
			if [ -f "$ROOT/answers/$index.next" ]; then
				file=$(/usr/bin/head -1 "$ROOT/answers/$index.next")
				if [ "$(/usr/bin/wc -l < "$ROOT/answers/$index.next")" -gt 1 ]; then
					/usr/bin/tail -n +2 "$ROOT/answers/$index.next" > "$ROOT/answers/$index.tmp"
					/bin/mv "$ROOT/answers/$index.tmp" "$ROOT/answers/$index.next"
				fi
			fi
			. "$file"
			return $?
		fi
		index=$((index + 1))
	done
	return $UNSCRIPTED
}
noise() { printf 'noise of %s\n' "$1" >&2; }
query() { record "$1"; answer "$1"; }
fake_ps() { if [ "$1" = "-o" ]; then noise ps; fi; query "ps $(name "$@")"; }
fake_lsof() { if [ "$1" = "-ti" ]; then noise lsof; fi; query "lsof $(name "$@")"; }
fake_sleep() {
	record "sleep $(name "$@")"
	if [ -n "$WAIT_SIGNAL" ] && [ "$1" = "0.1" ]; then builtin kill "-$WAIT_SIGNAL" $$; fi
}
fake_date() {
	case $- in *m*) record "job control is still on" ;; esac
	record "date $(name "$@")"; printf '12:34:56\n'
}
fake_mkdir() { if [ -n "$MKDIR_SIGNAL" ]; then builtin kill "-$MKDIR_SIGNAL" $$; fi; /bin/mkdir "$@"; }
kill() {
	local call="kill $(name "$@")" target="${!#}" signal="$1" status
	record "$call"; noise kill
	if [ "$signal" = "-0" ]; then
		UNSCRIPTED=111; answer "alive $(name "$target")"; status=$?; UNSCRIPTED=1
		if [ "$status" -eq 111 ] && [ "$target" = "$MLX_PID" ]; then builtin kill -0 "$target" 2>/dev/null; return $?; fi
		return $status
	fi
	if [ -n "$MLX_PID" ] && { [ "$target" = "$MLX_PID" ] || [ "$target" = "-$MLX_PGID" ]; }; then
		if [ -z "$STUBBORN" ] || [ "$signal" = "-KILL" ]; then builtin kill -KILL "$MLX_PID" 2>/dev/null; fi
	fi
	return ${KILL_STATUS:-0}
}
]==]

local FAKE_KILL = [==[#!/bin/bash
printf 'xargs kill %s\n' "$*" >> "$ROOT/calls"
echo 'noise of xargs kill' >&2
]==]

local FAKE_PYTHON = [==[#!/bin/bash
{
	printf 'python'; printf ' <%s>' "$@"; printf '\n'
	printf 'env %s|%s|%s|%s|%s\n' "$HF_HUB_DISABLE_XET" "$HF_HUB_OFFLINE" "$TRANSFORMERS_OFFLINE" \
		"$PYTHONUNBUFFERED" "${PATH%%:/fixture/path*}"
	if [ "$(/bin/ps -o pgid= -p $$ | /usr/bin/tr -d ' ')" = "$$" ]; then printf 'env leads its own group\n'; fi
} >> "$ROOT/calls"
]==]





-- ===============================
-- ===============================
-- ======= 1/ File Helpers =======
-- ===============================
-- ===============================

--- Quotes one value for a POSIX shell.
--- @param value string
--- @return string
function M.quote(value)
	return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

--- Runs one fixture command.
--- @param command string
--- @return string output
function M.shell(command)
	local pipe = assert(io.popen(command .. " 2>&1"))
	local output = pipe:read("*a")
	assert(pipe:close(), "fixture command failed: " .. command .. "\n" .. output)
	return output
end

--- Reads a whole file, or nil when it is absent.
--- @param path string
--- @return string|nil
function M.read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = file:read("*a")
	file:close()
	return text
end

--- Writes a whole file.
--- @param path string
--- @param text string
function M.write(path, text)
	local file = assert(io.open(path, "wb"))
	assert(file:write(text))
	assert(file:close())
end

--- Creates an empty sandbox.
--- @return string root
function M.new_root()
	local root = os.tmpname()
	os.remove(root)
	M.shell("/bin/mkdir -p " .. M.quote(root .. "/tmp") .. " " .. M.quote(root .. "/bin") .. " "
		.. M.quote(root .. "/home") .. " " .. M.quote(root .. "/answers"))
	return root
end

--- Removes a sandbox.
--- @param root string
function M.dispose(root)
	M.shell("/bin/rm -rf " .. M.quote(root))
end





-- ============================
-- ============================
-- ======= 2/ Execution =======
-- ============================
-- ============================

--- Swaps the host programs of a command for the sandbox fakes.
--- @param root string
--- @param script string
--- @return string
local function rewrite(root, script)
	for _, swap in ipairs({
		{ "/tmp/mlx_", root .. "/tmp/mlx_" }, { "/tmp/ergopti_mlx_", root .. "/tmp/ergopti_mlx_" }, { "-x /usr/sbin/lsof", "-x " .. root .. "/bin/lsof" }, { "/usr/sbin/lsof", "fake_lsof" },
		{ "/bin/ps", "fake_ps" }, { "/bin/sleep", "fake_sleep" }, { "/bin/date", "fake_date" },
		{ "/bin/mkdir", "fake_mkdir" }, { "/bin/kill", root .. "/bin/kill" },
	}) do
		script = script:gsub(swap[1]:gsub("%p", "%%%0"), (swap[2]:gsub("%%", "%%%%")))
	end
	return script
end

--- Publishes the scripted answers of ps, lsof and process liveness.
--- @param root string
--- @param answers table call -> output, or a list of successive outputs. An
---   output is shell source when it starts with "!", text otherwise.
local function write_answers(root, answers)
	local index = 0
	for call, output in pairs(answers) do
		local base = root .. "/answers/" .. index
		M.write(base .. ".key", call)
		local list, names = type(output) == "table" and output or { output }, {}
		for step, text in ipairs(list) do
			names[step] = base .. "." .. step .. ".out"
			M.write(names[step], text:sub(1, 1) == "!" and text:sub(2) .. "\n"
				or "printf '%s\\n' " .. M.quote(text) .. "\n")
		end
		M.write(base .. ".next", table.concat(names, "\n") .. "\n")
		index = index + 1
	end
end

--- Runs one command with default signal dispositions and waits for its exit.
--- @param command string
--- @return number status
local function run_to_exit(command)
	local uv = require("luv")
	local status, handle, pid
	local deadline = uv.new_timer()
	handle, pid = uv.spawn("/bin/bash", { args = { "-c", command }, detached = true }, function(code)
		status = code
		handle:close()
		deadline:close()
	end)
	assert(handle, pid)
	local expired = false
	-- A timer counts from the loop's cached clock, which stands still while a
	-- long suite runs no loop: the deadline would already be over.
	uv.update_time()
	deadline:start(DEADLINE_MS, 0, function()
		expired = true
		uv.kill(-pid, "sigkill")
	end)
	while status == nil do uv.run("once") end
	uv.run("nowait")
	assert(not expired, "the command did not end by itself")
	return status
end

--- Runs one emitted command in a sandbox.
--- @param root string
--- @param script string Emitted shell source.
--- @param options table|nil { answers, python, env, shell, no_lsof }.
--- @return table run { status, output, calls }
function M.run(root, script, options)
	options = options or {}
	local answers = {}
	for call, output in pairs(GROUPS) do answers["ps " .. call] = output end
	for call, output in pairs(options.answers or {}) do answers[call] = output end
	write_answers(root, answers)
	M.write(root .. "/calls", "")
	M.write(root .. "/bin/kill", FAKE_KILL)
	if options.no_lsof ~= true then M.write(root .. "/bin/lsof", FAKE_KILL) end
	if options.python then
		M.write(root .. "/bin/my python", FAKE_PYTHON .. options.python .. "\n")
		M.shell("/bin/chmod 755 " .. M.quote(root .. "/bin/my python"))
	end
	M.shell("/bin/chmod 755 " .. M.quote(root .. "/bin/kill"))
	if options.no_lsof ~= true then M.shell("/bin/chmod 755 " .. M.quote(root .. "/bin/lsof")) end
	M.write(root .. "/script", PRELUDE .. rewrite(root, script))
	local command = "cd " .. M.quote(root) .. " && ROOT=" .. M.quote(root) .. " HOME=" .. M.quote(root .. "/home")
		.. " PATH=/fixture/path:$PATH " .. (options.env or "") .. " /bin/bash " .. M.quote(root .. "/script")
		.. " > " .. M.quote(root .. "/stdout") .. " 2>&1 < /dev/null"
	local status = run_to_exit(command)
	--- Hides the sandbox folder and the child's number.
	local function normalize(text)
		text = text:gsub(root:gsub("%p", "%%%0"), "ROOT")
		return (text:gsub("PID %d+ PGID 800%.", "PID PYTHON PGID 800."))
	end
	return {
		status = status,
		output = normalize(M.read(root .. "/stdout") or ""),
		calls = normalize(M.read(root .. "/calls") or ""),
	}
end

return M
