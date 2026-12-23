// Draws the wine glass, in a 440 by 540 space with the rim centered at x = 220.
// `level` runs from 0 (empty) to 1 (full). `pour` is how far the falling letters have moved.
const glass = (() => {
  const center = 220, rim = 116, bottom = 416, full = 236, foot = 506;
  const cell = 9.6, line = 17;
  const words =
    "docker tailscale battery focus bluetooth calendar notes monitor clipboard music vpn backup weather timer sync chat keyboard volume camera screenshots windows passwords translate updates network printer display ";
  const falling = [..."mail  games "], step = 18.5;

  // The bowl, as half its width at each height.
  const curve = Array.from({ length: 400 }, (_, i) => {
    const t = i / 399, u = 1 - t;
    const mix = (a, b, c, d) => u ** 3 * a + 3 * u * u * t * b + 3 * u * t * t * c + t ** 3 * d;
    return { half: mix(134, 178, 156, 0), y: mix(rim, 270, bottom, bottom) };
  });
  const half = (y) => curve.reduce((a, b) => (Math.abs(b.y - y) < Math.abs(a.y - y) ? b : a)).half;

  // Rows are worked out once, so each name stays put while the level changes.
  let letter = 0;
  const rows = [];
  for (let y = full; y < bottom - 6; y += line) {
    const count = Math.floor((half(y) * 2 - 22) / cell);
    const depth = (y - full) / (bottom - full);
    const color = `rgb(${255 - 45 * depth} ${104 - 62 * depth} ${134 - 56 * depth})`;
    const text = Array.from({ length: count }, () => (y === full ? "~" : words[letter++ % words.length]));
    rows.push({ y, color, text });
  }

  return (context, { level = 1, pour = 0, stream = 1 } = {}) => {
    const put = (text, x, y, color, alpha = 1) => {
      context.globalAlpha = alpha;
      context.fillStyle = color;
      context.fillText(text, x, y);
    };
    context.font = '400 16px "IBM Plex Mono", monospace';
    context.textAlign = "center";
    context.textBaseline = "middle";

    const surface = Math.round((1 - level) * (rows.length - 1));
    rows.slice(surface).forEach((row, i) => {
      row.text.forEach((c, j) => put(i ? c : "~", center + (j - (row.text.length - 1) / 2) * cell, row.y, row.color));
    });

    const outline = "#8fa6ee";
    for (let y = rim; y < bottom - 10; y += line) {
      const lean = half(y + line / 2) - half(y - line / 2);
      const [left, right] = Math.abs(lean) < 5 ? "||" : lean < 0 ? "\\/" : "/\\";
      put(left, center - half(y), y, outline);
      put(right, center + half(y), y, outline);
    }
    for (let i = -5; i <= 5; i++) put("_", center + i * cell, bottom - 7, outline);
    for (let y = bottom + 12; y < foot; y += line) put("|", center, y, outline);
    for (let i = -9; i <= 9; i++) put("_", center + i * cell, foot, outline);

    const stars = [[-half(rim), rim - 12, 3], [half(rim), rim - 12, 3], [-half(270), 270, 2.4], [half(270), 270, 4], [0, bottom + 2, 3], [-96, foot + 6, 2.4], [96, foot + 6, 3.6]];
    context.globalAlpha = 1;
    context.fillStyle = "#ece6dc";
    for (const [x, y, radius] of stars) {
      context.beginPath();
      context.arc(center + x, y, radius, 0, 7);
      context.fill();
    }

    const span = falling.length * step;
    falling.forEach((c, i) => {
      const drop = (((i * step + pour * span) % span) + span) % span;
      const y = 28 + drop;
      if (y < rows[surface].y - 12) put(c, center + Math.sin((drop / step) * 1.1) * 9, y, "#ff7d98", stream * Math.min(1, 0.5 + (drop / step) * 0.08));
    });
  };
})();
