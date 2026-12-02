"""Attach curated starter photos to products that have no gallery image.

Usage (from backend/):

    python manage.py seed_product_images [--dry-run] [--limit 20]
        [--category grocery]

Idempotent: products with an existing image are never overwritten. Downloads
go through the normal ImageField pipeline (WebP compression, absolute URLs),
so customer-web and Flutter pick them up from the regular API payloads.
"""

from django.core.management.base import BaseCommand

from products.image_seed import ensure_product_images, format_image_stats
from products.models import Product


class Command(BaseCommand):
    help = "Seed missing product images from curated category art (idempotent)."

    def add_arguments(self, parser):
        parser.add_argument(
            "--dry-run",
            action="store_true",
            help="Report how many products would be seeded without writing.",
        )
        parser.add_argument(
            "--limit",
            type=int,
            default=0,
            help="Only process the first N products (0 = all).",
        )
        parser.add_argument(
            "--category",
            default="",
            help="Only process products in this category slug.",
        )

    def handle(self, *args, **options):
        products = (
            Product.objects.filter(is_active=True, images__isnull=True)
            .select_related("category")
            .prefetch_related("images")
            .distinct()
            .order_by("category__sort_order", "category_id", "name")
        )
        category = options["category"].strip()
        if category:
            products = products.filter(category__slug=category)
        limit = options["limit"]
        if limit and limit > 0:
            products = products[:limit]

        stats = ensure_product_images(products, dry_run=options["dry_run"])
        self.stdout.write(
            self.style.SUCCESS("Product imagery: " + format_image_stats(stats) + ".")
        )
        if options["dry_run"]:
            self.stdout.write(self.style.WARNING("DRY RUN — nothing written."))
