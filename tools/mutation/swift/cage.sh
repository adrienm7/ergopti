#!/bin/bash
# tools/mutation/swift/cage.sh
#
# Runs one test program where a mutant can harm nothing. The launcher ends processes
# and removes folders, so a changed number or an empty path could reach the host's
# own. In here the disk is read-only but for a throwaway /tmp and home and the
# worker's folder, and no process or port of the host exists.
#
# USAGE: cage.sh <worker folder> <program> [<argument>...]
set -euo pipefail

if [ "${1:-}" != --inside ]; then
	exec unshare --user --map-root-user --mount --pid --net --fork --kill-child "$0" --inside "$(id -u)" "$(id -g)" "$@"
fi
user=$2 group=$3 folder=$4
shift 4

root=$folder/root
mkdir -p "$root"
mount --make-rprivate /
mount --rbind / "$root"
# A device or a system folder has no file of the user to protect.
findmnt -rno TARGET,OPTIONS --types noproc,sysfs,devtmpfs,devpts,cgroup2 | while read -r at options; do
	case "$at:$options" in "$root"*) ;; *) continue ;; esac
	# Without a program of its own per mount: this loop was two fifths of a run.
	kept=
	for option in ${options//,/ }; do
		case $option in nosuid | nodev | noexec | noatime | relatime | nodiratime) kept+=,$option ;; esac
	done
	kept=${kept#,}
	mount -o "remount,bind,ro${kept:+,$kept}" "$at"
done
mount -t proc proc "$root/proc"
mount -t tmpfs -o mode=1777 tmpfs "$root/dev/shm"
mount -t tmpfs -o mode=1777 tmpfs "$root/tmp"
# The commands of a Mac a test may start, over the host's own.
mount -t overlay -o "ro,lowerdir=$(dirname "$(realpath "$0")")/commands:/usr/bin" overlay "$root/usr/bin"
mkdir "$root/tmp/home"
# A test may start a copy of the launcher from a folder of its own: the switch is
# also found above /tmp, and what the copy reaches is written beside the original.
for name in mutation-active mutation-reached mutation-needs-mac; do ln -s "$folder/$name" "$root/tmp/$name"; done
# The builds may lie under /tmp, which the line above hid. Tests read their sources.
builds=$(dirname "$folder")
mkdir -p "$root$builds"
mount --bind "$builds" "$root$builds"
mount -o remount,bind,ro "$root$builds"
mount --bind "$folder" "$root$folder"
chown -R 0:0 "$root/tmp/home"
ip link set lo up

umask 022
export HOME=/tmp/home CFFIXED_USER_HOME=/tmp/home TMPDIR=/tmp SWIFT_BACKTRACE=enable=no
# This shell stays, as the parent every orphan falls back to: it collects them.
status=0
# The cage becomes the whole disk rather than a folder the program is confined to: only then does
# the kernel let a test open a room of its own inside, where it is root (AdministratorRoom.swift).
cd "$root"
pivot_root . .
umount -l .
cd "$folder"
unshare --user --map-user="$user" --map-group="$group" setsid --wait "$@" || status=$?
exit "$status"
