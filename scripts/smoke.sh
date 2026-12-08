#!/usr/bin/env bash
set -euo pipefail

for role in nginx dashboard api websocket; do
    ref="${IMAGE:?}/$role:${VERSION:?}"
    metadata=$(docker image inspect "$ref" \
        --format '{{.Os}}/{{.Architecture}} {{index .Config.Labels "org.opencontainers.image.version"}}')
    [[ "$metadata" == "linux/arm64 $VERSION" ]] || {
        printf 'Unexpected platform or version on %s: %s\n' "$ref" "$metadata" >&2
        exit 1
    }
done

SMOKE_DB_PASSWORD=$(openssl rand -hex 24)
DJANGO_SECRET_KEY=$(openssl rand -hex 32)
HOME_STACK_OPENWISP_ADMIN_PASSWORD=$(openssl rand -hex 24)
export SMOKE_DB_PASSWORD DJANGO_SECRET_KEY HOME_STACK_OPENWISP_ADMIN_PASSWORD
work=$(mktemp -d)
compose=(docker compose --file scripts/smoke.compose.yml --project-name "openwisp-smoke-$$")
cleanup() {
    if [[ $? != 0 ]]; then
        "${compose[@]}" logs >&2 || true
    fi
    "${compose[@]}" down --volumes --timeout 10
    rm -rf "$work"
}
trap cleanup EXIT

"${compose[@]}" up --detach
address=$("${compose[@]}" port nginx 443)
dashboard=dashboard.smoke.test
api=api.smoke.test
request=(curl --insecure --silent --show-error --noproxy '*' --max-time 5
    --connect-to "$dashboard:443:$address" --connect-to "$api:443:$address"
    --output "$work/response" --write-out '%{http_code}')

await_status() {
    local expected=$1 actual
    shift
    for _ in {1..45}; do
        actual=$("${request[@]}" "$@" 2>/dev/null) || true
        if [[ "$actual" =~ ^($expected)$ ]]; then
            return
        fi
        sleep 2
    done
    printf 'Expected HTTP %s, got %s from %s\n' "$expected" "$actual" "${!#}" >&2
    return 1
}

login="https://$dashboard/admin/login/"
await_status 200 --cookie-jar "$work/cookies" "$login"
csrf=$(awk '$1 == ".smoke.test" && $6 == "csrftoken" { print $7 }' "$work/cookies")
[[ -n "$csrf" ]]
[[ $("${request[@]}" --cookie "$work/cookies" --cookie-jar "$work/cookies" \
    --referer "$login" --data-urlencode "csrfmiddlewaretoken=$csrf" \
    --data-urlencode "username=admin" --data-urlencode "password=$HOME_STACK_OPENWISP_ADMIN_PASSWORD" \
    "$login") == 302 ]]
[[ $("${request[@]}" --cookie "$work/cookies" "https://$dashboard/admin/") == 200 ]]
printf 'Dashboard login and cookie domain verified\n'

await_status '401|403' --header 'Accept: application/json' "https://$api/api/v1/users/user/"
jq -e '.detail | type == "string"' "$work/response" >/dev/null
printf 'API route verified\n'

# Daphne must answer the upgrade with an origin rejection through Nginx.
await_status 403 --http1.1 --header 'Connection: Upgrade' --header 'Upgrade: websocket' \
    --header 'Sec-WebSocket-Version: 13' --header 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' \
    --header 'Origin: https://untrusted.example' "https://$dashboard/ws/smoke/"
printf 'WebSocket upgrade routing and origin validation verified\n'

for _ in {1..30}; do
    if "${compose[@]}" exec -T celerybeat test -s /opt/openwisp/schedule/celerybeat-schedule; then
        break
    fi
    sleep 1
done
"${compose[@]}" exec -T celerybeat test -s /opt/openwisp/schedule/celerybeat-schedule
printf 'Celery Beat schedule verified\n'

"${compose[@]}" stop --timeout 10 nginx api dashboard
for role in nginx api dashboard; do
    container=$("${compose[@]}" ps --all --quiet "$role")
    [[ $(docker inspect --format '{{.State.ExitCode}}' "$container") == 0 ]]
done
printf 'Nginx and uWSGI stopped cleanly\n'
