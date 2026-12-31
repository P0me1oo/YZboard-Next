#!/bin/sh
# YZboard Next bootstrap. The installed controller also works without network.
set +x
set -eu
umask 077
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
[ "$(id -u)" = 0 ] || { echo '请以 root 运行安装脚本' >&2; exit 1; }
[ "$(uname -s)" = Linux ] || { echo '仅支持 Linux' >&2; exit 1; }
if [ "$#" -ne 0 ]; then
    if [ "$#" -ne 1 ] || [ "$1" != reinstall ]; then
        echo '请运行 sh install.sh 或 sh install.sh reinstall' >&2
        exit 1
    fi
    [ -f /etc/yzboard/owner ] || { echo '当前没有安装记录' >&2; exit 1; }
fi
case "$(uname -m)" in x86_64|amd64|arm64|aarch64) ;; *) echo '仅支持 amd64 和 arm64'; exit 1;; esac
if [ "$#" -eq 0 ] && [ -f /etc/yzboard/owner ] && [ -x /usr/local/bin/yzctl ]; then
    exec /usr/local/bin/yzctl
fi
if ! command -v bash >/dev/null || ! command -v curl >/dev/null || ! command -v flock >/dev/null || ! command -v gzip >/dev/null; then
    echo '准备 Bash、curl、文件锁和压缩工具'
    if command -v apk >/dev/null; then apk add --no-cache bash curl ca-certificates util-linux-misc gzip
    elif command -v apt-get >/dev/null; then apt-get -o DPkg::Lock::Timeout=120 update && apt-get -o DPkg::Lock::Timeout=120 install -y --no-install-recommends bash curl ca-certificates util-linux gzip
    elif command -v dnf >/dev/null; then dnf install -y bash curl ca-certificates util-linux gzip
    elif command -v pacman >/dev/null; then pacman -S --needed --noconfirm bash curl ca-certificates util-linux gzip
    elif command -v zypper >/dev/null; then zypper -n in bash curl ca-certificates util-linux gzip
    else echo '请先安装 bash curl gzip flock 和系统 CA 证书'; exit 1; fi
fi
tmp=$(mktemp -d /tmp/yzboard-bootstrap.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
base=${YZBOARD_RELEASE_BASE:-https://github.com/P0me1oo/YZboard-Next/releases}
if [ "$#" -gt 0 ] && [ -z "${YZBOARD_RELEASE_BASE:-}" ] && [ -f /etc/yzboard/release-base ]; then
    base=$(cat /etc/yzboard/release-base)
fi
fetch() {
    curl -q -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 12 --retry 2 --max-time 120 \
        "$base/latest/download/$1" -o "$tmp/$1"
}
printf 'YZboard Next 安装向导\n\n'
fetch SHA256SUMS
fetch yzctl
hash=$(awk '$2=="yzctl" {print $1}' "$tmp/SHA256SUMS")
if [ "${#hash}" != 64 ] || [ "$hash" != "$(sha256sum "$tmp/yzctl" | cut -d' ' -f1)" ]; then
    echo '安装工具校验失败，请重试' >&2
    exit 1
fi
bash "$tmp/yzctl" "$@"
