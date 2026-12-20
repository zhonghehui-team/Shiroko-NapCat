#!/usr/bin/env bash
set -euo pipefail

# Shiroko-NapCat Linux 一键部署脚本
# 用法:
#   curl -fsSL <url> -o install.sh && sudo bash install.sh
#   sudo bash install.sh --mode shell|framework --version latest|vX.Y.Z --install-qq

REPO="zhonghehui-team/Shiroko-NapCat"
MODE="shell"
VERSION="latest"
INSTALL_DIR="/opt/shiroko-napcat"
QQ_DIR=""
CREATE_SERVICE="1"
SERVICE_NAME="shiroko-napcat"
FORCE="0"
INSTALL_QQ="0"
QQ_PACKAGE=""
QQ_URL=""
LOCAL_SOURCE=""

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

log()  { echo -e "${CYAN}[Shiroko-NapCat]${NC} $*"; }
ok()   { echo -e "${GREEN}[OK]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
err()  { echo -e "${RED}[ERR]${NC} $*" >&2; }
die()  { err "$*"; exit 1; }

usage() {
  cat <<'EOF'
Shiroko-NapCat Linux 部署脚本

选项:
  --mode shell|framework        安装模式（默认: shell）
  --version latest|<tag>        版本标签（默认: latest，自动回退到最新预发布）
  --install-dir <dir>           安装目录（默认: /opt/shiroko-napcat）
  --qq-dir <dir>                QQ 安装目录（默认自动探测 /opt/QQ）
  --service-name <name>         systemd 服务名（默认: shiroko-napcat）
  --no-service                  不创建 systemd 服务
  --force                       全量覆盖安装目录（默认保留 config/ 与 logs/）
  --install-qq                  未检测到本地 QQ 且无内置包时，联网下载并安装最新版 QQ
  --qq-package <deb|rpm|appimage> 指定 QQ 包格式（默认自动检测）
  --qq-url <url>                指定 QQ 安装包下载地址（优先使用）
  --local <zip|dir>             从本地发布包/目录安装（推荐）
  -h, --help                    显示帮助

示例:
  # 在解压后的发布包目录内执行（推荐）
  sudo bash install.sh --local .

  # 从本地 zip 安装
  sudo bash install.sh --local ./NapCat.Shell.zip --install-qq

  # 从 GitHub Release 下载安装（需要网络）
  sudo bash install.sh --version latest --install-qq
EOF
}

need_cmd() { command -v "$1" >/dev/null 2>&1; }

as_root() {
  if [[ "${EUID}" -ne 0 ]]; then
    if need_cmd sudo; then
      sudo "$@"
    else
      die "需要 root 权限: $*"
    fi
  else
    "$@"
  fi
}

detect_pkg_mgr() {
  if need_cmd apt-get || need_cmd dpkg; then echo "deb"; return; fi
  if need_cmd dnf || need_cmd yum || need_cmd rpm; then echo "rpm"; return; fi
  echo "appimage"
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --mode) MODE="${2:-}"; shift 2 ;;
      --version) VERSION="${2:-}"; shift 2 ;;
      --install-dir) INSTALL_DIR="${2:-}"; shift 2 ;;
      --qq-dir) QQ_DIR="${2:-}"; shift 2 ;;
      --service-name) SERVICE_NAME="${2:-}"; shift 2 ;;
      --no-service) CREATE_SERVICE="0"; shift 1 ;;
      --force) FORCE="1"; shift 1 ;;
      --install-qq) INSTALL_QQ="1"; shift 1 ;;
      --qq-package) QQ_PACKAGE="${2:-}"; shift 2 ;;
      --qq-url) QQ_URL="${2:-}"; shift 2 ;;
      --local) LOCAL_SOURCE="${2:-}"; shift 2 ;;
      -h|--help) usage; exit 0 ;;
      *) die "未知参数: $1（使用 --help 查看）" ;;
    esac
  done
}

detect_env() {
  case "$MODE" in
    shell|framework) ;;
    *) die "--mode 仅支持 shell 或 framework" ;;
  esac

  ARCH="$(uname -m)"
  case "$ARCH" in
    x86_64|amd64) ARCH_LABEL="x64" ;;
    aarch64|arm64) ARCH_LABEL="arm64" ;;
    *) warn "未识别架构: $ARCH，将按原样继续"; ARCH_LABEL="$ARCH" ;;
  esac

  if [[ -z "$QQ_DIR" ]]; then
    if [[ -d "/opt/QQ" ]]; then
      QQ_DIR="/opt/QQ"
    elif [[ -d "/usr/share/QQ" ]]; then
      QQ_DIR="/usr/share/QQ"
    else
      QQ_DIR="/opt/QQ"
    fi
  fi

  for c in curl unzip; do
    need_cmd "$c" || die "缺少依赖命令: $c（请先安装）"
  done
}

fetch_release() {
  local api_base releases_json http_code release_url
  api_base="https://api.github.com/repos/${REPO}/releases"
  release_json="${TMP_DIR}/release.json"

  if [[ "$VERSION" == "latest" ]]; then
    log "获取最新发布信息..."
    http_code="$(curl -sSL -w '%{http_code}' -o "$release_json" "${api_base}/latest")" || true
    if [[ "$http_code" != "200" ]]; then
      releases_json="${TMP_DIR}/releases.json"
      http_code="$(curl -sSL -w '%{http_code}' -o "$releases_json" "${api_base}?per_page=20")" || true
      [[ "$http_code" == "200" ]] || die "获取 release 列表失败 (HTTP ${http_code})"
      if need_cmd python3; then
        python3 - "$releases_json" "$release_json" <<'PY'
import json,sys
releases = json.load(open(sys.argv[1]))
pick = None
for r in releases:
    if r.get('draft'):
        continue
    if r.get('assets'):
        pick = r
        break
    if pick is None:
        pick = r
if not pick:
    sys.exit(2)
open(sys.argv[2], 'w').write(json.dumps(pick))
PY
      else
        TAG_NAME="$(grep -o '"tag_name"[[:space:]]*:[[:space:]]*"[^"]*"' "$releases_json" | head -1 | sed 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/')"
        [[ -n "$TAG_NAME" ]] || die "无法从 release 列表解析版本（建议安装 python3）"
        http_code="$(curl -sSL -w '%{http_code}' -o "$release_json" "${api_base}/tags/${TAG_NAME}")" || true
        [[ "$http_code" == "200" ]] || die "获取 release 失败 (HTTP ${http_code})"
      fi
    fi
  else
    release_url="${api_base}/tags/${VERSION}"
    log "获取发布信息: ${release_url}"
    http_code="$(curl -sSL -w '%{http_code}' -o "$release_json" "$release_url")" || true
    [[ "$http_code" == "200" ]] || die "获取 release 失败 (HTTP ${http_code})，请确认版本号是否正确"
  fi

  if need_cmd python3; then
    TAG_NAME="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("tag_name",""))' "$release_json")"
  else
    TAG_NAME="$(grep -o '"tag_name"[[:space:]]*:[[:space:]]*"[^"]*"' "$release_json" | head -1 | sed 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/')"
  fi
  [[ -n "$TAG_NAME" ]] || die "无法解析 release tag_name"
  ok "目标版本: ${TAG_NAME}"
}

download_package() {
  local asset_name download_url http_code
  if [[ "$MODE" == "shell" ]]; then
    asset_name="NapCat.Shell.zip"
  else
    asset_name="NapCat.Framework.zip"
  fi

  download_url=""
  if need_cmd python3; then
    download_url="$(python3 - "$release_json" "$asset_name" <<'PY'
import json,sys
data=json.load(open(sys.argv[1]))
name=sys.argv[2]
for a in data.get('assets',[]):
    if a.get('name') == name:
        print(a.get('browser_download_url',''))
        break
PY
)"
  fi
  [[ -n "$download_url" ]] || download_url="https://github.com/${REPO}/releases/download/${TAG_NAME}/${asset_name}"

  ZIP_PATH="${TMP_DIR}/${asset_name}"
  log "下载: ${download_url}"
  http_code="$(curl -fL --retry 3 --retry-delay 2 -w '%{http_code}' -o "$ZIP_PATH" "$download_url")" || true
  if [[ "$http_code" != "200" ]]; then
    die "下载失败 (HTTP ${http_code}): ${download_url}"
  fi
  ok "下载完成: ${asset_name} ($(du -h "$ZIP_PATH" | awk '{print $1}'))"
}

install_package() {
  local work_dir src_dir found backup_dir keep

  if [[ -n "${SRC_DIR:-}" ]]; then
    src_dir="$SRC_DIR"
  else
    [[ -n "${ZIP_PATH:-}" && -f "$ZIP_PATH" ]] || die "未找到可安装的 NapCat 包（请使用 --local 指定 zip/目录）"
    work_dir="${TMP_DIR}/extract"
    mkdir -p "$work_dir"
    unzip -oq "$ZIP_PATH" -d "$work_dir"
    src_dir="$work_dir"
    if [[ ! -f "$src_dir/package.json" && ! -f "$src_dir/napcat.mjs" ]]; then
      found="$(find "$work_dir" -maxdepth 2 -type f \( -name 'napcat.mjs' -o -name 'package.json' \) | head -1 || true)"
      [[ -n "$found" ]] && src_dir="$(dirname "$found")"
    fi
  fi

  as_root mkdir -p "$INSTALL_DIR"

  backup_dir="${TMP_DIR}/backup"
  mkdir -p "$backup_dir"
  local had_user_config="0"
  if [[ -f "${INSTALL_DIR}/config/napcat.json" ]]; then
    had_user_config="1"
  fi
  for keep in config logs; do
    if [[ -d "${INSTALL_DIR}/${keep}" ]]; then
      cp -a "${INSTALL_DIR}/${keep}" "${backup_dir}/${keep}"
    fi
  done

  if [[ "$FORCE" == "1" && -d "$INSTALL_DIR" ]]; then
    log "清理旧安装 (--force)"
    as_root find "$INSTALL_DIR" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
  fi

  log "部署文件到 ${INSTALL_DIR}"
  as_root cp -a "${src_dir}/." "${INSTALL_DIR}/"

  for keep in config logs; do
    if [[ -d "${backup_dir}/${keep}" ]]; then
      as_root mkdir -p "${INSTALL_DIR}/${keep}"
      as_root cp -a "${backup_dir}/${keep}/." "${INSTALL_DIR}/${keep}/"
    fi
  done

  as_root mkdir -p "${INSTALL_DIR}/config"
  if [[ "$had_user_config" == "1" ]]; then
    ok "保留现有配置: ${INSTALL_DIR}/config/napcat.json"
  else
    cat > "${TMP_DIR}/napcat.json" <<'JSON'
{
  "fileLog": true,
  "consoleLog": true,
  "fileLogLevel": "debug",
  "consoleLogLevel": "info",
  "packetBackend": "auto",
  "packetServer": "",
  "o3HookMode": 0,
  "autoTimeSync": true,
  "sendMessageDelayMs": 0,
  "sendMessageRandomDelayMs": 0,
  "sendMessageMinIntervalMs": 0,
  "sendMessageMaxPerMinute": 0,
  "bypass": {
    "hook": true,
    "window": true,
    "module": true,
    "process": true,
    "container": true,
    "js": true
  }
}
JSON
    as_root cp "${TMP_DIR}/napcat.json" "${INSTALL_DIR}/config/napcat.json"
    ok "已生成默认配置: ${INSTALL_DIR}/config/napcat.json"
  fi
}

write_launcher() {
  cat > "${TMP_DIR}/run.sh" <<RUN
#!/usr/bin/env bash
set -euo pipefail
export NAPCAT_QQ_PATH="\${NAPCAT_QQ_PATH:-${QQ_DIR}}"
export LD_LIBRARY_PATH="\${NAPCAT_QQ_PATH}:\${NAPCAT_QQ_PATH}/resources/app:\${LD_LIBRARY_PATH:-}"
cd "${INSTALL_DIR}"
exec node napcat.mjs "\$@"
RUN
  as_root cp "${TMP_DIR}/run.sh" "${INSTALL_DIR}/run.sh"
  as_root chmod +x "${INSTALL_DIR}/run.sh"
  ok "启动脚本已生成: ${INSTALL_DIR}/run.sh"
}

install_systemd_service() {
  [[ "$CREATE_SERVICE" == "1" ]] || { log "已跳过 systemd 服务创建（--no-service）"; return; }
  if ! need_cmd systemctl; then
    warn "未检测到 systemd，跳过服务创建"
    return
  fi
  local service_file
  service_file="/etc/systemd/system/${SERVICE_NAME}.service"
  cat > "${TMP_DIR}/${SERVICE_NAME}.service" <<SERVICE
[Unit]
Description=Shiroko-NapCat (${MODE})
After=network.target

[Service]
Type=simple
WorkingDirectory=${INSTALL_DIR}
Environment=NAPCAT_QQ_PATH=${QQ_DIR}
ExecStart=/usr/bin/env node ${INSTALL_DIR}/napcat.mjs
Restart=on-failure
RestartSec=5
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
SERVICE
  as_root cp "${TMP_DIR}/${SERVICE_NAME}.service" "$service_file"
  as_root systemctl daemon-reload
  ok "已创建 systemd 服务: ${SERVICE_NAME}"
  log "启动:     sudo systemctl start ${SERVICE_NAME}"
  log "开机自启: sudo systemctl enable ${SERVICE_NAME}"
  log "查看日志: sudo journalctl -u ${SERVICE_NAME} -f"
}

install_qq_package_file() {
  local pkg="$1"
  case "$pkg" in
    *.deb)
      if need_cmd apt-get; then
        as_root apt-get install -y "$pkg" || as_root dpkg -i "$pkg" || true
        as_root apt-get -f install -y || true
      elif need_cmd dpkg; then
        as_root dpkg -i "$pkg" || true
      else
        die "未找到 dpkg/apt-get，无法安装 .deb"
      fi
      ;;
    *.rpm)
      if need_cmd dnf; then
        as_root dnf install -y "$pkg"
      elif need_cmd yum; then
        as_root yum install -y "$pkg"
      elif need_cmd rpm; then
        as_root rpm -Uvh --replacepkgs "$pkg"
      else
        die "未找到 rpm/dnf/yum，无法安装 .rpm"
      fi
      ;;
    *.AppImage)
      as_root mkdir -p "$QQ_DIR"
      as_root cp "$pkg" "$QQ_DIR/QQ.AppImage"
      as_root chmod +x "$QQ_DIR/QQ.AppImage"
      warn "AppImage 已放置到 $QQ_DIR/QQ.AppImage，请确保系统已具备运行依赖"
      ;;
    *)
      die "不支持的 QQ 包格式: $pkg"
      ;;
  esac
  if [[ -d "/opt/QQ" ]]; then QQ_DIR="/opt/QQ"; fi
}

find_bundled_qq() {
  local fmt arch_pat
  [[ -d "${INSTALL_DIR}/qq" ]] || return 1
  fmt="$QQ_PACKAGE"
  [[ -n "$fmt" ]] || fmt="$(detect_pkg_mgr)"
  if [[ "$ARCH_LABEL" == "x64" ]]; then arch_pat="amd64\|x86_64"; else arch_pat="arm64\|aarch64"; fi

  BUNDLED_QQ="$(find "${INSTALL_DIR}/qq" -maxdepth 1 -type f \( -name "*.deb" -o -name "*.rpm" -o -name "*.AppImage" \) | grep -i "$arch_pat" | grep -i "\.${fmt}$" | head -1 || true)"
  if [[ -z "$BUNDLED_QQ" ]]; then
    BUNDLED_QQ="$(find "${INSTALL_DIR}/qq" -maxdepth 1 -type f \( -name "*.deb" -o -name "*.rpm" -o -name "*.AppImage" \) | grep -i "$arch_pat" | head -1 || true)"
  fi
  [[ -n "$BUNDLED_QQ" ]]
}

extract_qq_url() {
  local cfg_file="$1" arch="$2" fmt="$3" key block url
  if [[ "$arch" == "x64" ]]; then
    key="x64DownloadUrl"
  else
    key="armDownloadUrl"
  fi

  # 不依赖 python3：从 linuxConfig.js 中提取对应架构/格式的下载地址
  block="$(grep -oE "\"${key}\"[[:space:]]*:[[:space:]]*\\{[^}]*\\}" "$cfg_file" | head -1 || true)"
  if [[ -z "$block" ]]; then
    url="$(grep -oE "\"${key}\"[[:space:]]*:[[:space:]]*\"https://[^\"]+\"" "$cfg_file" | head -1 | sed -E 's/.*"(https:\/\/[^"]+)".*/\1/')"
    echo "$url"
    return 0
  fi

  url="$(echo "$block" | grep -oE "\"${fmt}\"[[:space:]]*:[[:space:]]*\"https://[^\"]+\"" | head -1 | sed -E 's/.*"(https:\/\/[^"]+)".*/\1/')"
  if [[ -z "$url" ]]; then
    for fmt_fallback in deb rpm appimage; do
      url="$(echo "$block" | grep -oE "\"${fmt_fallback}\"[[:space:]]*:[[:space:]]*\"https://[^\"]+\"" | head -1 | sed -E 's/.*"(https:\/\/[^"]+)".*/\1/')"
      [[ -n "$url" ]] && break
    done
  fi
  echo "$url"
}

download_latest_qq() {
  local cfg tmp_cfg fmt url ext tried key block

  # 用户指定 QQ URL 时直接使用
  if [[ -n "$QQ_URL" ]]; then
    case "$QQ_URL" in
      *.deb) ext="deb" ;;
      *.rpm) ext="rpm" ;;
      *.AppImage) ext="AppImage" ;;
      *) ext="${QQ_PACKAGE:-deb}" ;;
    esac
    QQ_PKG_PATH="${TMP_DIR}/QQ-install.${ext}"
    log "下载 QQ（指定 URL）: $QQ_URL"
    curl -fL --retry 2 --retry-delay 2 -o "$QQ_PKG_PATH" "$QQ_URL" || die "下载 QQ 安装包失败: $QQ_URL"
    ok "QQ 安装包下载完成: $(basename "$QQ_PKG_PATH")"
    return 0
  fi

  cfg="https://cdn-go.cn/qq-web/im.qq.com_new/latest/rainbow/linuxConfig.js"
  tmp_cfg="${TMP_DIR}/linuxConfig.js"
  log "获取 Linux QQ 最新版本信息..."
  curl -fsSL "$cfg" -o "$tmp_cfg" || die "获取 QQ 版本信息失败: $cfg"

  fmt="$QQ_PACKAGE"
  [[ -n "$fmt" ]] || fmt="$(detect_pkg_mgr)"

  # 构造候选 URL 列表：首选指定格式，其次同架构其他格式
  tried=""
  for try_fmt in "$fmt" deb rpm appimage; do
    url="$(extract_qq_url "$tmp_cfg" "$ARCH_LABEL" "$try_fmt")"
    [[ -n "$url" ]] || continue
    echo " $tried " | grep -q " $url " && continue
    tried="${tried} ${url}"

    case "$url" in
      *.deb) ext="deb" ;;
      *.rpm) ext="rpm" ;;
      *.AppImage) ext="AppImage" ;;
      *) ext="$try_fmt" ;;
    esac
    QQ_PKG_PATH="${TMP_DIR}/QQ-install.${ext}"
    log "下载 Linux QQ (${try_fmt}): $url"
    if curl -fL --retry 2 --retry-delay 2 -o "$QQ_PKG_PATH" "$url"; then
      ok "QQ 安装包下载完成: $(basename "$QQ_PKG_PATH")"
      return 0
    fi
    warn "下载失败，尝试其他格式/地址..."
    rm -f "$QQ_PKG_PATH"
  done

  # 兜底：尝试已知最新版地址（避免 CDN 返回旧配置导致 403）
  local fallback_urls=""
  if [[ "$ARCH_LABEL" == "x64" ]]; then
    fallback_urls="https://qqdl.gtimg.cn/qqfile/QQNTV2/9.9.38/release/1f13231a/QQ_3.2.36_261216_x86_64_01.rpm https://qqdl.gtimg.cn/qqfile/QQNTV2/9.9.38/release/1f13231a/QQ_3.2.36_261216_amd64_01.deb https://qqdl.gtimg.cn/qqfile/QQNTV2/9.9.38/release/1f13231a/QQ_3.2.36_261216_x86_64_01.AppImage"
  else
    fallback_urls="https://qqdl.gtimg.cn/qqfile/QQNTV2/9.9.38/release/1f13231a/QQ_3.2.36_261216_aarch64_01.rpm https://qqdl.gtimg.cn/qqfile/QQNTV2/9.9.38/release/1f13231a/QQ_3.2.36_261216_arm64_01.deb https://qqdl.gtimg.cn/qqfile/QQNTV2/9.9.38/release/1f13231a/QQ_3.2.36_261216_arm64_01.AppImage"
  fi
  for url in $fallback_urls; do
    echo " $tried " | grep -q " $url " && continue
    case "$url" in
      *.deb) ext="deb" ;;
      *.rpm) ext="rpm" ;;
      *.AppImage) ext="AppImage" ;;
      *) ext="bin" ;;
    esac
    QQ_PKG_PATH="${TMP_DIR}/QQ-install.${ext}"
    log "尝试兜底地址: $url"
    if curl -fL --retry 2 --retry-delay 2 -o "$QQ_PKG_PATH" "$url"; then
      ok "QQ 安装包下载完成: $(basename "$QQ_PKG_PATH")"
      return 0
    fi
    rm -f "$QQ_PKG_PATH"
  done

  die "下载 QQ 安装包失败（已尝试所有可用地址）"
}

setup_qq_compat() {
  # 兼容旧版 QQ 扁平目录结构：补齐 NapCat 期望的 versions 路径
  local app_dir ver pkg_ver
  app_dir="${QQ_DIR}/resources/app"
  [[ -d "$app_dir" ]] || return 0

  pkg_ver=""
  if [[ -f "${app_dir}/package.json" ]]; then
    pkg_ver="$(grep -oE '"version"[[:space:]]*:[[:space:]]*"[^"]+"' "${app_dir}/package.json" | head -1 | sed -E 's/.*"([^"]+)".*/\1/' || true)"
  fi

  if [[ -n "$pkg_ver" && -f "${app_dir}/wrapper.node" ]]; then
    mkdir -p "${app_dir}/versions/${pkg_ver}"
    for f in wrapper.node package.json; do
      if [[ -f "${app_dir}/${f}" && ! -e "${app_dir}/versions/${pkg_ver}/${f}" ]]; then
        ln -sfn "${app_dir}/${f}" "${app_dir}/versions/${pkg_ver}/${f}"
      fi
    done
  fi

  # 兼容 NapCat 旧版按 process.execPath 推导 QQ 路径的行为
  if [[ -d "${QQ_DIR}/resources" && ! -e "/usr/bin/resources" ]]; then
    ln -sfn "${QQ_DIR}/resources" "/usr/bin/resources" 2>/dev/null || true
  fi
}

install_qq_if_requested() {
  if [[ -x "${QQ_DIR}/qq" || -d "${QQ_DIR}/resources" ]]; then
    ok "检测到 QQ 已安装（${QQ_DIR}）"
    setup_qq_compat
    return 0
  fi

  # 未检测到本地 QQ 时，优先自动使用发布包内置 QQ
  local pkg=""
  if find_bundled_qq; then
    pkg="$BUNDLED_QQ"
    log "未检测到本地 QQ，自动使用发布包内置 QQ 安装包: $(basename "$pkg")"
    log "安装 Linux QQ..."
    install_qq_package_file "$pkg"
    ok "Linux QQ 安装完成（目录: ${QQ_DIR}）"
    setup_qq_compat
    return 0
  fi

  # 没有内置 QQ 时，仅在明确指定 --install-qq/--qq-url 时才联网下载
  if [[ "$INSTALL_QQ" == "1" || -n "$QQ_URL" ]]; then
    download_latest_qq
    pkg="$QQ_PKG_PATH"
    log "安装 Linux QQ..."
    install_qq_package_file "$pkg"
    ok "Linux QQ 安装完成（目录: ${QQ_DIR}）"
    setup_qq_compat
    return 0
  fi

  warn "未检测到本地 QQ，且发布包内未找到内置 QQ；可使用 --install-qq 联网安装最新版 QQ"
}

print_summary() {
  echo
  ok "Shiroko-NapCat ${TAG_NAME} (${MODE}) 部署完成"
  echo -e "  安装目录: ${INSTALL_DIR}"
  echo -e "  QQ 目录:  ${QQ_DIR}"
  echo -e "  启动命令: ${INSTALL_DIR}/run.sh"
  echo -e "  配置文件: ${INSTALL_DIR}/config/napcat.json"
  if [[ ! -x "${QQ_DIR}/qq" && ! -d "${QQ_DIR}/resources" ]]; then
    warn "未检测到 QQ 安装（${QQ_DIR}）。请先安装 Linux QQ，或使用 --install-qq 自动安装。"
  fi
}

main() {
  parse_args "$@"
  detect_env

  TMP_DIR="$(mktemp -d)"
  cleanup() { rm -rf "$TMP_DIR"; }
  trap cleanup EXIT

  log "检测环境: os=$(uname -s) arch=${ARCH_LABEL} mode=${MODE}"
  log "安装目录: ${INSTALL_DIR}"
  log "QQ 目录:  ${QQ_DIR}"

  # 本地安装优先：--local / 当前目录包 / 当前目录 zip；否则从 GitHub Release 下载
  SRC_DIR=""
  ZIP_PATH=""
  TAG_NAME="${VERSION}"
  if [[ -n "$LOCAL_SOURCE" ]]; then
    if [[ -d "$LOCAL_SOURCE" ]]; then
      SRC_DIR="$(cd "$LOCAL_SOURCE" && pwd)"
      [[ -f "$SRC_DIR/napcat.mjs" || -f "$SRC_DIR/package.json" ]] || die "本地目录不是有效的 NapCat 包: $SRC_DIR"
      ok "使用本地目录: $SRC_DIR"
    elif [[ -f "$LOCAL_SOURCE" ]]; then
      ZIP_PATH="$LOCAL_SOURCE"
      ok "使用本地安装包: $ZIP_PATH"
    else
      die "本地来源不存在: $LOCAL_SOURCE"
    fi
  elif [[ -f "$(pwd)/napcat.mjs" ]]; then
    SRC_DIR="$(pwd)"
    ok "检测到当前目录为 NapCat 包，使用本地安装: $SRC_DIR"
  else
    fetch_release
    download_package
  fi

  install_package
  write_launcher
  install_qq_if_requested
  install_systemd_service
  print_summary
}

main "$@"
