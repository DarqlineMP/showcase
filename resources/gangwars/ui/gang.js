// The player's gang: its capture under way or the buttons to start one where the player stands, the arsenal vote, the
// season's table of the gangs, the player's rank and results, and the ways to another gang or mode.
const captureButtons = [document.getElementById("capture-hold"), document.getElementById("capture-kills")];
const $ = (id) => document.getElementById(id);

const PHASES = {
  announced: (left) => `The capture starts in ${left}`,
  capture: (left) => `${left} left`,
  finale: () => "The fight is over",
};

// The fight's time counts down here between snapshots, as the countdown at the top of the screen does.
let fightText = null;
let fightEnd = 0;

function showFightTime() {
  if (fightText) {
    const left = Math.max(0, Math.ceil((fightEnd - Date.now()) / 1000));
    $("fight-time").textContent = fightText(ui.clock(left));
  }
}

setInterval(showFightTime, 250);

function showSupport(support) {
  $("support").hidden = !support;
  if (!support) {
    return;
  }
  $("support-text").textContent =
    `Arsenal: armor at your Burrito for $${support.price}. Your treasury has $${support.treasury}.`;
  $("support-votes").textContent = `Votes: ${support.arsenal} for, ${support.none} against.`;
  $("vote-arsenal").classList.toggle("on", support.mine === "arsenal");
  $("vote-none").classList.toggle("on", support.mine === "none");
}

function showCapture(capture) {
  const fight = capture.fight;
  $("fight-box").hidden = !fight;
  $("idle").hidden = Boolean(fight);
  if (fight) {
    $("fight-title").textContent = `${fight.attacker} attack a ${fight.defender} zone`;
    $("fight-how").textContent =
      fight.kind === "kills"
        ? "By kills: the attackers need at least 5 kills and more than the defenders. A kill counts when the killer or the killed is in the zone, which flashes on the radar."
        : "By holding: the side with more players in the zone moves the bar. The zone flashes on the radar.";
    $("kills").hidden = fight.kind !== "kills";
    if (fight.kind === "kills") {
      $("kills-attack").textContent = String(fight.kills.attack);
      $("kills-defense").textContent = String(fight.kills.defense);
    }
    const overtime = fight.overtime && fight.phase === "capture";
    fightText = overtime ? () => "Overtime: the attackers hold on to the zone" : PHASES[fight.phase];
    fightEnd = Date.now() + fight.left * 1000;
    showFightTime();
  } else {
    fightText = null;
    for (const button of captureButtons) {
      button.hidden = !capture.possible;
    }
    $("idle-text").textContent = capture.possible
      ? "Start a capture of the zone you stand in."
      : "No fight is under way.";
    $("reason").textContent = capture.reason || "";
  }
  showSupport(capture.support);
}

function showSeason(state) {
  if (state.season) {
    $("season-title").textContent = `Season ${state.season.number}`;
    $("season-left").textContent = `Season ${state.season.number} ends in ${state.season.left}`;
  }
  const money = (value) => (value === undefined ? "" : `$${value}`);
  const rows = state.gangs.map((gang) => {
    const tr = ui.el("tr", gang.own ? "own" : "");
    const name = ui.el("td", "", gang.name);
    name.style.color = ui.hex(gang.color);
    const cells = [gang.players, gang.zones, gang.points ?? "", money(gang.treasury), money(gang.arsenal)];
    tr.append(name, ...cells.map((value) => ui.el("td", "num", String(value))));
    return tr;
  });
  document.querySelector("#score tbody").replaceChildren(...rows);
}

function showStanding(state) {
  const stats = state.stats;
  $("rank").textContent = state.rank;
  const next = state.next_rank;
  $("reputation").textContent = next
    ? `Reputation ${stats.reputation} of ${next.from} for ${next.name}`
    : `Reputation ${stats.reputation}, the highest rank`;
  const share = next ? (stats.reputation - state.rank_from) / (next.from - state.rank_from) : 1;
  $("rep-bar").style.setProperty("--value", String(Math.max(0, Math.min(1, share))));
  const cells = [
    [stats.fights, "fights"],
    [stats.wins, "won"],
    [stats.losses, "lost"],
    [stats.kills, "kills"],
    [stats.deaths, "deaths"],
    [ui.clock(stats.point_seconds), "time in contested zones"],
  ];
  $("stats").replaceChildren(
    ...cells.map(([value, label]) => {
      const cell = ui.el("div");
      cell.append(ui.el("dt", "", String(value)), ui.el("dd", "", label));
      return cell;
    }),
  );
}

darqlinemp.on("gang", (state) => {
  const name = $("name");
  name.textContent = state.gang.name;
  name.style.color = ui.hex(state.gang.color);
  $("change").disabled = state.fighting;
  showCapture(state.capture);
  showSeason(state);
  showStanding(state);
});

captureButtons[0].addEventListener("click", () => darqlinemp.action("capture", { kind: "hold" }));
captureButtons[1].addEventListener("click", () => darqlinemp.action("capture", { kind: "kills" }));
$("vote-arsenal").addEventListener("click", () => darqlinemp.action("support", { choice: "arsenal" }));
$("vote-none").addEventListener("click", () => darqlinemp.action("support", { choice: "none" }));
$("change").addEventListener("click", () => darqlinemp.action("change_gang", {}));
$("modes").addEventListener("click", () => darqlinemp.action("modes", {}));
$("close").addEventListener("click", () => darqlinemp.action("close", {}));
