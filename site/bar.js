// The page's own menu bar. Every part of the page reads and changes this one, so what you see at the
// top is what Sommelier would do. Icon shapes are from Lucide (ISC license, lucide.dev).
const bar = (() => {
  const items = [
    ["docker", "Docker Desktop", "com.electron.dockerdesktop", "M22 7.7c0-.6-.4-1.2-.8-1.5l-6.3-3.9a1.72 1.72 0 0 0-1.7 0l-10.3 6c-.5.2-.9.8-.9 1.4v6.6c0 .5.4 1.2.8 1.5l6.3 3.9a1.72 1.72 0 0 0 1.7 0l10.3-6c.5-.3.9-1 .9-1.5ZM10 21.9V14L2.1 9.1M10 14l11.9-6.9M14 19.8v-8.1M18 17.5V9.4"],
    ["vpn", "VPN", "com.example.vpn", "M20 13c0 5-3.5 7.5-7.66 8.95a1 1 0 0 1-.67-.01C7.5 20.5 4 18 4 13V6a1 1 0 0 1 1-1c2 0 4.5-1.2 6.24-2.72a1.17 1.17 0 0 1 1.52 0C14.51 3.81 17 5 19 5a1 1 0 0 1 1 1z"],
    ["music", "Music", "com.example.music", "M9 18V5l12-2v13M3 18a3 3 0 1 0 6 0a3 3 0 1 0 -6 0M15 16a3 3 0 1 0 6 0a3 3 0 1 0 -6 0"],
    ["chat", "Chat", "com.example.chat", "M7.9 20A9 9 0 1 0 4 16.1L2 22Z"],
    ["mail", "Mail", "com.example.mail", "M4 4h16a2 2 0 0 1 2 2v12a2 2 0 0 1 -2 2h-16a2 2 0 0 1 -2 -2v-12a2 2 0 0 1 2 -2zM22 7l-8.97 5.7a1.94 1.94 0 0 1-2.06 0L2 7"],
    ["clipboard", "Clipboard", "com.example.clipboard", "M9 2h6a1 1 0 0 1 1 1v2a1 1 0 0 1 -1 1h-6a1 1 0 0 1 -1 -1v-2a1 1 0 0 1 1 -1zM16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2"],
    ["backup", "Backup", "com.example.backup", "M17.5 19H9a7 7 0 1 1 6.71-9h1.79a4.5 4.5 0 1 1 0 9Z"],
    ["focus", "Focus", "apple.focusmode", "M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9Z"],
    ["games", "Games", "com.example.games", "M6 11L10 11M8 9L8 13M15 12L15.01 12M18 10L18.01 10M17.32 5H6.68a4 4 0 0 0-3.978 3.59c-.006.052-.01.101-.017.152C2.604 9.416 2 14.456 2 16a3 3 0 0 0 3 3c1 0 1.5-.5 2-1l1.414-1.414A2 2 0 0 1 9.828 16h4.344a2 2 0 0 1 1.414.586L17 18c.5.5 1 1 2 1a3 3 0 0 0 3-3c0-1.545-.604-6.584-.685-7.258-.007-.05-.011-.1-.017-.151A4 4 0 0 0 17.32 5z"],
    ["timer", "Timer", "com.example.timer", "M10 2L14 2M12 14L15 11M4 14a8 8 0 1 0 16 0a8 8 0 1 0 -16 0"],
    ["screenshots", "Screenshots", "com.example.screenshots", "M14.5 4h-5L7 7H4a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2V9a2 2 0 0 0-2-2h-3l-2.5-3zM9 13a3 3 0 1 0 6 0a3 3 0 1 0 -6 0"],
    ["calendar", "Calendar", "com.cron.electron", "M8 2v4M16 2v4M5 4h14a2 2 0 0 1 2 2v14a2 2 0 0 1 -2 2h-14a2 2 0 0 1 -2 -2v-14a2 2 0 0 1 2 -2zM3 10h18"],
    ["stats", "System stats", "com.example.stats", "M22 12h-2.48a2 2 0 0 0-1.93 1.46l-2.35 8.36a.25.25 0 0 1-.48 0L9.24 2.18a.25.25 0 0 0-.48 0l-2.35 8.36A2 2 0 0 1 4.49 12H2"],
    ["wifi", "Wi-Fi", "apple.wifi", "M12 20h.01M2 8.82a15 15 0 0 1 20 0M5 12.859a10 10 0 0 1 14 0M8.5 16.429a5 5 0 0 1 7 0"],
  ].map(([key, name, id, path]) => ({ key, name, id, path }));

  const state = {
    hidden: new Set(), // where each icon belongs
    open: false, // the dots were clicked
    notch: false,
    rules: new Map(), // icons a rule is showing right now, with any text beside them
    clock: null, // a time of day, while the day is being scrubbed
    menu: null, // the icon whose menu is open
  };
  const listeners = [];
  const narrow = matchMedia("(max-width: 900px)");
  const usesStrip = () => state.notch || narrow.matches;
  const place = (key) =>
    !state.hidden.has(key) || state.rules.has(key) ? "bar" : !state.open ? "wine" : usesStrip() ? "strip" : "bar";

  const change = (edit) => {
    const before = new Map(items.map(({ key }) => [key, place(key)]));
    edit(state);
    listeners.forEach((listen) => listen(before));
  };
  narrow.addEventListener("change", () => change(() => {}));

  const find = (text) => {
    const query = text.trim().toLowerCase();
    return query ? items.filter((item) => item.name.toLowerCase().includes(query) || item.id.toLowerCase().includes(query)) : [];
  };
  const glyph = (item, size = 18) =>
    `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="${item.path}"/></svg>`;

  return {
    items, state, place, change, find, glyph, usesStrip,
    listen: (listener) => listeners.push(listener),
    hide: (key) => change((s) => { s.hidden.add(key); s.menu = null; }),
    show: (key) => change((s) => { s.hidden.delete(key); }),
    toggle: (open = !state.open) => change((s) => { s.open = open; s.menu = null; }),
  };
})();
