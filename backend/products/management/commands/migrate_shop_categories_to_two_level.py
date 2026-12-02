"""Migrate the seeded flat catalog to the two-level shop taxonomy.

The command is a one-off migration, not a Django schema migration. It reads the
same checklist/child mapping as ``seed_shop_catalog`` and moves each named
product from its parent category into the correct child category.

    python manage.py migrate_shop_categories_to_two_level --dry-run
    python manage.py migrate_shop_categories_to_two_level --apply
    python manage.py migrate_shop_categories_to_two_level --verify
    python manage.py migrate_shop_categories_to_two_level \
        --rollback --snapshot path/to/snapshot.json

Apply writes a JSON snapshot before moving products; rollback uses that
snapshot. Cached category/product payloads are invalidated after commit.
"""

import json
from pathlib import Path

from django.core.management.base import BaseCommand, CommandError
from django.db import transaction
from django.utils import timezone

from categories.models import Category
from common.cache import invalidate
from products.models import Product

BASE_PATH = Path(__file__).parent
CHECKLIST_PATH = BASE_PATH / "shop_stock_checklist.json"
CHILD_CATEGORIES_PATH = BASE_PATH / "shop_stock_child_categories.json"
DEFAULT_SNAPSHOT_PATH = BASE_PATH / "shop_categories_snapshot.json"
CACHE_NAMESPACES = ("categories", "products", "search", "storefront")


class Command(BaseCommand):
    help = "Move seeded products into 36 child categories with snapshot/rollback."

    def add_arguments(self, parser):
        mode = parser.add_mutually_exclusive_group()
        mode.add_argument("--dry-run", action="store_true",
                          help="Report changes without writing (default).")
        mode.add_argument("--apply", action="store_true",
                          help="Create children and reassign products.")
        mode.add_argument("--verify", action="store_true",
                          help="Check the current database against the mapping.")
        mode.add_argument("--rollback", action="store_true",
                          help="Restore product categories from a snapshot.")
        parser.add_argument("--snapshot", default=str(DEFAULT_SNAPSHOT_PATH),
                            help="Snapshot path used by --apply/--rollback.")
        parser.add_argument("--overwrite-snapshot", action="store_true",
                            help="Allow --apply to replace an existing snapshot.")

    def handle(self, *args, **options):
        checklist = json.loads(CHECKLIST_PATH.read_text(encoding="utf-8"))
        child_map = json.loads(CHILD_CATEGORIES_PATH.read_text(encoding="utf-8"))
        self._validate_mapping(checklist, child_map)

        if options["rollback"]:
            return self._rollback(Path(options["snapshot"]))
        if options["verify"]:
            return self._verify(checklist, child_map)

        plan = self._build_plan(checklist, child_map)
        if options["apply"]:
            return self._apply(plan, Path(options["snapshot"]),
                               options["overwrite_snapshot"])
        return self._dry_run(plan)

    # -- planning ----------------------------------------------------------

    def _validate_mapping(self, checklist, child_map):
        expected_snos = {
            item["sno"] for block in checklist for item in block["items"]
        }
        actual = []
        for block in child_map:
            parent = next(
                (p for p in checklist if p["category"] == block["parent"]), None
            )
            if parent is None:
                raise CommandError(f"Unknown parent {block['parent']!r} in child map.")
            snos = [sno for child in block["children"] for sno in child["snos"]]
            if len(snos) != len(parent["items"]) or set(snos) != {
                item["sno"] for item in parent["items"]
            }:
                raise CommandError(f"SNo coverage mismatch for {block['parent']!r}.")
            actual.extend(snos)
        if len(actual) != len(expected_snos) or set(actual) != expected_snos:
            raise CommandError("Child map does not cover the checklist exactly.")

    def _build_plan(self, checklist, child_map):
        child_by_sno = {
            sno: (block["parent"], child["name"])
            for block in child_map
            for child in block["children"]
            for sno in child["snos"]
        }
        children_by_parent = {
            block["parent"]: block["children"] for block in child_map
        }
        plan = []
        missing = []
        for block in checklist:
            parent_slug = self._slug(block["category"])
            parent = Category.objects.filter(slug=parent_slug).first()
            if parent is None:
                raise CommandError(
                    f"Parent category {parent_slug!r} is missing; seed it first."
                )

            child_positions = {
                child["name"]: position
                for position, child in enumerate(children_by_parent[block["category"]])
            }
            for entry in block["items"]:
                parent_name, child_name = child_by_sno[entry["sno"]]
                if parent_name != block["category"]:
                    raise CommandError(
                        f"SNo {entry['sno']} maps to {parent_name!r}."
                    )
                child_slug = f"{parent_slug}-{self._slug(child_name)}"
                child = Category.objects.filter(slug=child_slug).first()
                product = self._find_product(entry["name"], parent, child)
                if product is None:
                    missing.append(
                        f"SNo {entry['sno']}: {entry['name']!r} not found under "
                        f"{block['category']!r}"
                    )
                    continue
                plan.append({
                    "parent": parent,
                    "child_slug": child_slug,
                    "child_name": child_name,
                    "child_sort_order": child_positions[child_name],
                    "product": product,
                    "old_category_id": product.category_id,
                    "sno": entry["sno"],
                })
        if missing:
            raise CommandError("Missing products:\n" + "\n".join(missing))
        return plan

    def _find_product(self, name, parent, child):
        candidates = Product.objects.filter(name__iexact=name)
        tree_ids = [parent.id, *parent.children.values_list("id", flat=True)]
        in_tree = candidates.filter(category_id__in=tree_ids).order_by("id")
        if in_tree.exists():
            return in_tree.first()
        if child is not None:
            in_child = candidates.filter(category=child).order_by("id")
            if in_child.exists():
                return in_child.first()
        if candidates.count() == 1:
            return candidates.first()
        return None

    # -- modes -------------------------------------------------------------

    def _dry_run(self, plan):
        child_slugs = {step["child_slug"] for step in plan}
        to_create = sum(
            1 for slug in child_slugs if not Category.objects.filter(slug=slug).exists()
        )
        to_move = sum(
            1 for step in plan
            if not Category.objects.filter(slug=step["child_slug"]).exists()
            or step["product"].category_id
            != Category.objects.get(slug=step["child_slug"]).id
        )
        self.stdout.write(self.style.WARNING(
            f"DRY RUN — {to_create} child categories to create, "
            f"{to_move} of {len(plan)} products to move; nothing written."
        ))

    def _apply(self, plan, snapshot_path, overwrite_snapshot):
        if snapshot_path.exists() and not overwrite_snapshot:
            raise CommandError(
                f"Snapshot {snapshot_path} already exists. Use "
                "--overwrite-snapshot only when the old rollback point is not needed."
            )

        created_ids = []
        moved = 0
        with transaction.atomic():
            child_by_slug = {}
            for step in plan:
                slug = step["child_slug"]
                if slug in child_by_slug:
                    continue
                child = Category.objects.filter(slug=slug).first()
                if child is None:
                    child = Category.objects.create(
                        name=step["child_name"],
                        slug=slug,
                        parent=step["parent"],
                        sort_order=step["child_sort_order"],
                        is_active=True,
                    )
                    created_ids.append(child.id)
                child_by_slug[slug] = child

            parents = {step["parent"].id: step["parent"] for step in plan}
            snapshot = {
                "version": 1,
                "parents": [
                    {
                        "slug": parent.slug,
                        "parent_id": parent.parent_id,
                        "is_active": parent.is_active,
                        "sort_order": parent.sort_order,
                    }
                    for parent in parents.values()
                ],
                "created_category_ids": created_ids,
                "products": [
                    {"id": step["product"].id, "category_id": step["old_category_id"]}
                    for step in plan
                ],
            }
            self._write_snapshot(snapshot_path, snapshot)

            for step in plan:
                child = child_by_slug[step["child_slug"]]
                if step["product"].category_id != child.id:
                    Product.objects.filter(pk=step["product"].pk).update(
                        category=child, updated_at=timezone.now()
                    )
                    moved += 1

            # Product.objects.update() bypasses model signals, so clear the
            # cached read payloads explicitly once the transaction commits.
            transaction.on_commit(lambda: invalidate(CACHE_NAMESPACES))

        self.stdout.write(self.style.SUCCESS(
            f"Applied: {len(created_ids)} child categories created, "
            f"{moved} products moved. Snapshot: {snapshot_path}"
        ))

    def _verify(self, checklist, child_map):
        errors = []
        for block in child_map:
            parent_slug = self._slug(block["parent"])
            parent = Category.objects.filter(slug=parent_slug).first()
            if parent is None:
                errors.append(f"Missing parent {parent_slug!r}")
                continue
            if parent.products.exists():
                errors.append(f"{parent_slug!r} still has direct products")
            for child_map_entry in block["children"]:
                child_slug = f"{parent_slug}-{self._slug(child_map_entry['name'])}"
                child = Category.objects.filter(slug=child_slug).first()
                if child is None:
                    errors.append(f"Missing child {child_slug!r}")
                elif child.parent_id != parent.id:
                    errors.append(f"{child_slug!r} has the wrong parent")

        plan = self._build_plan(checklist, child_map)
        for step in plan:
            child = Category.objects.filter(slug=step["child_slug"]).first()
            if child is None or step["product"].category_id != child.id:
                errors.append(
                    f"SNo {step['sno']} is not in {step['child_slug']!r}"
                )
        if errors:
            raise CommandError("Verification failed:\n" + "\n".join(errors))
        self.stdout.write(self.style.SUCCESS(
            f"Verified: {len(child_map)} parents, "
            f"{sum(len(b['children']) for b in child_map)} children, "
            f"{len(plan)} products."
        ))

    def _rollback(self, snapshot_path):
        snapshot = json.loads(snapshot_path.read_text(encoding="utf-8"))
        if snapshot.get("version") != 1:
            raise CommandError(f"Unsupported snapshot version in {snapshot_path}.")

        restored = 0
        with transaction.atomic():
            for entry in snapshot["products"]:
                if not Category.objects.filter(pk=entry["category_id"]).exists():
                    raise CommandError(
                        f"Original category {entry['category_id']} no longer exists."
                    )
                Product.objects.filter(pk=entry["id"]).update(
                    category_id=entry["category_id"], updated_at=timezone.now()
                )
                restored += 1

            for entry in snapshot["parents"]:
                Category.objects.filter(slug=entry["slug"]).update(
                    parent_id=entry["parent_id"],
                    is_active=entry["is_active"],
                    sort_order=entry["sort_order"],
                )

            removed = 0
            for category_id in reversed(snapshot["created_category_ids"]):
                child = Category.objects.filter(pk=category_id).first()
                if child is None:
                    continue
                if child.products.exists():
                    raise CommandError(
                        f"Cannot delete {child.slug!r}: it still has products."
                    )
                child.delete()
                removed += 1

            transaction.on_commit(lambda: invalidate(CACHE_NAMESPACES))

        self.stdout.write(self.style.SUCCESS(
            f"Rolled back {restored} product assignments and removed "
            f"{removed} child categories."
        ))

    # -- helpers -----------------------------------------------------------

    def _write_snapshot(self, path, snapshot):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(snapshot, indent=2) + "\n", encoding="utf-8")

    @staticmethod
    def _slug(value):
        from django.utils.text import slugify
        return slugify(value) or value.lower().replace(" ", "-")
