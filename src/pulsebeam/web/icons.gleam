/// Small line icons owned by PulseBeam. Icons accompany a visible label.
pub type Icon {
  Pulse
  Grid
  Lock
  Server
  ArrowRight
  ArrowLeft
  ArrowUp
  ArrowDown
  Pause
  CircleMinus
  Plus
  Edit
  Gauge
  Clock
  Activity
  Bell
  Star
  Check
  Alert
  Message
  User
  Logout
}

pub fn svg(icon: Icon) -> String {
  let drawing = case icon {
    Pulse -> "<path d='M2 12h4l3-7 4 14 3-7h6'/>"
    Grid ->
      "<rect x='3' y='3' width='7' height='7' rx='1'/><rect x='14' y='3' width='7' height='7' rx='1'/><rect x='3' y='14' width='7' height='7' rx='1'/><rect x='14' y='14' width='7' height='7' rx='1'/>"
    Lock ->
      "<rect x='4' y='11' width='16' height='10' rx='2'/><path d='M8 11V7a4 4 0 1 1 8 0v4m-4 4v2'/>"
    Server ->
      "<rect x='3' y='4' width='18' height='6' rx='2'/><rect x='3' y='14' width='18' height='6' rx='2'/><path d='M7 7h.01M7 17h.01M11 7h6m-6 10h6'/>"
    ArrowRight -> "<path d='M4 12h15m-6-6 6 6-6 6'/>"
    ArrowLeft -> "<path d='M20 12H5m6 6-6-6 6-6'/>"
    ArrowUp -> "<path d='M12 20V4m-6 6 6-6 6 6'/>"
    ArrowDown -> "<path d='M12 4v16m-6-6 6 6 6-6'/>"
    Pause -> "<path d='M9 5v14m6-14v14' stroke-width='2.75'/>"
    CircleMinus -> "<circle cx='12' cy='12' r='9'/><path d='M8 12h8'/>"
    Edit -> "<path d='m15 6 3 3M5 15l-1 5 5-1L20 8a2.1 2.1 0 0 0-4-4L5 15z'/>"
    Plus -> "<path d='M12 5v14M5 12h14'/>"
    Gauge -> "<path d='M4 19a9 9 0 1 1 16 0H4zm8-2 4-5m-10 3h1m10 0h1'/>"
    Clock -> "<circle cx='12' cy='12' r='9'/><path d='M12 7v5l3 2'/>"
    Activity -> "<path d='M4 19h16M7 15v-3m5 3V5m5 10V9'/>"
    Bell -> "<path d='M5 17h14l-2-3V9a5 5 0 1 0-10 0v5l-2 3zm5 3h4'/>"
    Star ->
      "<path d='m12 3 2.8 5.7 6.2.9-4.5 4.4 1 6.2-5.5-3-5.5 3 1-6.2L3 9.6l6.2-.9L12 3z'/>"
    Check -> "<path d='m5 12 4 4L19 6'/>"
    Alert -> "<circle cx='12' cy='12' r='9'/><path d='M12 7v5m0 4h.01'/>"
    Message ->
      "<path d='M20 11.5a7.5 7.5 0 0 1-7.5 7.5H5l2.5-3A7.5 7.5 0 1 1 20 11.5Z'/>"
    User ->
      "<circle cx='12' cy='8' r='4'/><path d='M4 21v-2a8 8 0 0 1 16 0v2'/>"
    Logout ->
      "<path d='M10 4H5a1 1 0 0 0-1 1v14a1 1 0 0 0 1 1h5m4-12 4 4-4 4m-5-4h9'/>"
  }
  "<svg class='pb-icon' aria-hidden='true' focusable='false' viewBox='0 0 24 24' fill='none' stroke='currentColor' stroke-width='1.75' stroke-linecap='round' stroke-linejoin='round'>"
  <> drawing
  <> "</svg>"
}
