from rest_framework import generics, status
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response

from users.permissions import IsAdminOnly, role_required

from .models import Category, annotate_product_counts
from .serializers import (
    CategoryDetailSerializer,
    CategoryListSerializer,
    CategoryWriteSerializer,
)


class CategoryListView(generics.ListCreateAPIView):
    """GET /api/v1/categories/ — active categories (admin sees all, incl. inactive).
    POST /api/v1/categories/ — admin only.

    The public (anonymous) listing is cached in Redis for 1h; the
    categories.post_save signal invalidates it on every edit.

    Intentionally unpaginated: the taxonomy is a bounded two-level tree
    (~46 rows) and clients build the parent/child directory from one
    payload. The global 20-row cap would silently hide most of it."""

    queryset = Category.objects.all()
    serializer_class = CategoryListSerializer
    pagination_class = None

    def get_serializer_class(self):
        # Reads stay on the flat list shape; writes go through the writable
        # fields (a fully read-only serializer would 201 an empty row).
        if self.request.method == "POST":
            return CategoryWriteSerializer
        return CategoryListSerializer

    def get_permissions(self):
        if self.request.method == "GET":
            return [AllowAny()]
        return [IsAdminOnly()]

    def get_queryset(self):
        qs = Category.objects.all()
        if not self.request.user.is_staff:
            qs = qs.filter(is_active=True)
        return annotate_product_counts(qs)

    def list(self, request, *args, **kwargs):
        if request.user.is_staff:
            return super().list(request, *args, **kwargs)
        from common.cache import get_or_set

        payload = get_or_set(
            "categories",
            ["active-list"],
            lambda: super(CategoryListView, self)
            .list(request, *args, **kwargs)
            .data,
        )
        return Response(payload)


class CategoryDetailView(generics.RetrieveUpdateDestroyAPIView):
    """GET /api/v1/categories/{slug}/ — public-active only for non-staff.
    PATCH/DELETE — admin only. DELETE blocked while children/products exist."""

    lookup_field = "slug"
    serializer_class = CategoryDetailSerializer

    def get_serializer_class(self):
        # Same split as the list view: the detail shape is read-only, so
        # PUT/PATCH must use the writable fields or edits silently no-op.
        if self.request.method in ("PUT", "PATCH"):
            return CategoryWriteSerializer
        return CategoryDetailSerializer

    def get_permissions(self):
        if self.request.method == "GET":
            return [AllowAny()]
        return [IsAdminOnly()]

    def get_queryset(self):
        qs = Category.objects.all()
        if not self.request.user.is_staff:
            qs = qs.filter(is_active=True)
        return annotate_product_counts(qs)

    def destroy(self, request, *args, **kwargs):
        instance = self.get_object()
        if instance.children.exists() or instance.products.exists():
            return Response(
                {"detail": "Category has subcategories or products."},
                status=status.HTTP_409_CONFLICT,
            )
        return super().destroy(request, *args, **kwargs)
