"""Apply the image changes from Home Stack's bundle_openwisp_source."""

import re
import shutil
import sys
from pathlib import Path


def replace_once(path, old, new):
    content = path.read_text()
    if content.count(old) != 1:
        raise ValueError(f"Unexpected upstream source in {path}: expected one {old!r}")
    path.write_text(content.replace(old, new))


def prepare(source, base):
    images = source / "images"
    for relative, old, new in (
        (
            "openwisp_dashboard/load_init_data.py",
            '"admin", "admin@example.com", "admin"',
            '"admin", "admin@example.com", os.environ["HOME_STACK_OPENWISP_ADMIN_PASSWORD"]',
        ),
        (
            "common/openwisp/settings.py",
            'ROOT_DOMAIN = "." + tldextract.extract(os.environ["DASHBOARD_DOMAIN"]).registered_domain',
            'ROOT_DOMAIN = os.environ["HOME_STACK_OPENWISP_COOKIE_DOMAIN"]',
        ),
        (
            "common/init_command.sh",
            "exec celery -A openwisp beat -l ${DJANGO_LOG_LEVEL}",
            "exec celery -A openwisp beat -l ${DJANGO_LOG_LEVEL}"
            " --schedule /opt/openwisp/schedule/celerybeat-schedule",
        ),
        ("common/utils.sh", "\n\tuwsgi --ini uwsgi.ini\n", "\n\texec uwsgi --ini uwsgi.ini\n"),
        ("common/utils.sh", "\n\tnginx -g 'daemon off;'\n", "\n\texec nginx -g 'daemon off;'\n"),
        ("common/uwsgi.conf.ini", "master=True\n", "master=True\ndie-on-term=True\n"),
    ):
        replace_once(images / relative, old, new)

    shutil.copyfile(source / "LICENSE", images / "LICENSE")
    for role, parent in (("base", "python"), ("nginx", "nginx")):
        dockerfile = images / f"openwisp_{role}" / "Dockerfile"
        content, replacements = re.subn(
            rf"^FROM {parent}:", f"FROM docker.io/library/{parent}:", dockerfile.read_text(),
            flags=re.MULTILINE,
        )
        if not replacements:
            raise ValueError(f"Unexpected upstream base image in {dockerfile}")
        dockerfile.write_text(
            content.rstrip() + "\n\nCOPY LICENSE /usr/share/licenses/docker-openwisp/LICENSE\n"
        )

    for role in ("dashboard", "api", "websocket"):
        replace_once(
            images / f"openwisp_{role}" / "Dockerfile",
            'FROM openwisp/openwisp-base:${OPENWISP_VERSION}',
            f"FROM {base}",
        )


if __name__ == "__main__":
    source_dir, base_image = sys.argv[1:]
    prepare(Path(source_dir), base_image)
