#!/bin/zsh
# Builds a Release copy of Secret Vault, verifies its signature and entitlements, and installs it
# to /Applications. Usage (from anywhere):  zsh scripts/install-release.sh [TEAM_ID] [--verify-only]
# The Team ID can also come from $SV_TEAM_ID. Using the same team as before keeps access to the
# existing vault key (ADR-014).
set -euo pipefail
export PATH="/opt/homebrew/bin:$PATH"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERIFY_ONLY=0
ARGS=()
for a in "$@"; do [[ "$a" == "--verify-only" ]] && VERIFY_ONLY=1 || ARGS+=("$a"); done
TEAM="${ARGS[1]:-${SV_TEAM_ID:-}}"
[[ -n "$TEAM" ]] || { echo "Give your 10-character Apple Team ID: zsh scripts/install-release.sh ABCDE12345"; exit 1; }
command -v xcodegen >/dev/null || { echo "Installing XcodeGen with Homebrew…"; brew install xcodegen; }

mkdir -p "$ROOT/.build"   # a fresh clone or a release download has no build folder yet
cd "$ROOT/App"
SV_TEAM_ID="$TEAM" xcodegen generate --quiet
echo "Building Release (team $TEAM)…"
xcodebuild -project SecretVault.xcodeproj -scheme SecretVault -configuration Release \
  -derivedDataPath "$ROOT/.build/xcode" -allowProvisioningUpdates build > "$ROOT/.build/release-build.log" 2>&1 \
  || { grep -E "error:" "$ROOT/.build/release-build.log" | sort -u; echo "Build failed — full log: .build/release-build.log"; exit 1; }
APP="$ROOT/.build/xcode/Build/Products/Release/Secret Vault.app"

echo "Verifying…"
codesign --verify --strict "$APP"
ENTFILE="$(mktemp)"; trap 'rm -f "$ENTFILE"' EXIT
codesign -d --entitlements - --xml "$APP" > "$ENTFILE" 2>/dev/null
val() { /usr/libexec/PlistBuddy -c "Print :$1" "$ENTFILE" 2>/dev/null || echo "<absent>"; }
fail=0
for bad in com.apple.security.get-task-allow com.apple.security.network.client com.apple.security.network.server; do
  [[ "$(val $bad)" == "<absent>" || "$(val $bad)" == "false" ]] || { echo "  ✗ unexpected entitlement: $bad"; fail=1; }
done
[[ "$(val com.apple.security.app-sandbox)" == "true" ]] || { echo "  ✗ App Sandbox missing"; fail=1; }
[[ "$(val keychain-access-groups:0)" == "$TEAM.com.rakinsadaftab.secretvault" ]] || { echo "  ✗ Keychain access group missing"; fail=1; }
SIGINFO="$(codesign -dvv "$APP" 2>&1)"   # captured first: grep -q + pipefail would misreport a SIGPIPE
[[ "$SIGINFO" == *"flags="*"(runtime)"* ]] || { echo "  ✗ hardened runtime off"; fail=1; }
[[ "$SIGINFO" == *"TeamIdentifier=$TEAM"* ]] || { echo "  ✗ not signed by team $TEAM"; fail=1; }
(( fail == 0 )) || { echo "Not installing: the build failed the security checks above."; exit 1; }
echo "  ✓ signature valid, hardened runtime, sandbox, no network, no debugger entitlement"
(( VERIFY_ONLY == 0 )) || { echo "Verified (not installed): $APP"; exit 0; }

osascript -e 'tell application id "com.rakinsadaftab.secretvault" to quit' >/dev/null 2>&1 || true
rm -rf "/Applications/Secret Vault.app"
ditto "$APP" "/Applications/Secret Vault.app"
echo "Installed: /Applications/Secret Vault.app  (version $(defaults read "/Applications/Secret Vault.app/Contents/Info" CFBundleShortVersionString))"
