/**
 * EASYGET icon set — Iconly broken-set glyphs for every primary UI action,
 * with a small monochrome fallback set for brand marks and the few shapes
 * Iconly does not ship (minus, rupee, loader, social logos, ...).
 *
 * Everything inherits `currentColor`, so merchant theming and dark mode
 * apply automatically — feature code never picks a colour for an icon.
 */
import type { ComponentType, ReactNode } from "react";
import { Iconly, type IconProps as IconlyProps } from "react-iconly";

const ICONLY_NAMES = {
  home: "Home",
  search: "Search",
  grid: "Category",
  user: "User",
  chevronUp: "ChevronUp",
  chevronDown: "ChevronDown",
  chevronLeft: "ChevronLeft",
  chevronRight: "ChevronRight",
  arrowLeft: "ArrowLeft",
  arrowRight: "ArrowRight",
  filter: "Filter",
  sliders: "Filter2",
  cart: "Bag",
  bag: "Bag2",
  percent: "Discount",
  wallet: "Wallet",
  receipt: "Document",
  checkCircle: "TickSquare",
  alertCircle: "Danger",
  info: "InfoCircle",
  shieldCheck: "ShieldDone",
  clock: "TimeCircle",
  lock: "Lock",
  edit: "Edit",
  trash: "Delete",
  logout: "Logout",
  settings: "Setting",
  bell: "Notification",
  eye: "Show",
  eyeOff: "Hide",
  pin: "Location",
  phone: "Call",
  heart: "Heart",
  heartFilled: "Heart",
  star: "Star",
  starFilled: "Star",
} as const;

const FILLED_ICONS = new Set<IconName>(["heartFilled", "starFilled"]);

const FALLBACK_PATHS = {
  menu: <path d="M4 6.5h16M4 12h16M4 17.5h16" />,
  x: <path d="M18 6 6 18M6 6l12 12" />,
  // Official four-colour Google "G" (Google branding), drawn on a 48-unit grid
  // and scaled into the 24-unit icon box. Colour is fixed, not currentColor:
  // the mark is only recognisable in Google's own palette.
  google: (
    <g transform="scale(0.5)">
      <path
        fill="#EA4335"
        stroke="none"
        d="M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5Z"
      />
      <path
        fill="#4285F4"
        stroke="none"
        d="M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65Z"
      />
      <path
        fill="#FBBC05"
        stroke="none"
        d="M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19Z"
      />
      <path
        fill="#34A853"
        stroke="none"
        d="M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48Z"
      />
    </g>
  ),
  plus: <path d="M12 5v14M5 12h14" />,
  minus: <path d="M5 12h14" />,
  check: <path d="m4.5 12.5 5 5 10-11" />,
  arrowUpRight: <path d="M7 17 17 7M8 7h9v9" />,
  externalLink: (
    <>
      <path d="M14 4h6v6M20 4l-9 9" />
      <path d="M18 14v4.5a1.5 1.5 0 0 1-1.5 1.5h-11A1.5 1.5 0 0 1 4 18.5v-11A1.5 1.5 0 0 1 5.5 6H10" />
    </>
  ),
  sort: (
    <>
      <path d="M4 7h10M4 12h7M4 17h4" />
      <path d="M17 5v14M14 16l3 3 3-3" />
    </>
  ),
  refresh: (
    <>
      <path d="M20.5 11a8.5 8.5 0 0 0-15-4.5L3 9" />
      <path d="M3 4.5V9h4.5" />
      <path d="M3.5 13a8.5 8.5 0 0 0 15 4.5L21 15" />
      <path d="M21 19.5V15h-4.5" />
    </>
  ),
  share: (
    <>
      <circle cx="18" cy="5.5" r="2.5" />
      <circle cx="6" cy="12" r="2.5" />
      <circle cx="18" cy="18.5" r="2.5" />
      <path d="m8.3 10.8 7.4-4M8.3 13.2l7.4 4" />
    </>
  ),
  copy: (
    <>
      <rect x="8" y="8" width="12" height="12" rx="2" />
      <path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2" />
    </>
  ),
  bagCheck: (
    <>
      <path d="M5.5 8h13l1 12.5h-15L5.5 8Z" />
      <path d="M9 8V6.5a3 3 0 0 1 6 0V8" />
      <path d="m9.5 14.5 1.8 1.8 3.4-3.6" />
    </>
  ),
  box: (
    <>
      <path d="M21 7.5 12 3 3 7.5v9L12 21l9-4.5v-9Z" />
      <path d="M3.3 7.4 12 12l8.7-4.6" />
      <path d="M12 21v-9" />
    </>
  ),
  truck: (
    <>
      <path d="M14 7H3.5A1.5 1.5 0 0 0 2 8.5v9A1.5 1.5 0 0 0 3.5 19H6" />
      <path d="M14 7h3.6a2 2 0 0 1 1.6.8L22 12v6.5h-2.5" />
      <path d="M9 19h6" />
      <circle cx="7.5" cy="19" r="1.8" />
      <circle cx="17.5" cy="19" r="1.8" />
    </>
  ),
  store: (
    <>
      <path d="M4 9.5V19a1.5 1.5 0 0 0 1.5 1.5h13A1.5 1.5 0 0 0 20 19V9.5" />
      <path d="M3 9.5 5.2 4.5h13.6L21 9.5" />
      <path d="M3 9.5a3 3 0 0 0 6 0 3 3 0 0 0 6 0 3 3 0 0 0 6 0" />
      <path d="M10 20.5v-5h4v5" />
    </>
  ),
  tag: (
    <>
      <path d="M3 3h7.2L21 13.8 13.8 21 3 10.2V3Z" />
      <circle cx="7.2" cy="7.2" r="1.1" />
    </>
  ),
  rupee: (
    <>
      <path d="M6 3.5h12M6 8h12" />
      <path d="M6 3.5c7.5 0 7.5 9 0 9h2.5L15 20.5" />
    </>
  ),
  creditCard: (
    <>
      <rect x="2.5" y="5" width="19" height="14" rx="2.5" />
      <path d="M2.5 10h19M6 15h3" />
    </>
  ),
  gift: (
    <>
      <rect x="3.5" y="8" width="17" height="4" rx="1" />
      <path d="M5 12v7.5A1.5 1.5 0 0 0 6.5 21h11a1.5 1.5 0 0 0 1.5-1.5V12" />
      <path d="M12 8v13" />
      <path d="M12 8c-1.5 0-4.5-.4-4.5-2.6C7.5 4 8.6 3 10 3c2 0 2 5 2 5Zm0 0c1.5 0 4.5-.4 4.5-2.6C16.5 4 15.4 3 14 3c-2 0-2 5-2 5Z" />
    </>
  ),
  leaf: (
    <>
      <path d="M20 3.5C11 3.5 5.5 7 5.5 13a5.5 5.5 0 0 0 5.5 5.5c6 0 9-5.5 9-15Z" />
      <path d="M3.5 21c2.2-6.5 6.3-10.5 12.5-12.5" />
    </>
  ),
  xCircle: (
    <>
      <circle cx="12" cy="12" r="9" />
      <path d="m9 9 6 6M15 9l-6 6" />
    </>
  ),
  warning: (
    <>
      <path d="M12 3.5 2.8 19.2a1.2 1.2 0 0 0 1 1.8h16.4a1.2 1.2 0 0 0 1-1.8L12 3.5Z" />
      <path d="M12 9v4.5M12 17h.01" />
    </>
  ),
  help: (
    <>
      <circle cx="12" cy="12" r="9" />
      <path d="M9.6 9.3a2.5 2.5 0 0 1 4.8.8c0 1.7-2.4 2-2.4 3.4" />
      <path d="M12 17h.01" />
    </>
  ),
  loader: (
    <path d="M12 3v4M12 17v4M5.6 5.6l2.8 2.8M15.6 15.6l2.8 2.8M3 12h4M17 12h4M5.6 18.4l2.8-2.8M15.6 8.4l2.8-2.8" />
  ),
  mail: (
    <>
      <rect x="2" y="4.5" width="20" height="15" rx="2.5" />
      <path d="m2.8 7 8.2 5.4a2 2 0 0 0 2 0L21.2 7" />
    </>
  ),
  sparkles: (
    <>
      <path d="M12 3.5l1.7 4.3 4.3 1.7-4.3 1.7-1.7 4.3-1.7-4.3L6 9.5l4.3-1.7L12 3.5Z" />
      <path d="M18 15.5l.8 2 2 .8-2 .8-.8 2-.8-2-2-.8 2-.8.8-2Z" />
      <path d="M5.5 15.5l.6 1.4 1.4.6-1.4.6-.6 1.4-.6-1.4L3.5 17.5l1.4-.6.6-1.4Z" />
    </>
  ),
  zap: <path d="M13 2.5 4.5 13.5H10l-1 8 8.5-11H12l1-8Z" />,

  /* Monochrome social marks stay local: Iconly has no brand glyphs. */
  facebook: (
    <path d="M14.5 21v-7h2.4l.6-3h-3V9.2c0-.9.3-1.5 1.6-1.5H18V5.1c-.4-.1-1.6-.2-3-.2-3 0-4.5 1.7-4.5 4.5V11H8v3h2.5v7h4Z" />
  ),
  instagram: (
    <>
      <rect x="3.5" y="3.5" width="17" height="17" rx="5" />
      <circle cx="12" cy="12" r="4" />
      <path d="M17 7h.01" />
    </>
  ),
  xSocial: (
    <path d="M4 3.5h4.2l4.4 6.2L17.8 3.5H20l-6.4 7.4L20.5 20.5h-4.2l-4.7-6.6-5.6 6.6H3.8l6.8-8L4 3.5Z" />
  ),
  linkedin: (
    <>
      <rect x="3.5" y="3.5" width="17" height="17" rx="2.5" />
      <path d="M8 10.5V17M8 7.5h.01M12 17v-3.6a2.2 2.2 0 0 1 4.4 0V17" />
    </>
  ),
  youtube: (
    <>
      <rect x="2.5" y="6" width="19" height="12" rx="4" />
      <path d="m10.5 9.5 4.5 2.5-4.5 2.5v-5Z" />
    </>
  ),
} satisfies Record<string, ReactNode>;

export type IconName =
  | keyof typeof ICONLY_NAMES
  | keyof typeof FALLBACK_PATHS;

type IconlyComponentProps = IconlyProps & {
  className?: string;
  strokeWidth?: number;
};
const IconlyIcon = Iconly as ComponentType<IconlyComponentProps>;

export function Icon({
  name,
  size = 20,
  strokeWidth = 1.6,
  className,
}: {
  name: IconName;
  size?: number;
  strokeWidth?: number;
  className?: string;
}) {
  const iconlyName =
    ICONLY_NAMES[name as keyof typeof ICONLY_NAMES];
  if (iconlyName) {
    return (
      <IconlyIcon
        className={className}
        name={iconlyName}
        size={size}
        set="broken"
        filled={FILLED_ICONS.has(name as IconName)}
        primaryColor="currentColor"
        // A distinct secondary colour keeps Iconly from applying its
        // default 0.4 opacity while still inheriting the CSS text colour.
        secondaryColor="inherit"
        strokeWidth={strokeWidth}
        style={{ strokeWidth: strokeWidth === 0 ? 0 : `${strokeWidth}px` }}
      />
    );
  }

  return (
    <svg
      className={className}
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth={strokeWidth}
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
      focusable="false"
    >
      {FALLBACK_PATHS[name as keyof typeof FALLBACK_PATHS]}
    </svg>
  );
}
