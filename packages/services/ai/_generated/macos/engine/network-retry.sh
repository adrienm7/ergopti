#!/bin/bash
# ai/engine/network-retry.sh

# ============================================================================
# MODULE: Shared Bootstrap Network Policy
# DESCRIPTION:
# Owns the bounded retry and curl policy used by every macOS LLM bootstrap,
# and the network settings every download child receives on a managed
# (company) Mac: the system relay of `scutil --proxy` as HTTPS_PROXY,
# HTTP_PROXY and NO_PROXY (loopback always excluded), and the system trust
# store, where a company installs its inspection certificate. No CA file is
# ever handed to a child, and an inherited SSL_CERT_FILE or SSL_CERT_DIR is
# dropped: uv loads the keychain's roots (UV_SYSTEM_CERTS), Apple's curl and
# Python's truststore read it already. Callers provide
# log_info() and log_error() before invoking retry_network() or
# apply_system_network().
# ============================================================================

# EX_CONFIG: the client cannot apply the configured native route. It does not
# identify a PAC evaluation failure, and callers must not infer one from it.
OPAQUE_NETWORK_REFUSAL_EXIT_CODE=78
# The user's proxy override (Issue #101 point 2; the Lua prelude validates it
# with core/network/engine/proxy_override.lua and exports ERGOPTI_PROXY_OVERRIDE). It is
# applied before the inherited route is captured, so a relay becomes the
# explicit route every activation below keeps, and no PAC, WPAD or system lookup
# runs; "direct" drops every relay and the activations never read the system
# settings. Empty means automatic: nothing below changes. A set override is
# exported so an installer script sourcing this file again sees the same one.
OPAQUE_NETWORK_ROUTE_OVERRIDE=""

# Leaves no relay for this shell's children: every relay variable goes and every
# host is excluded, so nothing inherited applies. The direct override and a
# refused sign-in both need exactly this; the names are the shared policy's.
clear_proxy_environment() {
	unset http_proxy HTTP_PROXY https_proxy HTTPS_PROXY all_proxy ALL_PROXY
	export NO_PROXY="*" no_proxy="*"
}

case "${ERGOPTI_PROXY_OVERRIDE:-}" in
	"") ;;
	direct)
		OPAQUE_NETWORK_ROUTE_OVERRIDE=direct
		export ERGOPTI_PROXY_OVERRIDE
		clear_proxy_environment
		;;
	http://*|https://*|socks5://*|socks5h://*)
		OPAQUE_NETWORK_ROUTE_OVERRIDE=relay
		export ERGOPTI_PROXY_OVERRIDE
		unset all_proxy ALL_PROXY
		export https_proxy="$ERGOPTI_PROXY_OVERRIDE" HTTPS_PROXY="$ERGOPTI_PROXY_OVERRIDE"
		export http_proxy="$ERGOPTI_PROXY_OVERRIDE" HTTP_PROXY="$ERGOPTI_PROXY_OVERRIDE"
		;;
	*)
		# The prelude never exports another value; refuse rather than guess.
		OPAQUE_NETWORK_ROUTE_OVERRIDE=invalid
		;;
esac
# Capture the caller's route before the default/native-curl activation exports
# system static values. Those exports cannot later become an explicit override.
OPAQUE_NETWORK_INHERITED_HTTPS_ROUTE="${https_proxy:-${HTTPS_PROXY:-${all_proxy:-${ALL_PROXY:-}}}}"

NETWORK_MAX_RETRIES=6
NETWORK_BASE_BACKOFF_SEC=5
CURL_CONNECT_TIMEOUT_SEC=30
CURL_MAX_TIME_SEC=600
CURL_RETRY_COUNT=5
CURL_RETRY_DELAY_SEC=5
CURL_RETRY_MAX_TIME_SEC=300

# The stages of the native route lookup after which a download goes direct
# instead of refusing: the automatic configuration (PAC, WPAD) could not be
# fetched or evaluated, which is not a route decision. Projected from
# proxy_policy.json "pac_unavailable_fallback" (test-managed-proxy-route-contract.cjs
# pins the copy). An explicit inherited relay never reaches the lookup, and a
# relay the PAC names that then fails is never retried direct.
PAC_UNAVAILABLE_FALLBACK_STAGES="native_proxy_lookup native_proxy_budget native_proxy_candidates native_pac_download native_pac_evaluation native_proxy_routes native_wpad_discovery native_route_empty"
# Read by the Lua callers before the admission line, to name both causes when
# the direct attempt fails too (ai/engine/api/opaque_network_admission.lua).
PAC_DIRECT_FALLBACK_MARKER="__ERGOPTI_PAC_DIRECT_FALLBACK_V1__:"
# Set to the stage once this script went direct after an unusable PAC.
OPAQUE_NETWORK_PAC_FALLBACK_STAGE=""
PAC_FALLBACK_OUTCOME_REPORTED=""

# Whether a failed lookup stage lets the download go direct.
pac_unavailable_fallback_applies() {
	local stage="$1" candidate
	[ -n "$stage" ] || return 1
	for candidate in $PAC_UNAVAILABLE_FALLBACK_STAGES; do
		[ "$candidate" = "$stage" ] && return 0
	done
	return 1
}

# Sends this script's downloads direct after an unusable automatic configuration,
# with one warning naming the stage that gave up. Nothing the system named is
# exported, so no relay variable survives; loopback stays excluded by the caller.
apply_pac_direct_fallback() {
	local stage="$1"
	unset HTTPS_PROXY https_proxy
	export OPAQUE_NETWORK_PAC_FALLBACK_STAGE="$stage"
	printf '%s%s\n' "$PAC_DIRECT_FALLBACK_MARKER" "$stage" >&2
	# A caller without log_warn gets the level spelled in the line itself.
	if declare -F log_warn >/dev/null; then
		log_warn "The automatic network configuration could not be used ($stage). Trying a direct connection."
	else
		log_info "WARNING: The automatic network configuration could not be used ($stage). Trying a direct connection."
	fi
}

# Reports, once, whether the direct attempt that replaced an unusable automatic
# configuration worked. A no-op when no fallback happened.
report_pac_fallback_outcome() {
	local outcome="$1" cause="${2:-}"
	[ -n "$OPAQUE_NETWORK_PAC_FALLBACK_STAGE" ] && [ -z "$PAC_FALLBACK_OUTCOME_REPORTED" ] || return 0
	PAC_FALLBACK_OUTCOME_REPORTED=1
	if [ "$outcome" = success ]; then
		log_info "The direct connection worked after the automatic network configuration failed ($OPAQUE_NETWORK_PAC_FALLBACK_STAGE)."
	else
		log_error "The automatic network configuration was unreachable ($OPAQUE_NETWORK_PAC_FALLBACK_STAGE) and the direct connection failed ($cause)."
	fi
}

# Runs an exact command with bounded exponential backoff.
retry_network() {
	local attempt=1
	local backoff="$NETWORK_BASE_BACKOFF_SEC"
	local rc=1
	while [ "$attempt" -le "$NETWORK_MAX_RETRIES" ]; do
		if "$@"; then
			report_pac_fallback_outcome success
			return 0
		else
			rc=$?
		fi
		if [ "$rc" -eq "$OPAQUE_NETWORK_REFUSAL_EXIT_CODE" ]; then
			# The same settings would be refused again: retrying only delays the error.
			log_error "Network attempt $attempt/$NETWORK_MAX_RETRIES refused by the configured network route (code $rc) -- not retrying."
			report_pac_fallback_outcome failure "code $rc"
			return "$rc"
		fi
		if [ "$attempt" -ge "$NETWORK_MAX_RETRIES" ]; then
			log_error "Network attempt $attempt/$NETWORK_MAX_RETRIES failed (code $rc) -- giving up."
			report_pac_fallback_outcome failure "code $rc"
			return "$rc"
		fi
		log_info "Network attempt $attempt/$NETWORK_MAX_RETRIES failed (code $rc) -- retrying in ${backoff}s."
		sleep "$backoff"
		attempt=$((attempt + 1))
		backoff=$((backoff * 2))
	done
	return 1
}

# A large archive on a slow link needs longer than CURL_MAX_TIME_SEC, and a
# restart from zero after each timeout never finishes: an attempt ends only
# when the transfer stalls below this rate for this long.
CURL_STALL_BYTES_PER_SEC=1024
CURL_STALL_SEC=60

# Applies one canonical bounded curl policy before caller-specific arguments.
curl_resilient() {
	curl -LsSf \
		--connect-timeout "$CURL_CONNECT_TIMEOUT_SEC" \
		--max-time "$CURL_MAX_TIME_SEC" \
		--retry "$CURL_RETRY_COUNT" \
		--retry-delay "$CURL_RETRY_DELAY_SEC" \
		--retry-max-time "$CURL_RETRY_MAX_TIME_SEC" \
		--retry-all-errors \
		"$@"
}

# Downloads a large archive into the file named by "-o", resuming the bytes a
# previous attempt already wrote. The caller verifies the complete file.
curl_resumable() {
	curl -LsSf \
		--connect-timeout "$CURL_CONNECT_TIMEOUT_SEC" \
		--speed-limit "$CURL_STALL_BYTES_PER_SEC" \
		--speed-time "$CURL_STALL_SEC" \
		--retry "$CURL_RETRY_COUNT" \
		--retry-delay "$CURL_RETRY_DELAY_SEC" \
		--retry-max-time "$CURL_RETRY_MAX_TIME_SEC" \
		--retry-all-errors \
		--continue-at - \
		"$@"
}

# A bundle download crosses the signed native request boundary for each full
# URL, including redirects. Explicit inherited routes keep the caller's curl
# selection; they never silently become a different system-selected route.
# The caller owns the private destination and the pinned complete asset.
managed_bootstrap_json_string() {
	local value="$1" character code escaped index
	local LC_ALL=C
	printf '"'
	for ((index=0; index<${#value}; index++)); do
		character="${value:index:1}"
		case "$character" in
			'"') printf '\\"' ;;
			'\') printf '\\\\' ;;
			*)
				printf -v code '%d' "'$character"
				if [ "$code" -lt 32 ]; then
					printf -v escaped '\\u%04x' "$code"
					printf '%s' "$escaped"
				else
					printf '%s' "$character"
				fi
				;;
		esac
	done
	printf '"'
}

# The application supplies the exact launcher's native stat identity. A
# missing Python never permits an uninspected executable from PATH instead.
managed_bootstrap_launcher_available() {
	local launcher="${ERGOPTI_LAUNCHER_EXECUTABLE:-}" identity
	case "$launcher" in */Contents/MacOS/Ergoptia) ;; *) return 1 ;; esac
	[ -f "$launcher" ] && [ -x "$launcher" ] && [ ! -L "$launcher" ] || return 1
	identity="$(/usr/bin/stat -f '%d:%i' "$launcher" 2>/dev/null)" || return 1
	[ "$identity" = "${ERGOPTI_LAUNCHER_DEVICE:-}:${ERGOPTI_LAUNCHER_INODE:-}" ]
}

# Seconds the launcher may spend naming the route of one origin (a PAC
# download and its evaluation included).
PAC_ROUTE_BUDGET_SEC=20

# The shared origin inventory, beside this file in the bundle and the checkout
# (macos/ai/engine -> common/core/network/data). A caller may override it.
# The folder is resolved inside an if: a failing command substitution in a
# plain assignment ended every `set -e` caller that sourced this file, with no
# line saying why, whenever the folder was missing. The unresolved path then
# stays the default, and route_origins_for_client refuses it when it is used.
if [ -z "${ROUTE_ORIGINS_FILE:-}" ]; then
	if ROUTE_ORIGINS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../common/core/network/data" 2>/dev/null && pwd)"; then
		ROUTE_ORIGINS_FILE="$ROUTE_ORIGINS_DIR/route_origins.json"
	else
		ROUTE_ORIGINS_FILE="$(dirname "${BASH_SOURCE[0]}")/../../../common/core/network/data/route_origins.json"
	fi
	unset ROUTE_ORIGINS_DIR
fi

# The origins one download client contacts, redirect targets included, as the
# shared inventory (common/core/network/data/route_origins.json) lists them.
# Prints one origin per line; fails for an unknown client or a missing file.
route_origins_for_client() {
	local client="$1" file="${2:-${ROUTE_ORIGINS_FILE:-}}"
	[ -n "$client" ] && [ -f "$file" ] || return 1
	awk -v client="$client" '
		$0 ~ "\"" client "\"[ \t]*:[ \t]*\\[" { active = 1 }
		active {
			line = $0
			while (match(line, /"https:\/\/[^"]+"/)) {
				print substr(line, RSTART + 1, RLENGTH - 2)
				line = substr(line, RSTART + RLENGTH)
				found = 1
			}
			if (line ~ /\]/) exit
		}
		END { exit found ? 0 : 1 }
	' "$file"
}

# Twin of common/core/network/engine/route_plan.lua and common/core/network/native/go/route_plan: both
# answer common/tests/corpus/network/route_plan_vectors.json. Reads
# "<https origin><TAB><route>" lines on stdin, one per looked-up origin, where a
# route is "direct" or an http, https, socks5 or socks5h relay with a port and
# an optional userinfo (an apostrophe in it must be percent-encoded). Prints
# "PLAN|<relay or direct>|<comma list of origins the lookup sent direct>" or
# "REFUSED|<closed reason>". A client holding one environment relay cannot serve
# two different relays, so that is refused rather than guessed.
route_plan_from_entries() {
	LC_ALL=C awk -F '\t' '
		function refuse(reason) { print "REFUSED|" reason; refused = 1; exit 0 }
		{ count++; origin[count] = $1; route[count] = $2; fields[count] = NF }
		END {
			if (count == 0) refuse("route-plan-empty")
			for (i = 1; i <= count; i++) {
				host = tolower(origin[i])
				if (fields[i] != 2 || host !~ /^https:\/\/[A-Za-z0-9.-]+$/) refuse("route-plan-invalid")
				sub(/^https:\/\//, "", host)
				sub(/\.$/, "", host)
				if (host == "" || length(host) > 253 || index(host, "..") > 0) refuse("route-plan-invalid")
				hostname[i] = host
				if (route[i] != "direct") {
					if (route[i] !~ /^(https?|socks5h?):\/\/([A-Za-z0-9._~%!$&()*+,;=:-]+@)?(\[[0-9A-Fa-f:]+\]|[A-Za-z0-9._-]+):[0-9]+$/) refuse("route-plan-invalid")
					parts = split(route[i], pieces, ":")
					if (length(pieces[parts]) > 5 || pieces[parts] + 0 < 1 || pieces[parts] + 0 > 65535) refuse("route-plan-invalid")
				}
			}
			relay = ""
			for (i = 1; i <= count; i++) {
				if (hostname[i] in known) {
					if (known[hostname[i]] != route[i]) refuse("route-plan-conflict")
					continue
				}
				known[hostname[i]] = route[i]
				if (route[i] == "direct") {
					direct = direct (direct == "" ? "" : ",") hostname[i]
				} else if (relay != "" && relay != route[i]) {
					refuse("route-plan-conflict")
				} else {
					relay = route[i]
				}
			}
			print "PLAN|" (relay == "" ? "direct" : relay) "|" (relay == "" ? "" : direct)
		}
	'
}

# Seconds are bounded by PAC_ROUTE_BUDGET_SEC per origin; the origins are looked
# up one after the other, so a download with N origins waits at most N times it.
# A client that reads only environment relay variables (the Ollama daemon, uv)
# cannot evaluate a PAC. When the caller names the origins it downloads from,
# redirect targets included, in OPAQUE_NETWORK_PAC_PROBE_URLS (or the single
# OPAQUE_NETWORK_PAC_PROBE_URL), the launcher resolves each one through the
# system (PAC, WPAD), walking its ordered list within that origin's budget,
# and the plan above turns the selected answers into HTTPS_PROXY plus
# a NO_PROXY entry for each origin the PAC sends direct, or no relay at all when
# every answer is DIRECT. A host the lookups did not name still follows
# HTTPS_PROXY: the plan cannot see a redirect that leaves the inventory.
# Neither a route nor a PAC is ever logged: only the step that gave up by its
# closed stage code, or the closed reason of a refused plan.
# Returns 0 when a route was settled, 1 otherwise (nothing is exported then);
# OPAQUE_NETWORK_ROUTE_LOOKUP_STAGE then names the launcher stage that gave up,
# empty when no lookup ran or the plan refused the answers.
resolve_system_route_for_probe() {
	local origins="${OPAQUE_NETWORK_PAC_PROBE_URLS:-${OPAQUE_NETWORK_PAC_PROBE_URL:-}}"
	local origin output status stage route entries="" plan kind first second existing
	local tab=$'\t' newline=$'\n'
	OPAQUE_NETWORK_ROUTE_LOOKUP_STAGE=""
	[ -n "$origins" ] || return 1
	managed_bootstrap_launcher_available || return 1
	for origin in $origins; do
		case "$origin" in https://*) ;; *) return 1 ;; esac
		output="$("$ERGOPTI_LAUNCHER_EXECUTABLE" --managed-proxy-route "$origin" "$PAC_ROUTE_BUDGET_SEC" 2>&1 </dev/null)"
		status=$?
		if [ "$status" -ne 0 ]; then
			stage="$(printf '%s\n' "$output" | LC_ALL=C sed -n 's/^STAGE \(native_[a-z_]*\)$/\1/p' | head -n 1)"
			OPAQUE_NETWORK_ROUTE_LOOKUP_STAGE="${stage:-}"
			log_info "The automatic network settings named no route (${stage:-unknown step})."
			return 1
		fi
		route="$(printf '%s\n' "$output" | sed -n 's/^ROUTE \(.*\)$/\1/p' | head -n 1)"
		entries="${entries}${origin}${tab}${route}${newline}"
	done
	plan="$(printf '%s' "$entries" | route_plan_from_entries)"
	IFS='|' read -r kind first second <<EOF_ROUTE_PLAN
$plan
EOF_ROUTE_PLAN
	case "$kind" in
		PLAN) ;;
		REFUSED)
			log_info "The automatic network settings cannot be applied to every host of this download (${first})."
			return 1
			;;
		*) return 1 ;;
	esac
	if [ "$first" = direct ]; then
		log_info "The automatic network settings send model downloads directly."
		return 0
	fi
	export HTTPS_PROXY="$first" https_proxy="$first"
	if [ -n "$second" ]; then
		existing="${NO_PROXY:-${no_proxy:-}}"
		export NO_PROXY="${existing:+$existing,}$second" no_proxy="${existing:+$existing,}$second"
	fi
	log_info "Model downloads use the relay the automatic network settings name."
	return 0
}

# Runs "$@" (the stock Ollama daemon) under Ergoptia's local sign-in relay when
# the relay HTTPS_PROXY names answers 407 with NTLM or Negotiate
# (apps/ergoptia/docs/design/proxy-auth-relay.md); the daemon cannot answer
# that sign-in itself. Only a plain http relay without credentials is probed:
# userinfo is Basic, which the daemon sends, and socks or https relays are not
# signed in.
# The relay is the one bundled beside the admitted launcher; the probe signs in
# once, so "required" proves the user's Kerberos ticket before the daemon
# depends on it. The probe line is read as core/network/engine/proxy_auth_relay_core.lua reads it
# (the shared proxy_auth_relay_probe_vectors.json pins both). A relay that is
# not bundled starts the daemon under the proxy as named. A refused sign-in
# starts the daemon without the proxy, as Windows and Linux do, so the models
# already on disk keep working: the closed reason goes to the log and to
# ERGOPTI_PROXY_RELAY_REFUSAL_FILE, which refuses the pull with its message
# (ai/engine/api/proxy_relay_receipt.lua). Never logs the proxy.
# Deadlines come from the caller (constants.toml [adapters] proxy_relay_*_ms):
# ERGOPTI_PROXY_RELAY_DIAL_MS, ERGOPTI_PROXY_RELAY_HANDSHAKE_MS and
# ERGOPTI_PROXY_RELAY_IDLE_MS; the registry is the first OPAQUE_NETWORK_PAC_PROBE_URLS origin.
run_with_proxy_sign_in_relay() {
	local upstream="${HTTPS_PROXY:-}" relay origin authority output status reason
	local dial="${ERGOPTI_PROXY_RELAY_DIAL_MS:-}" handshake="${ERGOPTI_PROXY_RELAY_HANDSHAKE_MS:-}"
	local idle="${ERGOPTI_PROXY_RELAY_IDLE_MS:-}" receipt="${ERGOPTI_PROXY_RELAY_REFUSAL_FILE:-}"
	[ "$#" -gt 0 ] || return 2
	# A receipt names the daemon of its own start, never a later one.
	[ -z "$receipt" ] || rm -f "$receipt"
	if ! printf '%s' "$upstream" | LC_ALL=C grep -Eq '^http://[A-Za-z0-9.-]+:[0-9]{1,5}/?$'; then
		"$@"
		return
	fi
	upstream="${upstream%/}"
	origin="${OPAQUE_NETWORK_PAC_PROBE_URLS:-${OPAQUE_NETWORK_PAC_PROBE_URL:-}}"
	origin="${origin%% *}"
	case "$origin" in https://*) authority="${origin#https://}:443" ;; *) authority="" ;; esac
	case "$dial:$handshake:$idle" in
		*[!0-9:]*|:*|*::*|*:) authority="" ;;
	esac
	if [ -z "$authority" ] || ! printf '%s' "$authority" | LC_ALL=C grep -Eq '^[A-Za-z0-9.-]+:443$'; then
		log_error "The proxy sign-in relay was not probed: its inputs are incomplete (relay_unavailable)."
		start_without_proxy_after_refusal relay_unavailable "$receipt" "$@"
		return
	fi
	relay=""
	if managed_bootstrap_launcher_available; then
		relay="${ERGOPTI_LAUNCHER_EXECUTABLE%/*}/ergopti-proxy-relay"
	fi
	if [ -z "$relay" ] || [ ! -f "$relay" ] || [ ! -x "$relay" ] || [ -L "$relay" ]; then
		log_info "The proxy sign-in relay is not installed: a proxy that demands NTLM or Negotiate will refuse model downloads (not_installed)."
		"$@"
		return
	fi
	output="$("$relay" probe --upstream "$upstream" --authority "$authority" \
		--dial-timeout-ms "$dial" --handshake-timeout-ms "$handshake" 2>/dev/null </dev/null)"
	status=$?
	case "$status:$output" in
		'0:{"schema":1,"status":"not_needed"}')
			"$@"
			return
			;;
		'0:{"schema":1,"status":"required","scheme":"negotiate"}'|'0:{"schema":1,"status":"required","scheme":"ntlm"}')
			log_info "The proxy demands a network sign-in: model downloads go through the local relay."
			"$relay" run --upstream "$upstream" --variable HTTPS_PROXY --variable https_proxy \
				--dial-timeout-ms "$dial" --handshake-timeout-ms "$handshake" --idle-timeout-ms "$idle" -- "$@"
			return
			;;
		[23]':{"schema":1,"status":"refused","reason":"'*'"}')
			reason="${output#*\"reason\":\"}"
			reason="${reason%\"\}}"
			printf '%s' "$reason" | LC_ALL=C grep -Eq '^[a-z_]{1,40}$' || reason=relay_unavailable
			;;
		*) reason=relay_unavailable ;;
	esac
	log_error "The proxy sign-in relay refused (${reason}): the daemon starts without the proxy."
	start_without_proxy_after_refusal "$reason" "$receipt" "$@"
}

# Records a closed refusal for the pull, then runs the daemon with no proxy at
# all. The subshell keeps the caller's own route for whatever it does next.
start_without_proxy_after_refusal() {
	local reason="$1" receipt="$2"
	shift 2
	if [ -n "$receipt" ]; then
		if ! mkdir -p "${receipt%/*}" || ! printf '%s\n' "$reason" > "$receipt"; then
			log_error "The proxy sign-in refusal could not be recorded for the model pull (${reason})."
		fi
	fi
	(
		clear_proxy_environment
		exec "$@"
	)
}

# Prints the SHA-256 hex digest of one file. shasum marks a line whose name
# holds a backslash or a newline with a leading backslash before the digest,
# so the first field alone was "\<digest>" for such a path and never matched.
sha256_file_digest() {
	local line
	line="$(shasum -a 256 "$1")" || return 1
	line="${line%% *}"
	printf '%s\n' "${line#\\}"
}

managed_bootstrap_download() {
	local url="$1" output="$2" digest="$3" size="${4:-}" transfer="${5:-resumable}" replace_owner="${6:-}"
	case "$transfer" in resilient|resumable) ;; *) return 64 ;; esac
	# The signed native worker reads the system routes itself: a proxy override
	# (relay or direct) takes the environment-driven path below instead.
	if [ -n "${ERGOPTI_LAUNCHER_EXECUTABLE:-}" ] && [ -z "$OPAQUE_NETWORK_INHERITED_HTTPS_ROUTE" ] \
		&& [ -z "$OPAQUE_NETWORK_ROUTE_OVERRIDE" ]; then
		if [ ! -x "${ERGOPTI_BOOTSTRAP_PYTHON:-}" ]; then
			if ! managed_bootstrap_launcher_available; then
				log_error "The native download input owner is unavailable. No download was started."
				return "$OPAQUE_NETWORK_REFUSAL_EXIT_CODE"
			fi
			local budget_ms=$((CURL_MAX_TIME_SEC * 1000)) payload
			payload="{\"version\":1,\"url\":$(managed_bootstrap_json_string "$url"),\"sha256\":$(managed_bootstrap_json_string "$digest"),\"output\":$(managed_bootstrap_json_string "$output"),\"timeout_ms\":$budget_ms"
			if [ -n "$size" ]; then
				case "$size" in *[!0-9]*|0) return 64 ;; esac
				payload="$payload,\"size\":$size"
			fi
			payload="$payload}"
			# The native spool reads system routes itself and interprets only
			# the canonical caller bypass entries from its environment.
			if [ "$replace_owner" = --replace-owner ]; then
				exec "$ERGOPTI_LAUNCHER_EXECUTABLE" --managed-bootstrap-download "$budget_ms" <<< "$payload"
			fi
			(
				exec "$ERGOPTI_LAUNCHER_EXECUTABLE" --managed-bootstrap-download "$budget_ms" <<< "$payload"
			)
			return $?
		fi
		if [ ! -f "$SCRIPT_DIR/managed_bootstrap_http.py" ]; then
			log_error "The native download input helper is missing. No download was started."
			return "$OPAQUE_NETWORK_REFUSAL_EXIT_CODE"
		fi
		local command=("$ERGOPTI_BOOTSTRAP_PYTHON" "$SCRIPT_DIR/managed_bootstrap_http.py" \
			--timeout "$CURL_MAX_TIME_SEC" --idle-timeout "$CURL_STALL_SEC" \
			download --url "$url" --output "$output" --sha256 "$digest")
		if [ -n "$size" ]; then command+=(--size "$size"); fi
		if [ "$replace_owner" = --replace-owner ]; then exec "${command[@]}"; fi
		"${command[@]}"
		return $?
	fi
	# A manual checkout has no signed request worker. Preserve the existing
	# direct/static/environment implementation, but never pretend it reads PAC.
	if [ -x /usr/sbin/scutil ]; then apply_system_network opaque || return $?; fi
	if [ "$transfer" = resilient ]; then
		curl_resilient -o "$output" "$url" || return $?
	else
		curl_resumable -o "$output" "$url" || return $?
	fi
	# The native worker checks what it receives; curl writes whatever answered.
	# A file that is not the pinned one never reaches the caller.
	if [ "$(sha256_file_digest "$output")" != "$digest" ]; then
		/bin/rm -f "$output"
		log_error "The file $url served does not match its pinned SHA-256. It was removed."
		return 1
	fi
}

# Loopback hosts never go through a relay: a relay variable without them
# sends the local Ollama and MLX servers to the company's.
LOOPBACK_NO_PROXY="localhost,127.0.0.1,::1"

# Names of the CA-file variables a download child never inherits: they override
# uv's and Python's system trust, and the signed native worker ignores them.
INHERITED_TRUST_VARIABLES="SSL_CERT_FILE SSL_CERT_DIR"

# Drops an inherited CA file or folder so every child uses the system and
# keychain trust only, where the policy puts a company root. Ergopti never sets
# either; the field run of 2026-10-27 19:47 inherited one the worker could not
# read, and every download stopped. One INFO line per dropped name: once unset,
# a later activation in the same child has nothing left to report.
drop_inherited_trust_variables() {
	local name
	for name in $INHERITED_TRUST_VARIABLES; do
		if [ -n "${!name:-}" ]; then
			log_info "Inherited $name ignored: downloads use the system and keychain trust."
		fi
		unset "$name"
	done
}

# Repeated admission checks keep the same child environment. Never append a CA
# file: uv's native trust selection is the same Boolean activation every time.
apply_client_network_environment() {
	drop_inherited_trust_variables
	local exclusions="${NO_PROXY:-${no_proxy:-}}" host
	local IFS=,
	for host in $LOOPBACK_NO_PROXY; do
		case ",$exclusions," in
			*",$host,"*) ;;
			*) exclusions="${exclusions:+$exclusions,}$host" ;;
		esac
	done
	export NO_PROXY="$exclusions" no_proxy="$exclusions"
	export UV_SYSTEM_CERTS=1
}

# Reads `scutil --proxy` on stdin and prints NAME=VALUE lines: HTTPS_PROXY
# and HTTP_PROXY for the enabled entries, NO_PROXY for the exceptions, and
# PAC_URL when only an automatic configuration is set, which a shell cannot
# evaluate. Pure text in, text out, so it is tested without a Mac.
system_network_from_scutil() {
	awk '
		/ExceptionsList : <array> \{/ { in_exceptions = 1; next }
		in_exceptions && /^[ \t]*\}/ { in_exceptions = 0; next }
		in_exceptions {
			entry = $0
			sub(/^[ \t]*[0-9]+ : /, "", entry)
			gsub(/[ \t]+$/, "", entry)
			sub(/^\*/, "", entry)
			if (entry != "") exceptions = exceptions (exceptions == "" ? "" : ",") entry
			next
		}
		{
			line = $0
			sub(/^[ \t]+/, "", line)
			separator = index(line, " : ")
			if (separator > 0) value[substr(line, 1, separator - 1)] = substr(line, separator + 3)
		}
		END {
			if (value["HTTPSEnable"] == "1" && value["HTTPSProxy"] != "") {
				print "HTTPS_PROXY=http://" value["HTTPSProxy"] (value["HTTPSPort"] != "" ? ":" value["HTTPSPort"] : "")
				explicit = 1
			}
			if (value["HTTPEnable"] == "1" && value["HTTPProxy"] != "") {
				print "HTTP_PROXY=http://" value["HTTPProxy"] (value["HTTPPort"] != "" ? ":" value["HTTPPort"] : "")
				explicit = 1
			}
			if (explicit && exceptions != "") print "NO_PROXY=" exceptions
			if (!explicit && value["ProxyAutoConfigEnable"] == "1" && value["ProxyAutoConfigURLString"] != "")
				print "PAC_URL=" value["ProxyAutoConfigURLString"]
			else if (!explicit && value["ProxyAutoDiscoveryEnable"] == "1")
				print "PAC_URL=auto-discovery (WPAD)"
		}
	'
}

# Reads only the native configuration. The opaque-client receiver replaces
# this function with literal snapshots; production always uses the native tool.
opaque_system_proxy_snapshot() {
	[ -x /usr/sbin/scutil ] || return 1
	/usr/sbin/scutil --proxy 2>/dev/null
}

# Automatic configuration has precedence even when static entries coexist.
# A successfully read dictionary with neither mode enabled admits its static
# routes or DIRECT. A failed/malformed getter never establishes DIRECT.
opaque_automatic_mode_from_scutil() {
	awk '
		BEGIN {
			flag_keys[++flag_count] = "HTTPEnable"
			flag_keys[++flag_count] = "HTTPSEnable"
			flag_keys[++flag_count] = "SOCKSEnable"
			flag_keys[++flag_count] = "FTPEnable"
			flag_keys[++flag_count] = "GopherEnable"
			flag_keys[++flag_count] = "RTSPEnable"
			flag_keys[++flag_count] = "ProxyAutoConfigEnable"
			flag_keys[++flag_count] = "ProxyAutoDiscoveryEnable"
			flag_keys[++flag_count] = "ExcludeSimpleHostnames"
			for (i = 1; i <= flag_count; i++) flags[flag_keys[i]] = 1
			proxy_keys["HTTPEnable"] = "HTTP"
			proxy_keys["HTTPSEnable"] = "HTTPS"
			proxy_keys["SOCKSEnable"] = "SOCKS"
			proxy_keys["FTPEnable"] = "FTP"
			proxy_keys["GopherEnable"] = "Gopher"
			proxy_keys["RTSPEnable"] = "RTSP"
		}
		function relevant(key) {
			return flags[key] || key ~ /^(HTTP|HTTPS|SOCKS|FTP|Gopher|RTSP)(Proxy|Port)$/ \
				|| key == "ProxyAutoConfigURLString"
		}
		function fingerprint(node, result, i, key, value, host, port, family) {
			for (i = 1; i <= flag_count; i++) {
				key = flag_keys[i]
				value = field[node, key] == "" ? "0" : field[node, key]
				result = result SUBSEP key "=" value
				if (value == "1" && proxy_keys[key] != "") {
					family = proxy_keys[key]
					host = field[node, family "Proxy"]
					port = field[node, family "Port"]
					if (host == "" || host ~ /[ \t]/ \
						|| (port != "" && (port !~ /^[0-9]+$/ || port + 0 < 1 || port + 0 > 65535))) bad = 1
					result = result SUBSEP host SUBSEP port
				}
			}
			if (field[node, "ProxyAutoConfigEnable"] == "1")
				result = result SUBSEP field[node, "ProxyAutoConfigURLString"]
			return result SUBSEP exceptions[node]
		}
		NF {
			line = $0
			sub(/^[ \t]+/, "", line)
			sub(/[ \t]+$/, "", line)
			if (!started) {
				if (line != "<dictionary> {" && line != "<dictionary> {}") { bad = 1; next }
				started = 1
				nodes = 1
				kind[1] = "dictionary"
				route_dictionary[1] = 1
				if (line == "<dictionary> {}") closed = 1
				else { depth = 1; stack[1] = 1 }
				next
			}
			if (closed || depth == 0) { bad = 1; next }
			if (line == "}") {
				depth--
				if (depth == 0) closed = 1
				next
			}
			separator = index(line, " :")
			if (separator == 0) { bad = 1; next }
			key = substr(line, 1, separator - 1)
			value = substr(line, separator + 2)
			if (value != "" && substr(value, 1, 1) != " ") { bad = 1; next }
			sub(/^ /, "", value)
			node = stack[depth]
			if (kind[node] == "array") {
				if (key !~ /^(0|[1-9][0-9]*)$/ || key + 0 != next_index[node]++) { bad = 1; next }
			} else if (key == "" || key ~ /[ \t:{}]/) { bad = 1; next }
			if (seen_key[node, key]++) { bad = 1; next }
			container = value == "<dictionary> {" || value == "<array> {" \
				|| value == "<dictionary> {}" || value == "<array> {}"
			if (kind[node] == "dictionary" && relevant(key)) {
				route_dictionary[node] = 1
				if (container || (flags[key] && value != "0" && value != "1")) { bad = 1; next }
				field[node, key] = value
			}
			if (kind[node] == "dictionary" && key == "ExceptionsList") {
				route_dictionary[node] = 1
				if (value != "<array> {" && value != "<array> {}") { bad = 1; next }
			}
			if ((key == "__SCOPED__" && value != "<dictionary> {" && value != "<dictionary> {}") \
				|| (key == "__SUPPLEMENTAL__" && value != "<array> {" && value != "<array> {}")) { bad = 1; next }
			if (exception_owner[node]) {
				if (container || value == "") { bad = 1; next }
				exceptions[exception_owner[node]] = exceptions[exception_owner[node]] SUBSEP value
			}
			if (container) {
				child = ++nodes
				kind[child] = substr(value, 1, 7) == "<array>" ? "array" : "dictionary"
				if (key == "ExceptionsList" && kind[node] == "dictionary") exception_owner[child] = node
				if (key == "__SCOPED__") scoped_container[child] = 1
				if (key == "__SUPPLEMENTAL__") supplemental_container[child] = 1
				if (scoped_container[node] || supplemental_container[node]) {
					if (kind[child] != "dictionary") { bad = 1; next }
					route_dictionary[child] = 1
				}
				if (substr(value, length(value) - 1) != "{}") stack[++depth] = child
			} else if (scoped_container[node] || supplemental_container[node] \
				|| value ~ /^<(dictionary|array)>/ || value == "{" || value == "}") { bad = 1; next }
		}
		END {
			if (bad || !started || !closed || depth != 0) exit 1
			global_route = fingerprint(1)
			for (node = 2; node <= nodes; node++) {
				if (route_dictionary[node] && fingerprint(node) != global_route) bad = 1
			}
			if (bad) exit 1
			if (field[1, "ProxyAutoConfigEnable"] == "1") print "pac"
			else if (field[1, "ProxyAutoDiscoveryEnable"] == "1") print "wpad"
			else if (field[1, "SOCKSEnable"] == "1" && field[1, "HTTPSEnable"] != "1") print "unsupported"
			else print "none"
		}
	'
}

# Names the proxy override in the child log once per activation and refuses
# an override value the prelude cannot have exported. A direct override also
# completes the activation: the system settings are never read. The lines name
# the kind of route only, never the relay.
apply_route_override_activation() {
	case "$OPAQUE_NETWORK_ROUTE_OVERRIDE" in
		"") return 0 ;;
		direct)
			log_info "Downloads go direct: the proxy override in the Ergoptia settings says so."
			apply_client_network_environment
			export NO_PROXY="*" no_proxy="*"
			return 0 ;;
		relay)
			log_info "Downloads use the relay the proxy override in the Ergoptia settings names."
			return 0 ;;
		*)
			OPAQUE_NETWORK_FAILURE_PROVENANCE=verified
			OPAQUE_NETWORK_PROXY_RESOLUTION_STATUS=unavailable
			log_error "The proxy override in the Ergoptia settings is not valid. No download was started."
			return "$OPAQUE_NETWORK_REFUSAL_EXIT_CODE" ;;
	esac
}

# uv, HTTPX/HuggingFace and the owned Ollama Go daemon have no native,
# per-request full-URL PAC adapter. An explicit HTTPS environment route remains
# supported; a system automatic route must be refused before any child starts.
# These facts belong to this admission only, not to unstructured child stderr.
apply_opaque_system_network() {
	local relay snapshot mode mode_name settings line
	OPAQUE_NETWORK_FAILURE_PROVENANCE=""
	OPAQUE_NETWORK_PROXY_RESOLUTION_STATUS=""
	apply_route_override_activation || return $?
	if [ "$OPAQUE_NETWORK_ROUTE_OVERRIDE" = direct ]; then return 0; fi
	relay="$OPAQUE_NETWORK_INHERITED_HTTPS_ROUTE"
	if [ -n "$relay" ]; then
		# Go does not consume ALL_PROXY. Materialize the selected environment
		# route as HTTPS_PROXY too, with the shared lowercase-first precedence.
		export HTTPS_PROXY="$relay" https_proxy="$relay"
	else
		if ! snapshot="$(opaque_system_proxy_snapshot)"; then
			OPAQUE_NETWORK_FAILURE_PROVENANCE=unavailable
			OPAQUE_NETWORK_PROXY_RESOLUTION_STATUS=unavailable
			log_error "The system network configuration is unavailable. No download was started."
			return "$OPAQUE_NETWORK_REFUSAL_EXIT_CODE"
		fi
		if ! mode="$(printf '%s\n' "$snapshot" | opaque_automatic_mode_from_scutil)"; then
			OPAQUE_NETWORK_FAILURE_PROVENANCE=unavailable
			OPAQUE_NETWORK_PROXY_RESOLUTION_STATUS=unavailable
			log_error "The system network configuration could not be read. No download was started."
			return "$OPAQUE_NETWORK_REFUSAL_EXIT_CODE"
		fi
		if [ "$mode" = pac ] || [ "$mode" = wpad ]; then
			if resolve_system_route_for_probe; then
				# The launcher evaluated the automatic configuration for the origin the
				# caller downloads from; its route is exported, so the client is admitted.
				apply_client_network_environment
				return 0
			fi
			if pac_unavailable_fallback_applies "${OPAQUE_NETWORK_ROUTE_LOOKUP_STAGE:-}"; then
				# The configuration could not be fetched or evaluated: a terminal goes
				# direct and works, so the download tries the same (issue #101).
				apply_pac_direct_fallback "$OPAQUE_NETWORK_ROUTE_LOOKUP_STAGE"
				apply_client_network_environment
				return 0
			fi
		fi
		if [ "$mode" != none ]; then
			OPAQUE_NETWORK_FAILURE_PROVENANCE=verified
			OPAQUE_NETWORK_PROXY_RESOLUTION_STATUS=unavailable
			# Name the setting: the log is all a maintainer gets from a user's Mac (#99)
			case "$mode" in
				pac) mode_name="an automatic proxy configuration file (PAC)" ;;
				wpad) mode_name="automatic proxy discovery (WPAD)" ;;
				*) mode_name="a SOCKS proxy without an HTTPS proxy" ;;
			esac
			log_error "The system proxy configuration ($mode_name) cannot be used by this client. No download was started."
			return "$OPAQUE_NETWORK_REFUSAL_EXIT_CODE"
		fi
		settings="$(printf '%s\n' "$snapshot" | system_network_from_scutil)" || return "$OPAQUE_NETWORK_REFUSAL_EXIT_CODE"
		while IFS= read -r line; do
			case "$line" in
				HTTPS_PROXY=*) export HTTPS_PROXY="${line#HTTPS_PROXY=}" https_proxy="${line#HTTPS_PROXY=}" ;;
				HTTP_PROXY=*)
					if [ -z "${http_proxy:-${HTTP_PROXY:-}}" ]; then
						export HTTP_PROXY="${line#HTTP_PROXY=}" http_proxy="${line#HTTP_PROXY=}"
					fi ;;
				NO_PROXY=*)
					if [ -z "${NO_PROXY:-${no_proxy:-}}" ]; then export NO_PROXY="${line#NO_PROXY=}"; fi ;;
			esac
		done <<EOF_OPAQUE_SETTINGS
$settings
EOF_OPAQUE_SETTINGS
	fi
	apply_client_network_environment
}

# Exports the system network settings for every child of the calling script.
# An explicit relay in the environment wins: whoever started the script chose
# it. The line naming the settings avoids the words a failure classifier reads.
apply_system_network() {
	if [ "${1:-}" = opaque ]; then
		apply_opaque_system_network
		return $?
	fi
	local settings line
	apply_route_override_activation || return $?
	if [ "$OPAQUE_NETWORK_ROUTE_OVERRIDE" = direct ]; then return 0; fi
	if [ -z "${http_proxy:-}${HTTP_PROXY:-}${https_proxy:-}${HTTPS_PROXY:-}${all_proxy:-}${ALL_PROXY:-}" ]; then
		# Reuse the native getter; explicit inherited routes never trigger it.
		settings="$(opaque_system_proxy_snapshot 2>/dev/null | system_network_from_scutil)" || settings=""
		while IFS= read -r line; do
			case "$line" in
				HTTPS_PROXY=*) export HTTPS_PROXY="${line#HTTPS_PROXY=}" https_proxy="${line#HTTPS_PROXY=}" ;;
				HTTP_PROXY=*) export HTTP_PROXY="${line#HTTP_PROXY=}" http_proxy="${line#HTTP_PROXY=}" ;;
				NO_PROXY=*) export NO_PROXY="${line#NO_PROXY=}" ;;
				PAC_URL=*)
					if [ -n "${OPAQUE_NETWORK_PAC_PROBE_URL:-}${OPAQUE_NETWORK_PAC_PROBE_URLS:-}" ] && resolve_system_route_for_probe; then
						:
					elif pac_unavailable_fallback_applies "${OPAQUE_NETWORK_ROUTE_LOOKUP_STAGE:-}"; then
						# The daemon starts either way; say that its downloads go direct.
						apply_pac_direct_fallback "$OPAQUE_NETWORK_ROUTE_LOOKUP_STAGE"
					elif managed_bootstrap_launcher_available; then
						log_info "Automatic network settings will be evaluated by the native download helper."
					else
						log_info "Automatic network settings require the native download helper or an explicit relay."
					fi
					;;
			esac
		done <<EOF_SETTINGS
$settings
EOF_SETTINGS
		if [ -n "${HTTPS_PROXY:-}${HTTP_PROXY:-}" ]; then
			log_info "Downloads use the relay the system network settings name."
		fi
	fi
	apply_client_network_environment
}
