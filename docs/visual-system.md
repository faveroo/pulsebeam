# Pulsebeam visual system

Pulsebeam is an operator console, not a marketing dashboard. It uses a single
dark theme even when a browser or system requests a light appearance. All UI changes must follow the [design guidelines](design-guidelines.md).

## Design direction

- Graphite canvas and a closely related surface; thin neutral borders separate
  panels, measurements, and rows. Corners are small, with no decorative gradients.
- A restrained blue accent identifies navigation, focus, and actions. Green,
  red, and amber indicate operational states, never arbitrary decoration.
- Private monitors are sorted by attention needed, not simply by name. At wider
  widths, the inventory shares a single visible header for service, state, HTTP,
  latency, and timestamp columns. Narrow screens retain the same labels in each row.
- Text and SVGs complement status color; measurements use tabular, monospaced
  numerals. Keyboard focus, browser-native controls, and reduced-motion preferences
  are preserved. The fixed dark palette does not require JavaScript.

## Design references

The following public concepts informed the hierarchy and visual density, but no
assets or exact layouts were imported:

- [Uptime – Infrastructure Monitoring Dashboard](https://dribbble.com/shots/27614052-Uptime-Infrastructure-Monitoring-Dashboard),
  Ananto Nugroho Putra / Korsa: dark graphite, system health and status-focused metrics.
- [Observability Platform Dashboard UI Design](https://dribbble.com/shots/27684826-Observability-Platform-Dashboard-UI-Design),
  Purrweb: dense operational evidence, contextual diagnostics, and restrained status colors.
- [Cloud Monitoring Dashboard](https://dribbble.com/shots/26153545-Cloud-Monitoring-Dashboard),
  Delbueno: technical rows and direct numerical measurements; Pulsebeam uses its own
  service inventory and response history.
