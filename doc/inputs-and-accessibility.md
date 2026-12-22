# Inputs and accessibility

## Inputs

* **Touch / stylus / trackpad / mouse** — wired by default.
* **Mouse wheel / trackpad scroll** — zooms around the pointer location. With `mouseWheelBehavior: .paging`, scrolling along the pager axis turns pages while cross-axis scrolling keeps zooming. Browser pinch zooms regardless.
* **Trackpad pinch (macOS)** — wired in.
* **Mouse drag on web/desktop** — swipes pages out of the box (`swipeDragDevices` includes mouse).
* **Mouse right-click / long-press** — `onSecondaryTapUp` / `onLongPress` hooks for context menus and save/share actions.
* **Hardware keyboard** — Arrow keys move to the page visually in that direction (RTL / `reverse`-aware; Up/Down for vertical pagers), PageUp/Down move in logical order, Escape is two-stage: first press resets zoom on a zoomed photo, second press dismisses, or, without `dismiss`, goes on to the app. Android back also resets the zoom first; the second press pops the route, without calling `onDismiss` or asking `confirmDismiss`.

## Accessibility

* **Page announcements** — every page change is spoken by TalkBack / VoiceOver (`'Photo 2 of 12'` by default; localize with `pageAnnouncementBuilder`, silence with `announcePageChanges: false`).
* **Semantics everywhere** — pages take `semanticLabel`, thumbnail tiles are buttons with a selected state (`ViewfinderThumbnails.semanticLabelBuilder` to localize), the dots indicator carries a position label.
* **Reduce motion** — when the platform requests reduced motion (`MediaQuery.disableAnimations`), double-tap zoom, page animations, flings, rubber-band snap-backs, thumbnail scrolling, and chrome fades all jump instead of animating.
* **RTL** — a horizontal pager follows the ambient `Directionality`; edge handoff and arrow keys track the visual order.
