from django.core.cache import cache
from django.test import TestCase
from rest_framework.test import APIClient

from products.models import Product

from .models import Category, annotate_product_counts


class CategoryModelTests(TestCase):
    def setUp(self):
        self.grocery = Category.objects.create(
            name="Grocery", is_active=True, sort_order=0
        )
        self.snacks = Category.objects.create(
            name="Snacks", parent=self.grocery, is_active=True, sort_order=1
        )
        self.off = Category.objects.create(
            name="Off", parent=self.grocery, is_active=False
        )

    def test_slug_auto_generated_and_unique(self):
        self.assertEqual(self.grocery.slug, "grocery")
        self.assertEqual(self.snacks.slug, "snacks")

    def test_unique_slug_on_collision(self):
        dup = Category.objects.create(name="Grocery", is_active=True)
        self.assertNotEqual(dup.slug, "grocery")
        self.assertTrue(dup.slug.startswith("grocery"))

    def test_is_subcategory(self):
        self.assertFalse(self.grocery.is_subcategory)
        self.assertTrue(self.snacks.is_subcategory)

    def test_active_children_ordering(self):
        active = list(
            self.grocery.children.filter(is_active=True).order_by("sort_order")
        )
        self.assertEqual([c.id for c in active], [self.snacks.id])

    def test_str_top_level(self):
        self.assertEqual(str(self.grocery), "Grocery")

    def test_str_subcategory(self):
        self.assertEqual(str(self.snacks), "Grocery / Snacks")


class CategoryProductCountTests(TestCase):
    """A parent hub counts its own products plus every active child's."""

    def setUp(self):
        self.parent = Category.objects.create(
            name="Fancy Items", is_active=True, sort_order=0
        )
        self.child = Category.objects.create(
            name="Jewellery", slug="fancy-items-jewellery",
            parent=self.parent, is_active=True, sort_order=0,
        )
        self.off_child = Category.objects.create(
            name="Hidden", slug="fancy-items-hidden",
            parent=self.parent, is_active=False, sort_order=1,
        )
        Product.objects.create(name="Direct One", category=self.parent, is_active=True)
        Product.objects.create(name="Direct Off", category=self.parent, is_active=False)
        Product.objects.create(name="Child One", category=self.child, is_active=True)
        Product.objects.create(name="Child Off", category=self.child, is_active=False)
        Product.objects.create(name="Hidden One", category=self.off_child, is_active=True)

    def _count(self, category):
        return annotate_product_counts(
            Category.objects.filter(pk=category.pk)
        ).get().product_count

    def test_parent_counts_active_direct_and_child_products(self):
        # Direct One + Child One; inactive products and the inactive child's
        # product are excluded.
        self.assertEqual(self._count(self.parent), 2)

    def test_child_counts_only_its_own_active_products(self):
        self.assertEqual(self._count(self.child), 1)

    def test_inactive_child_reports_its_own_active_products(self):
        # The child's own annotation is independent of its active flag.
        self.assertEqual(self._count(self.off_child), 1)


class CategoryHierarchyApiTests(TestCase):
    """Public list/detail expose parent/child shape and child counts."""

    def setUp(self):
        cache.clear()
        self.client = APIClient()
        self.parent = Category.objects.create(
            name="Fancy Items", slug="fancy-items", is_active=True, sort_order=0
        )
        self.child = Category.objects.create(
            name="Jewellery", slug="fancy-items-jewellery",
            parent=self.parent, is_active=True, sort_order=0,
        )
        Product.objects.create(name="Child One", category=self.child, is_active=True)

    def test_list_marks_parent_and_exposes_counts(self):
        res = self.client.get("/api/v1/categories/")
        self.assertEqual(res.status_code, 200, res.data)
        self.assertIsInstance(res.data, list)
        rows = {row["slug"]: row for row in res.data}
        self.assertTrue(rows["fancy-items"]["has_children"])
        self.assertFalse(rows["fancy-items-jewellery"]["has_children"])
        self.assertEqual(rows["fancy-items"]["product_count"], 1)
        self.assertEqual(rows["fancy-items-jewellery"]["product_count"], 1)

    def test_detail_serializes_children_with_counts(self):
        res = self.client.get(f"/api/v1/categories/{self.parent.slug}/")
        self.assertEqual(res.status_code, 200, res.data)
        self.assertEqual(len(res.data["children"]), 1)
        child = res.data["children"][0]
        self.assertEqual(child["slug"], "fancy-items-jewellery")
        self.assertEqual(child["product_count"], 1)

    def test_list_is_not_paginated(self):
        """The directory is one bounded tree; a 20-row page would hide hubs."""
        Category.objects.bulk_create(
            [
                Category(name=f"Hub {i}", slug=f"hub-{i}", is_active=True)
                for i in range(25)
            ]
        )
        res = self.client.get("/api/v1/categories/")
        self.assertEqual(res.status_code, 200, res.data)
        self.assertIsInstance(res.data, list)
        self.assertEqual(len(res.data), 27)  # 25 hubs + parent + child
