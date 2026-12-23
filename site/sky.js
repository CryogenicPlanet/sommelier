// Scatters stars over a canvas. Seeded, so every visit and every rebuild draws the same sky.
const sky = (canvas, { width, height, count = 150, cross = "#7f97e0", skip = () => false }) => {
  let seed = 26;
  const random = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  canvas.width = width * 2;
  canvas.height = height * 2;
  const context = canvas.getContext("2d");
  context.scale(2, 2);
  context.font = '400 16px "IBM Plex Mono", monospace';
  for (let i = 0; i < count; i++) {
    const x = random() * width, y = random() * height, plus = random() < 0.14, glow = random();
    if (skip(x, y)) continue;
    context.globalAlpha = plus ? 0.55 : 0.12 + glow * 0.25;
    context.fillStyle = plus ? cross : "#ece6dc";
    if (plus) context.fillText("+", x, y);
    else context.fillRect(x, y, 1.8, 1.8);
  }
};
