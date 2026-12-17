# Pulsebeam design guidelines

These requirements apply to every new or modified user-facing screen. Pulsebeam is an operator console: make monitored service state and evidence easy to scan, understand and act on. Read [Visual system](visual-system.md) for the rationale and Dribbble references. The [security and performance guidelines](security-performance-guidelines.md) take precedence over visual convenience.

## Visual foundation

- Use the existing dark-only palette, including when the OS or a saved legacy preference requests light. Do not reintroduce a light theme or theme switch.
- Extend the shared CSS tokens in `src/pulsebeam/web/styles.gleam`: `--paper` (canvas), `--surface` (panels), `--subtle` (secondary surfaces), `--ink` and `--muted` (text), `--line` (separators). Use `--primary` and `--ring` for actions and focus.
- Keep graphite surfaces, thin borders, small radii (typically 4–6px) and a restrained blue accent. Avoid gradients, glass effects, oversized marketing headings, decorative shadows, excessive animation, ornamental charts and nested cards that repeat the same hierarchy.
- Use the existing system font for UI copy and tabular or monospaced numerals for timestamps, HTTP codes and measurements. Keep units and time zones explicit.
- Use the established SVG icon system in `src/pulsebeam/web/icons.gleam`. Pair icons with visible labels: green/arrow up for successful checks, red/arrow down for failures, amber for paused/stale observations, neutral tones for missing data. Never encode meaning through color alone.

## Operational hierarchy

- Prioritize current state, actionable failures, freshness and evidence over decorative KPIs. Preserve the failure-first inventory and compact row/column structure; collapse columns into labeled readings on narrow screens. Public Status prioritizes problems within its current page without changing public API pagination.
- Show actual HTTP outcome, method, measured latency and observed timestamp where relevant and available. Clearly distinguish no observations, stale observations, paused monitors and unavailable data from Down. Never invent measurements, represent missing values as zero or imply that a historical result is live.
- Preserve public/private boundaries. Never expose private endpoints, request configuration, credentials, raw response bodies or internal diagnostic material on public Status pages. Use bounded, sanitized diagnostics.
- Use progressive disclosure for advanced configuration. Keep required inputs, specific validation errors, save/cancel actions and recurring POST side-effect warnings obvious. Pair short scalar fields when space allows; long bodies, explanations and authentication controls need sufficient width. Token fields must remain write-only.

## Interaction and implementation

- Reuse repository-native Gleam rendering, CSS, SVGs and components. Prefer semantic HTML, native controls and server-rendered content over frontend dependencies. Introduce a dependency only when it materially improves usability, accessibility or maintainability and document the reason.
- All interactive controls must be keyboard reachable with a visible focus ring. Use proper headings, accessible names, form labels and tab order. Dialogs must support Escape/Cancel, sensible focus and focus restoration. Preserve working non-JavaScript fallbacks.
- Maintain WCAG AA contrast (4.5:1 for normal text, 3:1 for large text and necessary control boundaries); respect `prefers-reduced-motion`. Animations should explain feedback or changes, not delay access to data.
- Keep CSP protections unchanged. When editing the inline enhancement script in `src/pulsebeam/web/theme.gleam`, regenerate the exact SHA-256 hash and verify it with the public HTTP smoke test. Do not introduce unsafe-inline scripts or broaden the policy for visual code.
- Fit desktop, tablet and phone without page-wide horizontal scrolling. A genuinely wide table may scroll within a labeled, keyboard-accessible container. Ensure long service names, timestamps, payloads and errors wrap without breaking layout.

## Changing the system

Reuse established tokens and components first. Add a shared component or token only for a repeated need that the existing system cannot serve cleanly. Explain any deliberate departure in the PR, update this document and the visual system where applicable, and verify all affected views. Do not redesign unrelated parts opportunistically or copy assets/layouts from reference projects.

## Acceptance checklist

- [ ] Dark-only appearance is consistent on Status, My Pulsebeam, detail/history and relevant forms; OS light preference and legacy storage cannot override it.
- [ ] Validate the real application at 1440, 768, 390 and 320 CSS pixels: no page overflow, clipped critical values or inaccessible actions.
- [ ] Check keyboard navigation, focus, dialog open/close and Escape/Cancel, reduced motion and contrast.
- [ ] Verify success/failure, stale, no-data, paused, loading/error/empty states as applicable, including long names and missing values; no private or sensitive content leaks.
- [ ] Test relevant create/edit flows, validation and errors through real HTTP/browser entry points, plus repository formatting, compile, tests and HTTP smoke tests.
- [ ] Refresh affected README screenshots using real app rendering with an isolated database and fictional services/check history. Never use production data, secrets or fabricated mockups as evidence of implementation. Inspect captured screenshots and keep alternative text accurate.
