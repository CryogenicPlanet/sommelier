// A pool of wine, drawn in characters, that icons fall into and float on.
// The surface is a row of springs. Icons are discs with gravity, buoyancy and collisions.
// `top` says how far down the canvas the surface rests.
const wine = (canvas, { top = (height) => height * 0.62, seed = 7 } = {}) => {
  const context = canvas.getContext("2d");
  const ramp = " .·:-=+*#%";
  const cell = { w: 10, h: 15 }, step = 1 / 60, radius = 23;
  let size = { w: 0, h: 0, rest: 0, ratio: 1 }, heights = [], speeds = [], atlas = null, clock = 0, state = seed;
  let bodies = [], drops = [], held = null, hovered = null;
  const pointer = { x: -999, y: -999, vx: 0, vy: 0, moved: 0 };
  const random = () => (state = (state * 16807) % 2147483647) / 2147483647;
  const gap = 8;
  const rest = () => size.rest;
  const column = (x) => Math.max(0, Math.min(heights.length - 1, Math.round(x / gap)));
  const swell = (x) => Math.sin(x * 0.011 + clock * 1.1) * 4 + Math.sin(x * 0.023 - clock * 0.8) * 2.5;
  const surface = (x) => rest() + (heights[column(x)] ?? 0) + swell(x);

  const buildAtlas = () => {
    const sheet = document.createElement("canvas");
    sheet.width = ramp.length * cell.w * size.ratio;
    sheet.height = cell.h * size.ratio;
    const pen = sheet.getContext("2d");
    pen.scale(size.ratio, size.ratio);
    pen.font = '500 14px "Spline Sans Mono", monospace';
    pen.textAlign = "center";
    pen.textBaseline = "middle";
    pen.fillStyle = "#ffa9b4";
    [...ramp].forEach((c, i) => pen.fillText(c, (i + 0.5) * cell.w, cell.h / 2));
    atlas = sheet;
  };

  const resize = () => {
    const box = canvas.getBoundingClientRect();
    const last = size;
    size = { w: box.width, h: box.height, rest: top(box.height), ratio: Math.min(devicePixelRatio || 1, 2) };
    canvas.width = size.w * size.ratio;
    canvas.height = size.h * size.ratio;
    const count = Math.ceil(size.w / gap) + 1;
    heights = Array.from({ length: count }, () => 0);
    speeds = Array.from({ length: count }, () => 0);
    bodies.forEach((body) => { body.x *= last.w ? size.w / last.w : 1; });
    buildAtlas();
  };

  const splash = (x, force) => {
    const middle = column(x);
    for (let i = -4; i <= 4; i++) {
      const at = middle + i;
      if (at >= 0 && at < speeds.length) speeds[at] += force * Math.cos((i / 5) * (Math.PI / 2));
    }
    const count = Math.min(16, Math.floor(Math.abs(force) / 26));
    for (let i = 0; i < count; i++)
      drops.push({ x: x + (random() - 0.5) * 30, y: surface(x) - 4, vx: (random() - 0.5) * 260, vy: -120 - random() * Math.abs(force) * 0.9, c: ramp[4 + Math.floor(random() * 6)] });
  };

  const tick = () => {
    clock += step;
    for (let i = 0; i < heights.length; i++) speeds[i] += -heights[i] * 26 * step - speeds[i] * 1.5 * step;
    for (let pass = 0; pass < 3; pass++)
      for (let i = 0; i < heights.length; i++) {
        const left = heights[i - 1] ?? heights[i], right = heights[i + 1] ?? heights[i];
        speeds[i] += (left + right - 2 * heights[i]) * 210 * step;
      }
    for (let i = 0; i < heights.length; i++) heights[i] = Math.max(-70, Math.min(70, heights[i] + speeds[i] * step));

    for (const body of bodies) {
      if (body === held) {
        body.vx = (pointer.x - body.x) * 14;
        body.vy = (pointer.y - body.y) * 14;
      } else if (body.leaving) {
        body.vx += ((body.target - body.x) * 9 - body.vx * 3) * step * 4;
        body.vy = Math.max(-1500, body.vy - 3600 * step);
      } else {
        const under = Math.max(0, Math.min(1, (body.y + radius - surface(body.x)) / (radius * 2)));
        const slope = surface(body.x + 14) - surface(body.x - 14);
        body.vy += (1500 - under * body.lift) * step;
        body.vx += (-slope * 9 * under + Math.sin(clock * 0.5 + body.phase) * 14 * under) * step;
        const drag = Math.exp(-under * 4.5 * step);
        body.vx *= drag;
        body.vy *= drag;
      }
      body.x += body.vx * step;
      body.y += body.vy * step;
      // One splash for each fall. If bobbing splashed too, the pool would never settle.
      const wet = body.y > surface(body.x);
      if (wet && !body.wet) splash(body.x, Math.min(420, Math.abs(body.vy) * 0.55));
      body.wet = wet || (body.wet && body !== held && body.y > rest() - 90);
      if (!body.leaving) {
        if (body.x < radius || body.x > size.w - radius) body.vx *= -0.5;
        body.x = Math.max(radius, Math.min(size.w - radius, body.x));
        body.y = Math.min(size.h - radius, body.y);
        body.tilt += (body.vx * 0.002 - body.tilt) * 0.08;
      }
    }
    for (let a = 0; a < bodies.length; a++)
      for (let b = a + 1; b < bodies.length; b++) {
        const one = bodies[a], two = bodies[b];
        if (one.leaving || two.leaving) continue;
        const dx = two.x - one.x, dy = two.y - one.y, far = Math.hypot(dx, dy) || 1, overlap = radius * 2 + 3 - far;
        if (overlap <= 0) continue;
        const px = (dx / far) * overlap * 0.25, py = (dy / far) * overlap * 0.25;
        one.x -= px; one.y -= py; two.x += px; two.y += py;
        one.vx -= px * 9; two.vx += px * 9;
      }
    bodies = bodies.filter((body) => !(body.leaving && body.y < -radius));
    drops.forEach((drop) => { drop.vy += 1300 * step; drop.x += drop.vx * step; drop.y += drop.vy * step; });
    drops = drops.filter((drop) => drop.y < surface(drop.x) + 6);
  };

  const draw = () => {
    context.setTransform(size.ratio, 0, 0, size.ratio, 0, 0);
    context.clearRect(0, 0, size.w, size.h);
    const body = context.createLinearGradient(0, rest() - 30, 0, size.h);
    body.addColorStop(0, "#c22a50");
    body.addColorStop(1, "#8f1537");
    context.beginPath();
    context.moveTo(0, size.h);
    for (let x = 0; x <= size.w + gap; x += gap) context.lineTo(x, surface(x));
    context.lineTo(size.w, size.h);
    context.closePath();
    context.fillStyle = body;
    context.fill();

    // The current: two slow swirls folded into each other, shaded by how dense a character is.
    const { ratio } = size, first = Math.floor((rest() - 80) / cell.h), rows = Math.ceil(size.h / cell.h), columns = Math.ceil(size.w / cell.w);
    for (let col = 0; col < columns; col++) {
      const x = (col + 0.5) * cell.w, edge = surface(x);
      for (let row = first; row < rows; row++) {
        const y = (row + 0.5) * cell.h, depth = y - edge;
        if (depth < 5) continue;
        const fold = Math.sin(y * 0.021 + clock * 0.35 + Math.sin(x * 0.006 - clock * 0.2) * 2.2) * 1.7;
        const swirl = Math.sin(x * 0.0135 + fold + clock * 0.3) + Math.sin(y * 0.034 - x * 0.0065 + fold * 1.3 - clock * 0.45);
        const near = Math.abs(heights[column(x)] ?? 0) * 0.03 * Math.exp(-depth / 70);
        const value = Math.max(0, Math.min(0.999, (swirl + 2) / 4 + near + (depth < 22 ? 0.18 : 0)));
        const index = Math.floor(value * ramp.length);
        if (!index) continue;
        context.globalAlpha = 0.12 + value * 0.6;
        context.drawImage(atlas, index * cell.w * ratio, 0, cell.w * ratio, cell.h * ratio, col * cell.w, row * cell.h, cell.w, cell.h);
      }
    }
    context.globalAlpha = 1;
    context.font = '600 17px "Spline Sans Mono", monospace';
    context.textAlign = "center";
    context.fillStyle = "#c22a50";
    drops.forEach((drop) => context.fillText(drop.c, drop.x, drop.y));

    for (const item of bodies) {
      const hot = item === hovered || item === held;
      context.save();
      context.translate(item.x, item.y);
      context.rotate(item.tilt);
      context.beginPath();
      context.arc(0, 0, radius, 0, 7);
      context.fillStyle = hot ? "#ffffff" : "#fff1e6";
      context.fill();
      context.lineWidth = 2;
      context.strokeStyle = "#35060f";
      context.stroke();
      context.scale(0.96, 0.96);
      context.translate(-12, -12);
      context.lineCap = context.lineJoin = "round";
      context.stroke(item.shape);
      context.restore();
      if (hot) {
        context.font = '600 14px "Instrument Sans", sans-serif';
        const width = context.measureText(item.name).width + 20;
        const x = Math.max(width / 2 + 4, Math.min(size.w - width / 2 - 4, item.x));
        context.fillStyle = "#35060f";
        context.beginPath();
        context.roundRect(x - width / 2, item.y - radius - 36, width, 27, 7);
        context.fill();
        context.fillStyle = "#fff1e6";
        context.fillText(item.name, x, item.y - radius - 18);
      }
    }
  };

  const hit = (x, y) => bodies.find((body) => !body.leaving && Math.hypot(body.x - x, body.y - y) < radius + 5) ?? null;
  const drop = (item, x, y = -radius) => {
    bodies = bodies.filter((body) => body.key !== item.key);
    bodies.push({ key: item.key, name: item.name, shape: new Path2D(item.path), x, y, vx: (random() - 0.5) * 220, vy: 60 + random() * 160, lift: 2500 + random() * 700, phase: random() * 7, tilt: (random() - 0.5) * 0.8, leaving: false, target: x, wet: false });
  };
  const lift = (key, target) => bodies.forEach((body) => { if (body.key === key) Object.assign(body, { leaving: true, target }); });

  // `onPick` hears about an icon that was clicked, or thrown up out of the pool.
  const listen = (onPick) => {
    const track = (event) => {
      const box = canvas.getBoundingClientRect();
      const x = event.clientX - box.left, y = event.clientY - box.top;
      Object.assign(pointer, { vx: x - pointer.x, vy: y - pointer.y, moved: pointer.moved + Math.hypot(x - pointer.x, y - pointer.y), x, y });
    };
    canvas.addEventListener("pointermove", (event) => {
      track(event);
      hovered = held ?? hit(pointer.x, pointer.y);
      canvas.style.cursor = held ? "grabbing" : hovered ? "grab" : "";
      const depth = pointer.y - surface(pointer.x);
      if (!held && depth > -16 && depth < 90) speeds[column(pointer.x)] += Math.max(-60, Math.min(60, pointer.vy * 5 + Math.abs(pointer.vx) * 1.4));
    });
    canvas.addEventListener("pointerdown", (event) => {
      track(event);
      pointer.moved = 0;
      held = hit(pointer.x, pointer.y);
      if (held) { canvas.setPointerCapture(event.pointerId); event.preventDefault(); }
      else if (pointer.y > surface(pointer.x)) splash(pointer.x, 260);
    });
    const release = () => {
      const body = held;
      held = null;
      if (body && (pointer.moved < 6 || body.y < radius)) onPick(body.key);
    };
    canvas.addEventListener("pointerup", release);
    canvas.addEventListener("pointercancel", () => { held = null; });
    canvas.addEventListener("pointerleave", () => { if (!held) hovered = null; });
    canvas.addEventListener("touchstart", (event) => { if (held) event.preventDefault(); }, { passive: false });
  };

  const settle = (seconds) => { for (let t = 0; t < seconds; t += step) tick(); draw(); };
  const run = () => {
    let last = 0, spare = 0, seen = true;
    new IntersectionObserver(([entry]) => { seen = entry.isIntersecting; }).observe(canvas);
    const frame = (now) => {
      spare = Math.min(0.05, spare + (now - last) / 1000);
      last = now;
      if (seen) {
        while (spare >= step) { tick(); spare -= step; }
        draw();
      }
      requestAnimationFrame(frame);
    };
    requestAnimationFrame(frame);
  };
  resize();
  return { drop, lift, listen, settle, run, resize, draw };
};
