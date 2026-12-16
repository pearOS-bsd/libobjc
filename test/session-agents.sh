#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# session-agents.sh DIR: ONLY on a throwaway macOS VM (SIP off, disk changes discarded).  Puts our libobjc (and libdispatch.dylib when DIR has it) into
# the five login-session agents that launchctl setenv does not reach: Finder, Dock, SystemUIServer, ControlCenter, NotificationCenter.
# Each Apple job plist is copied to /tmp, given EnvironmentVariables:DYLD_LIBRARY_PATH, and bootstrapped into gui/<uid> under the same Label after
# the Apple one is booted out (nothing under /System is touched; a reboot brings Apple's jobs back).  Then it opens a Finder window and some apps and reports,
# per agent, whether vmmap shows our libraries.
d=$(cd "$1" && pwd) || exit 2; J=/tmp/pear-wf/jobs; mkdir -p $J; codesign -f -s - $d/*.dylib || exit 1
s() { echo pear | sudo -S -p "" "$@"; }; u=$(id -u)
for n in Finder Dock SystemUIServer controlcenter notificationcenterui; do
	dst=$J/$n.plist; cp /System/Library/LaunchAgents/com.apple.$n.plist $dst; chmod u+w $dst
	/usr/libexec/PlistBuddy -c "Add :EnvironmentVariables dict" -c "Add :EnvironmentVariables:DYLD_LIBRARY_PATH string $d" $dst
	label=$(/usr/libexec/PlistBuddy -c "Print :Label" $dst)
	launchctl bootout gui/$u/$label 2>&1 | tail -1; sleep 1; launchctl bootstrap gui/$u $dst 2>&1 | tail -2
done
# Dock and SystemUIServer have KeepAlive AfterInitialDemand: they wait for demand, so start them (kickstart works on a user-domain job)
launchctl kickstart gui/$u/com.apple.Dock.agent; launchctl kickstart gui/$u/com.apple.SystemUIServer.agent; sleep 10
open ~; sleep 3; open -a Calculator; open -a Safari; sleep 3; open -a "System Settings"; sleep 20
ls ~/Library/Logs/DiagnosticReports | sort > /tmp/pear-wf/crash.0
sleep ${SOAK:-120}
rc=0
for n in Finder Dock SystemUIServer ControlCenter NotificationCenter; do
	p=$(pgrep -x $n | head -1); [ -n "$p" ] || { echo "$n: NOT RUNNING"; rc=1; continue; }
	v=$(s vmmap $p 2>/dev/null)
	echo "$n: pid $p up $(ps -o etime= -p $p | tr -d ' '), libobjc mappings $(echo "$v" | grep -c "$d/libobjc.A"), libdispatch mappings $(echo "$v" | grep -c "$d/libdispatch")"
done
echo "new crash reports (ControlCenter loops with Apple's libraries too, BoardServices):"
ls ~/Library/Logs/DiagnosticReports | sort | comm -13 /tmp/pear-wf/crash.0 - | grep -v '^ControlCenter-\|^SFA-'
launchctl asuser $u screencapture -x /tmp/pear-wf/agents.png 2>&1
exit $rc
