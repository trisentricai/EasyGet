/**
 * Categories hub (#/categories) — the full directory behind home's
 * "See all". Cover grid of every parent aisle, then that aisle's child
 * collections, then product shelves for the first few hubs,
 * MNC-category-landing style. Public, no auth needed.
 */
import { useQuery } from "@tanstack/react-query";
import {
  asArray,
  groupCategories,
  listCategories,
  listProductsPaged,
  type Category,
  type Product,
} from "../services/api";
import { href } from "../hooks/useHashRoute";
import { EmptyState, PageCrumbs, ProductCard, Section, Spinner } from "../components/ui";
import { Icon } from "../components/icons";
import { CategorySidebar } from "./CategorySidebar";
import { CategoryTilesFromCategories } from "../components/category-tiles";

function CategoryShelf({ category }: { category: Category }) {
  const items = useQuery({
    queryKey: ["products", "category-shelf", category.slug],
    queryFn: () => listProductsPaged({ category: category.slug, page_size: "8" }),
    staleTime: 2 * 60_000,
  });
  const products: Product[] = asArray(
    (items.data as { results?: Product[] } | Product[] | undefined) ?? [],
  ).slice(0, 8);
  if (items.isLoading || items.isError || products.length === 0) return null;
  return (
    <Section
      title={`Top in ${category.name}`}
      action={<a className="link" href={href(`browse?category=${category.slug}`)}>See all</a>}
    >
      <div className="rail">
        {products.map((p) => (
          <div className="rail-item" key={p.id}>
            <ProductCard product={p} />
          </div>
        ))}
      </div>
    </Section>
  );
}

export function CategoriesPage() {
  const catsQuery = useQuery({
    queryKey: ["categories"],
    queryFn: listCategories,
    staleTime: 5 * 60_000,
  });
  const cats = asArray(catsQuery.data);
  // The API returns one flat, unpaginated list; hubs and children are grouped
  // here so the directory can render a hub-first cover grid.
  const { parents, childrenByParent } = groupCategories(cats);

  if (catsQuery.isLoading) {
    return (
      <div className="page">
        <Spinner />
      </div>
    );
  }
  if (catsQuery.error || parents.length === 0) {
    return (
      <div className="page">
        <EmptyState
          icon="store"
          title="No categories yet"
          text={catsQuery.error ? "Couldn't load categories." : "Check back soon."}
        />
      </div>
    );
  }

  return (
    <div className="page">
      <PageCrumbs current="All categories" />
      <div className="browse-layout">
        <CategorySidebar
          activeCategory=""
          activeBrand=""
          activeDiscount=""
          onCategoryChange={(slug) => { if (slug) window.location.hash = `#/browse?category=${encodeURIComponent(slug)}`; }}
          onBrandChange={() => undefined}
          onDiscountChange={() => undefined}
        />
        <div className="browse-main">
          <div className="pagehead">
            <h1>All categories</h1>
            <p className="muted">
              {parents.length} aisle{parents.length === 1 ? "" : "s"} ·{" "}
              {cats.length - parents.length} collections · everything in one place
            </p>
          </div>
          <Section title="Shop by aisle">
            <CategoryTilesFromCategories categories={parents} style="cover" />
          </Section>
          {parents.map((parent) => {
            const children = childrenByParent.get(parent.id) ?? [];
            if (children.length === 0) return null;
            return (
              <Section
                key={parent.id}
                title={parent.name}
                subtitle={`${children.length} collection${children.length === 1 ? "" : "s"}`}
                action={
                  <a className="link link-arrow" href={href(`browse?category=${parent.slug}`)}>
                    View all <Icon name="arrowRight" size={14} />
                  </a>
                }
              >
                <div className="cat-pills" role="list">
                  {children.map((child) => (
                    <a
                      key={child.id}
                      role="listitem"
                      className="cat-pill"
                      href={href(`browse?category=${child.slug}`)}
                    >
                      <span className="cat-pill-dot" aria-hidden="true">
                        {child.name.slice(0, 1).toUpperCase()}
                      </span>
                      <span className="cat-pill-name">{child.name}</span>
                    </a>
                  ))}
                </div>
              </Section>
            );
          })}
          {parents.slice(0, 4).map((c) => (
            <CategoryShelf key={c.slug} category={c} />
          ))}
        </div>
      </div>
    </div>
  );
}
