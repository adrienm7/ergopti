#!/bin/bash
# tools/ci/local/docker-with-authority.sh
#
# The `docker` command of a job on a host whose network checks certificates
# against an authority of its own. A step that starts a container of a
# distribution gets that image with the authority added, by the tool the
# distribution has for it: its package manager reads nothing else. Every other
# command goes to Docker unchanged.
#
#   docker run|create …          the real command, on the completed image
#   docker complete-image <name> prints the name of the completed image

set -euo pipefail

REAL="${CI_LOCAL_DOCKER:-/usr/bin/docker}"
AUTHORITY="${CI_LOCAL_AUTHORITY:-/etc/ci-local-authority.pem}"

# Builds the image with the authority; Docker keeps the layers between calls.
complete_image() {
	local image="$1" folder name user
	name="ergopti-ci-local-image:$(printf '%s' "$image" | sha256sum | cut -c1-16)"
	"$REAL" image inspect "$image" >/dev/null 2>&1 || "$REAL" pull --quiet "$image" >&2
	user="$("$REAL" image inspect --format '{{.Config.User}}' "$image")"
	folder="$(mktemp -d)"
	cp "$AUTHORITY" "$folder/authority.pem"
	cat >"$folder/Dockerfile" <<-EOF
		FROM $image
		USER root
		COPY authority.pem /etc/ci-local-authority.pem
		COPY authority.pem /usr/local/share/ca-certificates/ci-local.crt
		COPY authority.pem /etc/pki/ca-trust/source/anchors/ci-local.pem
		COPY authority.pem /etc/ca-certificates/trust-source/anchors/ci-local.pem
		COPY authority.pem /usr/share/pki/trust/anchors/ci-local.pem
		RUN if command -v update-ca-trust; then update-ca-trust; elif command -v update-ca-certificates; then update-ca-certificates; elif [ -f /etc/ssl/certs/ca-certificates.crt ]; then cat /etc/ci-local-authority.pem >> /etc/ssl/certs/ca-certificates.crt; fi
		ENV SSL_CERT_FILE=/etc/ci-local-authority.pem CURL_CA_BUNDLE=/etc/ci-local-authority.pem GIT_SSL_CAINFO=/etc/ci-local-authority.pem NODE_EXTRA_CA_CERTS=/etc/ci-local-authority.pem REQUESTS_CA_BUNDLE=/etc/ci-local-authority.pem PIP_CERT=/etc/ci-local-authority.pem NIX_SSL_CERT_FILE=/etc/ci-local-authority.pem
		USER ${user:-root}
	EOF
	if ! "$REAL" build --quiet --tag "$name" "$folder" >"$folder/log" 2>&1; then
		cat "$folder/log" >&2
		rm -rf "$folder"
		return 1
	fi
	rm -rf "$folder"
	printf '%s' "$name"
}

case "${1:-}" in
complete-image)
	complete_image "$2"
	;;
run | create)
	words=("$@")
	at=1
	# The image is the first word that is neither an option nor the value of one.
	while [[ "${words[at]:-}" == -* ]]; do
		case "${words[at]}" in
		--*=* | --rm | --init | --privileged | --read-only | --detach | --interactive | --tty | --quiet | --publish-all | --no-healthcheck) ;;
		--* | -[ehluvwpm] | -[acl]) at=$((at + 1)) ;;
		-*) ;;
		esac
		at=$((at + 1))
	done
	# Assigned alone: an image that cannot be completed must stop here.
	image="$(complete_image "${words[at]}")"
	words[at]="$image"
	exec "$REAL" "${words[@]}"
	;;
*)
	exec "$REAL" "$@"
	;;
esac
