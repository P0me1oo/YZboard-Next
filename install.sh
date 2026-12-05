#!/usr/bin/env bash
# YZboard Next installer — P0me1oo
set -Eeuo pipefail
umask 077

redact_message() {
  local message=$* name value
  for name in ADMIN_PASSWORD PG_PASSWORD DATABASE_URL REDIS_URL LOG_GITHUB_TOKEN; do
    value=${!name:-}
    [[ -z $value ]] || message=${message//"$value"/[已隐藏]}
  done
  local url_pattern='[[:alpha:]][[:alnum:]+.-]*://[^[:space:]"<>]*(@|[?])[^[:space:]"<>]*'
  while [[ $message =~ $url_pattern ]]; do
    message=${message//"${BASH_REMATCH[0]}"/[连接信息已隐藏]}
  done
  local secret_pattern='(Authorization|authorization|[Pp][Aa][Ss][Ss][Ww][Oo][Rr][Dd]|[Tt][Oo][Kk][Ee][Nn]|[Ss][Ee][Cc][Rr][Ee][Tt]|ACCOUNT_KEY|密码|私钥)["'\'']?[[:space:]]*[:=]'
  if [[ $message =~ $secret_pattern ]]; then
    message="${message%%"${BASH_REMATCH[0]}"*}${BASH_REMATCH[0]}[已隐藏]"
  fi
  printf '%s' "$message"
}
fail() {
  local status=$?
  ((status != 0)) || status=1
  INSTALL_ERROR=$*
  if [[ -z ${INSTALL_MAIN_PID:-} ]]; then info "错误：$*"; fi
  exit "$status"
}
info() {
  local message
  message=$(redact_message "$*")
  install_log "$message"
  printf '[YZboard Next] %s\n' "$message" >&2
}
install_log() {
  [[ -n ${INSTALL_LOG:-} ]] || return 0
  printf '%s [%s] %s\n' "$(date -Iseconds)" "${INSTALL_STAGE:-安装准备}" "$*" >>"$INSTALL_LOG"
}
stage() {
  INSTALL_STAGE=$1
  INSTALL_ERROR=""
  info "$1…"
}
command_output() {
  local line private_key=false LOG_GITHUB_TOKEN=""
  if [[ -n ${GITHUB_TOKEN_FILE:-} && -f $GITHUB_TOKEN_FILE ]]; then
    LOG_GITHUB_TOKEN=$(cat "$GITHUB_TOKEN_FILE")
  fi
  while IFS= read -r line || [[ -n $line ]]; do
    if [[ $line == *'-----BEGIN '*'PRIVATE KEY-----'* ]]; then
      private_key=true
      info '私钥输出已隐藏'
      continue
    fi
    if [[ $private_key == true ]]; then
      [[ $line != *'-----END '*'PRIVATE KEY-----'* ]] || private_key=false
      continue
    fi
    line=$(redact_message "$line")
    printf '%s\n' "$line" >&2
    install_log "$line"
  done
}
run_logged() {
  local status=0
  "$@" 2>&1 | command_output || status=$?
  return "$status"
}
finish_install() {
  local status=$1
  [[ $BASHPID == "$INSTALL_MAIN_PID" ]] || return 0
  trap - EXIT ERR INT TERM
  if ((status != 0)); then
    info "安装未完成：${INSTALL_ERROR:-当前步骤执行失败}（退出码：$status）"
    info "失败阶段：${INSTALL_STAGE:-安装准备}"
    [[ -z ${INSTALL_ERROR_LINE:-} ]] || info "脚本位置：第 $INSTALL_ERROR_LINE 行"
    [[ -z ${INSTALL_LOG:-} ]] || info "安装日志：$INSTALL_LOG"
    if [[ ${INSTALL_RESUMABLE:-false} == true ]]; then
      info '安装选项已保存。处理上述问题后，重新运行 bash install.sh 继续安装。'
      if [[ ${INSTALL_LOCAL_PACKAGE:-false} == true ]]; then
        info '本地包续装请同时提供原来的 --package-file 和 --checksums-file。'
      fi
    else
      info '请根据上述提示处理问题后，重新运行原安装命令。'
    fi
    if [[ ${ENABLE_UPGRADE:-false} == true ]]; then
      info '补齐在线升级请沿用 --enable-upgrade 参数。'
    fi
  fi
  if [[ -n ${TASK_DIR:-} && -d $TASK_DIR ]]; then rm -rf -- "$TASK_DIR"; fi
  exit "$status"
}
start_install_log() {
  if [[ ! -d /etc/yznext ]]; then install -d -m 0700 /etc/yznext; fi
  [[ ! -L /etc/yznext/install.log ]] || fail '安装日志不能是符号链接'
  INSTALL_LOG=/etc/yznext/install.log
  touch "$INSTALL_LOG"
  chmod 0600 "$INSTALL_LOG"
  cat >&2 <<'EOF'

  █   █ █████ █                           █     █   █               █
  █   █     █ █                           █     ██  █               █
   █ █     █  ████   ███   ███  █ ██   ████     ██  █  ███  █   █ █████
    █     █   █   █ █   █     █ ██  █ █   █     █ █ █ █   █  █ █    █
    █    █    █   █ █   █  ████ █     █   █     █  ██ █████   █     █
    █   █     █   █ █   █ █   █ █     █   █     █  ██ █      █ █    █ █
    █   █████ ████   ███   ████ █      ████     █   █  ████ █   █    █

EOF
  info '开始安装 YZboard Next'
  info "安装日志：$INSTALL_LOG"
}
certificate_options() {
  cat >&2 <<'EOF'

auto      自动申请 Let's Encrypt 免费证书并配置自动续期
          申请及续期需向公网开放 TCP 80 端口，且端口未被占用。
existing  使用已有 HTTPS 证书
          需提供匹配域名或 IP 的证书及私钥文件，并自行维护续期。
off       使用 HTTP，数据传输未加密
          存在敏感信息泄露和通信内容被篡改的风险。

EOF
}
ask() {
  local prompt=$1 fallback=$2 value
  if [[ $NONINTERACTIVE == true ]]; then printf '%s' "$fallback"; return; fi
  if [[ -n $fallback ]]; then prompt="$prompt（默认：$fallback）"; fi
  read -r -p "$prompt：" value </dev/tty || return 1
  printf '%s' "${value:-$fallback}"
}
secret() {
  local value
  read -r -s -p "$1：" value </dev/tty || return 1
  printf '\n' >/dev/tty
  printf '%s' "$value"
}
random_text() {
  python3 - "$1" <<'PY'
import secrets,string,sys
print(''.join(secrets.choice(string.ascii_letters+string.digits) for _ in range(int(sys.argv[1]))))
PY
}
validate_host() {
  run_logged python3 - "$1" <<'PY'
import ipaddress,re,sys
v=sys.argv[1]
try: ipaddress.ip_address(v)
except ValueError:
 if len(v)>253 or '.' not in v or not all(re.fullmatch(r'[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?',s) for s in v.split('.')):
  sys.exit('请输入域名或 IP，不含协议、端口和路径')
PY
}
is_loopback_host() {
  python3 - "$1" <<'PY'
import ipaddress,sys
v=sys.argv[1].strip().lower()
if v=='localhost':sys.exit(0)
try:sys.exit(0 if ipaddress.ip_address(v).is_loopback else 1)
except ValueError:sys.exit(1)
PY
}
confirm_http_exposure() {
  [[ $TLS_MODE == off ]] || return 0
  if is_loopback_host "$SITE_HOST"; then return 0; fi
  if [[ ${ALLOW_INSECURE_HTTP:-false} == true ]]; then
    info '已显式确认在非回环地址上使用明文 HTTP'
    return 0
  fi
  if [[ $NONINTERACTIVE == true ]]; then
    fail '非回环地址使用明文 HTTP 存在凭据泄露风险；请改用 --tls auto|existing，或显式添加 --allow-insecure-http 确认风险'
  fi
  [[ $(ask '警告：非回环地址使用明文 HTTP 会暴露登录凭据与通信内容，确认继续？y/N' N) =~ ^[Yy]$ ]] || fail '已取消明文 HTTP 安装'
  info '已确认在非回环地址上使用明文 HTTP'
}
validate_account() {
  run_logged python3 <<'PY'
import os,sys,unicodedata
n,p=os.environ['ADMIN_USER'],os.environ['ADMIN_PASSWORD']
if not n.strip() or n!=n.strip() or len(n.encode())>120 or any(unicodedata.category(c).startswith('C') for c in n):
 sys.exit('用户名无效')
if not 5<=len(p.encode())<=72 or any(c in p for c in '\r\n\0'):
 sys.exit('密码须为 5 至 72 字节，不能包含换行')
PY
}
available_port() {
  python3 - "${1:-random}" <<'PY'
import secrets,socket,sys
value=sys.argv[1]
ports=[int(value)] if value.isdecimal() else [10000+secrets.randbelow(50000) for _ in range(100)]
if value!='random' and not value.isdecimal(): sys.exit('端口须为数字或 random')
for port in ports:
 if not 1<=port<=65535: sys.exit('端口须为 1 至 65535')
 sockets=[]
 try:
  for family,address in [(socket.AF_INET,'0.0.0.0'),(socket.AF_INET6,'::')]:
   if family==socket.AF_INET6 and not socket.has_ipv6: continue
   s=socket.socket(family);sockets.append(s)
   if family==socket.AF_INET6:s.setsockopt(socket.IPPROTO_IPV6,socket.IPV6_V6ONLY,1)
   s.bind((address,port))
  print(port);break
 except OSError:
  if value!='random': sys.exit('指定端口已被占用或不可用')
 finally:
  for s in sockets:s.close()
else:sys.exit('没有找到可用端口')
PY
}
select_panel_port() {
  local candidate=${PORT:-} default_port error
  if [[ -z $candidate ]]; then default_port=$(available_port random); fi
  while true; do
    if [[ -z $candidate ]]; then candidate=$(ask '设置面板端口' "$default_port"); fi
    if error=$(available_port "$candidate" 2>&1); then
      if [[ $TLS_MODE != auto || $error != 80 ]]; then PORT=$error; break; fi
      error='自动申请证书需要保留 80 端口，请为面板选择其他端口'
    fi
    if [[ -n ${PORT:-} || $NONINTERACTIVE == true ]]; then fail "$error"; fi
    info "$error，请重新输入。"
    candidate=""
  done
  info "已设置面板端口：$PORT"
}
select_admin_path() {
  local candidate=${ADMIN_PATH:-} default_path
  if [[ -z $candidate || $candidate == random ]]; then
    default_path=$(random_text "$(python3 -c 'import secrets;print(8+secrets.randbelow(5))')")
  fi
  while true; do
    if [[ -z $candidate ]]; then candidate=$(ask '设置后台入口' "$default_path"); fi
    [[ $candidate != random ]] || candidate=$default_path
    candidate=${candidate#/}; candidate=${candidate%/}
    if [[ $candidate =~ ^[A-Za-z0-9_-]{1,64}$ ]]; then
      case ${candidate,,} in api|agent|sub|assets|flags) ;; *) break;; esac
    fi
    if [[ -n ${ADMIN_PATH:-} || $NONINTERACTIVE == true ]]; then
      fail '后台入口须为 1 至 64 个字母、数字、下划线或连字符，且不能使用公共入口名称'
    fi
    info '后台入口无效或与公共入口冲突，请重新输入。'
    candidate=""
  done
  ADMIN_PATH="/$candidate/"
  info "已设置后台入口：$ADMIN_PATH"
}
download() {
  local label=${3:-下载文件} status=0
  local headers=()
  if [[ $1 == https://api.github.com/* && -n ${GITHUB_TOKEN_FILE:-} ]]; then
    [[ -f $GITHUB_TOKEN_FILE ]] || fail 'GitHub 凭据文件不存在'
    python3 - "$GITHUB_TOKEN_FILE" "$TASK_DIR/github.headers" <<'PY'
import pathlib,sys
token=pathlib.Path(sys.argv[1]).read_text().strip()
if not token or any(c in token for c in '\r\n'):sys.exit('GitHub 凭据格式错误')
pathlib.Path(sys.argv[2]).write_text('Authorization: Bearer '+token+'\n')
PY
    headers=(--header "@$TASK_DIR/github.headers")
  fi
  if [[ $1 == https://api.github.com/*/releases/assets/* ]]; then headers+=(-H 'Accept: application/octet-stream'); fi
  info "$label"
  local options=(--proto '=https' --tlsv1.2 --fail --location --show-error --retry 3 --connect-timeout 15 --max-time 600)
  if [[ -t 2 && ${NONINTERACTIVE:-false} == false ]]; then
    curl "${options[@]}" "${headers[@]}" "$1" -o "$2" \
      --write-out '下载完成：%{size_download} 字节，平均 %{speed_download} 字节/秒，用时 %{time_total} 秒\n' >"$TASK_DIR/download.stats" || status=$?
    if ((status == 0)); then command_output <"$TASK_DIR/download.stats"; fi
  else
    run_logged curl --silent "${options[@]}" "${headers[@]}" "$1" -o "$2" \
      --write-out '下载结果：HTTP %{http_code}，%{size_download} 字节，用时 %{time_total} 秒\n' || status=$?
  fi
  if ((status != 0)); then
    info "$label 失败（curl 退出码：$status），请检查网络及发布源访问权限。"
  fi
  return "$status"
}
package_lock_holders() {
  lslocks --noheadings --notruncate --output PID,COMMAND,PATH |
    awk '$NF == "/var/lib/dpkg/lock-frontend" || $NF == "/var/lib/dpkg/lock" ||
         $NF == "/var/lib/apt/lists/lock" || $NF == "/var/cache/apt/archives/lock" {
           printf "%s（PID %s，%s）\n", $2, $1, $NF
         }'
}
wait_for_package_manager() {
  local deadline=$1 holders remaining waited=false
  while true; do
    holders=$(package_lock_holders) || fail '无法检查软件包锁，请检查 lslocks 是否可用'
    if [[ -z $holders ]]; then
      if [[ $waited == true ]]; then info '软件包锁已释放，继续安装。'; fi
      return
    fi
    remaining=$((deadline - SECONDS))
    if ((remaining <= 0)); then
      fail '等待软件包管理器超时；系统更新或其他安装任务仍在运行，请等待其完成后续装'
    fi
    info "软件包管理器被占用：${holders//$'\n'/；}"
    info "等待其他安装或系统更新完成（剩余 ${remaining} 秒）…"
    waited=true
    if ((remaining > 5)); then sleep 5; else sleep "$remaining"; fi
  done
}
packages() {
  # Limit the first supported installer to apt/systemd distributions.
  local deadline remaining
  info "准备系统依赖：$*"
  deadline=$((SECONDS + ${PACKAGE_LOCK_TIMEOUT:-120}))
  wait_for_package_manager "$deadline"
  info '正在更新软件包索引…'
  DEBIAN_FRONTEND=noninteractive run_logged apt-get update || fail '更新软件包索引失败，请查看上方错误或安装日志'
  deadline=$((SECONDS + ${PACKAGE_LOCK_TIMEOUT:-120}))
  wait_for_package_manager "$deadline"
  remaining=$((deadline - SECONDS))
  ((remaining > 0)) || remaining=1
  info "正在安装系统依赖：$*…"
  DEBIAN_FRONTEND=noninteractive run_logged apt-get -o "DPkg::Lock::Timeout=$remaining" install -y --no-install-recommends "$@" ||
    fail '系统依赖安装失败，请根据上方软件包管理器错误处理后续装'
  info "系统依赖已就绪：$*"
}
usage() {
  cat <<'EOF'
YZboard Next 安装
  sudo bash install.sh
  --yes                         使用默认选项（必须提供 --host）
  --host DOMAIN_OR_IP            统一站点的域名或 IP
  --port PORT|random            面板端口，默认随机可用端口
  --admin-path PATH              后台入口，默认随机 8–12 位
  --database postgres|sqlite     默认 postgres
  --database-url-file FILE       连接已有 PostgreSQL，文件内容为连接地址
  --username NAME --password-file FILE
                                自定义账号；省略则 YZboard + 随机18位密码
  --redis auto|install|none       默认 auto：可用本机实例自动接入，没有时询问
  --redis-url-file FILE          使用需要认证等特殊配置的已有 Redis
  --tls off|auto|existing        默认 off；auto 自动申请域名或 IP 证书
  --allow-insecure-http         非交互模式下确认在非回环地址使用明文 HTTP
  --cert FILE --key FILE         使用已有 PEM 证书和私钥
  --email EMAIL                 自动申请证书的账户邮箱
  --version vX.Y.Z               默认选择正式发布版
  --github-token-file FILE       私有发布源的只读 GitHub 凭据
  --package-file FILE --checksums-file FILE
                                使用本地发布包和 SHA256SUMS
  --enable-upgrade              为已安装的兼容版本补齐在线升级服务
新安装默认启用在线升级；重复运行保留已有安装。在线升级只更新面板。
安装日志：/etc/yznext/install.log；软件包锁占用最多等待 120 秒。
EOF
}
prepare_release() {
  stage '获取安装包'
  if [[ -z $PACKAGE_FILE ]]; then
    local release_api=https://api.github.com/repos/P0me1oo/YZboard-Next/releases/latest
    [[ -z $VERSION ]] || release_api="https://api.github.com/repos/P0me1oo/YZboard-Next/releases/tags/$VERSION"
    download "$release_api" "$TASK_DIR/release-api.json" '正在获取正式发布信息…'
    VERSION=$(python3 - "$TASK_DIR/release-api.json" <<'PY'
import json,re,sys
r=json.load(open(sys.argv[1]));v=r.get('tag_name','')
if r.get('draft') or r.get('prerelease') or not re.fullmatch(r'v[0-9]+\.[0-9]+\.[0-9]+',v):sys.exit('未找到可安装的正式版本')
print(v)
PY
)
    local name="yzboard-next-${VERSION}-linux-${ARCH}.tar.gz"
    info "安装版本：$VERSION，系统架构：linux/$ARCH"
    PACKAGE_FILE="$TASK_DIR/$name"
    CHECKSUMS_FILE="$TASK_DIR/SHA256SUMS"
    local asset_url checksum_url
    asset_url=$(release_asset_url "$name")
    checksum_url=$(release_asset_url SHA256SUMS)
    download "$asset_url" "$PACKAGE_FILE" "正在下载 $name…"
    download "$checksum_url" "$CHECKSUMS_FILE" '正在下载 SHA256SUMS…'
  else
    info "使用本地安装包，系统架构：linux/$ARCH"
  fi
  [[ -f $PACKAGE_FILE && -f $CHECKSUMS_FILE ]] || fail '需要发布包及对应 SHA256SUMS'
  stage '校验并解压安装包'
  mkdir "$TASK_DIR/package"
  run_logged python3 - "$PACKAGE_FILE" "$CHECKSUMS_FILE" "$TASK_DIR/package" "$ARCH" "${VERSION:-}" <<'PY'
import hashlib,json,pathlib,re,shutil,sys,tarfile
archive,sums,destination,arch,requested=sys.argv[1:]
archive=pathlib.Path(archive);root=pathlib.Path(destination)
def digest_file(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for block in iter(lambda:f.read(1024*1024),b''):h.update(block)
 return h.hexdigest()
matches=[line.split()[0] for line in pathlib.Path(sums).read_text().splitlines() if len(line.split())==2 and line.split()[1].lstrip('*')==archive.name]
if len(matches)!=1 or digest_file(archive)!=matches[0]:sys.exit('发布包校验失败')
if archive.stat().st_size>512*1024**2:sys.exit('发布包超出大小限制')
with tarfile.open(archive) as tar:
 members=tar.getmembers()
 if len(members)>20000 or sum(m.size for m in members)>1024**3:sys.exit('发布包超出大小限制')
 seen=set()
 for m in members:
  p=pathlib.PurePosixPath(m.name)
  if p.is_absolute() or '..' in p.parts or '\\' in m.name or not (m.isfile() or m.isdir()):sys.exit('发布包包含非法路径或文件类型')
  if str(p) in seen:sys.exit('发布包含重复文件')
  seen.add(str(p))
 # Extract only validated plain files/directories; never apply archive ownership,
 # links or special modes. This also works before tarfile gained data filters.
 for m in members:
  target=root/pathlib.PurePosixPath(m.name)
  if m.isdir():target.mkdir(parents=True,exist_ok=True);continue
  target.parent.mkdir(parents=True,exist_ok=True)
  with tar.extractfile(m) as source,target.open('xb') as output:shutil.copyfileobj(source,output)
manifest=json.loads((root/'release.json').read_text())
if manifest['platform']!='linux/'+arch:sys.exit('发布包架构不匹配')
if not re.fullmatch(r'v?[0-9]+\.[0-9]+\.[0-9]+',manifest['version']):sys.exit('版本格式错误')
version='v'+manifest['version'].lstrip('v')
if requested and requested!=version:sys.exit('发布包版本与所选版本不一致')
name_version=re.fullmatch(r'yzboard-next-(v[0-9]+\.[0-9]+\.[0-9]+)-linux-(amd64|arm64)\.tar\.gz',archive.name)
if name_version and (name_version[1]!=version or name_version[2]!=arch):sys.exit('发布包名称与清单版本或架构不一致')
for name,digest in manifest['files'].items():
 p=pathlib.PurePosixPath(name)
 if p.is_absolute() or '..' in p.parts or '\\' in name or str(p)!=name:sys.exit('发布清单路径错误')
 if digest_file(root/name)!=digest:sys.exit('包内文件校验失败')
if not all((root/name).is_file() for name in ('yznext','yznext-updater','yznextctl','web/dist/index.html')):sys.exit('发布包缺少后端、前端、升级程序或维护命令')
if manifest.get('updater_compatible')!=2:sys.exit('请使用支持升级协议 2 的配套发布包（0.50.0 起）')
for name in ('yznext','yznext-updater','yznextctl','web/dist/index.html'):
 if name not in manifest['files']:sys.exit('发布清单未覆盖必要文件')
if not manifest.get('installer_compatible'):sys.exit('此版本不支持安装初始化，请使用0.48.0及之后的配套发布包')
for p in root.rglob('*'):
 if p.is_file() and p.relative_to(root).as_posix() not in manifest['files'] and p.relative_to(root).as_posix() not in ('release.json','README.md','CHANGELOG.md'):
  sys.exit('发布包包含未经清单校验的文件')
PY
  info '安装包校验通过'
}
release_asset_url() {
  python3 - "$TASK_DIR/release-api.json" "$1" "${GITHUB_TOKEN_FILE:-}" <<'PY'
import json,sys
r=json.load(open(sys.argv[1]))
matches=[a for a in r.get('assets',[]) if a.get('name')==sys.argv[2]]
if len(matches)!=1:sys.exit('发布版本缺少所需附件')
print(matches[0]['url' if sys.argv[3] else 'browser_download_url'])
PY
}
postgres_probe() {
  export DATABASE_URL
  python3 <<'PY'
import os,subprocess,urllib.parse,sys
u=urllib.parse.urlsplit(os.environ['DATABASE_URL'])
if u.scheme not in ('postgres','postgresql'):sys.exit('请提供 PostgreSQL URI 连接地址')
env=os.environ.copy()
for key,value in {'PGHOST':u.hostname or 'localhost','PGPORT':str(u.port or 5432),'PGDATABASE':u.path.lstrip('/'),
                  'PGUSER':u.username or '', 'PGPASSWORD':u.password or ''}.items():env[key]=urllib.parse.unquote(value)
for k,v in urllib.parse.parse_qsl(u.query):
 if k in ('host','port','sslmode','sslrootcert','sslcert','sslkey','connect_timeout','options'):env['PG'+k.upper()]=v
env.setdefault('PGCONNECT_TIMEOUT','5')
r=subprocess.run(['psql','-X','-w','-v','ON_ERROR_STOP=1','-Atqc','SELECT 1'],env=env,capture_output=True)
if r.returncode:sys.exit(r.returncode)
r=subprocess.run(['psql','-X','-w','-Atqc',"SELECT to_regclass('admin_security') IS NOT NULL"],env=env,capture_output=True,text=True)
if r.returncode or r.stdout.strip()=='t':sys.exit('数据库中已有面板，请沿用原安装配置，不执行新安装')
PY
}
prepare_postgres() {
  stage '准备 PostgreSQL 数据库'
  if [[ -z $DATABASE_URL_FILE && -f /etc/yznext/database-connection ]]; then
    DATABASE_URL_FILE=/etc/yznext/database-connection
  fi
  if [[ -n $DATABASE_URL_FILE ]]; then
    DATABASE_URL=$(cat "$DATABASE_URL_FILE")
    command -v psql >/dev/null || packages postgresql-client
    postgres_probe || fail 'PostgreSQL 连接失败'
    info 'PostgreSQL 连接检查通过'
    return
  fi
  command -v pg_lsclusters >/dev/null || packages postgresql
  local clusters cluster_port
  clusters=$(pg_lsclusters --no-header)
  [[ -n $clusters ]] || fail '没有可用的本机 PostgreSQL 集群'
  [[ $(printf '%s\n' "$clusters" | wc -l) == 1 ]] || fail '发现多个 PostgreSQL 集群，请通过 --database-url-file 明确选择'
  read -r PG_VERSION PG_CLUSTER cluster_port PG_STATUS _ <<< "$clusters"
  if [[ $PG_STATUS != online ]]; then run_logged pg_ctlcluster --skip-systemctl-redirect "$PG_VERSION" "$PG_CLUSTER" start; fi
  local existing
  existing=$(runuser -u postgres -- psql -p "$cluster_port" -X -Atqc "SELECT (SELECT count(*) FROM pg_roles WHERE rolname='yznext')+(SELECT count(*) FROM pg_database WHERE datname='yznext')")
  [[ $existing == 0 ]] || fail '发现已有 yznext 数据库或账号，请通过 --database-url-file 接入，避免覆盖'
  PG_PASSWORD=$(random_text 36)
  info '正在创建面板专用数据库和账号…'
  DATABASE_URL="postgres://yznext:${PG_PASSWORD}@127.0.0.1:${cluster_port}/yznext?sslmode=disable"
  printf '%s\n' "$DATABASE_URL" > /etc/yznext/database-connection
  chmod 0600 /etc/yznext/database-connection
  # Password is generated from an allowlisted alphabet and stays off the command line.
  printf "CREATE ROLE yznext LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE PASSWORD '%s';\nCREATE DATABASE yznext OWNER yznext;\nREVOKE CONNECT ON DATABASE yznext FROM PUBLIC;\n" "$PG_PASSWORD" |
    run_logged runuser -u postgres -- psql -p "$cluster_port" -X -v ON_ERROR_STOP=1
  postgres_probe || fail '新建 PostgreSQL 连接验证失败，连接配置已保存在 /etc/yznext/database-connection'
  info 'PostgreSQL 数据库已就绪'
}
redis_probe() {
  REDIS_PROBE_URL="$1" runuser -u yznext --preserve-environment -- python3 <<'PY'
import os
import socket,sys
from urllib.parse import urlsplit,unquote
u=urlsplit(os.environ['REDIS_PROBE_URL'])
try:
 if u.scheme=='unix':
  s=socket.socket(socket.AF_UNIX);s.settimeout(2);s.connect(u.path)
 else:s=socket.create_connection((u.hostname or '127.0.0.1',u.port or 6379),2)
 f=s.makefile('rb')
 def cmd(*args):
  b=[str(x).encode() for x in args];s.sendall(b'*'+str(len(b)).encode()+b'\r\n'+b''.join(b'$'+str(len(x)).encode()+b'\r\n'+x+b'\r\n' for x in b));return f.readline().rstrip()
 if u.password:
  auth=['AUTH'];auth+=([unquote(u.username)] if u.username else []);auth+=[unquote(u.password)]
  if cmd(*auth)!=b'+OK':sys.exit(1)
 if cmd('PING')!=b'+PONG':sys.exit(1)
except (OSError,ValueError):sys.exit(1)
PY
}
select_redis_database() {
  # Reserve an empty logical database without flushing any existing data.
  REDIS_PROBE_URL="$REDIS_URL" python3 <<'PY'
import os,socket,sys,urllib.parse
u=urllib.parse.urlsplit(os.environ['REDIS_PROBE_URL'])
if u.scheme=='unix':
 s=socket.socket(socket.AF_UNIX);s.settimeout(3);s.connect(u.path)
else:s=socket.create_connection((u.hostname or '127.0.0.1',u.port or 6379),3)
f=s.makefile('rb')
def cmd(*a):
 b=[str(x).encode() for x in a];s.sendall(b'*'+str(len(b)).encode()+b'\r\n'+b''.join(b'$'+str(len(x)).encode()+b'\r\n'+x+b'\r\n' for x in b));return f.readline().rstrip()
if u.password:
 a=['AUTH'];a+=([urllib.parse.unquote(u.username)] if u.username else []);a+=[urllib.parse.unquote(u.password)]
 if cmd(*a)!=b'+OK':sys.exit('Redis 认证失败')
for db in range(15,0,-1):
 if cmd('SELECT',db)!=b'+OK':continue
 if cmd('DBSIZE')!=b':0':continue
 if cmd('SET','yz:installation','yznext','NX')!=b'+OK':continue
 query=[(k,v) for k,v in urllib.parse.parse_qsl(u.query,keep_blank_values=True) if k!='db']
 if u.scheme=='unix':
  query.append(('db',str(db)))
  u=u._replace(query=urllib.parse.urlencode(query))
 else:u=u._replace(path='/'+str(db),query=urllib.parse.urlencode(query))
 print(urllib.parse.urlunsplit(u))
 break
else:sys.exit('已有 Redis 没有空闲逻辑库，请提供独立 Redis')
PY
}
prepare_redis() {
  stage '配置缓存'
  CACHE_MODE=redis
  if [[ $REDIS_MODE != none && -f /etc/yznext/redis-connection ]]; then
    REDIS_URL=$(cat /etc/yznext/redis-connection)
    redis_probe "$REDIS_URL" || fail '之前安装的 Redis 暂不可用，请检查服务后重试'
    info '已沿用之前保存的 Redis 配置'
    return
  fi
  if [[ -n $REDIS_URL_FILE ]]; then
    REDIS_URL=$(cat "$REDIS_URL_FILE")
    redis_probe "$REDIS_URL" || fail '提供的 Redis 无法连接或认证'
    REDIS_URL=$(select_redis_database)
    printf '%s\n' "$REDIS_URL" >/etc/yznext/redis-connection
    info '已连接指定的 Redis，并选择空闲逻辑库'
    return
  fi
  if [[ $REDIS_MODE == auto ]]; then
    for REDIS_URL in redis://127.0.0.1:6379 unix:///run/redis/redis-server.sock; do
      if redis_probe "$REDIS_URL"; then
        REDIS_URL=$(select_redis_database)
        printf '%s\n' "$REDIS_URL" >/etc/yznext/redis-connection
        info '已连接本机 Redis，并选择空闲逻辑库'
        return
      fi
    done
    if command -v redis-server >/dev/null || systemctl is-active --quiet redis-server.service; then
      fail '检测到已有 Redis，但无法连接或认证。请用 --redis-url-file 提供连接信息，或 --redis none。'
    fi
    local choice
    choice=$(ask '未检测到 Redis，是否安装 [Y/n]' Y)
    case "$choice" in n|N|no|NO) REDIS_MODE=none;; *) REDIS_MODE=install;; esac
  fi
  if [[ $REDIS_MODE == none ]]; then
    CACHE_MODE=local; REDIS_URL=""
    info '使用本地缓存，跳过 Redis 安装'
    return
  fi
  info '正在安装并配置专用 Redis…'
  command -v redis-server >/dev/null || packages redis-server
  install -d -m 0700 -o yznext -g yznext /var/lib/yznext-redis
  cat >/etc/yznext/redis.conf <<'EOF'
port 0
unixsocket /run/yznext-redis/redis.sock
unixsocketperm 700
dir /var/lib/yznext-redis
appendonly yes
appendfsync everysec
save 900 1
maxmemory 256mb
maxmemory-policy noeviction
EOF
  cat >/etc/systemd/system/yznext-redis.service <<EOF
[Unit]
Description=YZboard Next Redis
After=network.target
[Service]
User=yznext
Group=yznext
ExecStart=$(command -v redis-server) /etc/yznext/redis.conf
Restart=on-failure
NoNewPrivileges=true
ProtectSystem=strict
ReadWritePaths=/var/lib/yznext-redis
RuntimeDirectory=yznext-redis
RuntimeDirectoryMode=0700
[Install]
WantedBy=multi-user.target
EOF
  chown root:yznext /etc/yznext/redis.conf
  chmod 0640 /etc/yznext/redis.conf
  run_logged systemctl daemon-reload
  run_logged systemctl enable --now yznext-redis.service
  REDIS_URL=unix:///run/yznext-redis/redis.sock
  printf '%s\n' "$REDIS_URL" >/etc/yznext/redis-connection
  for _ in {1..20}; do
    if redis_probe "$REDIS_URL"; then info 'Redis 已启动，连接检查通过'; return; fi
    sleep 0.5
  done
  fail 'Redis 启动检查失败'
}
prepare_certificate() {
  TLS_CERT="" TLS_KEY="" SCHEME=http
  [[ $TLS_MODE != off ]] || return 0
  if [[ $TLS_MODE == auto ]]; then
    stage "为 $SITE_HOST 申请 Let's Encrypt 证书"
  else
    stage '检查并配置已有 HTTPS 证书'
  fi
  install -d -m 0750 -o root -g yznext /etc/yznext/tls || return 1
  if [[ $TLS_MODE == auto ]]; then
    available_port 80 >/dev/null || return 1
    command -v socat >/dev/null || packages socat
    local acme=/opt/yznext/acme/acme.sh
    install -d -m 0700 /opt/yznext/acme || return 1
    download https://raw.githubusercontent.com/acmesh-official/acme.sh/3.1.7/acme.sh "$TASK_DIR/acme.sh" '正在下载证书申请工具…' || return 1
    [[ $(sha256sum "$TASK_DIR/acme.sh" | cut -d' ' -f1) == 35bf6b947478666be137f938f77c5089954f120798220e6fff390949c5ea5692 ]] || return 1
    install -m 0700 "$TASK_DIR/acme.sh" "$acme" || return 1
    local flags=(--home /opt/yznext/acme --config-home /etc/yznext/acme --server letsencrypt)
    if [[ -n $ACME_EMAIL ]]; then run_logged "$acme" --register-account "${flags[@]}" -m "$ACME_EMAIL" || return 1; fi
    local profile=()
    if python3 -c 'import ipaddress,sys;ipaddress.ip_address(sys.argv[1])' "$SITE_HOST" 2>/dev/null; then
      profile=(--certificate-profile shortlived --days 3)
    fi
    run_logged "$acme" --issue "${flags[@]}" --standalone -d "$SITE_HOST" --keylength ec-256 "${profile[@]}" || return 1
    run_logged "$acme" --install-cert "${flags[@]}" -d "$SITE_HOST" --ecc \
      --fullchain-file /etc/yznext/tls/fullchain.pem --key-file /etc/yznext/tls/private.key \
      --reloadcmd 'chown root:yznext /etc/yznext/tls/*.pem /etc/yznext/tls/private.key && chmod 640 /etc/yznext/tls/*.pem /etc/yznext/tls/private.key && { if [ ! -e /var/lib/yznext-updater/maintenance ] && systemctl cat yznext-panel.service >/dev/null 2>&1; then systemctl try-restart yznext-panel.service; fi; }' || return 1
    cat >/etc/systemd/system/yznext-certificate.service <<'EOF' || return 1
[Unit]
Description=YZboard Next certificate renewal
[Service]
Type=oneshot
ExecStart=/opt/yznext/acme/acme.sh --cron --home /opt/yznext/acme --config-home /etc/yznext/acme
EOF
    cat >/etc/systemd/system/yznext-certificate.timer <<'EOF' || return 1
[Unit]
Description=YZboard Next certificate renewal schedule
[Timer]
OnCalendar=*-*-* 00,12:00:00
RandomizedDelaySec=3600
Persistent=true
[Install]
WantedBy=timers.target
EOF
    run_logged systemctl daemon-reload || return 1
    run_logged systemctl enable --now yznext-certificate.timer || return 1
    info '已配置证书自动续期'
  else
    [[ -f $CERT_FILE && -f $KEY_FILE ]] || fail '请提供可读取的证书及私钥文件'
    install -m 0640 -o root -g yznext "$CERT_FILE" /etc/yznext/tls/fullchain.pem || return 1
    install -m 0640 -o root -g yznext "$KEY_FILE" /etc/yznext/tls/private.key || return 1
  fi
  TLS_CERT=/etc/yznext/tls/fullchain.pem TLS_KEY=/etc/yznext/tls/private.key
  run_logged openssl x509 -in "$TLS_CERT" -noout -checkend 0 || return 1
  local cert_public key_public
  cert_public=$(openssl x509 -in "$TLS_CERT" -pubkey -noout) || return 1
  key_public=$(openssl pkey -in "$TLS_KEY" -pubout) || return 1
  [[ $cert_public == "$key_public" ]] || return 1
  SCHEME=https
  info 'HTTPS 证书检查通过'
}
write_config() {
  export DATABASE_DRIVER DATABASE_URL REDIS_URL CACHE_MODE ADMIN_USER ADMIN_PASSWORD ADMIN_SETUP_PENDING
  export SITE_URL ADMIN_ORIGIN ADMIN_ADDR ADMIN_PATH TLS_CERT TLS_KEY
  python3 <<'PY'
import os,pathlib,tempfile
values={k:os.environ[k] for k in ('DATABASE_DRIVER','DATABASE_URL','REDIS_URL','CACHE_MODE','ADMIN_USER','ADMIN_PASSWORD','ADMIN_SETUP_PENDING','SITE_URL','ADMIN_ORIGIN','ADMIN_ADDR','ADMIN_PATH','TLS_CERT','TLS_KEY')}
values.update(PANEL_PUBLIC='true',CACHE_FILE='/var/lib/yznext/local-state.json',ADMIN_AUTH_KEY_FILE='/var/lib/yznext/admin-auth.key',WEB_DIR='/opt/yznext/current/web/dist')
def quote(v):return '"'+v.replace('\\','\\\\').replace('"','\\"')+'"'
p=pathlib.Path('/etc/yznext/panel.env')
text=''.join(k+'='+quote(v)+'\n' for k,v in values.items())
if p.exists():
 if p.read_text()!=text:raise SystemExit('已有运行配置与安装记录不同，请检查后继续，未覆盖配置')
else:
 fd,name=tempfile.mkstemp(prefix='.panel-',dir=p.parent)
 try:
  with os.fdopen(fd,'w') as f:f.write(text);f.flush();os.fsync(f.fileno())
  os.chmod(name,0o600)
  os.replace(name,p)
  fd=os.open(str(p.parent),os.O_RDONLY);os.fsync(fd);os.close(fd)
 finally:
  if os.path.exists(name):os.unlink(name)
PY
  cat >/etc/systemd/system/yznext-panel.service <<'EOF'
[Unit]
Description=YZboard Next panel
After=network.target postgresql.service yznext-redis.service
[Service]
User=yznext
Group=yznext
EnvironmentFile=/etc/yznext/panel.env
WorkingDirectory=/opt/yznext
ExecStart=/opt/yznext/current/yznext
Restart=on-failure
RestartSec=3
UMask=0077
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true
ReadWritePaths=/var/lib/yznext
AmbientCapabilities=CAP_NET_BIND_SERVICE
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
[Install]
WantedBy=multi-user.target
EOF
}
configure_upgrade() {
  # Keep the updater executable and service policy installer-managed.
  # Online upgrades can refresh only the verified maintenance command here.
  install -d -m 0750 -o root -g yznext /var/lib/yznext-updater /opt/yznext/updater
  install -d -m 0700 -o root -g root /var/lib/yznext-updater/backups
  install -m 0755 -o root -g root "$TASK_DIR/package/yznext-updater" /opt/yznext/updater/yznext-updater.new
  mv -f /opt/yznext/updater/yznext-updater.new /opt/yznext/updater/yznext-updater
  install -m 0755 -o root -g root "$TASK_DIR/package/yznextctl" /opt/yznext/updater/yznextctl.new
  mv -f /opt/yznext/updater/yznextctl.new /opt/yznext/updater/yznextctl
  ln -sfn /opt/yznext/updater/yznextctl /usr/local/bin/yznextctl
  if [[ -n $GITHUB_TOKEN_FILE ]]; then
    if [[ $GITHUB_TOKEN_FILE != /etc/yznext/github-token ]]; then
      install -m 0600 -o root -g root "$GITHUB_TOKEN_FILE" /etc/yznext/github-token
    fi
  fi
  python3 <<'PY'
import json,pathlib
p=pathlib.Path('/etc/yznext/updater.json')
values={'install_dir':'/opt/yznext','state_dir':'/var/lib/yznext-updater','data_dir':'/var/lib/yznext',
 'config_dir':'/etc/yznext','socket':'/run/yznext-updater/control.sock','socket_group':'yznext',
 'health_socket':'/run/yznext-health/ready.sock','service':'yznext-panel.service'}
if pathlib.Path('/etc/yznext/github-token').is_file():values['github_token_file']='/etc/yznext/github-token'
p.write_text(json.dumps(values,indent=2)+'\n');p.chmod(0o600)
PY
  install -d -m 0755 /etc/systemd/system/yznext-panel.service.d
  cat >/etc/systemd/system/yznext-panel.service.d/upgrade.conf <<'EOF'
[Service]
ExecStart=
ExecStart=/opt/yznext/current/yznext
Environment=WEB_DIR=/opt/yznext/current/web/dist
Environment=UPDATER_SOCKET=/run/yznext-updater/control.sock
Environment=UPDATER_HEALTH_SOCKET=/run/yznext-health/ready.sock
Environment=UPDATER_MAINTENANCE_FILE=/var/lib/yznext-updater/maintenance
RuntimeDirectory=yznext-health
RuntimeDirectoryMode=0700
EOF
  # EnvironmentFile has precedence over Environment; override only upgrade keys.
  cat >/etc/yznext/upgrade.env <<'EOF'
WEB_DIR=/opt/yznext/current/web/dist
UPDATER_SOCKET=/run/yznext-updater/control.sock
UPDATER_HEALTH_SOCKET=/run/yznext-health/ready.sock
UPDATER_MAINTENANCE_FILE=/var/lib/yznext-updater/maintenance
EOF
  chmod 0600 /etc/yznext/upgrade.env
  cat >>/etc/systemd/system/yznext-panel.service.d/upgrade.conf <<'EOF'
EnvironmentFile=/etc/yznext/upgrade.env
EOF
  cat >/etc/systemd/system/yznext-updater.service <<'EOF'
[Unit]
Description=YZboard Next panel updater
After=network-online.target
Wants=network-online.target
[Service]
User=root
Group=yznext
EnvironmentFile=/etc/yznext/panel.env
ExecStart=/opt/yznext/updater/yznext-updater --config /etc/yznext/updater.json
RuntimeDirectory=yznext-updater
RuntimeDirectoryMode=0750
UMask=0077
Restart=on-failure
RestartSec=3
TimeoutStopSec=50min
NoNewPrivileges=true
ProtectSystem=full
ProtectHome=true
PrivateTmp=true
[Install]
WantedBy=multi-user.target
EOF
}
install_release() {
  local release_version
  release_version=$(python3 - "$TASK_DIR/package/release.json" <<'PY'
import json,sys
print('v'+json.load(open(sys.argv[1]))['version'].lstrip('v'))
PY
)
  install -d -m 0755 /opt/yznext/releases
  if [[ ! -d /opt/yznext/releases/$release_version ]]; then
    local staging
    staging=$(mktemp -d /opt/yznext/releases/.install.XXXXXXXX)
    cp -a "$TASK_DIR/package/." "$staging/"
    mv -T "$staging" "/opt/yznext/releases/$release_version"
  else
    diff -qr "$TASK_DIR/package" "/opt/yznext/releases/$release_version" >/dev/null || fail '安装目录与已校验发布包不同，请检查原目录'
  fi
  chmod -R a+rX "/opt/yznext/releases/$release_version"
  chmod 0755 "/opt/yznext/releases/$release_version/yznext" "/opt/yznext/releases/$release_version/yznext-updater"
  python3 - "$release_version" <<'PY'
import os,pathlib,sys
root=pathlib.Path('/opt/yznext')
for name,target in {'current':'releases/'+sys.argv[1],'yznext':'current/yznext','web':'current/web','release.json':'current/release.json'}.items():
 p=root/name
 if p.is_symlink() and os.readlink(p)==target:continue
 if p.exists() or p.is_symlink():sys.exit('已有程序路径与安装记录不同，未覆盖')
 p.symlink_to(target)
fd=os.open(str(root),os.O_RDONLY);os.fsync(fd);os.close(fd)
PY
}
save_install_state() {
  export INSTALL_PHASE VERSION DATABASE_DRIVER DATABASE_URL_FILE REDIS_MODE REDIS_URL_FILE
  export SITE_HOST PORT ADMIN_PATH ADMIN_USER ADMIN_PASSWORD ADMIN_SETUP_PENDING TLS_MODE CERT_FILE KEY_FILE ACME_EMAIL
  export DATABASE_URL REDIS_URL CACHE_MODE TLS_CERT TLS_KEY SCHEME SITE_URL ADMIN_ORIGIN ADMIN_ADDR
  python3 <<'PY'
import json,os,pathlib,tempfile
keys='INSTALL_PHASE VERSION DATABASE_DRIVER DATABASE_URL_FILE REDIS_MODE REDIS_URL_FILE SITE_HOST PORT ADMIN_PATH ADMIN_USER ADMIN_PASSWORD ADMIN_SETUP_PENDING TLS_MODE CERT_FILE KEY_FILE ACME_EMAIL DATABASE_URL REDIS_URL CACHE_MODE TLS_CERT TLS_KEY SCHEME SITE_URL ADMIN_ORIGIN ADMIN_ADDR'.split()
p=pathlib.Path('/etc/yznext/install-state.json')
fd,name=tempfile.mkstemp(prefix='.installation-',dir=p.parent)
try:
 with os.fdopen(fd,'w') as f:
  json.dump({k:os.environ.get(k,'') for k in keys},f);f.flush();os.fsync(f.fileno())
 os.replace(name,p)
 fd=os.open(str(p.parent),os.O_RDONLY);os.fsync(fd);os.close(fd)
finally:
 if os.path.exists(name):os.unlink(name)
PY
}
load_install_state() {
  local key value
  python3 >"$TASK_DIR/installation-values" <<'PY'
import json,pathlib,stat,sys
p=pathlib.Path('/etc/yznext/install-state.json')
s=p.lstat()
if not stat.S_ISREG(s.st_mode) or s.st_uid!=0 or s.st_mode&0o077:sys.exit('安装记录权限无效')
data=json.loads(p.read_text())
keys='INSTALL_PHASE VERSION DATABASE_DRIVER DATABASE_URL_FILE REDIS_MODE REDIS_URL_FILE SITE_HOST PORT ADMIN_PATH ADMIN_USER ADMIN_PASSWORD ADMIN_SETUP_PENDING TLS_MODE CERT_FILE KEY_FILE ACME_EMAIL DATABASE_URL REDIS_URL CACHE_MODE TLS_CERT TLS_KEY SCHEME SITE_URL ADMIN_ORIGIN ADMIN_ADDR'.split()
if data.get('INSTALL_PHASE') not in ('preparing','prepared'):sys.exit('安装阶段记录无效')
for k in keys:
 v=data.get(k,'')
 if not isinstance(v,str) or '\0' in v:sys.exit('安装记录格式无效')
 sys.stdout.buffer.write(k.encode()+b'\0'+v.encode()+b'\0')
PY
  while IFS= read -r -d '' key && IFS= read -r -d '' value; do
    printf -v "$key" '%s' "$value"
    export "$key"
  done <"$TASK_DIR/installation-values"
}
complete_install() {
  if [[ $INSTALL_PHASE == preparing ]]; then
    if [[ $DATABASE_DRIVER == postgres ]]; then prepare_postgres; else
      stage '准备 SQLite 数据库'
      DATABASE_URL=sqlite:///var/lib/yznext/panel.db
      info '使用 SQLite，无需安装数据库服务'
    fi
    prepare_redis
    if ! prepare_certificate; then
      if [[ $TLS_MODE == auto ]]; then
        info '证书申请失败，请检查站点地址以及公网 TCP 80 端口。'
      else
        info '证书配置失败，请检查 PEM 文件、证书有效期和配套私钥。'
      fi
      [[ $NONINTERACTIVE == false ]] || fail '证书申请或校验失败，未切换为 HTTP'
      [[ $(ask '证书配置失败，是否继续使用 HTTP？y/N' N) =~ ^[Yy]$ ]] || fail '安装停止，保留已准备的依赖'
      TLS_CERT="" TLS_KEY="" SCHEME=http
      info '已选择继续使用 HTTP'
    fi
    local authority=$SITE_HOST
    [[ $authority != *:* ]] || authority="[$authority]"
    SITE_URL="$SCHEME://$authority:$PORT"
    ADMIN_ORIGIN=$SITE_URL ADMIN_ADDR=":$PORT"
    INSTALL_PHASE=prepared
    save_install_state
  fi
  stage '安装面板程序'
  install_release
  info '面板程序已安装'
  stage '写入运行配置'
  write_config
  info '运行配置已保存'
  if [[ $DATABASE_DRIVER == postgres ]]; then
    command -v pg_dump >/dev/null && command -v pg_restore >/dev/null || packages postgresql-client
  fi
  stage '配置在线升级'
  configure_upgrade
  stage '启动面板与升级服务'
  run_logged systemctl daemon-reload
  run_logged systemctl enable --now yznext-updater.service
  run_logged systemctl enable --now yznext-panel.service
  stage '检查面板运行状态'
  local ready=false authority=$SITE_HOST
  [[ $authority != *:* ]] || authority="[$authority]"
  local curl_tls=()
  [[ -z $TLS_CERT ]] || curl_tls=(--cacert "$TLS_CERT")
  for _ in {1..30}; do
    if curl -fsS --max-time 2 "${curl_tls[@]}" --connect-to "$authority:$PORT:127.0.0.1:$PORT" "$SCHEME://$authority:$PORT${ADMIN_PATH}api/auth/options" >/dev/null 2>&1; then ready=true; break; fi
    sleep 1
  done
  [[ $ready == true ]] || fail '面板就绪检查失败，请运行 journalctl -u yznext-panel -n 50 --no-pager 查看服务日志'
  info '面板就绪检查通过'
  local result saved_record
  result=$(printf '管理地址：%s%s\n用户名：%s\n密码：%s\n' "$SITE_URL" "$ADMIN_PATH" "$ADMIN_USER" "$ADMIN_PASSWORD")
  saved_record=$(printf '管理地址：%s%s\n用户名：%s\n密码：（仅在安装终端一次性显示，未写入此文件）\n' "$SITE_URL" "$ADMIN_PATH" "$ADMIN_USER")
  printf '%s\n' "$saved_record" > /etc/yznext/installation.txt
  chmod 0600 /etc/yznext/installation.txt
  python3 <<'PY'
import os,pathlib
p=pathlib.Path('/etc/yznext/install-state.json')
p.unlink()
fd=os.open(str(p.parent),os.O_RDONLY);os.fsync(fd);os.close(fd)
PY
  INSTALL_RESUMABLE=false
  INSTALL_STAGE=安装完成
  info '安装完成'
  printf '%s\n' "$result"
  info "请在防火墙或云平台安全组中放行 TCP $PORT 端口。"
  if [[ $TLS_MODE == auto && $SCHEME == https ]]; then
    info '证书自动续期需保持 TCP 80 端口可达且未被占用。'
  fi
  info '在线升级已启用；安装信息保存在 /etc/yznext/installation.txt。'
  info "安装日志：$INSTALL_LOG"
}
enable_existing_upgrade() {
  stage '检查已有安装'
  [[ -f /etc/yznext/panel.env && -f /opt/yznext/release.json ]] || fail '需要标准安装目录与原始配置，不能为未知部署自动开启升级'
  python3 <<'PY'
import json,pathlib,sys
m=json.loads(pathlib.Path('/opt/yznext/release.json').read_text())
if m.get('updater_compatible') not in (1,2):sys.exit('已安装版本尚未包含升级接口，请先部署0.49.0及之后的配套面板版本，再补齐升级配置')
PY
  # Inspect without evaluating the environment file as a shell script.
  if python3 - <<'PY'
import pathlib,sys
text=pathlib.Path('/etc/yznext/panel.env').read_text()
sys.exit(0 if any(line.startswith('DATABASE_DRIVER=') and 'postgres' in line for line in text.splitlines()) else 1)
PY
  then
    command -v pg_dump >/dev/null && command -v pg_restore >/dev/null || packages postgresql-client
  fi
  prepare_release
  [[ ! -e /var/lib/yznext-updater/maintenance ]] || fail '升级或恢复尚未完成，请先处理原任务'
  if systemctl cat yznext-updater.service >/dev/null 2>&1; then
    systemctl stop yznext-updater.service || fail '无法停止已有升级服务'
  fi
  if [[ -d /var/lib/yznext-updater ]]; then
    exec 8>/var/lib/yznext-updater/executor.lock
    flock -n 8 || fail '另一个升级程序仍在执行'
  fi
  [[ ! -e /var/lib/yznext-updater/maintenance ]] || fail '升级或恢复尚未完成，请先处理原任务'
  if [[ ! -L /opt/yznext/current ]]; then
    local existing_version
    existing_version=$(python3 -c "import json;print('v'+json.load(open('/opt/yznext/release.json'))['version'].lstrip('v'))")
    install -d -m 0755 "/opt/yznext/releases/$existing_version"
    cp -a /opt/yznext/yznext /opt/yznext/web /opt/yznext/release.json "/opt/yznext/releases/$existing_version/"
    ln -s "releases/$existing_version" /opt/yznext/current
  fi
  stage '配置在线升级'
  configure_upgrade
  if [[ -e /var/lib/yznext-updater/executor.lock ]]; then exec 8>&-; fi
  stage '启动升级服务并重启面板'
  run_logged systemctl daemon-reload
  run_logged systemctl enable --now yznext-updater.service
  run_logged systemctl restart yznext-panel.service
  info '在线升级能力已配置，请进入管理台「面板升级」。账号、路径、证书和业务数据沿用原配置。'
}
main() {
  INSTALL_MAIN_PID=$BASHPID INSTALL_STAGE=安装准备 INSTALL_ERROR="" INSTALL_ERROR_LINE="" INSTALL_RESUMABLE=false
  TASK_DIR="" INSTALL_LOG=""
  trap 'INSTALL_ERROR_LINE=$LINENO' ERR
  trap 'finish_install "$?"' EXIT
  trap 'INSTALL_ERROR="收到中断信号，安装已停止"; exit 130' INT
  trap 'INSTALL_ERROR="收到终止信号，安装已停止"; exit 143' TERM
  NONINTERACTIVE=false DATABASE_DRIVER="" DATABASE_URL_FILE="" REDIS_MODE=auto REDIS_URL_FILE=""
  SITE_HOST="" PORT="" ADMIN_PATH="" ADMIN_USER="" PASSWORD_FILE="" TLS_MODE="" CERT_FILE="" KEY_FILE="" ACME_EMAIL=""
  VERSION="" PACKAGE_FILE="" CHECKSUMS_FILE="" GITHUB_TOKEN_FILE="" ENABLE_UPGRADE=false ALLOW_INSECURE_HTTP=false
  while (($#)); do
    case "$1" in
      --help|-h) usage; return;;
      --yes) NONINTERACTIVE=true; shift; continue;;
      --enable-upgrade) ENABLE_UPGRADE=true; shift; continue;;
      --allow-insecure-http) ALLOW_INSECURE_HTTP=true; shift; continue;;
      --host) SITE_HOST=${2:?};;
      --port) PORT=${2:?};;
      --admin-path) ADMIN_PATH=${2:?};;
      --database) DATABASE_DRIVER=${2:?};;
      --database-url-file) DATABASE_URL_FILE=${2:?};;
      --username) ADMIN_USER=${2:?};;
      --password-file) PASSWORD_FILE=${2:?};;
      --redis) REDIS_MODE=${2:?};;
      --redis-url-file) REDIS_URL_FILE=${2:?};;
      --tls) TLS_MODE=${2:?};;
      --cert) CERT_FILE=${2:?};;
      --key) KEY_FILE=${2:?};;
      --email) ACME_EMAIL=${2:?};;
      --version) VERSION=${2:?};;
      --github-token-file) GITHUB_TOKEN_FILE=${2:?};;
      --package-file) PACKAGE_FILE=${2:?};;
      --checksums-file) CHECKSUMS_FILE=${2:?};;
      *) fail "未知参数：$1";;
    esac
    shift 2
  done
  INSTALL_LOCAL_PACKAGE=false
  [[ -z $PACKAGE_FILE ]] || INSTALL_LOCAL_PACKAGE=true
  [[ $(uname -s) == Linux && $EUID == 0 ]] || fail '请在 Linux 上以 root 运行'
  start_install_log
  stage '检查系统环境'
  [[ -d /run/systemd/system ]] || fail '当前安装器需要 systemd'
  command -v apt-get >/dev/null || fail '当前安装器支持 Debian/Ubuntu 系统'
  case $(uname -m) in x86_64) ARCH=amd64;; aarch64|arm64) ARCH=arm64;; *) fail '目前支持 amd64 和 arm64';; esac
  [[ -z $VERSION || $VERSION =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail '版本格式错误'
  [[ $(df -Pk /opt | awk 'NR==2 {print $4}') -gt 1048576 ]] || fail '可用空间至少需要 1 GiB'
  command -v lslocks >/dev/null || fail '缺少 lslocks，请先安装 util-linux'
  exec 9>/run/lock/yznext-install.lock
  flock -n 9 || fail '另一个安装任务正在执行'
  local missing=()
  for pair in curl:curl python3:python3 openssl:openssl; do command -v "${pair%%:*}" >/dev/null || missing+=("${pair#*:}"); done
  if ((${#missing[@]} != 0)); then
    stage '安装基础工具'
    packages "${missing[@]}" ca-certificates
  fi
  python3 -c 'import sys;sys.exit(0 if sys.version_info>=(3,8) else "安装器需要 Python 3.8 或更新版本")'
  TASK_DIR=$(mktemp -d /tmp/yznext-install.XXXXXXXX)
  info "系统检查通过，架构：linux/$ARCH"
  if [[ $ENABLE_UPGRADE == true ]]; then enable_existing_upgrade; return; fi
  if [[ -f /etc/yznext/install-state.json ]]; then
    load_install_state
    INSTALL_RESUMABLE=true
    if [[ -z $GITHUB_TOKEN_FILE && -f /etc/yznext/github-token ]]; then GITHUB_TOKEN_FILE=/etc/yznext/github-token; fi
    INSTALL_LOG=/etc/yznext/install.log
    info '继续上次未完成的安装，沿用已保存的账号和配置。'
    prepare_release
    complete_install
    return
  fi
  if [[ -e /etc/yznext/panel.env || -e /opt/yznext/yznext ]]; then
    if [[ -f /etc/yznext/panel.env && -f /opt/yznext/yznext && -f /etc/systemd/system/yznext-panel.service ]]; then
      info '检测到已有安装，保留账号、数据库和服务配置，不执行覆盖。'; return
    fi
    fail '检测到缺少恢复记录的未完整安装，请检查原配置和程序目录；未覆盖账号或数据库。'
  fi
  stage '设置安装选项'
  if [[ $NONINTERACTIVE == false ]]; then info '直接回车使用默认值。'; fi
  if [[ -z $DATABASE_DRIVER ]]; then
    if [[ $NONINTERACTIVE == false ]]; then
      printf 'postgres  PostgreSQL，按需安装独立数据库服务（推荐）\nsqlite    SQLite，使用本机文件存储\n' >&2
    fi
    DATABASE_DRIVER=$(ask '选择数据库 [postgres/sqlite]' postgres)
  fi
  [[ $DATABASE_DRIVER == postgres || $DATABASE_DRIVER == sqlite ]] || fail '数据库仅支持 postgres 或 sqlite'
  info "已选择数据库：$DATABASE_DRIVER"
  [[ -n $SITE_HOST ]] || SITE_HOST=$(ask '设置站点域名或 IP' '')
  validate_host "$SITE_HOST"
  info "已设置站点地址：$SITE_HOST"
  if [[ -z $TLS_MODE ]]; then
    if [[ $NONINTERACTIVE == false ]]; then certificate_options; fi
    TLS_MODE=$(ask '选择证书方式 [auto/existing/off]' off)
  fi
  [[ $TLS_MODE == off || $TLS_MODE == auto || $TLS_MODE == existing ]] || fail '证书选项错误'
  info "已选择证书方式：$TLS_MODE"
  confirm_http_exposure
  if [[ $TLS_MODE == existing ]]; then
    [[ -n $CERT_FILE ]] || CERT_FILE=$(ask '证书文件路径' '')
    [[ -n $KEY_FILE ]] || KEY_FILE=$(ask '私钥文件路径' '')
  fi
  select_panel_port
  select_admin_path
  ADMIN_SETUP_PENDING=false
  if [[ -n $PASSWORD_FILE ]]; then
    [[ -n $ADMIN_USER ]] || fail '自定义密码时须同时提供 --username'
    ADMIN_PASSWORD=$(cat "$PASSWORD_FILE")
  else
    if [[ -z $ADMIN_USER && $NONINTERACTIVE == false ]]; then ADMIN_USER=$(ask '设置管理员用户名（留空自动生成账号密码）' ''); fi
    if [[ -n $ADMIN_USER ]]; then
      [[ $NONINTERACTIVE == false ]] || fail '自定义用户名时须同时提供 --password-file'
      ADMIN_PASSWORD=$(secret '管理员密码')
      [[ $ADMIN_PASSWORD == "$(secret '确认密码')" ]] || fail '两次密码不一致'
    else
      ADMIN_USER=YZboard ADMIN_PASSWORD=$(random_text 18) ADMIN_SETUP_PENDING=true
    fi
  fi
  export ADMIN_USER ADMIN_PASSWORD
  validate_account
  info '管理员账号已设置'
  [[ $REDIS_MODE == auto || $REDIS_MODE == install || $REDIS_MODE == none ]] || fail 'Redis 选项错误'
  prepare_release
  stage '准备安装目录'
  id yznext >/dev/null 2>&1 || useradd --system --home-dir /var/lib/yznext --shell /usr/sbin/nologin yznext
  install -d -m 0750 -o root -g yznext /etc/yznext /opt/yznext
  install -d -m 0700 -o yznext -g yznext /var/lib/yznext
  if [[ -n $GITHUB_TOKEN_FILE && $GITHUB_TOKEN_FILE != /etc/yznext/github-token ]]; then
    install -m 0600 -o root -g root "$GITHUB_TOKEN_FILE" /etc/yznext/github-token
  fi
  VERSION=$(python3 -c "import json;print('v'+json.load(open('$TASK_DIR/package/release.json'))['version'].lstrip('v'))")
  INSTALL_PHASE=preparing
  save_install_state
  INSTALL_RESUMABLE=true
  info '安装选项已保存，开始准备依赖和服务。'
  complete_install
}
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi
