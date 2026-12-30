#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' EXIT
load_function() {
    local code
    code=$(awk -v name="$1" '
        $0 == name "() {" { found=1 }
        found && /^[a-zA-Z_][a-zA-Z_0-9]*\(\) \{/ && $0 != name "() {" { exit }
        found { print }
    ' "$ROOT/selfsteal.sh")
    [ -n "$code" ] || { echo "Missing function: $1"; exit 1; }
    eval "$code"
}
for fn in load_cloudflare_credentials run_cloudflare_acme update_cloudflare_certificate_files save_cloudflare_settings load_dns_settings issue_cloudflare_certificate setup_dns_auto_renewal renew_dns_ssl_command; do load_function "$fn"; done
# The wrapper template contains nested shell functions inside a heredoc.
eval "$(sed -n '/^write_acme_renew_wrapper() {/,/^# Bring an existing Nginx/p' "$ROOT/selfsteal.sh")"
ACME_WRAPPER_PATH="$sandbox/bin:$PATH"
ACME_LOCK_FILE="$sandbox/renew.lock"
ACME_LOG_FILE="$sandbox/renew.log"
ACME_REDIRECT_TAG=selfsteal-acme
SCRIPT_VERSION=test
HTML_DIR="$sandbox/html"
mkdir -p "$sandbox/bin"
printf '#!/usr/bin/env bash\necho touched >> "$CALLS"\nexit 1\n' > "$sandbox/bin/iptables"
chmod +x "$sandbox/bin/iptables"
export APP_DIR="$sandbox/app" ACME_HOME="$sandbox/acme" CALLS="$sandbox/calls"
export RENEW_SSL_DIR="$APP_DIR/ssl"
export CF_FIXTURE_MODE=ok
ACME_DNS_PROVIDER=cloudflare
ACME_DNS_CREDENTIALS="$sandbox/cloudflare.env"
WEB_SERVER=nginx
CONTAINER_NAME=nginx-selfsteal
FIXTURE_OWNER=0 FIXTURE_PERMISSIONS=600
mkdir -p "$APP_DIR/ssl" "$ACME_HOME"
printf 'CF_Token=fixture-token\nCF_Zone_ID=0123456789abcdef0123456789abcdef\n' > "$ACME_DNS_CREDENTIALS"
stat() {
    case "$1:$2" in
        -c:%u) echo "$FIXTURE_OWNER" ;;
        -c:%a) echo "$FIXTURE_PERMISSIONS" ;;
        *) command stat "$@" ;;
    esac
}
log_info() { :; }
log_success() { :; }
log_error() { echo "$*" >&2; }
log_warning() { :; }
check_acme_installed() { return 0; }
ensure_valid_acme_account() { return 0; }
ensure_cron_installed() { return 0; }
check_running_as_root() { :; }
docker() { printf '%s\n' "$*" >> "$sandbox/docker-calls"; return 1; }
iptables() { echo 'FAIL: DNS-01 touched iptables' >&2; return 1; }
cat > "$ACME_HOME/acme.sh" <<'SH'
#!/usr/bin/env bash
set -eu
if [[ " $* " == *' -d other.example.org '* ]]; then
    [ -z "${CF_Token:-}" ] && [ -z "${CF_Zone_ID:-}" ] || exit 1
    printf '%s\n' "$*" >> "$CALLS"
    exit 0
fi
[ "$CF_Token" = fixture-token ]
[ "$CF_Zone_ID" = 0123456789abcdef0123456789abcdef ]
printf '%s\n' "$*" >> "$CALLS"
echo 'fixture-token should never reach the console'
if [[ " $* " = *' --renew '* ]] && [ "$CF_FIXTURE_MODE" = partial_renew ]; then
    echo 'incomplete renewal key' > "$RENEW_SSL_DIR/private.key"
    exit 1
fi
[ "$CF_FIXTURE_MODE" != failure ] || exit 1
[ "$CF_FIXTURE_MODE" != notdue ] || exit 2
while [ "$#" -gt 0 ]; do
    case "$1" in
        --key-file) echo 'new key' > "$2"; [ "$CF_FIXTURE_MODE" != partial ] || exit 1; shift ;;
        --fullchain-file) echo 'new certificate' > "$2"; shift ;;
    esac
    shift
done
SH
chmod 755 "$ACME_HOME/acme.sh"

for bad in permissions owner injection missing; do
    FIXTURE_OWNER=0 FIXTURE_PERMISSIONS=600
    case "$bad" in
        permissions) FIXTURE_PERMISSIONS=644 ;;
        owner) FIXTURE_OWNER=1000 ;;
        injection) printf 'CF_Token=$(touch %s/pwned)\nCF_Zone_ID=0123456789abcdef0123456789abcdef\n' "$sandbox" > "$ACME_DNS_CREDENTIALS" ;;
        missing) printf 'CF_Token=fixture-token\n' > "$ACME_DNS_CREDENTIALS" ;;
    esac
    if (load_cloudflare_credentials "$ACME_DNS_CREDENTIALS") > "$sandbox/result" 2>&1; then echo "FAIL: accepted $bad credentials"; exit 1; fi
    [ ! -e "$sandbox/pwned" ]
    ! grep -q fixture-token "$sandbox/result"
done
FIXTURE_OWNER=0 FIXTURE_PERMISSIONS=600
printf 'CF_Token=fixture-token\nCF_Zone_ID=0123456789abcdef0123456789abcdef\n' > "$ACME_DNS_CREDENTIALS"
echo 'PASS: credentials require a private root-owned file and never execute file contents'
cp "$ACME_DNS_CREDENTIALS" "$APP_DIR/unsafe.env"
if (load_cloudflare_credentials "$APP_DIR/unsafe.env") > "$sandbox/result" 2>&1; then echo 'FAIL: accepted credentials in the installation tree'; exit 1; fi
echo 'PASS: credentials cannot be placed in the web server installation tree'

issue_cloudflare_certificate reality.example.com "$APP_DIR/ssl" true > "$sandbox/result" 2>&1
grep -q -- '--dns dns_cf' "$CALLS"
grep -q -- '--install-cert --ecc' "$CALLS"
! grep -q -- '--standalone\|--alpn\|--tlsport' "$CALLS"
! grep -q fixture-token "$sandbox/result"
[ "$(cat "$APP_DIR/ssl/private.key")" = 'new key' ]
[ "$(cat "$APP_DIR/ssl/fullchain.crt")" = 'new certificate' ]
[ "$(cat "$APP_DIR/.dns01-credentials")" = "$ACME_DNS_CREDENTIALS" ]
ACME_DNS_PROVIDER='' ACME_DNS_CREDENTIALS=''
load_dns_settings
[ "$ACME_DNS_PROVIDER" = cloudflare ] && [ "$ACME_DNS_CREDENTIALS" = "$sandbox/cloudflare.env" ]
echo 'PASS: DNS-01 issues through Cloudflare without standalone ports and remembers the credentials path'

printf 'old key\n' > "$APP_DIR/ssl/private.key"
printf 'old certificate\n' > "$APP_DIR/ssl/fullchain.crt"
CF_FIXTURE_MODE=partial
if issue_cloudflare_certificate reality.example.com "$APP_DIR/ssl" > "$sandbox/result" 2>&1; then echo 'FAIL: accepted partial installation'; exit 1; fi
[ "$(cat "$APP_DIR/ssl/private.key")" = 'old key' ]
[ "$(cat "$APP_DIR/ssl/fullchain.crt")" = 'old certificate' ]
! grep -q fixture-token "$sandbox/result"
CF_FIXTURE_MODE=ok
echo 'PASS: failed certificate installation restores the previous key and certificate without exposing credentials'

CF_FIXTURE_MODE=partial
if issue_cloudflare_certificate reality.example.com "$APP_DIR/empty-ssl" > "$sandbox/result" 2>&1; then echo 'FAIL: accepted incomplete first issuance'; exit 1; fi
[ ! -e "$APP_DIR/empty-ssl/private.key" ] && [ ! -e "$APP_DIR/empty-ssl/fullchain.crt" ]
cp() {
    case "${2:-}" in */.dns01-backup.*/private.key) return 1 ;; esac
    command cp "$@"
}
if issue_cloudflare_certificate reality.example.com "$APP_DIR/ssl" > "$sandbox/result" 2>&1; then echo 'FAIL: accepted recovery failure'; exit 1; fi
grep -q 'backup kept at' "$sandbox/result"
recovery=$(find "$APP_DIR/ssl" -maxdepth 1 -type d -name '.dns01-backup.*' -print -quit)
[ "$(cat "$recovery/private.key")" = 'old key' ]
unset -f cp
cp "$recovery/private.key" "$APP_DIR/ssl/private.key"
CF_FIXTURE_MODE=ok
echo 'PASS: incomplete first issuance leaves no partial pair; failed recovery retains the original key backup'

export FIXTURE_OWNER FIXTURE_PERMISSIONS
export -f stat
printf '0 1 * * * /root/another-job\n' > "$sandbox/crontab"
crontab() {
    if [ "$1" = -l ]; then cat "$sandbox/crontab"; else cat > "$sandbox/crontab"; fi
}
# Match production strict mode. The enclosing subshell must not be in an
# if/OR list: Bash would disable errexit for the success paths below.
(
    set -euo pipefail
    wrapper="$APP_DIR/acme-renew.sh"
    tab="$sandbox/strict-cron"
    crontab() {
        case "$1" in
            -l) [ -f "$tab" ] || { echo 'no crontab for root' >&2; return 1; }
                cat "$tab" ;;
            -) [ ! -f "$sandbox/fail-write" ] || return 1
               cat > "$tab"; echo written >> "$sandbox/cron-writes" ;;
            -r) rm -f "$tab" ;;
            *) return 1 ;;
        esac
    }
    setup_ssl_auto_renewal true
    grep -Fxq "0 0 * * * $wrapper" "$tab"
    remove_acme_renew_cron "$wrapper"
    [ ! -e "$tab" ]
    : > "$tab"
    setup_dns_auto_renewal reality.example.com
    grep -Fxq "0 0 * * * $wrapper" "$tab"
    echo 'PASS: strict mode schedules initial HTTP and DNS jobs with absent or empty crontab'

    cat > "$sandbox/unrelated" <<EOF
# 17 3 * * * $wrapper
@daily cp $wrapper /backups
0 3 * * * $wrapper.bak
0 1 * * * "$ACME_HOME-staging"/acme.sh --cron --home "$ACME_HOME-staging"
0 2 * * * "$ACME_HOME"/acme.sh --cron --home "$ACME_HOME-staging"
@weekly echo "$ACME_HOME/acme.sh --cron --home $ACME_HOME"
EOF
    cp "$sandbox/unrelated" "$tab"
    printf '1 2 * * * "%s"/acme.sh --cron --home "%s" > /dev/null 2>&1\n' "$ACME_HOME" "$ACME_HOME" >> "$tab"
    setup_dns_auto_renewal reality.example.com
    { cat "$sandbox/unrelated"; echo "0 0 * * * $wrapper"; } > "$sandbox/expected"
    cmp "$sandbox/expected" "$tab"
    remove_acme_renew_cron "$wrapper"
    cmp "$sandbox/unrelated" "$tab"
    echo 'PASS: installation and removal preserve backups, comments and other ACME homes'

    load_function acme_migrate_nginx_install
    id() { echo 0; }
    echo 'SELF_STEAL_DOMAIN=reality.example.com' > "$APP_DIR/.env"
    # This case represents a missing job, not a deliberately paused one.
    sed -i '/^# 17 3 /d' "$sandbox/unrelated" "$sandbox/expected" "$tab"
    echo 'ACME_DNS_CREDENTIALS=/old/path' > "$wrapper"
    touch "$sandbox/fail-write"
    if acme_migrate_nginx_install true 2>/dev/null; then exit 1; fi
    cmp "$sandbox/unrelated" "$tab"
    rm "$sandbox/fail-write"
    acme_migrate_nginx_install true
    cmp "$sandbox/expected" "$tab"
    cp "$sandbox/cron-writes" "$sandbox/before-retry"
    acme_migrate_nginx_install true
    cmp "$sandbox/before-retry" "$sandbox/cron-writes"
    echo 'PASS: failed DNS migration retries scheduling and then becomes a no-op'

    for command in \
        "$wrapper" \
        "$wrapper >> /var/log/renew.log 2>&1" \
        "/bin/bash $wrapper" \
        "bash \"$wrapper\" 1>>/var/log/renew.log 2>/var/log/errors" \
        "/usr/bin/env bash $wrapper >> \"/var/log/daily renew.log\" 2>&1"; do
        for order in custom-first default-first; do
            cp "$sandbox/unrelated" "$tab"
            if [ "$order" = default-first ]; then echo "0 0 * * * $wrapper" >> "$tab"; fi
            # Keep the custom entry in its original environment, after MAILTO.
            printf 'MAILTO=""\n15 3 * * * %s\n' "$command" > "$sandbox/custom-line"
            cat "$sandbox/custom-line" >> "$tab"
            cat "$sandbox/unrelated" "$sandbox/custom-line" > "$sandbox/custom"
            if [ "$order" = custom-first ]; then echo "0 0 * * * $wrapper" >> "$tab"; fi
            echo "20 2 * * * $ACME_HOME/acme.sh --cron --home $ACME_HOME >> /var/log/renew.log 2>&1" >> "$tab"
            acme_migrate_nginx_install true
            cmp "$sandbox/custom" "$tab"
            acme_migrate_nginx_install true
            cmp "$sandbox/custom" "$tab"
            remove_acme_renew_cron "$wrapper"
            { cat "$sandbox/unrelated"; echo 'MAILTO=""'; } > "$sandbox/after-remove"
            cmp "$sandbox/after-remove" "$tab"
        done
    done
    echo 'PASS: custom Bash launchers and log redirections survive deduplication and uninstall removes only managed jobs'

    # Boot-time checks supplement the recurring schedule, regardless of order.
    daily="0 0 * * * $wrapper"
    boot="@reboot $wrapper"
    for periodic in "$daily" "@daily $wrapper" "15 3 * * * $wrapper"; do
        for order in boot-first periodic-first; do
            if [ "$order" = boot-first ]; then
                printf '%s\n' "$boot" "$periodic" > "$tab"
            else
                printf '%s\n' "$periodic" "$boot" > "$tab"
            fi
            cp "$tab" "$sandbox/with-boot"
            acme_migrate_nginx_install true
            cmp "$sandbox/with-boot" "$tab"
        done
    done
    echo 'PASS: @reboot coexists with default and custom recurring schedules in either order'

    printf '%s\n' '@reboot backup' "# @reboot $wrapper" > "$sandbox/boot-unrelated"
    cp "$sandbox/boot-unrelated" "$tab"
    boot="@reboot /bin/bash \"$wrapper\" >> /var/log/renew.log 2>&1"
    printf '%s\n' "$boot" "$boot" >> "$tab"
    { cat "$sandbox/boot-unrelated"; printf '%s\n' "$boot" "$daily"; } > "$sandbox/with-boot"
    setup_ssl_auto_renewal true
    cmp "$sandbox/with-boot" "$tab"
    acme_migrate_nginx_install true
    cmp "$sandbox/with-boot" "$tab"
    remove_acme_renew_cron "$wrapper"
    cmp "$sandbox/boot-unrelated" "$tab"
    echo 'PASS: @reboot alone gets daily renewal, duplicates collapse and uninstall preserves unrelated jobs'

    printf '%s\n' "$boot" "# $daily" > "$tab"
    cp "$tab" "$sandbox/boot-paused"
    acme_migrate_nginx_install true
    cmp "$sandbox/boot-paused" "$tab"
    echo "# $boot" > "$tab"
    acme_migrate_nginx_install true
    printf '%s\n' "# $boot" "$daily" > "$sandbox/boot-paused"
    cmp "$sandbox/boot-paused" "$tab"
    echo 'PASS: @reboot and recurring DNS jobs have independent pause states'

    # Even at midnight a customized command outranks the generated line.
    # Among custom entries, keep the first one.
    printf '0 0 * * * %s >> /var/log/renew.log 2>&1\n' "$wrapper" > "$sandbox/midnight"
    { echo "0 0 * * * $wrapper"; cat "$sandbox/midnight"; echo "@daily $wrapper"; } > "$tab"
    acme_migrate_nginx_install true
    cmp "$sandbox/midnight" "$tab"
    echo 'PASS: the first custom job wins even with a midnight schedule'

    printf '  #15 3 * * * /bin/bash "%s" >> /var/log/renew.log 2>&1\n@daily backup\n' "$wrapper" > "$tab"
    cp "$tab" "$sandbox/paused"
    cp "$sandbox/cron-writes" "$sandbox/before-pause"
    acme_migrate_nginx_install true
    acme_migrate_nginx_install true
    cmp "$sandbox/paused" "$tab"
    CF_FIXTURE_MODE=notdue renew_dns_ssl_command
    cmp "$sandbox/before-pause" "$sandbox/cron-writes"
    echo 'PASS: menu migration respects a manually commented DNS job'

    # Rotate the credentials file while paused, then resume without a menu visit.
    original_credentials="$ACME_DNS_CREDENTIALS"
    ACME_DNS_CREDENTIALS="$sandbox/rotated credentials.env"
    mv "$original_credentials" "$ACME_DNS_CREDENTIALS"
    CF_FIXTURE_MODE=notdue renew_dns_ssl_command
    grep -Fxq "$ACME_DNS_CREDENTIALS" "$APP_DIR/.dns01-credentials"
    cmp "$sandbox/paused" "$tab"
    cmp "$sandbox/before-pause" "$sandbox/cron-writes"
    sed -i 's/^  #15/15/' "$tab"
    : > "$CALLS"
    CF_FIXTURE_MODE=notdue bash "$wrapper"
    grep -q -- '--renew --ecc -d reality.example.com' "$CALLS"
    cp "$sandbox/paused" "$tab"
    mv "$ACME_DNS_CREDENTIALS" "$original_credentials"
    ACME_DNS_CREDENTIALS="$original_credentials"
    save_cloudflare_settings
    acme_migrate_nginx_install true
    cmp "$sandbox/paused" "$tab"
    cmp "$sandbox/before-pause" "$sandbox/cron-writes"
    CF_FIXTURE_MODE=notdue bash "$wrapper"
    echo 'PASS: paused manual renewal and migration refresh credentials without editing cron'

    touch "$sandbox/fail-write"
    if setup_dns_auto_renewal reality.example.com 2>/dev/null; then exit 1; fi
    rm "$sandbox/fail-write"
    acme_migrate_nginx_install true
    grep -Fxq "0 0 * * * $wrapper" "$tab"
    cp "$sandbox/paused" "$tab"
    acme_migrate_nginx_install true
    cmp "$sandbox/paused" "$tab"
    echo 'PASS: an explicit enable retries after failure and clears its pending state'

)
setup_dns_auto_renewal reality.example.com
setup_dns_auto_renewal reality.example.com
if [ "$(uname -s)" = Linux ]; then
    [ "$(command stat -c %a "$ACME_HOME")" = 700 ]
    [ "$(command stat -c %a "$ACME_HOME/selfsteal-dns.log")" = 600 ]
    [ "$(command stat -c %a "$APP_DIR/acme-renew.sh")" = 700 ]
fi
[ "$(grep -c 'acme-renew.sh' "$sandbox/crontab")" = 1 ]
grep -q '/root/another-job' "$sandbox/crontab"
if grep -q fixture-token "$APP_DIR/acme-renew.sh"; then exit 1; fi
CF_FIXTURE_MODE=notdue bash "$APP_DIR/acme-renew.sh" > "$sandbox/result" 2>&1
! grep -q fixture-token "$sandbox/result"
if CF_FIXTURE_MODE=partial_renew bash "$APP_DIR/acme-renew.sh" > "$sandbox/result" 2>&1; then echo 'FAIL: accepted partial automatic renewal'; exit 1; fi
[ "$(cat "$APP_DIR/ssl/private.key")" = 'old key' ]
[ "$(cat "$APP_DIR/ssl/fullchain.crt")" = 'old certificate' ]
if grep -q touched "$CALLS"; then echo 'FAIL: DNS renewal touched firewall'; exit 1; fi
echo 'PASS: daily DNS renewal accepts not-due status, preserves other cron jobs and never changes firewall rules'
echo 'PASS: partial automatic renewal restores the previously served certificate pair'

printf 'SELF_STEAL_DOMAIN=reality.example.com\n' > "$APP_DIR/.env"
# Simulate a previous Nginx installation that already replaced acme.sh --cron.
setup_ssl_auto_renewal true
printf '17 3 * * * %s/acme-renew.sh\n' "$APP_DIR" > "$sandbox/crontab"
for d in reality.example.com other.example.org; do
    mkdir -p "$ACME_HOME/${d}_ecc"
    printf "Le_CertCreateTime='123'\nLe_Webroot='dns_cf'\n" > "$ACME_HOME/${d}_ecc/$d.conf"
done
setup_dns_auto_renewal reality.example.com
grep -qxF "17 3 * * * $APP_DIR/acme-renew.sh" "$sandbox/crontab"
: > "$CALLS"
CF_FIXTURE_MODE=notdue bash "$APP_DIR/acme-renew.sh"
[ "$(grep -c ' -d reality.example.com' "$CALLS")" = 1 ]
[ "$(grep -c ' -d other.example.org' "$CALLS")" = 1 ]
: > "$CALLS"
if CF_FIXTURE_MODE=failure bash "$APP_DIR/acme-renew.sh" 2>/dev/null; then exit 1; fi
grep -q ' -d other.example.org' "$CALLS"
echo 'PASS: switching to DNS renews other domains once without exposing credentials, even on DNS failure'

CF_FIXTURE_MODE=notdue
renew_dns_ssl_command > "$sandbox/result" 2>&1
CF_FIXTURE_MODE=ok
renew_dns_ssl_command true > "$sandbox/result" 2>&1
grep -q -- '--renew --ecc -d reality.example.com --force' "$CALLS"
! grep -q -- 'compose stop\|iptables\|--tlsport' "$CALLS"
echo 'PASS: manual renewal and forced reissue use DNS without stopping the web server'

WEB_SERVER=caddy
issue_cloudflare_certificate reality.example.com "$APP_DIR/ssl" > "$sandbox/result" 2>&1
grep -q 'docker restart caddy-selfsteal' "$CALLS"
for fn in create_caddy_config create_nginx_config; do load_function "$fn"; done
WHITE='' GRAY='' GREEN='' YELLOW='' NC='' CYAN='' NODE_IP=127.0.0.1 DEBUG_MODE=false FORCE_MODE=false
HTML_DIR="$APP_DIR/html" CADDY_VERSION=2.11.4 NGINX_VERSION=1.30.7-alpine
VOLUME_PREFIX=caddy CONTAINER_NAME=caddy-selfsteal
MANUAL_SSL_CERT="$APP_DIR/ssl/fullchain.crt" MANUAL_SSL_KEY="$APP_DIR/ssl/private.key"
create_dir_safe() { mkdir -p "$1"; }
show_ssl_certificate_info() { :; }
create_caddy_config reality.example.com 9443 > "$sandbox/result" 2>&1
grep -q 'tls /etc/caddy/ssl/fullchain.crt /etc/caddy/ssl/private.key' "$APP_DIR/Caddyfile"
grep -q './ssl:/etc/caddy/ssl:ro' "$APP_DIR/docker-compose.yml"
! grep -q fixture-token "$APP_DIR/.env" "$APP_DIR/docker-compose.yml" "$APP_DIR/Caddyfile"
WEB_SERVER=nginx USE_SOCKET=true SOCKET_PATH=/dev/shm/nginx.sock
CONTAINER_NAME=nginx-selfsteal VOLUME_PREFIX=nginx
create_nginx_config reality.example.com 9443 > "$sandbox/result" 2>&1
grep -q 'ssl_certificate.*fullchain.crt' "$APP_DIR/conf.d/selfsteal.conf"
! grep -q fixture-token "$APP_DIR/.env" "$APP_DIR/docker-compose.yml" "$APP_DIR/conf.d/selfsteal.conf"
echo 'PASS: both Caddy and Nginx use issued certificates without embedding Cloudflare credentials in their configuration'

load_function acme_migrate_nginx_install
printf '#!/bin/bash\nACME_DNS_CREDENTIALS=/old/path\n' > "$APP_DIR/acme-renew.sh"
( id() { echo 0; }; acme_migrate_nginx_install true )
grep -qx 'DNS_DOMAIN=reality.example.com' "$APP_DIR/acme-renew.sh"
echo 'PASS: existing single-domain DNS renewal upgrades on menu startup'
(
    id() { echo 0; }
    acme_lock() { echo 'FAIL: webroot migration started for DNS-01' >&2; exit 1; }
    acme_migrate_nginx_install true
)
grep -q 'update_cloudflare_certificate_files' "$APP_DIR/acme-renew.sh"
echo 'PASS: Nginx migration leaves Cloudflare DNS-01 renewal intact'

for fn in issue_ssl_certificate renew_ssl_command reissue_cert_command; do load_function "$fn"; done
issue_ssl_certificate reality.example.com "$APP_DIR/ssl" true > "$sandbox/result" 2>&1
renew_ssl_command > "$sandbox/result" 2>&1
reissue_cert_command > "$sandbox/result" 2>&1
[ ! -s "$sandbox/docker-calls" ]
! grep -q fixture-token "$sandbox/result"
echo 'PASS: existing issuance, renewal and reissue entrypoints route to DNS-01 without stopping Nginx'

bash "$ROOT/selfsteal.sh" --help > "$sandbox/help"
grep -q -- '--dns-cloudflare' "$sandbox/help"
grep -q -- '--dns-credentials' "$sandbox/help"
if bash "$ROOT/selfsteal.sh" --dns-credentials > "$sandbox/result" 2>&1; then echo 'FAIL: accepted missing credentials argument'; exit 1; fi
echo 'PASS: CLI documents DNS options and rejects a missing credentials path'

load_function configure_dns01_command
clear() { :; }
rm "$APP_DIR/.dns01-credentials"
ACME_DNS_PROVIDER='' ACME_DNS_CREDENTIALS="$sandbox/cloudflare.env"
rm "$ACME_DNS_CREDENTIALS"
configure_dns01_command <<< "$(printf 'fixture-token\n0123456789abcdef0123456789abcdef\ny\n')" > "$sandbox/menu" 2>&1
[ "$ACME_DNS_PROVIDER" = cloudflare ]
[ "$ACME_DNS_CREDENTIALS" = "$sandbox/cloudflare.env" ]
grep -qx 'CF_Token=fixture-token' "$ACME_DNS_CREDENTIALS"
grep -qx 'CF_Zone_ID=0123456789abcdef0123456789abcdef' "$ACME_DNS_CREDENTIALS"
# Windows Git Bash does not expose POSIX permissions; Linux CI checks the real mode.
if [ "$(uname -s)" = Linux ]; then [ "$(command stat -c %a "$ACME_DNS_CREDENTIALS")" = 600 ]; fi
! grep -q fixture-token "$sandbox/menu"
before=$(wc -l < "$CALLS")
cp "$ACME_DNS_CREDENTIALS" "$sandbox/credentials-before"
if configure_dns01_command <<< $'replacement-token\ninvalid-zone\ny' > "$sandbox/menu" 2>&1; then echo 'FAIL: accepted invalid interactive credentials'; exit 1; fi
cmp "$sandbox/credentials-before" "$ACME_DNS_CREDENTIALS"
configure_dns01_command <<< $'replacement-token\n0123456789abcdef0123456789abcdef\nn' > "$sandbox/menu" 2>&1
cmp "$sandbox/credentials-before" "$ACME_DNS_CREDENTIALS"
configure_dns01_command <<< q > "$sandbox/menu" 2>&1
[ "$(wc -l < "$CALLS")" = "$before" ]
configure_dns01_command <<< $'\ny' > "$sandbox/menu" 2>&1
echo 'PASS: interactive DNS setup creates private credentials, preserves them on invalid input/cancellation, and supports reuse'

eval "$(awk '/^main_menu\(\) \{/ { inside=1 } inside { print } inside && /^}$/ { exit }' "$ROOT/selfsteal.sh")"
report_nginx_version() { :; }
check_for_updates_silent() { :; }
print_menu_ssl_line() { return 0; }
docker() { [ "$*" != 'compose ps --format {{.State}}' ] || echo running; }
SCRIPT_VERSION=test WEB_SERVER_EXPLICIT=false BLUE='' RED=''
(main_menu <<< 0) > "$sandbox/menu" 2>&1
grep -q '15).*Cloudflare DNS-01' "$sandbox/menu"
grep -q 'DNS-01:.*Cloudflare' "$sandbox/menu"
WEB_SERVER=caddy
(main_menu <<< 0) > "$sandbox/menu" 2>&1
! grep -q '15).*Cloudflare DNS-01' "$sandbox/menu"
echo 'PASS: the Nginx menu exposes DNS-01 configuration and active status'
