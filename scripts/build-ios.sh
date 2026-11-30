#!/usr/bin/env bash
# Builds MarketPulse, then installs and launches it on the connected iPhone.
set -euo pipefail

cd "$(dirname "$0")/.."
xcodegen generate --quiet

if [[ $# -gt 0 ]]; then
    device=$1
else
    device=$(xcrun devicectl list devices --json-output - 2>/dev/null | python3 -I -c '
import json, sys
devices = json.load(sys.stdin)["result"]["devices"]
connected = [d for d in devices if d.get("hardwareProperties", {}).get("reality") == "physical"
             and d.get("connectionProperties", {}).get("tunnelState") == "connected"]
print(connected[0]["hardwareProperties"]["udid"] if len(connected) == 1 else "")
')
fi
[[ -n "$device" ]] || { echo "Connect one iPhone by cable, or pass its UDID: $0 <udid>" >&2; exit 1; }

configuration=${CONFIGURATION:-Release}
xcodebuild -quiet -project MarketPulse.xcodeproj -scheme MarketPulse -configuration "$configuration" \
    -destination "id=$device" -derivedDataPath build -allowProvisioningUpdates build
xcrun devicectl device install app --device "$device" "build/Build/Products/$configuration-iphoneos/MarketPulse.app"
if ! launched=$(xcrun devicectl device process launch --device "$device" com.stockjingxuan.mobile 2>&1); then
    echo "$launched" >&2
    if grep -q "explicitly trusted" <<<"$launched"; then
        echo "已安装。首次打开前先在手机上信任开发者一次：设置 → 通用 → VPN与设备管理 → 开发者APP → 信任。" >&2
    fi
    exit 1
fi
