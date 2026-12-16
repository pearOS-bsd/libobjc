#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# session-mac.sh DIR [WITH_DISPATCH]: ONLY on a throwaway macOS VM (SIP off, disk changes discarded).  DIR holds libobjc.A.dylib and libobjc-trampolines.dylib
# (and libdispatch.dylib when ours goes in as well).  Every program the login session starts from now on loads them in place of Apple's
# (launchctl setenv DYLD_LIBRARY_PATH); the Finder, the Dock and the menu bar are restarted, some of Apple's applications are opened, and for each process
# the report says which libobjc is mapped, whether it is still alive and whether anything crashed.  Undone at the end (launchctl unsetenv).
d=$(cd "$1" && pwd) || exit 2; mkdir -p /tmp/pear-wf; codesign -f -s - $d/*.dylib || exit 1
s() { echo pear | sudo -S -p "" "$@"; }
console=$(stat -f %Su /dev/console); echo "console user: $console"
ls ~/Library/Logs/DiagnosticReports /Library/Logs/DiagnosticReports 2>/dev/null | grep ips | sort > /tmp/pear-wf/crash.before
gui() { s launchctl asuser $(id -u) sudo -u $(id -un) "$@"; }
# CONTROL=1: the same restart with a directory that holds none of ours (tells what an override does by itself)
[ -z "$CONTROL" ] || { d=/tmp/pear-wf/empty; mkdir -p $d; }
gui launchctl setenv DYLD_LIBRARY_PATH $d; echo "session DYLD_LIBRARY_PATH: $(gui launchctl getenv DYLD_LIBRARY_PATH)"
# the agents the login session restarts (Finder, Dock, menu bar) did NOT take the variable in the lab VM (launchd starts them without it); only what 'open --env' starts does
killall Finder Dock SystemUIServer ControlCenter NotificationCenter cfprefsd 2>/dev/null; sleep 5
for a in TextEdit Calculator Preview "System Settings" Safari Terminal; do gui open --env DYLD_LIBRARY_PATH=$d -a "$a" 2>&1; sleep 4; done
sleep 30
rc=0
for n in Finder Dock SystemUIServer ControlCenter NotificationCenter TextEdit Calculator Preview "System Settings" Safari Terminal; do
	p=$(pgrep -x "$n" | head -1)
	[ -n "$p" ] || { echo "$n: NOT RUNNING"; rc=1; continue; }
	m=$(s vmmap $p 2>/dev/null | grep -o "$d/[^ ]*" | sort -u | tr '\n' ' ')
	echo "$n: pid $p, mapped from $d: ${m:-NOTHING}, up $(ps -o etime= -p $p | tr -d ' ')"
done
echo "processes of the machine with ours mapped: $(s lsof 2>/dev/null | grep "$d/libobjc.A.dylib" | awk '{print $1}' | sort -u | tr '\n' ' ')"
ls ~/Library/Logs/DiagnosticReports /Library/Logs/DiagnosticReports 2>/dev/null | grep ips | sort > /tmp/pear-wf/crash.after
echo "new crash reports:"; comm -13 /tmp/pear-wf/crash.before /tmp/pear-wf/crash.after
mkdir -p /tmp/pear-wf/crashes
for f in $(comm -13 /tmp/pear-wf/crash.before /tmp/pear-wf/crash.after); do s cat ~/Library/Logs/DiagnosticReports/$f /Library/Logs/DiagnosticReports/$f 2>/dev/null > /tmp/pear-wf/crashes/$f; done
gui screencapture -x /tmp/pear-wf/shot.png 2>&1
gui launchctl unsetenv DYLD_LIBRARY_PATH
exit $rc
