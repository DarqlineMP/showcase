// The gangs of the season with their players in the mode; the server decides who may join which.
const list = document.getElementById("gangs");
const rules = document.getElementById("rules");
const toggle = document.getElementById("rules-toggle");

// The counts change for everyone watching the page: a tile keeps its button and changes only its content.
function gangCard(gang, current, node) {
  const button = node ?? ui.el("button");
  if (!node) {
    button.type = "button";
    button.addEventListener("click", () => darqlinemp.action("pick", { gang: button.dataset.key }));
  }
  button.className = gang.id === current ? "tile gang selected" : "tile gang";
  button.style.setProperty("--gang", ui.hex(gang.color));
  button.disabled = !gang.available;
  const footer = ui.el("footer");
  footer.append(ui.el("span", "players", ui.count(gang.players, "player")));
  if (gang.own) {
    footer.append(ui.el("span", "node"), ui.el("span", "", "Your gang"));
  }
  const parts = [ui.el("h2", "", gang.name), footer];
  if (gang.reason) {
    parts.push(ui.el("p", "error small", gang.reason));
  }
  button.replaceChildren(...parts);
  return button;
}

darqlinemp.on("choose", (state) => {
  ui.keyed(
    list,
    state.gangs,
    (gang) => gang.id,
    (gang, node) => gangCard(gang, state.current, node),
  );
  if (state.season) {
    const last = state.season.last ? `. Last season: ${state.season.last}` : "";
    document.getElementById("season").textContent = `Gang Wars, season ${state.season.number}${last}`;
  }
});

toggle.addEventListener("click", () => {
  rules.hidden = !rules.hidden;
  toggle.classList.toggle("on", !rules.hidden);
});
document.getElementById("modes").addEventListener("click", () => darqlinemp.action("modes", {}));
