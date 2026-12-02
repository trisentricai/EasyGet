from django.db import models
from django.db.models import Count, Q
from django.db.models.functions import Coalesce
from django.utils.text import slugify


def annotate_product_counts(queryset):
    """Add a shopper-facing product count, including active child categories."""
    return queryset.annotate(
        product_count=Coalesce(
            Count("products", filter=Q(products__is_active=True), distinct=True), 0
        )
        + Coalesce(
            Count(
                "children__products",
                filter=Q(
                    children__is_active=True,
                    children__products__is_active=True,
                ),
                distinct=True,
            ),
            0,
        )
    )


class Category(models.Model):
    name = models.CharField(max_length=200)
    slug = models.SlugField(max_length=220, unique=True, blank=True)
    parent = models.ForeignKey(
        "self",
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name="children",
    )
    description = models.TextField(blank=True, default="")
    icon = models.ImageField(upload_to="categories/", blank=True, null=True)
    is_active = models.BooleanField(default=True)
    sort_order = models.PositiveIntegerField(default=0)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["sort_order", "name"]
        verbose_name_plural = "categories"
        indexes = [
            # is_active filters every public category list; (sort_order, name)
            # backs the default ordering.
            models.Index(fields=["is_active"]),
            models.Index(fields=["sort_order", "name"]),
        ]

    def save(self, *args, **kwargs):
        if not self.slug:
            base = slugify(self.name) or "category"
            slug = base
            suffix = 1
            while Category.objects.filter(slug=slug).exists():
                slug = f"{base}-{suffix}"
                suffix += 1
            self.slug = slug
        super().save(*args, **kwargs)

    @property
    def is_subcategory(self):
        return self.parent_id is not None

    def __str__(self):
        if self.parent_id:
            return f"{self.parent.name} / {self.name}"
        return self.name
