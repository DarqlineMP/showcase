// The Freeroam menu on the resource's HUD page. The page stays empty until the resource gives it the player's input
// (dlmp.focus_hud); then it shows the menu and proposes its items, and the server decides what they do.
const $ = (id) => document.getElementById(id);
const { el } = ui;

const SECTIONS = [
  { id: "garage", label: "Garage" },
  { id: "activities", label: "Activities" },
  { id: "cities", label: "Cities" },
  { id: "records", label: "Records" },
  { id: "help", label: "Help" },
];

let state = null;
let section = "garage";
let focused = false;

function button(className, text, onClick) {
  const node = el("button", className, text);
  node.type = "button";
  node.addEventListener("click", onClick);
  return node;
}

const cityName = (id) => state.cities.find((city) => city.id === id)?.name ?? id;

// A tile that keeps its button across snapshots: `onClick(key)` gets the item's key at the time of the click.
function keyedTile(onClick) {
  return (title, selected, foot, node) => {
    const tile = node ?? button("tile", undefined, () => onClick(tile.dataset.key));
    tile.className = selected ? "tile selected" : "tile";
    tile.replaceChildren(el("h2", "", title), foot);
    return tile;
  };
}

const vehicleTile = keyedTile((model) => darqlinemp.action("take", { model: Number(model) }));
const cityTile = keyedTile((city) => darqlinemp.action("city", { city }));

function activityRow(title, action) {
  const row = el("div", "activity");
  const text = el("div");
  const head = el("div", "activity-head");
  head.append(el("h2", "", title), el("span", "muted small"));
  text.append(head, el("p", "muted"));
  row.append(text, action);
  return row;
}

function setRow(row, value, about) {
  const [head, text] = row.firstChild.children;
  head.lastChild.textContent = value ?? "";
  text.textContent = about;
}

// Each section builds its parts once and updates them from every snapshot, so a button under the pointer stays the
// same element while the menu refreshes.
const VIEWS = {
  garage: {
    build(box) {
      box.append(el("p", "muted lead"), el("div", "tiles"));
    },
    update(box) {
      const [lead, grid] = box.children;
      lead.textContent = `Your vehicle in ${cityName(state.featured)}. Taking another one replaces it.`;
      ui.keyed(
        grid,
        state.vehicles,
        (vehicle) => vehicle.model,
        (vehicle, node) => {
          const picked = vehicle.model === state.model;
          const foot = el("footer");
          if (picked) {
            foot.append(el("span", "node"), el("span", "", "Your last pick"));
          } else {
            foot.append(el("span", "go", "Drive"));
          }
          return vehicleTile(vehicle.name, picked, foot, node);
        },
      );
    },
  },
  activities: {
    build(box) {
      box.className = "activities";
      box.append(
        activityRow(
          "Time trial",
          button("btn primary", "Start", () => darqlinemp.action("trial", {})),
        ),
        activityRow(
          "Group race",
          button("btn", "", () => darqlinemp.action("race", { join: !state.race.joined })),
        ),
        activityRow(
          "Heist",
          button("btn primary", "Start", () => darqlinemp.action("heist", {})),
        ),
      );
    },
    update(box) {
      const [trial, raceRow, heist] = box.children;
      const city = cityName(state.featured);
      const race = state.race;
      let raceNote =
        "Same car for everyone. Sign-ups close 30 seconds after the first racer joins; at least two racers are needed.";
      if (race.running) {
        raceNote = "A race is under way. Join when this race ends.";
      } else if (race.waiting === 1) {
        raceNote = `1 racer waiting in ${race.city}. At least 2 are needed to start.`;
      } else if (race.waiting > 1) {
        raceNote = `${race.waiting} racers waiting in ${race.city}. Keep playing until the start.`;
      }
      setRow(trial, city, "The city's route against the clock, in the vehicle of your last garage pick.");
      setRow(raceRow, race.waiting > 0 ? race.city : city, raceNote);
      setRow(
        heist,
        null,
        "Enter the yard, grab the bag, and deliver it to the marked drop-off within 90 seconds. Solo, in a world of your own.",
      );
      const join = raceRow.lastChild;
      join.className = race.joined ? "btn secondary" : "btn primary";
      join.textContent = race.joined ? "Leave" : "Join";
      join.disabled = race.running && !race.joined;
    },
  },
  cities: {
    build(box) {
      box.append(
        el("p", "muted lead", "Go to a city. You respawn there until you pick another."),
        el("div", "tiles cities"),
        button("btn secondary random", "Random city", () => darqlinemp.action("city", { city: "random" })),
      );
    },
    update(box) {
      ui.keyed(
        box.children[1],
        state.cities,
        (city) => city.id,
        (city, node) => {
          const foot = el("footer", "lines");
          if (city.id === state.city) {
            const line = el("span", "line");
            line.append(el("span", "node"), el("span", "", "You respawn here"));
            foot.append(line);
          }
          if (city.id === state.featured) {
            foot.append(el("span", "line muted", "Activities run here"));
          }
          return cityTile(city.name, city.id === state.city, foot, node);
        },
      );
    },
  },
  records: {
    build() {},
    update(box) {
      box.replaceChildren(...records());
    },
  },
  help: {
    build(box) {
      box.append(el("ul", "help"));
    },
    update(box) {
      box.firstChild.replaceChildren(...state.help.map((line) => el("li", "", line)));
    },
  },
};

function records() {
  const data = state.records;
  if (!data) {
    return [el("p", "muted", "Loading the best times...")];
  }
  const parts = [el("p", "muted lead", `The best times of the ${data.city} route.`)];
  if (data.failed) {
    parts.push(el("p", "error", "The records are unavailable right now. Open the menu again later."));
  } else if (data.rows.length === 0) {
    parts.push(el("p", "", "Nobody has a time yet. Start a time trial and set the first one."));
  } else {
    const table = el("table", "grid");
    const head = el("tr");
    head.append(el("th", "num", "#"), el("th", "", "Name"), el("th", "num", "Time"));
    table.append(head);
    data.rows.forEach((row, i) => {
      const tr = el("tr");
      tr.append(el("td", "num muted", String(i + 1)), el("td", "", row.name), el("td", "num", row.time));
      table.append(tr);
    });
    parts.push(table);
  }
  const own = el("div", "own");
  if (data.wins === undefined || data.wins === null) {
    own.append(el("p", "muted", "Join through the launcher to keep your records."));
  } else {
    for (const [value, label] of [
      [data.best ?? "-", "your best"],
      [data.wins, "race wins"],
      [data.completions, "completions"],
    ]) {
      const cell = el("div");
      cell.append(el("b", "", String(value)), el("span", "muted small", label));
      own.append(cell);
    }
  }
  parts.push(own);
  return parts;
}

function render() {
  if (!state) {
    return;
  }
  $("featured").textContent = `Activities run in ${cityName(state.featured)}`;
  ui.keyed(
    $("sections"),
    SECTIONS,
    (entry) => entry.id,
    (entry, node) => {
      const row = node ?? button("row", entry.label, () => go(row.dataset.key));
      row.className = entry.id === section ? "row selected" : "row";
      return row;
    },
  );
  $("notice").hidden = !state.notice;
  $("notice").textContent = state.notice ? `Cannot do that: ${state.notice}.` : "";
  $("activity").hidden = !state.activity;
  $("activity").textContent = state.activity ? `You are in the ${state.activity}.` : "";
  ui.keyed(
    $("content"),
    [section],
    (id) => id,
    (id, node) => {
      const box = node ?? el("div");
      if (!node) {
        VIEWS[id].build(box);
      }
      VIEWS[id].update(box);
      return box;
    },
  );
}

function go(id) {
  if (id !== section) {
    section = id;
    if (state) {
      state.notice = null;
    }
    render();
    darqlinemp.action("section", { name: id });
  }
}

darqlinemp.onFocus((value) => {
  focused = value;
  $("stage").hidden = !value;
  document.body.classList.toggle("dim", value);
  if (value) {
    ui.marks();
  } else {
    ui.closePicker();
  }
});

darqlinemp.on("menu", (next) => {
  state = next;
  section = next.section;
  render();
});

document.addEventListener("keydown", (event) => {
  if (!focused || event.defaultPrevented) {
    return;
  }
  const index = SECTIONS.findIndex((entry) => entry.id === section);
  if (event.key === "ArrowDown" || event.key === "ArrowUp") {
    event.preventDefault();
    const step = event.key === "ArrowDown" ? 1 : -1;
    go(SECTIONS[(index + step + SECTIONS.length) % SECTIONS.length].id);
  } else if (event.key === "Backspace") {
    event.preventDefault();
    darqlinemp.action("close", {});
  }
});

$("close").addEventListener("click", () => darqlinemp.action("close", {}));
$("mode").addEventListener("click", () => darqlinemp.action("mode", {}));
