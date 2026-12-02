from unittest.mock import patch

from categories.models import Category
from common.seed_images import product_image_url
from django.test import TestCase
from products.image_seed import ensure_product_images
from products.models import Product, ProductImage


class ProductImageUrlTests(TestCase):
    def test_known_category_returns_stable_unsplash_url(self):
        first = product_image_url("grocery", "papad")
        again = product_image_url("grocery", "papad")
        self.assertEqual(first, again)
        self.assertTrue(first.startswith("https://images.unsplash.com/"))

    def test_unknown_category_has_no_url(self):
        self.assertIsNone(product_image_url("not-a-category", "thing"))


class EnsureProductImagesTests(TestCase):
    def setUp(self):
        self.category = Category.objects.create(
            name="Grocery", slug="grocery", is_active=True
        )
        self.product = Product.objects.create(
            name="Papad", slug="papad", category=self.category, is_active=True
        )

    @patch("products.image_seed.ensure_image", return_value="seeded")
    def test_seeds_missing_image_as_primary(self, ensure_image):
        stats = ensure_product_images([self.product])

        self.assertEqual(stats["seeded"], 1)
        image = ProductImage.objects.get(product=self.product)
        self.assertTrue(image.is_primary)
        ensure_image.assert_called_once()
        self.assertEqual(ensure_image.call_args.args[1], "image")
        self.assertTrue(
            ensure_image.call_args.args[2].startswith("https://images.unsplash.com/")
        )

    @patch("products.image_seed.ensure_image", return_value="seeded")
    def test_existing_image_is_kept(self, ensure_image):
        ProductImage.objects.create(product=self.product)

        stats = ensure_product_images([self.product])

        self.assertEqual(stats["kept"], 1)
        self.assertEqual(ProductImage.objects.filter(product=self.product).count(), 1)
        ensure_image.assert_not_called()

    @patch("products.image_seed.ensure_image", return_value="failed")
    def test_failed_download_leaves_no_empty_row(self, ensure_image):
        stats = ensure_product_images([self.product])

        self.assertEqual(stats["failed"], 1)
        self.assertFalse(ProductImage.objects.filter(product=self.product).exists())
