#!/usr/bin/env bash
# Prints the path of a new Firefox profile under <directory> whose window
# fills the Mac's built-in display, with first-run pages and prompts off.
#
#   tool/web/firefox_profile.sh <directory>
set -euo pipefail
profiles="$1"
dir="$profiles/$RANDOM$RANDOM"
mkdir -p "$dir"
cat >"$dir/user.js" <<'EOF'
user_pref("browser.shell.checkDefaultBrowser", false);
user_pref("browser.aboutwelcome.enabled", false);
user_pref("browser.startup.homepage_override.mstone", "ignore");
user_pref("datareporting.policy.dataSubmissionPolicyBypassNotification", true);
user_pref("toolkit.telemetry.reportingpolicy.firstRun", false);
user_pref("browser.tabs.warnOnClose", false);
user_pref("browser.sessionstore.resume_from_crash", false);
user_pref("trailhead.firstrun.didSeeAboutWelcome", true);
user_pref("app.normandy.enabled", false);
user_pref("app.shield.optoutstudies.enabled", false);
user_pref("messaging-system.rsexperimentloader.enabled", false);
user_pref("browser.newtabpage.activity-stream.asrouter.providers.message-groups", "");
user_pref("browser.newtabpage.activity-stream.asrouter.providers.cfr", "");
user_pref("datareporting.healthreport.uploadEnabled", false);
user_pref("datareporting.policy.dataSubmissionEnabled", false);
EOF
cat >"$dir/xulstore.json" <<'EOF'
{"chrome://browser/content/browser.xhtml":{"main-window":{"screenX":"0","screenY":"25","width":"1512","height":"957","sizemode":"normal"}}}
EOF
echo "$dir"
