// Connects the menu bar, the wine and the exhibits.
const $ = (selector) => document.querySelector(selector);
const still = matchMedia("(prefers-reduced-motion: reduce)").matches;

// The menu bar.
const icons = $("#icons"), strip = $("#strip"), dots = $("#dots"), menu = $("#menu"), clock = $("#clock");
const button = (item, size) => {
  const element = document.createElement("button");
  element.type = "button";
  element.className = "flex h-9 cursor-pointer items-center gap-2 rounded-md px-[7px] whitespace-nowrap outline-cream hover:bg-white/15 focus-visible:outline-2";
  element.innerHTML = `${bar.glyph(item, size)}<span class="text-[14px]"></span>`;
  element.addEventListener("click", () => bar.state.open || bar.state.hidden.has(item.key) ? openMenu(item.key) : bar.hide(item.key));
  return element;
};
const slots = new Map(bar.items.map((item) => {
  const slot = document.createElement("li"), inside = button(item, 18), below = document.createElement("li"), lower = button(item, 18);
  slot.className = "shrink-0 overflow-hidden transition-[max-width,opacity] duration-300 motion-reduce:transition-none";
  slot.append(inside);
  below.append(lower);
  icons.append(slot);
  strip.append(below);
  return [item.key, { slot, inside, below, lower }];
}));
const openMenu = (key) => bar.change((s) => { s.menu = s.menu === key ? null : key; });

// The wine rests below the buttons, with room for a splash.
const pool = wine($("#wine"), { top: (height) => Math.min(height - 130, Math.max(height * 0.6, $("#pitch").offsetHeight + 56)) });
const poolBox = () => $("#wine").getBoundingClientRect();

const render = () => {
  const { state } = bar;
  for (const item of bar.items) {
    const { slot, inside, below, lower } = slots.get(item.key), where = bar.place(item.key), text = state.rules.get(item.key) ?? "";
    const shown = where === "bar";
    slot.classList.toggle("max-w-0", !shown);
    slot.classList.toggle("opacity-0", !shown);
    slot.classList.toggle("max-w-56", shown);
    slot.inert = !shown;
    if (text || !shown) inside.lastChild.textContent = text; else inside.lastChild.textContent = "";
    inside.lastChild.hidden = !text;
    const action = state.hidden.has(item.key) || state.open ? "Open the menu of" : "Hide";
    inside.setAttribute("aria-label", `${action} ${item.name}${text ? `, ${text}` : ""}`);
    inside.title = `${action} ${item.name}`;
    lower.setAttribute("aria-label", `Open the menu of ${item.name}`);
    lower.title = item.name;
    below.hidden = where !== "strip";
  }
  strip.classList.toggle("hidden", !bar.items.some((item) => bar.place(item.key) === "strip"));
  strip.classList.toggle("flex", !strip.classList.contains("hidden"));
  dots.setAttribute("aria-expanded", String(state.open));
  dots.setAttribute("aria-label", state.open ? "Hide the icons again" : "Show hidden icons");
  $("#notch").classList.toggle("lg:block", state.notch);
  document.querySelectorAll("[data-notch]").forEach((choice) => choice.setAttribute("aria-pressed", String(choice.dataset.notch === String(state.notch))));

  const chosen = bar.items.find((item) => item.key === state.menu);
  menu.classList.toggle("hidden", !chosen);
  if (chosen) {
    menu.innerHTML = `<p class="px-2.5 py-1.5 font-semibold">${chosen.name}</p><p class="border-t border-cream/20 px-2.5 pt-2 pb-1.5 text-[14px] text-cream/85">Its own menu opens here, as if you'd clicked the icon.</p>`;
    const parts = slots.get(chosen.key), from = (bar.place(chosen.key) === "strip" ? parts.lower : bar.place(chosen.key) === "bar" ? parts.inside : dots).getBoundingClientRect();
    const low = bar.place(chosen.key) === "strip" ? strip.getBoundingClientRect().bottom + 6 : 48;
    menu.style.left = `${Math.max(8, Math.min(innerWidth - 216, from.left - 20))}px`;
    menu.style.top = `${low}px`;
  }
  tellTime();
};
const tellTime = () => {
  const minutes = bar.state.clock, now = new Date();
  const [hour, minute] = minutes === null ? [now.getHours(), now.getMinutes()] : [Math.floor(minutes / 60), minutes % 60];
  clock.textContent = `${((hour + 11) % 12) + 1}:${String(minute).padStart(2, "0")}`;
};

bar.listen((before) => {
  const box = poolBox();
  for (const item of bar.items) {
    const was = before.get(item.key), is = bar.place(item.key), { inside, lower } = slots.get(item.key);
    if (was !== "wine" && is === "wine") {
      const from = (was === "strip" ? lower : inside).getBoundingClientRect();
      pool.drop(item, Math.max(30, Math.min(box.width - 30, from.left + from.width / 2 - box.left)));
    }
    if (was === "wine" && is !== "wine") pool.lift(item.key, dots.getBoundingClientRect().left - box.left);
  }
  render();
  if (still) pool.settle(3);
});
pool.listen((key) => bar.show(key));
dots.addEventListener("click", (event) => {
  if (!event.altKey) return bar.toggle();
  $("#search").focus();
});
document.addEventListener("keydown", (event) => {
  if (event.key === "Escape" && (bar.state.menu || bar.state.open)) bar.change((s) => { s.menu = null; s.open = false; });
});
document.addEventListener("click", (event) => {
  if (bar.state.menu && !event.target.closest("header, #search, #found, #shell, #tries")) bar.change((s) => { s.menu = null; });
});
document.querySelectorAll("[data-notch]").forEach((choice) =>
  choice.addEventListener("click", () => bar.change((s) => { s.notch = choice.dataset.notch === "true"; s.open = true; s.menu = null; })));

// Search.
const search = $("#search"), found = $("#found");
const pick = (key) => bar.change((s) => { s.open = true; s.menu = key; });
search.addEventListener("input", () => {
  found.replaceChildren(...bar.find(search.value).slice(0, 2).map((item, index) => {
    const row = document.createElement("li"), choice = document.createElement("button");
    choice.type = "button";
    choice.className = `flex w-full cursor-pointer items-center gap-3 rounded-lg px-3 py-2 text-left outline-cream hover:bg-white/15 focus-visible:outline-2 ${index ? "" : "bg-white/15"}`;
    choice.innerHTML = `${bar.glyph(item)}<span>${item.name}</span>`;
    choice.addEventListener("click", () => pick(item.key));
    row.append(choice);
    return row;
  }));
});
search.addEventListener("keydown", (event) => {
  const first = bar.find(search.value)[0];
  if (event.key === "Enter" && first) pick(first.key);
});

// A day at work.
const day = { from: 480, to: 1080, monitor: [[545, 750], [900, 1020]], events: [[600, 645, "Standup"], [870, 930, "Design review"]] };
const time = $("#time"), percent = (minute) => ((minute - day.from) / (day.to - day.from)) * 100;
const lane = (top, label, spans) =>
  `<p class="absolute left-3 text-[14px] font-semibold" style="top:${top}px">${label}</p>` +
  spans.map(([start, end, name = ""]) => `<i class="absolute h-7 overflow-hidden rounded-md bg-blush px-2 text-[13px] leading-7 font-semibold whitespace-nowrap text-ink not-italic" style="top:${top + 24}px;left:${percent(start)}%;width:${percent(end) - percent(start)}%"><span class="hidden lg:inline">${name}</span></i>`).join("");
$("#lanes").innerHTML = lane(4, "Calendar", day.events) + lane(74, "Monitor plugged in", day.monitor);
$("#hours").innerHTML = ["8 AM", "10", "12", "2", "4", "6 PM"].map((hour, index, all) => `<span class="absolute whitespace-nowrap ${index === 0 ? "" : index === all.length - 1 ? "-translate-x-full" : "-translate-x-1/2"}" style="left:${index * 20}%">${hour}</span>`).join("");
const live = (at) => {
  const event = day.events.find(([start, end]) => at >= start - 10 && at < end);
  const plugged = day.monitor.some(([start, end]) => at >= start && at < end);
  const rules = new Map();
  if (event) rules.set("calendar", at < event[0] ? `${event[2]} in ${event[0] - at}m` : event[2]);
  if (plugged) rules.set("docker", "");
  return { event, plugged, rules };
};
const goTo = (at) => {
  const { event, plugged, rules } = live(at);
  const words = [
    event && (at < event[0] ? `${event[2]} is coming up, so your calendar shows.` : `You're in ${event[2] === "Standup" ? "standup" : "a design review"}, so your calendar stays.`),
    plugged && "You're at your desk, so Docker shows.",
  ].filter(Boolean);
  $("#now").textContent = words.join(" ") || "Nothing needs you. Your menu bar stays quiet.";
  document.querySelectorAll("[data-rule]").forEach((card) => card.toggleAttribute("data-on", rules.has(card.dataset.rule)));
  bar.change((s) => { s.clock = at; s.rules = rules; s.open = false; s.menu = null; });
};
const autoplay = { frame: 0 };
const stopDay = () => cancelAnimationFrame(autoplay.frame);
time.addEventListener("input", () => { stopDay(); goTo(Number(time.value)); });
time.addEventListener("pointerdown", stopDay);
new IntersectionObserver(([entry], watcher) => {
  if (!entry.isIntersecting) return;
  watcher.disconnect();
  if (still) { time.value = "592"; return goTo(592); }
  const start = performance.now();
  const play = (now) => {
    const at = Math.min(day.to, Math.round(day.from + Math.max(0, now - start) / 22));
    if (String(at) !== time.value) { time.value = String(at); goTo(at); }
    if (at < day.to) autoplay.frame = requestAnimationFrame(play);
  };
  goTo(day.from);
  autoplay.frame = requestAnimationFrame(play);
}, { threshold: 0.6 }).observe(time);
// Away from the day, the bar goes back to the real time.
new IntersectionObserver(([entry]) => {
  if (entry.isIntersecting || bar.state.clock === null) return;
  stopDay();
  bar.change((s) => { s.clock = null; s.rules = new Map(); });
}, { rootMargin: "-64px 0px 0px" }).observe($("#rules"));

// `som`, on this page's menu bar.
const output = $("#output"), line = $("#command-line");
const describe = (item) => `${(bar.state.hidden.has(item.key) ? "hidden" : "visible").padEnd(9)}${item.name.padEnd(16)}${item.id}`;
const commands = {
  help: () => "som list                  every icon, and where it belongs\nsom set <icon> <section>  visible or hidden\nsom click <icon>          open its menu, hidden or not\nsom show | hide           click the dots",
  list: () => bar.items.map(describe).join("\n"),
  show: () => { bar.toggle(true); return "state: revealed"; },
  hide: () => { bar.toggle(false); return "state: hidden"; },
  click: (query) => one(query, (item) => { pick(item.key); return `opened ${item.name}`; }),
  set: (query, section) => one(query, (item) => {
    if (section !== "visible" && section !== "hidden") return "bad_request: set needs a section, visible or hidden";
    bar[section === "hidden" ? "hide" : "show"](item.key);
    return describe(item);
  }),
};
const one = (query = "", run) => {
  const matches = bar.find(query);
  if (!matches.length) return `not_found: no menu bar item matches "${query}"`;
  return matches.length > 1 ? `ambiguous: "${query}" matches ${matches.map((item) => item.name).join(", ")}` : run(matches[0]);
};
const execute = (text) => {
  const [program, name = "help", ...rest] = text.trim().split(/\s+/);
  const reply = program !== "som" ? `command not found: ${program}. This shell only knows som.` : Object.hasOwn(commands, name) ? commands[name](...rest) : `unknown command: ${name}. Try som help.`;
  const asked = document.createElement("span");
  asked.className = "text-blush";
  asked.textContent = `$ ${text}\n`;
  output.append(asked, `${reply}\n`);
  output.scrollTop = output.scrollHeight;
};
$("#shell").addEventListener("submit", (event) => {
  event.preventDefault();
  if (line.value.trim()) execute(line.value);
  line.value = "";
});
$("#tries").append(...["som list", "som set music visible", "som click vpn", "som set stats hidden", "som show"].map((text) => {
  const suggestion = document.createElement("button");
  suggestion.type = "button";
  suggestion.className = "cursor-pointer rounded-full border border-cream/40 px-3 py-1 text-[13px] outline-cream hover:bg-cream hover:text-ink focus-visible:outline-2";
  suggestion.textContent = text;
  suggestion.addEventListener("click", () => execute(text));
  return suggestion;
}));

document.querySelectorAll("[data-copy]").forEach((copy) => {
  const label = copy.textContent;
  copy.addEventListener("click", async () => {
    const source = document.getElementById(copy.dataset.copy);
    const copied = await navigator.clipboard.writeText(source.textContent).then(() => true, () => false);
    if (!copied) getSelection().selectAllChildren(source);
    copy.textContent = copied ? "Copied" : "Press Command-C";
    setTimeout(() => { copy.textContent = label; }, 2000);
  });
});

// It opens with a crowded bar, and then the icons nobody needs fall out of it.
const extras = bar.items.filter((item) => !["stats", "wifi"].includes(item.key));
render();
setInterval(tellTime, 10_000);
addEventListener("resize", () => { pool.resize(); if (still) pool.draw(); });
document.fonts.load('500 14px "Spline Sans Mono"').finally(() => {
  pool.resize();
  if (still) {
    bar.change((s) => extras.forEach(({ key }) => s.hidden.add(key)));
    return execute("som list");
  }
  pool.run();
  extras.forEach((item, index) => setTimeout(() => bar.hide(item.key), 1100 + index * 110));
  setTimeout(() => execute("som list"), 1100 + extras.length * 110);
});
