"""Curated, committed demo imagery for the storefront seed commands.

The Unsplash source photos are downloaded and converted to WebP only by the
explicit ``fetch_demo_images`` developer command. Normal seed commands never
access the network: they point ImageFields at the committed files below
``backend/media/demo/seed/``. Those files ship in the Docker image, so database
rows keep working across ephemeral deployments.

With filesystem storage, rows reference the committed files directly without
making duplicate uploads. With object storage, the same committed bytes are
uploaded through the normal ImageField pipeline. Serializers therefore return
ordinary absolute storage URLs for admin, customer-web and Flutter.
"""

from __future__ import annotations

import hashlib
import logging
from pathlib import Path

from django.conf import settings
from django.core.files.storage import FileSystemStorage
from django.core.files.uploadedfile import SimpleUploadedFile
from django.utils.text import slugify

logger = logging.getLogger(__name__)

DEMO_MEDIA_PREFIX = "demo/seed"


def _photo(photo_id: str, *, width: int, height: int, quality: int = 80) -> str:
    """Build a deterministic, pre-cropped Unsplash URL."""
    return (
        f"https://images.unsplash.com/{photo_id}"
        f"?auto=format&fit=crop&w={width}&h={height}&q={quality}&fm=jpg"
    )


# Square catalog tiles, keyed by category slug. Slugs match both the platform
# demo categories and the Shop Stock Checklist seed.
CATEGORY_IMAGE_URLS: dict[str, str] = {
    "fancy-items": _photo("photo-1515562141207-7a88fb7ce338", width=800, height=800),
    "footwear": _photo("photo-1600185365483-26d7a4cc7519", width=800, height=800),
    "kitchen-tools": _photo("photo-1556909114-f6e7ad7d3136", width=800, height=800),
    "daily-usage-things": _photo(
        "photo-1584622650111-993a426fbf0a", width=800, height=800
    ),
    "glass-items": _photo("photo-1544145945-f90425340c7e", width=800, height=800),
    "gift-items": _photo("photo-1549465220-1a8b9238cd48", width=800, height=800),
    "wall-frames": _photo("photo-1513519245088-0e12902e5a38", width=800, height=800),
    "grocery": _photo("photo-1542838132-92c53300491e", width=800, height=800),
    "kitchen-items-ss-aluminium-clay": _photo(
        "photo-1556911220-bff31c812dba", width=800, height=800
    ),
    "skin-care": _photo("photo-1602143407151-7111542de6e8", width=800, height=800),
    # The demo PC row slug is simply "category"; keep the more descriptive
    # alias too so custom stores in either shape get the same art.
    "category": _photo("photo-1496181133206-80ce9b88a853", width=800, height=800),
    "pc-category": _photo("photo-1496181133206-80ce9b88a853", width=800, height=800),
}

# Square catalog photos for products that arrive without gallery uploads.
# A few pre-cropped options per category keep large seeded catalogs from
# looking identical; selection is deterministic (see product_image_url).
PRODUCT_IMAGE_URLS: dict[str, list[str]] = {
    "fancy-items": [
        _photo("photo-1515562141207-7a88fb7ce338", width=800, height=800),
        _photo("photo-1511707171634-5f897ff02aa9", width=800, height=800),
        _photo("photo-1523275335684-37898b6baf30", width=800, height=800),
        _photo("photo-1546868871-7041f2a55e12", width=800, height=800),
    ],
    "footwear": [
        _photo("photo-1600185365483-26d7a4cc7519", width=800, height=800),
        _photo("photo-1549298916-b41d501d3772", width=800, height=800),
        _photo("photo-1560769629-975ec94e6a86", width=800, height=800),
    ],
    "kitchen-tools": [
        _photo("photo-1556909114-f6e7ad7d3136", width=800, height=800),
        _photo("photo-1556911220-bff31c812dba", width=800, height=800),
        _photo("photo-1584622650111-993a426fbf0a", width=800, height=800),
    ],
    "daily-usage-things": [
        _photo("photo-1584622650111-993a426fbf0a", width=800, height=800),
        _photo("photo-1594035910387-fea47794261f", width=800, height=800),
        _photo("photo-1583947215259-38e31be8751f", width=800, height=800),
    ],
    "glass-items": [
        _photo("photo-1544145945-f90425340c7e", width=800, height=800),
        _photo("photo-1608571423902-eed4a5ad8108", width=800, height=800),
    ],
    "gift-items": [
        _photo("photo-1549465220-1a8b9238cd48", width=800, height=800),
        _photo("photo-1553062407-98eeb64c6a62", width=800, height=800),
        _photo("photo-1590874103328-eac38a683ce7", width=800, height=800),
    ],
    "wall-frames": [
        _photo("photo-1513519245088-0e12902e5a38", width=800, height=800),
        _photo("photo-1494438639946-1ebd1d20bf85", width=800, height=800),
        _photo("photo-1586023492125-27b2c045efd7", width=800, height=800),
    ],
    "grocery": [
        _photo("photo-1542838132-92c53300491e", width=800, height=800),
        _photo("photo-1604908176997-125f25cc6f3d", width=800, height=800),
        _photo("photo-1540189549336-e6e99c3679fe", width=800, height=800),
    ],
    "kitchen-items-ss-aluminium-clay": [
        _photo("photo-1556911220-bff31c812dba", width=800, height=800),
        _photo("photo-1556909114-f6e7ad7d3136", width=800, height=800),
    ],
    "skin-care": [
        _photo("photo-1602143407151-7111542de6e8", width=800, height=800),
        _photo("photo-1526947425960-945c6e72858f", width=800, height=800),
        _photo("photo-1556228720-195a672e8a03", width=800, height=800),
    ],
    "category": [
        _photo("photo-1496181133206-80ce9b88a853", width=800, height=800),
    ],
    "pc-category": [
        _photo("photo-1496181133206-80ce9b88a853", width=800, height=800),
    ],
}


def product_image_url(category_slug: str | None, product_slug: str) -> str | None:
    """Pick a stable starter photo for a product from its category pool.

    Child category slugs are prefixed with their parent slug, so an unmapped
    child falls back to the parent's curated pool rather than losing imagery.
    """
    slug = category_slug or ""
    if slug not in PRODUCT_IMAGE_URLS and slug not in CATEGORY_IMAGE_URLS:
        slug = next(
            (parent for parent in PRODUCT_IMAGE_URLS if slug.startswith(f"{parent}-")),
            slug,
        )
    urls = PRODUCT_IMAGE_URLS.get(slug)
    if not urls:
        return CATEGORY_IMAGE_URLS.get(slug)
    digest = hashlib.sha1(product_slug.encode("utf-8")).hexdigest()
    return urls[int(digest[:8], 16) % len(urls)]


# Wide art for HERO/BANNER carousel slides.
HERO_IMAGE_URLS: list[str] = [
    _photo("photo-1441986300917-64674bd600d8", width=1600, height=900),
    _photo("photo-1542838132-92c53300491e", width=1600, height=900),
    _photo("photo-1556909114-f6e7ad7d3136", width=1600, height=900),
    _photo("photo-1483985988355-763728e1935b", width=1600, height=900),
]


def all_seed_image_urls() -> list[str]:
    """Every curated source URL, in stable order for the asset fetch command."""
    urls = set(CATEGORY_IMAGE_URLS.values()) | set(HERO_IMAGE_URLS)
    for pool in PRODUCT_IMAGE_URLS.values():
        urls.update(pool)
    return sorted(urls)


def seed_image_name(url: str) -> str:
    """Map a curated source URL to its deterministic committed WebP path."""
    digest = hashlib.sha1(url.encode("utf-8")).hexdigest()[:16]
    return f"{DEMO_MEDIA_PREFIX}/{digest}.webp"


def _committed_image_path(url: str) -> Path:
    return Path(settings.BASE_DIR) / "media" / seed_image_name(url)


def _references_committed_media(storage) -> bool:
    """True when direct DB references resolve to the Dockerized demo files."""
    if not isinstance(storage, FileSystemStorage):
        return False
    try:
        media_root = Path(settings.BASE_DIR) / "media"
        return Path(storage.location).resolve() == media_root.resolve()
    except (OSError, TypeError, ValueError):
        return False


def _clear(instance, field_name: str) -> None:
    """Remove a dangling storage reference so clients render a fallback."""
    field = getattr(instance, field_name)
    try:
        field.delete(save=False)
    except Exception:
        # The storage may already be missing the file; clearing the DB
        # reference is still the right outcome.
        logger.debug("Could not delete stale seed image", exc_info=True)
    setattr(instance, field_name, None)
    instance.save(update_fields=[field_name])


def ensure_image(
    instance,
    field_name: str,
    url: str | None,
    *,
    force: bool = False,
    prefix: str = "seed",
) -> str:
    """Ensure ``instance.<field_name>`` points at a committed seed image.

    Returns one of ``kept`` (existing file is present), ``seeded`` (committed
    asset referenced or uploaded), ``cleared`` (dangling reference removed),
    ``failed`` (asset absent and there was nothing to keep) or ``skipped``
    (no URL configured). This function never downloads from the network.
    """
    field = getattr(instance, field_name)
    current_name = field.name if field else None
    exists: bool | None = None
    if current_name:
        try:
            exists = field.storage.exists(current_name)
        except Exception:
            logger.warning(
                "Could not check seed image storage for %s", current_name,
                exc_info=True,
            )
            exists = None

    if current_name and exists and not force:
        return "kept"

    if not url:
        if current_name and exists is False:
            _clear(instance, field_name)
            return "cleared"
        return "skipped"

    source_path = _committed_image_path(url)
    if not source_path.is_file():
        logger.warning("Committed seed image is missing: %s", source_path)
        if current_name and exists is False:
            _clear(instance, field_name)
            return "cleared"
        return "failed"

    seed_name = seed_image_name(url)
    if current_name and current_name != seed_name:
        # Demo files can be shared by many rows and must never be deleted.
        if not current_name.startswith(f"{DEMO_MEDIA_PREFIX}/"):
            try:
                field.delete(save=False)
            except Exception:
                logger.debug("Could not remove old seed image", exc_info=True)

    if _references_committed_media(field.storage):
        # Name-only assignment leaves the pre_save compression signal untouched
        # and avoids copying a file that is already inside MEDIA_ROOT.
        setattr(instance, field_name, seed_name)
    else:
        # Object storage and isolated test MEDIA_ROOTs need their own copy.
        filename = f"{slugify(prefix) or 'seed'}-{seed_name.rsplit('/', 1)[-1]}"
        upload = SimpleUploadedFile(
            filename, source_path.read_bytes(), content_type="image/webp"
        )
        setattr(instance, field_name, upload)

    instance.save(update_fields=[field_name])
    return "seeded"
