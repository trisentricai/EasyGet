"""Signal-wiring tests: admin category edits must bust the public caches.

These assert the receivers fire (the piece that was missing — the anonymous
list stayed stale for the full TTL). The delete_pattern mechanics belong to
django-redis and are not re-tested here.
"""

from unittest import mock

from django.test import TestCase

from categories.models import Category
from products.models import Product


class CategoryCacheSignalTests(TestCase):
    def test_save_busts_caches(self):
        category = Category.objects.create(name="Cache Probe", is_active=True)
        with mock.patch("categories.signals.invalidate") as bust:
            category.name = "Cache Probe Renamed"
            category.save()
        bust.assert_called_once_with(("categories", "products", "storefront"))

    def test_delete_busts_caches(self):
        category = Category.objects.create(name="Cache Gone", is_active=True)
        with mock.patch("categories.signals.invalidate") as bust:
            category.delete()
        bust.assert_called_once_with(("categories", "products", "storefront"))


class ProductCategoryCacheSignalTests(TestCase):
    """Product edits must bust the category list, not just product caches.

    Parent/child counts ride along in the category payload, so a product
    save/delete under a child would otherwise leave stale counts for the TTL.
    """

    def setUp(self):
        self.category = Category.objects.create(name="Grocery", is_active=True)

    def test_product_save_busts_category_cache(self):
        expected = ("categories", "products", "search", "storefront")
        with mock.patch("common.cache_signals.invalidate") as bust:
            with self.captureOnCommitCallbacks(execute=True):
                Product.objects.create(
                    name="Cache Product", category=self.category, is_active=True
                )
        bust.assert_called_once_with(expected)

    def test_product_delete_busts_category_cache(self):
        product = Product.objects.create(
            name="Cache Product", category=self.category, is_active=True
        )
        expected = ("categories", "products", "search", "storefront")
        with mock.patch("common.cache_signals.invalidate") as bust:
            with self.captureOnCommitCallbacks(execute=True):
                product.delete()
        bust.assert_called_once_with(expected)
