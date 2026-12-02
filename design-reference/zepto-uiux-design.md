# Zepto UI/UX reverse-engineering spec (EasyGet adaptation)

Source: live `https://www.zepto.com/` inspected via browser DOM + computed-style
extraction on 2026-11-26, with location set to Koramangala, Bengaluru so the
real catalogue/price components rendered. Values below are measured, not guessed.
This supersedes the Apple-inspired visual language for the customer surfaces.

## 1. Palette (measured from live computed styles)

| Token | Value | Where it appears |
| --- | --- | --- |
| Zepto pink (primary) | `#F9105E` (`rgb(249,16,94)`) | ADD button text/border/shadow, cart CTA |
| Pink bright | `#FF3269` | hover / emphasis |
| Pink soft | `#FA3778` | secondary accents |
| Ink purple | `#2B1E35` (`rgb(43,30,53)`) | dark text, overlays |
| Deep purple | `#332060` (`rgb(51,32,96)`) | "10 minutes" ETA label |
| Brand purple | `#9A16CA` / `#950EDB` | legacy/promotional surfaces |
| Price green | `#329537` (`rgb(50,149,55)`) | price tag fill |
| Price green edge | `#084121` (`rgb(8,65,33)`) | price tag border + hard shadow |
| Near black | `#101418` (`rgb(16,20,24)`) | headings |
| Muted slate | `#586274` / `#707686` | secondary copy |
| Border | `#E5E7EB` (`rgb(229,231,235)`) | hairlines, dividers |
| Surface | `#FFFFFF` | cards and header |

## 2. Typography

- Family: **Zepto Norms**, `system-ui`, `sans-serif`. We substitute a system sans
  stack (the licensed face is not ours to ship).
- Header ETA: 20px / 700, deep purple.
- Section headings: 20px / 700, near-black.
- Product name: 14px / 600, 3-line clamp, `#262B33`.
- Price: 16px / 700 white on green; pack size 12px muted.
- ADD: 14px / 600, uppercase.
- Small labels: 14px / 450–600.

## 3. Signature component geometry

- **ADD button** — 56×32px, white fill, 1px `#F9105E` border, pink text,
  8px radius, hard offset shadow `1px 1px 0 #F9105E`.
- **Price tag** — green `#329537` fill, white 16/700 price, 1px `#084121`
  border, 6px radius, hard shadow `1.5px 1.5px 0 #084121`; MRP struck through
  beside it in muted text.
- **Product card** — white surface, square-ish image, ADD overlaid on image,
  price tag directly under image, then name (3 lines) and pack size. No soft
  floating shadow — depth comes from hard 1–2px offset shadows.
- **Category tile** — image 100×100 `object-fit: contain` over a label, ~84px
  wide; horizontal scroll rail with "See All".
- **Header** — white, sticky, ~90px desktop; ETA + address on the left,
  pill search (`rounded-lg`, 1px border, `12px 16px` padding) centre,
  Login + Cart on the right.
- **CTA** — `#F9105E` fill, white 16/700, 10px radius, 48px tall
  ("Add to Cart" on PDP).
- **Cart** — right-side drawer (480px desktop); empty state shows "Browse Products".
- **Search** — dedicated route, plain input placeholder "Search for over 70,000
  products", results use the same product cards.
- **PDP** — gallery, green price tag with strikethrough MRP and discount line,
  pink Add to Cart bar, breadcrumb, "Highlights" spec grid, reviews, info.
- **Bottom nav (app)** — flat white bar, pink selected icon/label, 5 nouns:
  Home, Browse, Search, Cart, Orders.

## 4. Interaction language

- Fast, utilitarian feedback: hard shadows and 1–2px state shifts instead of
  long spring animations.
- Quantity steppers use the same pink fill as ADD when active.
- Everything is tappable at ≥32px; primary actions 44–48px.
- Reduced-motion is always honoured.
- Hard constraint retained from the existing app: **no live GPU
  `BackdropFilter` blur** on the Vivo device (Impeller leaks it full-screen).
  Zepto's flat surfaces suit this naturally.

## 5. EasyGet mapping

- Keep every existing API-backed flow untouched (cart pricing stays
  server-owned; coupons revalidated server-side; auth/Google unchanged).
- Web: a final `zepto.css` cascade layer retargets existing class names.
- App: Zepto tokens in `core/theme/tokens.dart`; shared catalog widgets
  (card, price, stepper, category tile), chrome (app bar, search, bottom nav)
  and PDP/cart CTAs adopt them.
- Brand mark stays **EG**; product copy stays EasyGet's own — this is a visual
  and interaction adaptation, not a Zepto clone.

## 6. Real Android app (APK) observations

Source: the real `com.zeptoconsumerapp` v26.11.2 (versionCode 780), extracted
from `zepto-26-11-2.xapk` (SHA-256
`AAEBE2D3F94A98249D67D28B1C05BF5C9A774DD87A30A88CE6F090E10D92D31B`) and
launched on a Vivo device on 2026-11-26. The unrelated Aptoide `zepto.apk`
(`cm.aptoide.pt` v10.0.2) was discarded as a source. Findings come from
`aapt2 dump resources`, Hermes-bundle string scans and runtime UI-hierarchy
dumps. Screenshot reading was unavailable, so bounds are measured from the
view hierarchy, not from a pixel diff.

- Bottom nav nouns: **Home, Categories, Deal Zone, Zepto, STOREFRONT**. Tapping
  `Zepto` opened a Cookies category listing, not an engagement page.
- Home: `8 minutes` ETA, address chip, account-settings button, search box with
  rotating suggestions (`Earphones`, `Search "Milk"`), promotional banner
  widgets, dense multi-column product rails.
- Product card accessibility text carries price, struck MRP, `₹14 OFF`, title,
  pack size and rating (`(3L)`), with `Add to Cart` over the image.
- Cart: savings banner `Yay! You saved ₹32 on this order`, an
  `Apply coupons + payment offers & save more` prompt, `Coupons & offers` and
  `Payment Offers` tabs, a `Have a code?` entry, and the note
  `You can now apply coupons and payment offers together.`
- Free-delivery strip: `Shop for ₹39, Unlock free delivery` (threshold varies by
  pincode; `₹49` was also observed).
- Account tiles observed: `Your, Orders`, `Help &, Support`, `Your, Wishlist`,
  `Zepto Cash` (`AVAILABLE BALANCE ₹0`, `Have a Gift Card?`, `Add Card`,
  `Recent Transactions`) and a review-and-earn screen with `ELIGIBLE REVIEW` /
  `WRITE A REVIEW TO EARN` counters.
- Bundle strings also reference ZCoins, Refer A Friend, SpinTheWheel, Super
  Saver and review rewards. They were not reachable in the walkthrough and have
  **no verified EasyGet backend**, so they are excluded from the adaptation.

## 7. Engagement mapping applied to `customer-app-v2`

Only surfaces backed by real EasyGet endpoints were adopted:

- Cart savings banner — shown only for a server-validated coupon discount.
- Free-delivery progress — from `GET /pincode/:code/` `free_delivery_over`;
  hidden when the threshold is unknown.
- Coupon affordance — retuned to the observed `Coupons & offers` row; the
  existing server-validated code sheet is unchanged. No fabricated
  `Payment Offers` tab.
- PDP offer chips — render the real `offers[]` top-5 coupons; tapping copies the
  code for use in the cart.
- Checkout now forwards the applied coupon code in `POST /orders/`, where the
  backend revalidates it. Previously the discount was cart-only.

Excluded: coins, spins, referral rewards, wallet balance, streaks and paid
membership — EasyGet has no customer-facing endpoints for them.

## 8. APK resource measurements

Manifest / bundle:

- Package `com.zeptoconsumerapp`, version `26.11.2`, versionCode `780`.
- `minSdk 29`, `targetSdk 36`, launch activity `com.zeptoconsumerapp.MainActivity`.
- Hermes bundle: `zepto-bundle.js`, 15,858,680 bytes, HBC magic `C6 1F BC 03`.
  `hbctool 0.1.5` rejects HBC version 96, so full disassembly was not possible;
  the usable signal is Android resources plus bundle string/token scans.
- Bundled font families include `ZeptoNorms-*`, `TTNormsPro-*`, `Zepto-*` and
  `ZIcons.ttf`. These are licensed app assets and are **not** shipped by
  EasyGet; the adaptation uses the system sans stack.

Colour tokens observed in APK resources / bundle strings:

| Token | Value | Use |
| --- | --- | --- |
| Zepto pink | `#F9105E` | primary action / ADD / cart |
| Near black | `#101418` | headings |
| Price green | `#329537` | price tag fill |
| Muted slate | `#8B96A7` | secondary copy |
| Pale border | `#EAEDF1` | dividers / card edges |
| Ink blue-grey | `#2E3642` | body copy |
| Link blue | `#1681F3` | links |

Design namespace strings found in the bundle:
`theme.spacing.x0_5`, `theme.spacing.x1_5`, `theme.spacing.x2`,
`theme.spacing.x4`, `theme.colors.border`, `theme.colors.black`,
`theme.colors.surface`. These confirm a tokenised system, but exact spacing
values could not be recovered from HBC 96 bytecode.

Runtime view bounds (`1080×2408`, density override `484`; values are raw px as
`[left,top][right,bottom]`):

| Element | Bounds |
| --- | --- |
| ETA line | `[102,130][337,197]` |
| Address | `[45,203][905,249]` |
| Account button | `[953,152][1035,228]` |
| Search field | `[50,291][726,412]` |
| Promo banner | `[752,302][1029,402]` |
| First product card | starts y `1242`, width ~`288`, x `45 / 369 / 693 / 1016` |
| Card ADD | `[217,1444][314,1489]` |
| Card price / OFF / name / pack | y `1552–1610 / 1630–1670 / 1682–1774 / 1785–1825` |
| See All row | `[36,1856][1044,1975]` |
| Free-delivery strip | `[20,2038][785,2169]` |
| Floating cart | `[785,2050][1048,2155]` |
| Bottom nav | y `2201–2323` |

Exact copy captured from the runtime hierarchy includes: `8 minutes`,
`Search "Milk"`, `₹14 OFF`, `Add to Cart`, `Shop for ₹39, Unlock free delivery`,
`Yay! You saved ₹32 on this order`,
`Apply coupons + payment offers & save more`, `Coupons & offers`,
`Payment Offers`, `Have a code?` and
`You can now apply coupons and payment offers together.` Bottom-nav nouns are
`Home`, `Categories`, `Deal Zone`, `Zepto`, `STOREFRONT`; EasyGet keeps its own
labels.

## 9. What is measured vs inferred

Measured: manifest metadata, APK hashes, font family names, colour tokens,
namespace strings, runtime bounds and exact copy above.

Inferred / adapted: Flutter dp values (100dp rail cards, 88×35dp floating
cart, 39/45/114dp card text slots, 88dp promo tile), icon choices for the flat
ETA line, and the exact hard-shadow finish. They are derived from the measured
ratios and the live computed styles in §§1–3, not from a screenshot diff.
Screenshot reading was unavailable, so no pixel-level comparison was possible.
Proprietary fonts and IP assets are intentionally excluded.

## 10. Applied exact-clone scope (`customer-app-v2`)

- **Home** — flat deep-purple ETA above the address, `Search "Milk"` hint,
  disabled `Fresh deals` promo tile, disabled `Rewards` row labelled `Soon`,
  square-photo product rails, real-cart free-delivery strip and floating cart.
  Storefront `BANNER`/`HERO`/`IMAGE_GALLERY` sections are filtered out:
  Home starts with real catalogue and category content, not promo carousels.
  The live API emits `section_type` (e.g. `Monsoon deals`, `Fresh picks, every
  day`), so the model now reads that key and image-led sections are classified
  as banners before title-led promos.
- **Catalog** — square image, overlay `ADD`, price then `₹X OFF`, name and pack
  size; flat card surface; `gridAspect(180) = 180/294`.
- **PDP** — real `offers[]` chips that copy codes, filled `ADD TO CART` CTA with
  hard offset shadow.
- **Cart** — server-validated savings banner, real pincode free-delivery strip,
  `Coupons & offers` row, disabled `Payment Offers` tile, coupon code forwarded
  to checkout for server revalidation.
- Preserved constraints: server-owned pricing, untouched auth/Google flows, no
  active `BackdropFilter`/`ImageFilter.blur`, and local debug builds that do
  not require `google-services.json`.
