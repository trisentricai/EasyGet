"""Tests for the one-off two-level category migration command.

The real checklist has 200 SKUs; these tests point the command at a tiny
temporary mapping so dry-run/apply/verify/rollback can run against a handful
of rows without seeding the whole shop.
"""

import io
import json
import tempfile
from pathlib import Path
from unittest import mock

from django.core.management import call_command
from django.core.management.base import CommandError
from django.test import TestCase

from categories.models import Category
from products.management.commands import (
    migrate_shop_categories_to_two_level as migrate_mod,
)
from products.models import Product

CHECKLIST = [
    {
        "category": "Fancy Items",
        "sort_order": 0,
        "items": [
            {"sno": 1, "name": "Earrings"},
            {"sno": 2, "name": "Necklace"},
        ],
    },
    {
        "category": "Footwear",
        "sort_order": 1,
        "items": [{"sno": 3, "name": "Sandals"}],
    },
]

CHILD_MAP = [
    {"parent": "Fancy Items", "children": [{"name": "Jewellery", "snos": [1, 2]}]},
    {"parent": "Footwear", "children": [{"name": "Everyday", "snos": [3]}]},
]


class MigrationCommandTests(TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        root = Path(self.tmp.name)
        self.checklist_path = root / "checklist.json"
        self.child_map_path = root / "children.json"
        self.checklist_path.write_text(json.dumps(CHECKLIST), encoding="utf-8")
        self.child_map_path.write_text(json.dumps(CHILD_MAP), encoding="utf-8")
        self.snapshot_path = root / "snapshot.json"

        patcher_a = mock.patch.object(
            migrate_mod, "CHECKLIST_PATH", self.checklist_path
        )
        patcher_b = mock.patch.object(
            migrate_mod, "CHILD_CATEGORIES_PATH", self.child_map_path
        )
        patcher_a.start()
        patcher_b.start()
        self.addCleanup(patcher_a.stop)
        self.addCleanup(patcher_b.stop)

        self.fancy = Category.objects.create(
            name="Fancy Items", is_active=True, sort_order=0
        )
        self.footwear = Category.objects.create(
            name="Footwear", is_active=True, sort_order=1
        )
        self.earrings = self._product("Earrings", self.fancy)
        self.necklace = self._product("Necklace", self.fancy)
        self.sandals = self._product("Sandals", self.footwear)

    @staticmethod
    def _product(name, category):
        return Product.objects.create(name=name, category=category, is_active=True)

    def _run(self, *args):
        out = io.StringIO()
        call_command(
            "migrate_shop_categories_to_two_level",
            *args,
            stdout=out,
            stderr=io.StringIO(),
        )
        return out.getvalue()

    def test_dry_run_reports_without_writing(self):
        output = self._run("--dry-run")
        self.assertIn("DRY RUN", output)
        self.assertFalse(Category.objects.filter(slug="fancy-items-jewellery").exists())
        for product in (self.earrings, self.necklace, self.sandals):
            product.refresh_from_db()
        self.assertEqual(self.earrings.category_id, self.fancy.id)
        self.assertEqual(self.sandals.category_id, self.footwear.id)
        self.assertFalse(self.snapshot_path.exists())

    def test_apply_creates_children_and_moves_products(self):
        self._run("--apply", "--snapshot", str(self.snapshot_path))

        jewellery = Category.objects.get(slug="fancy-items-jewellery")
        self.assertEqual(jewellery.parent_id, self.fancy.id)
        self.assertEqual(jewellery.name, "Jewellery")
        everyday = Category.objects.get(slug="footwear-everyday")
        self.assertEqual(everyday.parent_id, self.footwear.id)

        for product in (self.earrings, self.necklace):
            product.refresh_from_db()
            self.assertEqual(product.category_id, jewellery.id)
        self.sandals.refresh_from_db()
        self.assertEqual(self.sandals.category_id, everyday.id)

        snapshot = json.loads(self.snapshot_path.read_text(encoding="utf-8"))
        self.assertEqual(snapshot["version"], 1)
        self.assertEqual(len(snapshot["products"]), 3)
        self.assertEqual(len(snapshot["created_category_ids"]), 2)

    def test_verify_passes_after_apply(self):
        self._run("--apply", "--snapshot", str(self.snapshot_path))
        output = self._run("--verify")
        self.assertIn("Verified", output)

    def test_verify_fails_before_apply(self):
        with self.assertRaises(CommandError):
            self._run("--verify")

    def test_rollback_restores_assignments_and_removes_children(self):
        self._run("--apply", "--snapshot", str(self.snapshot_path))
        self._run("--rollback", "--snapshot", str(self.snapshot_path))

        self.earrings.refresh_from_db()
        self.necklace.refresh_from_db()
        self.sandals.refresh_from_db()
        self.assertEqual(self.earrings.category_id, self.fancy.id)
        self.assertEqual(self.necklace.category_id, self.fancy.id)
        self.assertEqual(self.sandals.category_id, self.footwear.id)
        self.assertFalse(Category.objects.filter(slug="fancy-items-jewellery").exists())
        self.assertFalse(Category.objects.filter(slug="footwear-everyday").exists())

    def test_apply_refuses_to_overwrite_existing_snapshot(self):
        self.snapshot_path.write_text("{}", encoding="utf-8")
        with self.assertRaises(CommandError):
            self._run("--apply", "--snapshot", str(self.snapshot_path))
        self.assertFalse(Category.objects.filter(slug="fancy-items-jewellery").exists())
