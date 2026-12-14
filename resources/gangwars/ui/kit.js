// The parts every page of the official server shares: the client's theme as CSS variables,
// the mark of a panel's title, a picker in place of a <select>, and small DOM helpers. The same file ships with modes,
// freeroam and gangwars: keep the copies identical.
(() => {
  const SVG = "http://www.w3.org/2000/svg";
  const root = document.documentElement;
  let theme = {
    color_line: 0x009dff,
    color_accent: 0xb548ff,
    glow: 1,
  };
  let markIds = 0;

  const rgb = (color) => `${(color >> 16) & 255} ${(color >> 8) & 255} ${color & 255}`;
  const hex = (color) => `#${color.toString(16).padStart(6, "0")}`;

  // Text on the middle of the gradient, as the client picks it: dark over a light middle.
  function onGradient(from, to) {
    const channel = (shift) => (((from >> shift) & 255) + ((to >> shift) & 255)) / 510;
    const luminance = 0.2126 * channel(16) ** 2.2 + 0.7152 * channel(8) ** 2.2 + 0.0722 * channel(0) ** 2.2;
    return luminance > 0.45 ? 0x05060a : 0xffffff;
  }

  function el(tag, className, text) {
    const node = document.createElement(tag);
    if (className) {
      node.className = className;
    }
    if (text !== undefined) {
      node.textContent = text;
    }
    return node;
  }

  function svg(tag, attrs, parent) {
    const node = document.createElementNS(SVG, tag);
    for (const [key, value] of Object.entries(attrs)) {
      node.setAttribute(key, String(value));
    }
    parent.append(node);
    return node;
  }

  // The logo's figure: the lower rail, a 45° step, the upper rail and a second rail back, meeting in the node. The
  // line comes out of the dark at the panel's edge.
  function drawMark(host) {
    const w = host.clientWidth;
    const h = host.clientHeight;
    host.replaceChildren();
    if (w <= 0 || h <= 0) {
      return;
    }
    const k = h / 24;
    const id = `mark${++markIds}`;
    const r = 7 * k;
    const up = 6 * k;
    const lo = 14 * k;
    const cy = 10 * k;
    const nx = w - r - 2 * k;
    const step = nx * 0.62;
    const rise = lo - up;
    const line = hex(theme.color_line);
    const accent = hex(theme.color_accent);
    const glow = Math.max(0, Math.min(1, theme.glow));
    const s = svg("svg", { width: w, height: h, viewBox: `0 0 ${w} ${h}` }, host);
    const defs = svg("defs", {}, s);
    const g = svg(
      "linearGradient",
      { id: `${id}g`, gradientUnits: "userSpaceOnUse", x1: 0, x2: w, y1: 0, y2: 0 },
      defs,
    );
    svg("stop", { offset: 0, "stop-color": line }, g);
    svg("stop", { offset: 1, "stop-color": accent }, g);
    const f = svg(
      "linearGradient",
      { id: `${id}f`, gradientUnits: "userSpaceOnUse", x1: 0, x2: 140 * k, y1: 0, y2: 0 },
      defs,
    );
    svg("stop", { offset: 0, "stop-color": "#fff", "stop-opacity": 0 }, f);
    svg("stop", { offset: 1, "stop-color": "#fff", "stop-opacity": 1 }, f);
    const m = svg(
      "mask",
      { id: `${id}k`, maskUnits: "userSpaceOnUse", x: -20, y: -20, width: w + 40, height: h + 40 },
      defs,
    );
    svg("rect", { x: -20, y: -20, width: w + 40, height: h + 40, fill: `url(#${id}f)` }, m);
    const upper = `M0,${lo} L${step},${lo} L${step + rise},${up} L${nx},${up}`;
    const lower = `M${step + rise * 1.5},${lo} L${nx},${lo}`;
    for (const [width, alpha] of [
      [12, 0.06 * glow],
      [7, 0.16 * glow],
      [2, 1],
    ]) {
      const common = { fill: "none", stroke: `url(#${id}g)`, "stroke-width": width * k, "stroke-opacity": alpha };
      svg("path", { ...common, d: upper, mask: `url(#${id}k)` }, s);
      svg("path", { ...common, d: lower }, s);
    }
    for (const [size, alpha] of [
      [2.9, 0.05],
      [2.1, 0.1],
      [1.5, 0.18],
    ]) {
      svg("circle", { cx: nx, cy, r: r * size, fill: accent, "fill-opacity": alpha * glow }, s);
    }
    svg("circle", { cx: nx, cy, r, fill: accent }, s);
    svg("circle", { cx: nx, cy, r: r * 0.76, fill: line }, s);
    svg("circle", { cx: nx, cy, r: r * 0.46, fill: "#fff" }, s);
  }

  const resized = new ResizeObserver((entries) => {
    for (const entry of entries) {
      drawMark(entry.target);
    }
  });

  /** Draws every `.mark` of the page, and again whenever one changes size. */
  function marks() {
    for (const host of document.querySelectorAll(".mark")) {
      resized.observe(host);
      drawMark(host);
    }
  }

  darqlinemp.onTheme((next) => {
    theme = next;
    const style = root.style;
    style.setProperty("--fs", String(next.font_size));
    style.setProperty("--text", rgb(next.color_text));
    style.setProperty("--name", rgb(next.color_name));
    style.setProperty("--time", rgb(next.color_time));
    style.setProperty("--line", rgb(next.color_line));
    style.setProperty("--accent", rgb(next.color_accent));
    style.setProperty("--on-gradient", rgb(onGradient(next.color_line, next.color_accent)));
    style.setProperty("--panel", rgb(next.color_panel));
    // A panel stays readable over a bright frame however light the theme makes the dark bars.
    style.setProperty("--panel-alpha", String(Math.max(next.opacity, 0.92)));
    style.setProperty("--glow", String(next.glow));
    root.classList.toggle("mono", next.font === "mono");
    marks();
  });

  // The open picker and its list. The list lives on the body: a panel's clip-path would cut it off at the panel's edge.
  let openPicker = null;
  let openList = null;

  function closePicker() {
    if (openPicker) {
      openPicker.classList.remove("open");
      openList.remove();
      openPicker = null;
      openList = null;
    }
  }

  document.addEventListener("pointerdown", (event) => {
    if (openPicker && !openPicker.contains(event.target) && !openList.contains(event.target)) {
      closePicker();
    }
  });
  window.addEventListener("resize", closePicker);
  document.addEventListener("scroll", closePicker, true);

  /**
   * A choice from a list that opens in place, for the pages' <select>s: the client draws no native popups. `options`
   * are `{ value, label, note?, why? }`; an option with `why` cannot be taken and says why. `onPick(value)` gets a new
   * choice. Arrows move through the open list, Enter takes the option, Backspace closes the list.
   */
  function picker({ options, value, onPick }) {
    const box = el("div", "picker");
    const field = el("button", "field");
    field.type = "button";
    const current = options.find((option) => option.value === value);
    field.append(el("span", "", current ? current.label : "Choose"));
    if (current?.note) {
      field.append(el("span", "value", current.note));
    }
    box.append(field);

    let active = -1;
    const rows = [];

    function highlight(index) {
      active = index;
      rows.forEach((row, i) => {
        row.classList.toggle("active", i === index);
      });
      rows[index]?.scrollIntoView({ block: "nearest" });
    }

    function take(option) {
      closePicker();
      if (!option.why && option.value !== value) {
        onPick(option.value);
      }
    }

    function open() {
      closePicker();
      const list = el("div", "picker-list");
      list.setAttribute("role", "listbox");
      rows.length = 0;
      options.forEach((option, i) => {
        const row = el("button", option.value === value ? "row selected" : "row");
        row.type = "button";
        row.disabled = Boolean(option.why);
        row.append(el("span", "", option.label));
        if (option.why || option.note) {
          row.append(el("span", "why", option.why || option.note));
        }
        row.addEventListener("click", () => take(option));
        row.addEventListener("pointerenter", () => highlight(i));
        rows.push(row);
        list.append(row);
      });
      const rect = field.getBoundingClientRect();
      list.style.left = `${rect.left}px`;
      list.style.minWidth = `${rect.width}px`;
      document.body.append(list);
      // Below the field, or above it when the screen ends first.
      const gap = 4;
      if (window.innerHeight - rect.bottom < list.offsetHeight + gap && rect.top > window.innerHeight - rect.bottom) {
        list.style.bottom = `${window.innerHeight - rect.top + gap}px`;
      } else {
        list.style.top = `${rect.bottom + gap}px`;
      }
      openPicker = box;
      openList = list;
      box.classList.add("open");
      highlight(Math.max(0, options.indexOf(current)));
    }

    field.addEventListener("click", () => (openPicker === box ? closePicker() : open()));
    box.addEventListener("keydown", (event) => {
      if (openPicker !== box) {
        if (event.key === "ArrowDown" || event.key === "Enter" || event.key === " ") {
          event.preventDefault();
          open();
        }
        return;
      }
      const steps = { ArrowDown: 1, ArrowUp: -1 };
      if (event.key in steps) {
        event.preventDefault();
        highlight((active + steps[event.key] + rows.length) % rows.length);
      } else if (event.key === "Enter" || event.key === " ") {
        event.preventDefault();
        if (options[active]) {
          take(options[active]);
        }
      } else if (event.key === "Backspace") {
        event.preventDefault();
        event.stopPropagation();
        closePicker();
        field.focus();
      }
    });
    return box;
  }

  /** `m:ss` for a number of seconds. */
  const clock = (seconds) => `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;

  /** "1 player", "3 players". */
  const count = (n, word) => `${n} ${word}${n === 1 ? "" : "s"}`;

  /**
   * Puts one node per item into `box`, in order, keeping the node of an item whose key it already shows:
   * `render(item, node)` fills `node`, or a new one when `node` is undefined, and returns it. A snapshot that arrives
   * between the press and the release of a button then leaves the button in place, and its click still counts.
   */
  function keyed(box, items, key, render) {
    const old = new Map();
    for (const node of box.children) {
      old.set(node.dataset.key, node);
    }
    const nodes = items.map((item) => {
      const name = String(key(item));
      const node = render(item, old.get(name));
      node.dataset.key = name;
      old.delete(name);
      return node;
    });
    for (const node of old.values()) {
      node.remove();
    }
    nodes.forEach((node, i) => {
      if (box.children[i] !== node) {
        box.insertBefore(node, box.children[i] ?? null);
      }
    });
  }

  globalThis.ui = { el, hex, marks, picker, closePicker, clock, count, keyed };
  document.addEventListener("DOMContentLoaded", marks);
})();
