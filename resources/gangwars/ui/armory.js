// The player's kits: two weapons each, one kit active. The server checks every kit it saves.
const box = document.getElementById("kits");
let weapons = [];

const weaponOf = (id) => weapons.find((weapon) => weapon.id === id);

// Two weapons of one slot cannot share a kit: the game holds one weapon per slot.
function why(weapon, other) {
  if (!other) {
    return undefined;
  }
  if (weapon.id === other.id) {
    return "Already in this kit";
  }
  return weapon.slot === other.slot ? `Same slot as ${other.name}` : undefined;
}

function picker(pair, index, save) {
  const other = weaponOf(pair[1 - index]);
  return ui.picker({
    value: pair[index],
    options: weapons.map((weapon) => ({
      value: weapon.id,
      label: weapon.name,
      note: `${weapon.ammo} rounds`,
      why: weapon.id === pair[index] ? undefined : why(weapon, other),
    })),
    onPick: (id) => {
      const next = [...pair];
      next[index] = id;
      save(next);
    },
  });
}

function kitCard(kit, slot, active) {
  const card = ui.el("div", slot === active ? "kit selected" : "kit");
  const head = ui.el("div", "kit-head");
  head.append(ui.el("h2", "", `Kit ${slot}`));
  if (slot === active) {
    head.append(ui.el("span", "node"), ui.el("span", "", "Active"));
  }
  card.append(head);
  // The card shows the new pair at once, so a second pick before the server's snapshot builds on the first one.
  const save = (pair) => {
    darqlinemp.action("save", { slot, first: pair[0], second: pair[1] });
    card.replaceWith(kitCard({ ...kit, first: pair[0], second: pair[1] }, slot, active));
  };
  const pair = [kit.first, kit.second];
  card.append(ui.el("p", "muted small", "First weapon"), picker(pair, 0, save));
  card.append(ui.el("p", "muted small", "Second weapon"), picker(pair, 1, save));
  const use = ui.el("button", "btn secondary small", slot === active ? "In use" : "Use this kit");
  use.type = "button";
  use.disabled = slot === active;
  use.addEventListener("click", () => darqlinemp.action("activate", { slot }));
  card.append(use);
  return card;
}

darqlinemp.on("armory", (state) => {
  ui.closePicker();
  weapons = state.weapons;
  box.replaceChildren(...state.kits.map((kit, i) => kitCard(kit, i + 1, state.active)));
});

document.getElementById("close").addEventListener("click", () => darqlinemp.action("close", {}));
