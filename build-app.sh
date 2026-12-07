#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="Clipcove"
CERT_NAME="Nook Local Signing"
INSTALL_PATH="/Applications/${APP_NAME}.app"
ENTITLEMENTS="${SCRIPT_DIR}/Clipcove/Clipcove.entitlements"

INSTALL=false
case "${1:-}" in
  "")
    ;;
  --install)
    INSTALL=true
    ;;
  *)
    echo "用法: $0 [--install]" >&2
    exit 1
    ;;
esac

if ! security find-identity -v -p codesigning | grep -Fq "\"${CERT_NAME}\""; then
  echo "错误：钥匙串中未找到有效的代码签名证书「${CERT_NAME}」，请先创建并信任该证书后再试。" >&2
  exit 1
fi

DERIVED_DATA="$(mktemp -d -t clipcove-build)"
cleanup_on_error() {
  rm -rf "${DERIVED_DATA}"
}
trap cleanup_on_error ERR

echo "正在编译 ${APP_NAME} (Release)…"
xcodebuild -quiet \
  -project "${SCRIPT_DIR}/Clipcove.xcodeproj" \
  -scheme Clipcove \
  -configuration Release \
  -derivedDataPath "${DERIVED_DATA}" \
  CODE_SIGN_IDENTITY="${CERT_NAME}" \
  DEVELOPMENT_TEAM= \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_ENTITLEMENTS="${ENTITLEMENTS}" \
  build

APP_PATH="${DERIVED_DATA}/Build/Products/Release/${APP_NAME}.app"
if [[ ! -d "${APP_PATH}" ]]; then
  echo "错误：未找到编译产物 ${APP_PATH}" >&2
  rm -rf "${DERIVED_DATA}"
  exit 1
fi

if [[ "${INSTALL}" == false ]]; then
  echo "编译完成：${APP_PATH}"
  exit 0
fi

if pgrep -x "${APP_NAME}" >/dev/null 2>&1; then
  echo "正在退出运行中的 ${APP_NAME}…"
  osascript -e "quit app \"${APP_NAME}\"" >/dev/null 2>&1 || true

  for _ in $(seq 1 50); do
    if ! pgrep -x "${APP_NAME}" >/dev/null 2>&1; then
      break
    fi
    sleep 0.2
  done

  if pgrep -x "${APP_NAME}" >/dev/null 2>&1; then
    echo "错误：${APP_NAME} 未能在超时内退出，请手动退出后重试。" >&2
    rm -rf "${DERIVED_DATA}"
    exit 1
  fi
fi

echo "正在安装到 ${INSTALL_PATH}…"
rm -rf "${INSTALL_PATH}"
ditto "${APP_PATH}" "${INSTALL_PATH}"
rm -rf "${DERIVED_DATA}"

echo "正在启动 ${APP_NAME}…"
open "${INSTALL_PATH}"
echo "安装并启动完成。"
