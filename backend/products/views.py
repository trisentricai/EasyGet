import csv
import io
from decimal import Decimal
from django.db import transaction
from django.db.models import (
    Avg,
    Count,
    ExpressionWrapper,
    F,
    FloatField,
    Max,
    Min,
    OuterRef,
    Q,
    Subquery,
)
from django.http import HttpResponse
from rest_framework import generics, status
from rest_framework.decorators import action
from rest_framework.exceptions import ValidationError
from rest_framework.pagination import PageNumberPagination
from rest_framework.parsers import FormParser, JSONParser, MultiPartParser
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response
from rest_framework.viewsets import ModelViewSet

from categories.models import Category
from tenants.permissions import IsTenantObjectMember, IsTenantWriter
from tenants.services import resolve_tenant_for_create, user_tenant_ids

from .models import Product, ProductImage, ProductReview, ProductVariant, WishlistItem
from .serializers import (
    ProductDetailSerializer,
    ProductImageListSerializer,
    ProductImageWriteSerializer,
    ProductListSerializer,
    ProductWriteSerializer,
    ReviewCreateSerializer,
    ReviewSerializer,
)


def with_rating_stats(qs):
    """Subquery-based rating aggregate — immune to join-row duplication
    from the stock/store visibility joins (an Avg over a multi-join would
    be skewed by duplicated rows)."""
    stats = (
        ProductReview.objects.filter(product=OuterRef("pk"), is_approved=True)
        .values("product")
        .annotate(avg=Avg("rating"), n=Count("id"))
        .values("avg", "n")[:1]
    )
    return qs.annotate(
        review_rating_avg=Subquery(stats.values("avg")),
        review_rating_count=Subquery(stats.values("n")),
    )


def stocked_product_ids(product_ids):
    """IDs (from the given list) with any in-stock (qty > 0) row in an
    active store. One query for the whole page — feeds the public
    `in_stock` flag so the storefront can render Out-of-Stock instead of
    hiding the product (Flipkart pattern). Imported lazily to avoid a
    products <-> inventory module cycle."""
    from inventory.models import StockItem

    ids = [p for p in product_ids if p is not None]
    if not ids:
        return set()
    return set(
        StockItem.objects.filter(
            variant__product_id__in=ids,
            store__is_active=True,
            quantity__gt=0,
        ).values_list("variant__product_id", flat=True)
    )


class ProductPagination(PageNumberPagination):
    """200+ item catalogs took ~3.5s per unpaginated request on Supabase."""

    page_size = 20
    page_size_query_param = "page_size"
    max_page_size = 20


class ReviewPagination(PageNumberPagination):
    page_size = 10
    page_size_query_param = "page_size"
    max_page_size = 20


class ProductBrandListView(generics.ListAPIView):
    """GET /api/v1/products/brands/ — distinct non-empty brands (for filters).
    Public: guests browsing the catalog need the brand facet too."""

    permission_classes = [AllowAny]

    def list(self, request, *args, **kwargs):
        brands = (
            Product.objects.exclude(brand__exact="")
            .exclude(brand__isnull=True)
            .order_by("brand")
            .values_list("brand", flat=True)
            .distinct()
        )
        return Response([{"name": b} for b in brands if (b or "").strip()])


class ProductViewSet(ModelViewSet):
    """Catalog API.

    Visibility (GET):
      - staff see everything;
      - tenant members additionally see their own catalog (incl. inactive);
      - platform products (no tenant) are public when active — even with
        zero stock, served with `in_stock: false` so the storefront renders
        Out-of-Stock instead of a dead 404 (Flipkart pattern);
      - merchant products stay private until stocked by an active store.
      `in_stock` reflects qty > 0 in an active store (one extra query per
      page, no serializer/model change).

    Writes (POST/PATCH/DELETE): staff or tenant members only. Created products
    are bound to the creator's tenant (staff may create platform products).
    """

    lookup_field = "slug"
    queryset = Product.objects.all()
    parser_classes = [JSONParser, FormParser, MultiPartParser]
    pagination_class = ProductPagination

    def get_permissions(self):
        # GET is public (marketplace-style guest browsing); the queryset
        # below still hides unstocked/inactive merchant catalogs from
        # non-staff. All writes stay authenticated.
        if self.request.method in {"GET", "HEAD", "OPTIONS"}:
            return [AllowAny()]
        if self.request.method == "POST":
            return [IsAuthenticated(), IsTenantWriter()]
        return [IsAuthenticated(), IsTenantObjectMember()]

    def get_serializer_class(self):
        if self.action == "retrieve":
            return ProductDetailSerializer
        if self.action == "list":
            return ProductListSerializer
        return ProductWriteSerializer

    def get_queryset(self):
        qs = with_rating_stats(
            Product.objects.select_related("category")
            # Images feed `primary_image` via the prefetched cache; variants
            # are covered by the annotation, so prefetch only images.
            .prefetch_related("images")
            .annotate(min_variant_price=Min(
                "variants__price",
                filter=Q(variants__is_active=True) & Q(variants__price__isnull=False),
            ))
        )
        params = self.request.query_params

        category_slug = params.get("category")
        if category_slug:
            category = Category.objects.filter(slug=category_slug).first()
            if category is None or (
                not self.request.user.is_staff and not category.is_active
            ):
                qs = qs.none()
            else:
                children = category.children.all()
                if not self.request.user.is_staff:
                    children = children.filter(is_active=True)
                category_ids = [category.id, *children.values_list("id", flat=True)]
                qs = qs.filter(category_id__in=category_ids)

        if params.get("is_featured") == "true":
            qs = qs.filter(is_featured=True)

        min_price = params.get("min_price")
        if min_price:
            qs = qs.filter(min_variant_price__gte=min_price)

        max_price = params.get("max_price")
        if max_price:
            qs = qs.filter(min_variant_price__lte=max_price)

        brand = (params.get("brand") or "").strip()
        if brand:
            qs = qs.filter(brand__iexact=brand)

        min_discount = params.get("min_discount")
        if min_discount:
            try:
                threshold = float(min_discount)
            except (TypeError, ValueError):
                threshold = 0
            # Guard first: NULL/zero MRP would divide by zero on Postgres.
            qs = qs.filter(mrp__gt=0, min_variant_price__isnull=False).annotate(
                discount_pct=ExpressionWrapper(
                    (F("mrp") - F("min_variant_price")) * 100.0 / F("mrp"),
                    output_field=FloatField(),
                )
            ).filter(discount_pct__gte=threshold)

        # Rating facet: review_rating_avg is annotated by with_rating_stats().
        # Unrated products (NULL) never match a positive threshold, matching
        # the "4★ & up" storefront contract.
        min_rating = params.get("min_rating")
        if min_rating:
            try:
                rating_threshold = float(min_rating)
            except (TypeError, ValueError):
                rating_threshold = 0
            if rating_threshold > 0:
                qs = qs.filter(review_rating_avg__gte=rating_threshold)

        # Availability facet: any active variant with qty > 0 in an active
        # store. Mirrors the public `in_stock` flag computed after pagination.
        if params.get("in_stock") == "true":
            qs = qs.filter(
                variants__stock_items__quantity__gt=0,
                variants__stock_items__store__is_active=True,
            ).distinct()

        # Visibility (applies BEFORE sorting so sorted lists can't leak
        # inactive/unstocked merchant catalogs to regular customers).
        # Platform products (tenant None) are public as soon as they are
        # active — zero-stock ones render Out-of-Stock via `in_stock`.
        user = self.request.user
        if not user.is_staff:
            tenant_ids = user_tenant_ids(user)
            platform_visible = Q(is_active=True, tenant__isnull=True)
            stocked_visible = Q(
                is_active=True, variants__stock_items__store__is_active=True
            )
            if tenant_ids:
                qs = qs.filter(
                    Q(tenant_id__in=tenant_ids)
                    | platform_visible
                    | stocked_visible
                ).distinct()
            else:
                qs = qs.filter(platform_visible | stocked_visible).distinct()

        sort = params.get("sort")
        if sort == "price_asc":
            return qs.order_by(F("min_variant_price").asc(nulls_last=True), "-id")
        if sort == "price_desc":
            return qs.order_by(F("min_variant_price").desc(nulls_last=True), "-id")
        if sort == "newest":
            return qs.order_by("-created_at", "-id")
        if sort == "rating":
            # Subquery annotation: NULLs (no reviews) sort last, then more
            # reviews wins — Flipkart's "Avg. Customer Review" ordering.
            return qs.order_by(
                F("review_rating_avg").desc(nulls_last=True),
                F("review_rating_count").desc(nulls_last=True),
                "-id",
            )

        # Explicit stable ordering: required for correct pagination
        # (silences UnorderedObjectListWarning; id breaks updated_at ties).
        return qs.order_by("-updated_at", "-id")

    def list(self, request, *args, **kwargs):
        response = super().list(request, *args, **kwargs)
        data = response.data
        results = data.get("results", []) if isinstance(data, dict) else data
        stocked = stocked_product_ids([r.get("id") for r in results])
        for row in results:
            row["in_stock"] = row.get("id") in stocked
        return response

    def retrieve(self, request, *args, **kwargs):
        response = super().retrieve(request, *args, **kwargs)
        data = response.data
        if isinstance(data, dict) and data.get("id") is not None:
            data["in_stock"] = data["id"] in stocked_product_ids([data["id"]])
        return response

    def create(self, request, *args, **kwargs):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        tenant = resolve_tenant_for_create(request.user)
        if tenant is None and not request.user.is_staff:
            return Response(
                {
                    "detail": "Join or create a merchant tenant before listing products."
                },
                status=status.HTTP_403_FORBIDDEN,
            )
        with transaction.atomic():
            serializer.save(tenant=tenant)
        return Response(serializer.data, status=status.HTTP_201_CREATED)

    def update(self, request, *args, **kwargs):
        partial = kwargs.pop("partial", False)
        instance = self.get_object()
        serializer = self.get_serializer(instance, data=request.data, partial=partial)
        serializer.is_valid(raise_exception=True)
        serializer.save()
        return Response(serializer.data)

    @action(detail=False, methods=["post"], permission_classes=[IsAuthenticated, IsTenantWriter])
    def bulk_update(self, request):
        """
        Bulk update products (price and/or stock).
        Body: {
            "product_ids": [1, 2, 3],
            "action": "increase_percent" | "decrease_percent" | "set_flat" | "set_stock",
            "value": 10
        }
        """
        product_ids = request.data.get("product_ids", [])
        action = request.data.get("action")
        value = request.data.get("value")

        if not product_ids:
            return Response({"detail": "product_ids is required."}, status=status.HTTP_400_BAD_REQUEST)
        if not action:
            return Response({"detail": "action is required."}, status=status.HTTP_400_BAD_REQUEST)
        if value is None:
            return Response({"detail": "value is required."}, status=status.HTTP_400_BAD_REQUEST)

        try:
            value = Decimal(str(value))
        except (ValueError, TypeError):
            return Response({"detail": "value must be a number."}, status=status.HTTP_400_BAD_REQUEST)

        valid_actions = ["increase_percent", "decrease_percent", "set_flat", "set_stock"]
        if action not in valid_actions:
            return Response(
                {"detail": f"Invalid action. Must be one of: {', '.join(valid_actions)}"},
                status=status.HTTP_400_BAD_REQUEST,
            )
        if value < 0:
            return Response({"detail": "value cannot be negative."}, status=status.HTTP_400_BAD_REQUEST)
        if action == "set_stock" and value != value.to_integral_value():
            return Response(
                {"detail": "Stock quantity must be a whole number."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        # Filter products the user has permission to modify
        qs = self.get_queryset().filter(id__in=product_ids)
        if not request.user.is_staff:
            tenant_ids = user_tenant_ids(request.user)
            if tenant_ids:
                qs = qs.filter(tenant_id__in=tenant_ids)
            else:
                qs = qs.none()

        products = list(qs)
        if not products:
            return Response({"detail": "No valid products found or no permission."}, status=status.HTTP_404_NOT_FOUND)

        updated_count = 0
        with transaction.atomic():
            if action == "set_stock":
                from inventory.models import StockItem
                from stores.models import Store

                platform_store = Store.objects.filter(is_platform=True).first()

            for product in products:
                variants = product.variants.filter(is_active=True)
                if not variants.exists():
                    continue

                for variant in variants:
                    if action in ["increase_percent", "decrease_percent", "set_flat"]:
                        # Price action
                        if action == "increase_percent":
                            variant.price = variant.price * (Decimal("1") + value / Decimal("100"))
                        elif action == "decrease_percent":
                            variant.price = variant.price * (Decimal("1") - value / Decimal("100"))
                        else:  # set_flat
                            variant.price = value
                        variant.price = max(Decimal("0"), variant.price).quantize(Decimal("0.01"))
                        variant.save(update_fields=["price", "updated_at"])
                    elif action == "set_stock":
                        # Stock action — set every stock row for the variant,
                        # creating a platform-store row when none exists yet
                        # (products with 0 stock have no row to update).
                        quantity = int(value)
                        stock_items = StockItem.objects.filter(variant=variant)
                        if stock_items.exists():
                            for stock_item in stock_items:
                                stock_item.quantity = quantity
                                stock_item.save(update_fields=["quantity", "updated_at"])
                        elif platform_store is not None:
                            StockItem.objects.create(
                                store=platform_store,
                                variant=variant,
                                quantity=quantity,
                                tenant=product.tenant or platform_store.tenant,
                            )

                    updated_count += 1

        return Response({"updated": updated_count, "message": f"Updated {updated_count} variants."}, status=status.HTTP_200_OK)

    @action(detail=False, methods=["get"], permission_classes=[IsAuthenticated])
    def export_csv(self, request):
        """
        Export products to CSV with columns: id, name, sku, price, stock, category, brand, is_active, is_demo
        """
        # Get queryset with same filtering as list
        qs = self.filter_queryset(self.get_queryset())

        # Prefetch variants for stock/price
        qs = qs.prefetch_related("variants", "category")

        response = HttpResponse(content_type="text/csv")
        response["Content-Disposition"] = 'attachment; filename="products_export.csv"'

        writer = csv.writer(response)
        writer.writerow([
            "id", "name", "slug", "sku", "price", "stock", "category", "brand",
            "is_active", "is_demo", "mrp", "description"
        ])

        for product in qs:
            variants = list(product.variants.filter(is_active=True))
            if variants:
                for variant in variants:
                    # Get stock quantity
                    stock_qty = 0
                    for stock_item in variant.stock_items.all():
                        if stock_item.store.is_active:
                            stock_qty += stock_item.quantity

                    writer.writerow([
                        product.id,
                        product.name,
                        product.slug,
                        variant.sku or "",
                        str(variant.price),
                        stock_qty,
                        product.category.name if product.category else "",
                        product.brand or "",
                        product.is_active,
                        product.is_demo,
                        str(product.mrp) if product.mrp else "",
                        product.description or "",
                    ])
            else:
                writer.writerow([
                    product.id,
                    product.name,
                    product.slug,
                    "",
                    "",
                    0,
                    product.category.name if product.category else "",
                    product.brand or "",
                    product.is_active,
                    product.is_demo,
                    str(product.mrp) if product.mrp else "",
                    product.description or "",
                ])

        return response

    @action(detail=False, methods=["post"], permission_classes=[IsAuthenticated, IsTenantWriter], parser_classes=[FormParser, MultiPartParser, JSONParser])
    def import_csv(self, request):
        """
        Import products from CSV.
        Expected columns: id (optional), name, sku, price, stock, category, brand, is_active, is_demo, mrp, description
        """
        if "file" not in request.FILES:
            return Response({"detail": "No file uploaded."}, status=status.HTTP_400_BAD_REQUEST)

        file = request.FILES["file"]
        if not file.name.endswith(".csv"):
            return Response({"detail": "File must be a CSV."}, status=status.HTTP_400_BAD_REQUEST)

        try:
            decoded_file = file.read().decode("utf-8")
        except UnicodeDecodeError:
            return Response({"detail": "File must be UTF-8 encoded."}, status=status.HTTP_400_BAD_REQUEST)

        reader = csv.DictReader(io.StringIO(decoded_file))
        required_columns = {"name", "sku", "price"}
        if not required_columns.issubset(set(reader.fieldnames or [])):
            missing = required_columns - set(reader.fieldnames or [])
            return Response({"detail": f"Missing required columns: {', '.join(missing)}"}, status=status.HTTP_400_BAD_REQUEST)

        results = {"created": 0, "updated": 0, "errors": []}
        tenant = None
        if not request.user.is_staff:
            from tenants.services import resolve_tenant_for_create
            tenant = resolve_tenant_for_create(request.user)

        for row_num, row in enumerate(reader, start=2):
            try:
                # Skip empty rows
                if not row.get("name") or not row.get("sku"):
                    continue

                sku = row["sku"].strip()
                name = row["name"].strip()

                with transaction.atomic():
                    # Check if product exists by SKU (via variant) or ID
                    product = None
                    variant = None

                    if row.get("id"):
                        try:
                            product = Product.objects.get(id=row["id"])
                            variant = product.variants.filter(sku=sku).first()
                        except Product.DoesNotExist:
                            pass

                    if not product and sku:
                        # Try to find by variant SKU
                        variant = ProductVariant.objects.select_related("product").filter(sku=sku).first()
                        if variant:
                            product = variant.product

                    if product:
                        # Update existing product/variant
                        # Check tenant permission
                        if not request.user.is_staff and product.tenant and not user_tenant_ids(request.user).__contains__(product.tenant_id):
                            results["errors"].append(f"Row {row_num}: No permission to update product {product.name}")
                            continue

                        if row.get("name"):
                            product.name = row["name"]
                        if row.get("description"):
                            product.description = row["description"]
                        if row.get("brand"):
                            product.brand = row["brand"]
                        if row.get("category"):
                            from categories.models import Category
                            category = (
                                Category.objects.filter(slug=row["category"]).first()
                                or Category.objects.filter(name__iexact=row["category"]).first()
                            )
                            if category:
                                product.category = category
                        if row.get("mrp"):
                            product.mrp = Decimal(row["mrp"])
                        if row.get("is_active") is not None:
                            product.is_active = row["is_active"].lower() in ("true", "1", "yes")
                        if row.get("is_demo") is not None:
                            product.is_demo = row["is_demo"].lower() in ("true", "1", "yes")
                        product.save()

                        if variant and row.get("price"):
                            variant.price = Decimal(row["price"])
                            variant.save()

                        if variant and row.get("stock"):
                            from inventory.models import StockItem
                            stock_qty = int(row["stock"])
                            for stock_item in variant.stock_items.all():
                                if stock_item.store.is_active:
                                    stock_item.quantity = stock_qty
                                    stock_item.save(update_fields=["quantity", "updated_at"])

                        results["updated"] += 1
                    else:
                        # Create new product
                        if not request.user.is_staff and not tenant:
                            results["errors"].append(f"Row {row_num}: No tenant resolved for new product")
                            continue

                        from categories.models import Category
                        category = None
                        if row.get("category"):
                            category = (
                                Category.objects.filter(slug=row["category"]).first()
                                or Category.objects.filter(name__iexact=row["category"]).first()
                            )
                        if category is None:
                            results["errors"].append(
                                f"Row {row_num}: Category '{row.get('category') or ''}' not found — new products need a valid category."
                            )
                            continue

                        product = Product.objects.create(
                            tenant=tenant,
                            category=category,
                            name=row["name"],
                            description=row.get("description", ""),
                            brand=row.get("brand", ""),
                            mrp=Decimal(row["mrp"]) if row.get("mrp") else None,
                            is_active=row.get("is_active", "true").lower() in ("true", "1", "yes"),
                            is_demo=row.get("is_demo", "false").lower() in ("true", "1", "yes"),
                        )

                        variant = ProductVariant.objects.create(
                            product=product,
                            name=row.get("name", "Default"),
                            sku=sku,
                            price=Decimal(row["price"]),
                            is_active=True,
                        )

                        if row.get("stock"):
                            from inventory.models import StockItem
                            from stores.models import Store
                            platform_store = Store.objects.filter(is_platform=True).first()
                            if platform_store:
                                StockItem.objects.create(
                                    store=platform_store,
                                    variant=variant,
                                    quantity=int(row["stock"]),
                                    tenant=tenant or platform_store.tenant,
                                )

                        results["created"] += 1

            except Exception as e:
                results["errors"].append(f"Row {row_num}: {str(e)}")

        return Response(results, status=status.HTTP_200_OK)


class ProductImageListCreateView(generics.ListCreateAPIView):
    """GET (public) / POST /api/v1/products/<slug>/images/ — gallery uploads.

    Multipart file in `image` (compressed to WebP 800px on save). New images
    append to the end; the first upload becomes primary, and posting
    `is_primary=true` demotes the rest. Writes require tenant membership on
    the product (staff may manage platform products)."""

    parser_classes = [JSONParser, FormParser, MultiPartParser]
    pagination_class = None

    def get_permissions(self):
        if self.request.method in {"GET", "HEAD", "OPTIONS"}:
            return [AllowAny()]
        # IsTenantObjectMember is enforced per-product in _get_product().
        return [IsAuthenticated(), IsTenantWriter(), IsTenantObjectMember()]

    def get_serializer_class(self):
        if self.request.method == "POST":
            return ProductImageWriteSerializer
        return ProductImageListSerializer

    def _get_product(self):
        product = generics.get_object_or_404(
            Product.objects.select_related("tenant"), slug=self.kwargs["slug"]
        )
        self.check_object_permissions(self.request, product)
        return product

    def get_queryset(self):
        return ProductImage.objects.filter(
            product__slug=self.kwargs["slug"]
        ).order_by("sort_order", "id")

    def create(self, request, *args, **kwargs):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        if "image" not in serializer.validated_data:
            raise ValidationError({"image": "Attach an image file."})
        product = self._get_product()
        with transaction.atomic():
            mine = ProductImage.objects.filter(product=product)
            is_first = not mine.exists()
            next_sort = (mine.aggregate(m=Max("sort_order"))["m"] or 0) + 1
            wants_primary = serializer.validated_data.get("is_primary", False)
            image = serializer.save(
                product=product,
                sort_order=next_sort,
                is_primary=is_first or wants_primary,
            )
            if image.is_primary:
                mine.exclude(pk=image.pk).update(is_primary=False)
        return Response(
            ProductImageListSerializer(
                image, context={"request": request}
            ).data,
            status=status.HTTP_201_CREATED,
        )


class ProductImageDetailView(generics.RetrieveUpdateDestroyAPIView):
    """GET / PATCH / DELETE /api/v1/products/images/<id>/ — gallery management.

    PATCH can replace the file (multipart) and/or update caption, is_primary
    (demotes the rest) and sort_order. Deleting the primary promotes the
    next image by sort order."""

    parser_classes = [JSONParser, FormParser, MultiPartParser]
    queryset = ProductImage.objects.all()

    def get_permissions(self):
        if self.request.method in {"GET", "HEAD", "OPTIONS"}:
            return [AllowAny()]
        # IsTenantObjectMember is enforced against the owning product in
        # get_object() (ProductImage itself carries no tenant).
        return [IsAuthenticated(), IsTenantObjectMember()]

    def get_serializer_class(self):
        if self.request.method in {"PATCH", "PUT"}:
            return ProductImageWriteSerializer
        return ProductImageListSerializer

    def get_object(self):
        image = generics.get_object_or_404(
            ProductImage.objects.select_related("product"), pk=self.kwargs["pk"]
        )
        # Tenant checks belong to the owning product (ProductImage has no
        # tenant attribute of its own).
        self.check_object_permissions(self.request, image.product)
        return image

    def update(self, request, *args, **kwargs):
        partial = kwargs.pop("partial", False)
        instance = self.get_object()
        serializer = self.get_serializer(instance, data=request.data, partial=partial)
        serializer.is_valid(raise_exception=True)
        image = serializer.save()
        if image.is_primary:
            ProductImage.objects.filter(product=image.product).exclude(
                pk=image.pk
            ).update(is_primary=False)
        return Response(
            ProductImageListSerializer(image, context={"request": request}).data
        )

    def perform_destroy(self, instance):
        product = instance.product
        was_primary = instance.is_primary
        instance.delete()
        if was_primary:
            nxt = (
                ProductImage.objects.filter(product=product)
                .order_by("sort_order", "id")
                .first()
            )
            if nxt:
                nxt.is_primary = True
                nxt.save(update_fields=["is_primary"])


class ProductReviewListCreateView(generics.ListCreateAPIView):
    """GET/POST /api/v1/products/<slug>/reviews/ — Flipkart rules:
    approved reviews only, one per shopper per product, verified-purchase
    badge derived from delivered orders server-side. Reading reviews is
    public; posting one requires an account."""

    pagination_class = ReviewPagination

    def get_permissions(self):
        if self.request.method in {"GET", "HEAD", "OPTIONS"}:
            return [AllowAny()]
        return [IsAuthenticated()]

    def get_serializer_class(self):
        if self.request.method == "POST":
            return ReviewCreateSerializer
        return ReviewSerializer

    def _get_product(self):
        return generics.get_object_or_404(
            Product.objects.only("id", "slug", "is_active"), slug=self.kwargs["slug"]
        )

    def get_queryset(self):
        product = self._get_product()
        return (
            ProductReview.objects.filter(product=product, is_approved=True)
            .select_related("user")
            .order_by("-created_at", "-id")
        )

    def create(self, request, *args, **kwargs):
        product = self._get_product()
        if not product.is_active and not request.user.is_staff:
            return Response(
                {"detail": "Product not found."}, status=status.HTTP_404_NOT_FOUND
            )

        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)

        if ProductReview.objects.filter(
            product=product, user=request.user
        ).exists():
            return Response(
                {"detail": "You have already reviewed this product. Edit your existing review instead."},
                status=status.HTTP_409_CONFLICT,
            )

        review = serializer.save(
            product=product,
            user=request.user,
            is_verified_purchase=self._is_verified_purchase(request.user, product),
        )
        return Response(
            ReviewSerializer(review).data, status=status.HTTP_201_CREATED
        )

    def _is_verified_purchase(self, user, product) -> bool:
        from orders.models import Order

        return Order.objects.filter(
            user=user,
            status=Order.Status.DELIVERED,
            items__variant__product=product,
        ).exists()


class WishlistView(generics.ListAPIView):
    """GET /products/wishlist/ - the signed-in shopper's saved products."""

    permission_classes = [IsAuthenticated]
    serializer_class = ProductListSerializer
    pagination_class = ProductPagination

    def get_queryset(self):
        return with_rating_stats(
            Product.objects.filter(wishlist_items__user=self.request.user)
            .annotate(min_variant_price=Min("variants__price"))
        ).order_by("-wishlist_items__created_at", "-id")

    def list(self, request, *args, **kwargs):
        response = super().list(request, *args, **kwargs)
        data = response.data
        results = data.get("results", []) if isinstance(data, dict) else data
        stocked = stocked_product_ids([r.get("id") for r in results])
        for row in results:
            row["in_stock"] = row.get("id") in stocked
        return response


class WishlistToggleView(generics.GenericAPIView):
    """POST /products/wishlist/<slug>/ = add (idempotent),
    DELETE /products/wishlist/<slug>/ = remove (idempotent)."""

    permission_classes = [IsAuthenticated]
    queryset = Product.objects.all()
    serializer_class = ProductListSerializer
    lookup_field = "slug"

    def post(self, request, slug):
        try:
            product = self.get_object()
        except Product.DoesNotExist:
            return Response(status=status.HTTP_404_NOT_FOUND)
        item, created = WishlistItem.objects.get_or_create(
            user=request.user, product=product
        )
        return Response(
            {"added": created, "slug": product.slug, "count": WishlistItem.objects.filter(user=request.user).count()},
            status=status.HTTP_201_CREATED if created else status.HTTP_200_OK,
        )

    def delete(self, request, slug):
        try:
            product = self.get_object()
        except Product.DoesNotExist:
            return Response(status=status.HTTP_404_NOT_FOUND)
        WishlistItem.objects.filter(user=request.user, product=product).delete()
        return Response(
            {"added": False, "slug": product.slug, "count": WishlistItem.objects.filter(user=request.user).count()},
            status=status.HTTP_200_OK,
        )
