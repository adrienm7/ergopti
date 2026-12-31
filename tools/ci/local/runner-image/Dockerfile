# tools/ci/local/runner-image/Dockerfile
#
# What the hosted Ubuntu runner has that the jobs of the CI count on. The
# languages come from the job's own setup steps, and every other package from the
# job itself: a tool missing here that a job uses is a tool to add, never a reason
# to call the job green.

ARG UBUNTU=latest
# The runner has a Node of its own, for the jobs that set none up.
FROM node:22-slim AS node
FROM ubuntu:${UBUNTU}
COPY --from=node /usr/local /usr/local
ARG RUNNER_UID
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
	&& apt-get install -y --no-install-recommends \
		apt-utils bash-completion binutils bison brotli build-essential bzip2 ca-certificates \
		cmake curl dbus dbus-x11 dnsutils docker.io docker-buildx file flex fakeroot fonts-dejavu-core fonts-liberation \
		fonts-noto-color-emoji g++ gawk gettext gh git gnupg iproute2 iputils-ping jq kmod less libssl-dev libxkbcommon0 \
		locales lsb-release lsof make netcat-openbsd ninja-build openssl patchelf perl \
		pkg-config procps psmisc python3 python3-dev python3-pip python3-venv rsync shellcheck socat \
		software-properties-common sqlite3 ssh strace sudo systemd time tree tzdata unzip wget \
		xauth xvfb xz-utils zip zsync zstd \
	&& rm -rf /var/lib/apt/lists/*
RUN userdel --remove ubuntu 2>/dev/null || true
RUN useradd --create-home --uid ${RUNNER_UID} --shell /bin/bash runner \
	&& usermod --append --groups adm,systemd-journal runner \
	&& printf 'runner ALL=(ALL) NOPASSWD:ALL\n' > /etc/sudoers.d/runner \
	&& chmod 0440 /etc/sudoers.d/runner
