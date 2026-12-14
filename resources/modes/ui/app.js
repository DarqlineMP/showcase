// Shows the modes the server offers and proposes a choice; the server decides where the player goes.
const cards = document.getElementById("cards");
const notice = document.getElementById("notice");
const warning = document.getElementById("warning");
let pending = null;

// The page redraws every second with fresh counts: a tile keeps its button and changes only its content.
function card(mode, node) {
  const button = node ?? ui.el("button");
  if (!node) {
    button.type = "button";
    button.addEventListener("click", () => darqlinemp.action("choose", { mode: button.dataset.key }));
  }
  button.className = mode.current ? "tile card selected" : "tile card";
  const parts = [ui.el("h2", "", mode.title), ui.el("p", "about", mode.description)];
  if (mode.status) {
    parts.push(ui.el("p", "status", mode.status));
  }
  if (mode.ends) {
    parts.push(ui.el("p", "ends", mode.ends));
  }
  const footer = ui.el("footer");
  footer.append(ui.el("span", "players", ui.count(mode.players, "player")));
  if (mode.current) {
    footer.append(ui.el("span", "node"), ui.el("span", "here", "You are here"));
  } else {
    footer.append(ui.el("span", "go", "Play"));
  }
  parts.push(footer);
  button.replaceChildren(...parts);
  return button;
}

darqlinemp.on("modes", (state) => {
  ui.keyed(cards, state.cards, (mode) => mode.id, card);
  notice.hidden = !state.notice;
  notice.textContent = state.notice || "";
  pending = state.warning ? state.warning.mode : null;
  warning.hidden = !state.warning;
  document.getElementById("warning-text").textContent = state.warning ? state.warning.text : "";
  document.getElementById("title").textContent = state.chosen ? "Modes" : "Choose a mode";
  document.getElementById("close").textContent = state.chosen ? "Back to the game" : "Close";
});

document.getElementById("confirm").addEventListener("click", () => {
  if (pending) {
    darqlinemp.action("choose", { mode: pending, confirm: true });
  }
});
document.getElementById("stay").addEventListener("click", () => {
  warning.hidden = true;
  pending = null;
  darqlinemp.action("stay", {});
});
document.getElementById("close").addEventListener("click", () => darqlinemp.action("close", {}));
