# daisyUI migration

Moving the UI from a hand-ported Tailwind UI kit to daisyUI on Tailwind v4, so new features
(and `mix phx.gen.*` output) use a small, consistent component vocabulary and the design lives
in one theme instead of thousands of utility classes.

Conventions for new code are in `AGENTS.md` (UI Conventions). `scripts/lint_ui` lists
remaining hard-coded palette classes and literal colors in app-owned Elixir, HEEx, JavaScript,
and CSS. Vendored code and the two theme definition blocks are excluded. The original
palette-only baseline was 766 lines in 61 files; expanded lint counts are not comparable.

## Decisions

- Merge each phase / page group to `main` as it's done (staging deploy first), rather than a
  long-lived branch.
- Buttons move to Phoenix's `variant` attribute; `color` stays as an alias during the migration.
- Icons move to `<.icon name="hero-...">` (heroicons Tailwind plugin) in Phase 2.
- `bikebrigade-dark` is a QA tool until Phase 4 (anything not themed stands out in it); ship
  dark mode then if wanted.
- `space-*` isn't banned: convert it where it misbehaves (wrapping rows, direction changes at a
  breakpoint, children with their own margins or inline children).

## How each page is checked

1. Run `main` (port 4003) and the branch (port 4001); look at both at desktop and 390px wide.
2. Look for misaligned controls, inconsistent spacing, wrapping at narrow widths, mismatched
   control heights, truncation, broken native inputs.
3. Exercise states: open modals and slide-overs, submit invalid forms, select table rows,
   hover, empty states.
4. Switch to `bikebrigade-dark` (`document.documentElement.dataset.theme = "bikebrigade-dark"`)
   to spot hard-coded colors, and list leftover palette classes in the live DOM.
5. Run the tests; update any that assert on classes.

## Accessibility acceptance

Apply these checks to core components and each migrated page at desktop and phone widths:

- [ ] Navigate controls with Tab/Shift+Tab; ensure visible focus and a logical focus order
- [ ] Operate menus, tooltips, checkboxes, radios and toggles with the keyboard
- [ ] Check modal/drawer focus trapping, Escape dismissal, and focus return to the opener
- [ ] Associate labels, help text and validation errors with inputs; announce flash messages
- [ ] Give icon-only controls accessible names; check table headers and selection labels
- [ ] Check text/control contrast in both themes, zoom/reflow, and reduced-motion behavior

## Phase 0: Foundation

- [x] Vendor daisyUI 5.7.50; `bikebrigade` and `bikebrigade-dark` themes
- [x] UI conventions in `AGENTS.md`
- [x] `scripts/lint_ui`
- [x] Advisory UI color scan and required lint checker tests in CI (strict enforcement in Phase 4)
- [x] Dev-only component gallery at `/dev/components`
- [x] Confirm no visual change on existing pages (pixel-diffed 9 pages against main; removed a stray `btn` class on campaign show that daisyUI started styling)

## Phase 1: Core components (Phoenix 1.8 shape)

Component implementation checked at 1440px and 390px, in both themes. Web regression
suite: 209 passed, 1 skipped; lint scanner fixture test passed. Map integration and the
generator acceptance check remain open. The temporary `.legacy-dropdown` class for the
campaign page's hover menus was removed along with those menus.

- [x] Button: `variant` attr (keep `color`/`size` as aliases); themed ghost and outlined variants fix the
      previous `clear` and `white` rendering issues
- [x] Input: fieldset/label structure, `hidden` type, `normalize_value`, `class`/`error_class`
      (keep `extra_class` as an alias), keep `help_text`; date/time inputs; default `id`/`errors` (safe outside a form field)
- [x] Checkbox, radio group, toggle (real checkbox input)
- [x] Table: `row_id`, `row_click`, `row_item`, streams; keep checkboxes/sort/stacking; the bulk-action
      bar sits above the table headers; selectable streams require `row_count`
- [x] Flash → `flash_group` with reconnect toasts
- [x] Modal and slide-over on daisyUI modal/drawer styling (keep LiveView JS)
- [x] New: `badge`, `card`, `stat`, `empty_state`, `dropdown`, `tooltip`; drop the app's custom
      `.dropdown`/`.tooltip`/`.link` CSS and the daisyUI excludes
- [x] Shared components: date chips, filter buttons, collapsible controls, header/form/error helpers
- [ ] Maps: shared map/location controls, Leaflet popups and controls; decide how tile and
      marker/route colors relate to themes (including semantically distinct map colors)
- [ ] Acceptance: `mix phx.gen.live` output renders correctly unedited (including the
      Phoenix 1.8 `Layouts.app` wrapper and icon component)

## Phase 2: App shell

- [ ] Sidebar → daisyUI drawer + menu (incl. mobile menu)
- [ ] Root / public / fullscreen layouts, login page
- [ ] `<.icon name="hero-...">` replaces `<Heroicons.* />`

## Phase 3: Pages

### A. Campaigns
- [ ] Campaigns index
- [ ] Campaign show: tasks list, riders list, messaging form, message list
- [ ] Campaign new / edit, task form, duplicate, add rider
- [ ] Printable assignments, printable safety check

### B. Messaging
- [ ] Inbox (all / campaigns / bulk tabs), conversation, rider deliveries, presence
- [ ] SMS index (non-inbox users), SMS message list, bulk message form

### C. Riders
- [ ] Riders index (list + map), rider show, rider form, tags
- [ ] Rider / user selection components, location picker

### D. Admin
- [ ] Programs index / show / form / items
- [ ] Opportunities
- [ ] Banners
- [ ] Tags
- [ ] Users
- [ ] Delivery notes
- [ ] Community fridges index / new / edit
- [ ] Standalone items index / new / edit (`/items`, separate from program items)

### E. Stats
- [ ] Dashboard (Chart.js colors from the theme)
- [ ] Leaderboard, stats nav

### F. Rider-facing
- [ ] Rider home
- [ ] Delivery signup index / show
- [ ] Itinerary
- [ ] Profile
- [ ] Public delivery page (`/app/delivery/:token`)
- [ ] Calendar embed

## Phase 4: Cleanup

- [ ] Drop `@tailwindcss/forms` and the daisyUI excludes
- [ ] Delete dead custom CSS in `app.css`
- [ ] Theme JS-injected classes/colors, navigation progress bar, and Tribute autocomplete menu
- [ ] Audit any intentional literal-color exceptions; keep them narrowly documented
- [ ] `scripts/lint_ui --strict` in CI
- [ ] Decide on shipping dark mode (theme toggle)
