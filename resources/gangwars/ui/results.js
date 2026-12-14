// The outcome of the fight: who holds the zone, how many zones each gang holds and what each player did.
darqlinemp.on("results", (state) => {
  document.getElementById("title").textContent = state.title;
  document.getElementById("reason").textContent = state.reason || "";
  document.getElementById("owner").textContent = `The zone belongs to ${state.owner}.`;
  const reputation = document.getElementById("reputation");
  reputation.hidden = state.reputation === undefined;
  reputation.textContent = `+${state.reputation} reputation`;

  const total = state.territory.reduce((sum, side) => sum + side.zones, 0);
  document.getElementById("territory-bar").replaceChildren(
    ...state.territory
      .filter((side) => side.zones > 0)
      .map((side) => {
        const part = ui.el("i");
        part.style.flexGrow = String(side.zones / total);
        part.style.background = ui.hex(side.color);
        return part;
      }),
  );
  document.getElementById("territory").replaceChildren(
    ...state.territory.map((side) => {
      const item = ui.el("li");
      const swatch = ui.el("span", "swatch");
      swatch.style.background = ui.hex(side.color);
      item.append(swatch, ui.el("span", "", side.gang), ui.el("span", "muted", ui.count(side.zones, "zone")));
      return item;
    }),
  );

  document.querySelector("#players tbody").replaceChildren(
    ...state.players.map((row) => {
      const tr = ui.el("tr");
      const gang = ui.el("td", "", row.gang);
      gang.style.color = ui.hex(row.color);
      tr.append(ui.el("td", "", row.name), gang);
      for (const value of [row.hold, row.defense, row.kills]) {
        tr.append(ui.el("td", "num", String(value)));
      }
      return tr;
    }),
  );
  document.getElementById("players").hidden = state.cancelled;
});

document.getElementById("freeroam").addEventListener("click", () => darqlinemp.action("freeroam", {}));
document.getElementById("close").addEventListener("click", () => darqlinemp.action("close", {}));
