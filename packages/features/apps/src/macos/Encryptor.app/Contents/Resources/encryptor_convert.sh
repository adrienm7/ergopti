#!/bin/sh
# apps/Encryptor.app/Contents/Resources/encryptor_convert.sh
#
# Runs one Encryptor conversion: the authenticated container of
# common/apps/data/encryptor/format.json (docs/security/encryptor_format.md),
# built around OpenSSL AES-256-CBC (PBKDF2-HMAC-SHA256, 600000 iterations).
#
# Usage: encryptor_convert.sh encrypt|decrypt INPUT OUTPUT PASSWORD_FILE
#
# The password is read by OpenSSL from PASSWORD_FILE (first line, "-pass file:"),
# never from a command argument: arguments are readable by any local process
# through the process table, so main.applescript writes the password into a
# private folder and passes only its path here. The key OpenSSL derives reaches
# this script through a pipe and stays in shell variables and builtins.
#
# A container is a 16-byte header, OpenSSL's enc envelope and an HMAC-SHA256
# tag over both. Decryption writes into a stage next to OUTPUT and checks the
# tag; OUTPUT is replaced only once the tag matched, so a wrong password is
# always refused and an existing OUTPUT (whose overwrite the user approved)
# stays byte for byte. A file in the former container (the bare envelope) has
# no tag: it still decrypts, but never replaces an existing file.
#
# Exit status: 0 converted; 1 refused (wrong password, corrupted or foreign
# file, or OpenSSL's own failure); 65 a former-container file whose OUTPUT
# exists; 64 usage; 66 no password file; 73 the stage cannot be created or
# OUTPUT is a folder; 74 the result cannot be published.
set -u

if [ "$#" -ne 4 ]; then
	echo "usage: encryptor_convert.sh encrypt|decrypt INPUT OUTPUT PASSWORD_FILE" >&2
	exit 64
fi
mode=$1
input=$2
output=$3
password_file=$4

case "$mode" in
	encrypt | decrypt) ;;
	*)
		echo "encryptor_convert.sh: unknown mode '$mode'" >&2
		exit 64
		;;
esac
if [ ! -f "$password_file" ]; then
	echo "encryptor_convert.sh: password file not found" >&2
	exit 66
fi

# The container constants of format.json, which the vectors test pins here.
ITERATIONS=600000
# "ErgoptiEnc", version 2, kdf_id 1 (PBKDF2-HMAC-SHA256), then the iterations
HEADER_HEX=$(printf '4572676f707469456e630201%08x' "$ITERATIONS")
HEADER_BYTES=16
ENVELOPE_HEX=53616c7465645f5f # "Salted__"
ENVELOPE_BYTES=8
SALT_BYTES=8
BLOCK_BYTES=16
MAC_BYTES=32
# "ergopti-encryptor-v2-mac" then the HKDF-Expand counter byte 0x01
MAC_INFO_HEX=6572676f7074692d656e63727970746f722d76322d6d616301

# Prints the bytes a hex string spells, each XORed with $2 (0 by default),
# through the printf builtin so key bytes never reach a command argument.
hex_bytes() {
	rest=$1
	format=
	while [ -n "$rest" ]; do
		pair=${rest%"${rest#??}"}
		rest=${rest#??}
		format="$format\\$(printf '%03o' $((0x$pair ^ ${2:-0})))"
	done
	printf "$format"
}

# Prints the lowercase hex of the bytes read from stdin.
to_hex() {
	od -An -v -tx1 | tr -d ' \n'
}

# Prints the hex HMAC-SHA256 of stdin keyed by the hex key $1 (at most 64 bytes).
hmac_hex() {
	padded=$1
	while [ ${#padded} -lt 128 ]; do padded="${padded}00"; done
	inner=$({
		hex_bytes "$padded" 54
		cat
	} | openssl dgst -sha256 -binary | to_hex)
	{
		hex_bytes "$padded" 92
		hex_bytes "$inner"
	} | openssl dgst -sha256 -binary | to_hex
}

# Sets key and iv from the "-p" lines OpenSSL printed ($1); fails when absent.
read_secret() {
	key=${1#*key=}
	key=${key%%[!0-9A-Fa-f]*}
	iv=${1#*iv =}
	iv=${iv%%[!0-9A-Fa-f]*}
	[ ${#key} -eq 64 ] && [ ${#iv} -eq 32 ]
}

# The tag key: HKDF-Expand-SHA256 of key || iv with the format's info.
mac_key_hex() {
	hex_bytes "$MAC_INFO_HEX" | hmac_hex "$key$iv"
}

# Whether the last MAC_BYTES of file $1 are the tag of the bytes before them.
tag_matches() {
	total=$(wc -c <"$1") || return 1
	total=$((total + 0))
	expected=$(head -c $((total - MAC_BYTES)) "$1" | hmac_hex "$mac_key")
	found=$(tail -c "$MAC_BYTES" "$1" | to_hex)
	[ ${#expected} -eq 64 ] && [ "$expected" = "$found" ]
}

# Runs OpenSSL's enc with the format's cipher, KDF and digest.
run_enc() {
	openssl enc "$@" -aes-256-cbc -pbkdf2 -iter "$ITERATIONS" -md sha256 -p -pass "file:$password_file"
}

# mv -f would move the stage into a folder named like OUTPUT and succeed, so
# a folder destination is refused, as Windows' MoveFileExW refuses it.
if [ -d "$output" ]; then
	echo "encryptor_convert.sh: the output is a folder" >&2
	exit 73
fi
size=$(wc -c <"$input") || exit 1
size=$((size + 0))
head_hex=$(head -c "$HEADER_BYTES" "$input" | to_hex)
if [ "$mode" = decrypt ]; then
	case "$head_hex" in
		"$HEADER_HEX"*) container=current ;;
		"$ENVELOPE_HEX"*) container=legacy ;;
		*)
			echo "encryptor_convert.sh: not an Encryptor file" >&2
			exit 1
			;;
	esac
	if [ "$container" = legacy ] && [ -e "$output" ]; then
		echo "encryptor_convert.sh: a former-container file never replaces an existing file" >&2
		exit 65
	fi
fi

stage=
envelope=
cleanup() {
	rm -f "$stage"
	[ -n "$envelope" ] && rm -f "$envelope"
}
# A stopped conversion takes its stage away: while decrypting, it is clear text.
trap 'cleanup; exit 129' HUP
trap 'cleanup; exit 130' INT
trap 'cleanup; exit 143' TERM
stage=$(mktemp "$(dirname "$output")/.$(basename "$output").XXXXXX") || {
	echo "encryptor_convert.sh: cannot create a stage next to the output" >&2
	exit 73
}
# Refuses: removes what this run created and exits 1.
refuse() {
	cleanup
	echo "encryptor_convert.sh: $1" >&2
	exit 1
}

if [ "$mode" = encrypt ]; then
	envelope=$(mktemp "$(dirname "$output")/.$(basename "$output").XXXXXX") || {
		rm -f "$stage"
		echo "encryptor_convert.sh: cannot create a stage next to the output" >&2
		exit 73
	}
	printed=$(run_enc -e -in "$input" -out "$envelope") || refuse "OpenSSL could not encrypt"
	read_secret "$printed" || refuse "OpenSSL printed no key"
	mac_key=$(mac_key_hex)
	{ hex_bytes "$HEADER_HEX" && cat "$envelope"; } >"$stage" || refuse "the container could not be written"
	rm -f "$envelope"
	envelope=
	tag=$(hmac_hex "$mac_key" <"$stage")
	[ ${#tag} -eq 64 ] || refuse "the tag could not be computed"
	hex_bytes "$tag" >>"$stage" || refuse "the container could not be written"
	# The file just written must verify, or no Encryptor could ever open it.
	tag_matches "$stage" || refuse "the container does not verify"
elif [ "$container" = current ]; then
	body=$((size - HEADER_BYTES - MAC_BYTES))
	cipher_bytes=$((body - ENVELOPE_BYTES - SALT_BYTES))
	if [ "$cipher_bytes" -lt "$BLOCK_BYTES" ] || [ $((cipher_bytes % BLOCK_BYTES)) -ne 0 ]; then
		refuse "the file is truncated"
	fi
	printed=$(tail -c +$((HEADER_BYTES + 1)) "$input" | head -c "$body" | run_enc -d -out "$stage") \
		|| refuse "wrong password or corrupted file"
	read_secret "$printed" || refuse "OpenSSL printed no key"
	mac_key=$(mac_key_hex)
	tag_matches "$input" || refuse "wrong password or corrupted file"
else
	printed=$(run_enc -d -in "$input" -out "$stage") || refuse "wrong password or corrupted file"
fi

# Checked again right before the move: nothing proves a former container's password.
if [ "$mode" = decrypt ] && [ "$container" = legacy ] && [ -e "$output" ]; then
	cleanup
	echo "encryptor_convert.sh: a former-container file never replaces an existing file" >&2
	exit 65
fi
# mktemp creates the stage 0600; give the output the mode a new file gets
mode_bits=$(printf '%o' $((0666 & ~$(umask))))
if ! chmod "$mode_bits" "$stage" || ! mv -f "$stage" "$output"; then
	cleanup
	echo "encryptor_convert.sh: cannot publish the converted file" >&2
	exit 74
fi
