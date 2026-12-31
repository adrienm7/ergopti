# tools/ci/local/runner-image/ubuntu.dockerfile
#
# What the hosted Ubuntu runner has that the jobs of the CI count on. The
# languages come from the job's own setup steps, and every other package from the
# job itself: a tool missing here that a job uses is a tool to add, never a reason
# to call the job green.

ARG UBUNTU=latest
ARG TARGETARCH
# The runner has a Node of its own, for the jobs that set none up.
FROM node:22-slim AS node
# PowerShell, as published; the checksums are those of its release (hashes.sha256).
FROM scratch AS powershell-amd64
ADD --checksum=sha256:59e5df675dacbfe45374c32c1bf2480168a33243423c9b19252d0476fd1b748c \
	https://github.com/PowerShell/PowerShell/releases/download/v7.4.13/powershell-7.4.13-linux-x64.tar.gz /powershell.tar.gz
FROM scratch AS powershell-arm64
ADD --checksum=sha256:bd48076333a08d210e87cb96215cfe49316ce09dd8c92f2cd79eef0f5112959c \
	https://github.com/PowerShell/PowerShell/releases/download/v7.4.13/powershell-7.4.13-linux-arm64.tar.gz /powershell.tar.gz
FROM powershell-${TARGETARCH} AS powershell
FROM ubuntu:${UBUNTU}
COPY --from=node /usr/local /usr/local
ARG RUNNER_UID
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
	&& apt-get install -y --no-install-recommends \
		apt-utils bash-completion binutils bison brotli build-essential bzip2 ca-certificates cargo \
		cmake curl dbus dbus-x11 dnsutils docker.io docker-buildx file flex fakeroot fonts-dejavu-core fonts-liberation \
		fonts-noto-color-emoji g++ gawk gettext gh git gnupg golang-go iproute2 iputils-ping jq kmod less libicu-dev libssl-dev libxkbcommon0 \
		locales lsb-release lsof make netcat-openbsd ninja-build openjdk-17-jdk-headless openssl patchelf perl \
		pkg-config procps psmisc python-is-python3 python3 python3-dev python3-pip python3-venv rsync shellcheck socat \
		software-properties-common sqlite3 ssh strace sudo systemd time tree tzdata unzip wget \
		xauth xvfb xz-utils zip zsync zstd \
	&& rm -rf /var/lib/apt/lists/*
# The browser the site checks start when Playwright installed none.
# Docker downloads it: behind a proxy that signs, only the host trusts the answer.
ADD https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb /tmp/chrome.deb
RUN apt-get update && apt-get install -y --no-install-recommends /tmp/chrome.deb \
	&& rm -rf /tmp/chrome.deb /var/lib/apt/lists/*
COPY --from=powershell /powershell.tar.gz /tmp/
RUN mkdir -p /opt/microsoft/powershell/7 \
	&& tar -xzf /tmp/powershell.tar.gz -C /opt/microsoft/powershell/7 \
	&& rm /tmp/powershell.tar.gz \
	&& chmod +x /opt/microsoft/powershell/7/pwsh
RUN ln -s /opt/microsoft/powershell/7/pwsh /usr/bin/pwsh && pwsh -NoProfile -Command 'exit 0'
RUN userdel --remove ubuntu 2>/dev/null || true
# A folder mounted below .cache makes Docker create it, for root, when it is missing.
RUN useradd --create-home --uid ${RUNNER_UID} --shell /bin/bash runner \
	&& install --directory --owner=runner --group=runner ~runner/.cache \
	&& usermod --append --groups adm,systemd-journal runner \
	&& printf 'runner ALL=(ALL) NOPASSWD:ALL\n' > /etc/sudoers.d/runner \
	&& chmod 0440 /etc/sudoers.d/runner
