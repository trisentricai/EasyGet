"""Shared product-gallery seeding used by the catalog and storefront commands."""

from collections import Counter

from common.seed_images import ensure_image, product_image_url

from .models import ProductImage

STAT_ORDER = ("seeded", "would-seed", "kept", "cleared", "failed", "skipped")


def ensure_product_images(products, *, dry_run: bool = False) -> Counter[str]:
    """Fill missing product galleries with a curated category photo.

    Products that already have an image are left untouched so merchant
    uploads are never replaced. Returns outcome counts for command output.
    """
    stats: Counter[str] = Counter()
    for product in products:
        if list(product.images.all()):
            stats["kept"] += 1
            continue

        slug = product.category.slug if product.category_id else None
        url = product_image_url(slug, product.slug)
        if not url:
            stats["skipped"] += 1
            continue

        if dry_run:
            stats["would-seed"] += 1
            continue

        image = ProductImage.objects.create(
            product=product,
            is_primary=True,
            sort_order=0,
            caption="Starter image",
        )
        result = ensure_image(
            image, "image", url, prefix=f"product-{product.slug}"
        )
        if result == "seeded":
            stats["seeded"] += 1
        else:
            # Never leave an empty gallery row behind on a failed download.
            image.delete()
            stats[result] += 1
    return stats


def format_image_stats(stats: Counter[str]) -> str:
    """Render counts in a stable order for management-command output."""
    parts = [f"{count} {key}" for key in STAT_ORDER if (count := stats.get(key))]
    return ", ".join(parts) if parts else "none"
