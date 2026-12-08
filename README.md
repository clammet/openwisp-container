# openwisp-container

Linux ARM64 images built from the [latest stable docker-openwisp release](https://github.com/openwisp/docker-openwisp/releases/latest) for Home Stack.

| Role | Image |
| --- | --- |
| Nginx | `ghcr.io/clammet/openwisp-container/nginx:latest` |
| Dashboard and Celery | `ghcr.io/clammet/openwisp-container/dashboard:latest` |
| API | `ghcr.io/clammet/openwisp-container/api:latest` |
| WebSocket | `ghcr.io/clammet/openwisp-container/websocket:latest` |

Use the same version tag for all four images to pin a deployment. The dashboard image also runs the Celery worker and scheduler with `MODULE_NAME=celery` and `MODULE_NAME=celerybeat`.

Set `HOME_STACK_OPENWISP_ADMIN_PASSWORD` on the dashboard for first boot and `HOME_STACK_OPENWISP_COOKIE_DOMAIN` on the Django services to the cookie domain shared by the dashboard and API. Mount a writable volume at `/opt/openwisp/schedule` for Celery Beat. OpenWISP also needs PostgreSQL with PostGIS and Redis. See the [upstream deployment docs](https://openwisp.io/docs/stable/docker/) for the remaining service settings.

## Automatic builds

The [GitHub Actions workflow](.github/workflows/build.yml) checks upstream hourly and builds new releases on a native ARM64 runner. It resolves the stable release to a Git commit, applies the Home Stack image patches, and runs a disposable stack to check HTTPS login, the API, WebSocket routing, Celery Beat, and graceful shutdown. After the checks pass, it publishes both the upstream version and `latest` for every image. The run summary records the matching registry digests.

Pushes to the build files on `main` also rebuild the images. Run **Build OpenWISP images** from the Actions tab to check on demand or force a rebuild.
