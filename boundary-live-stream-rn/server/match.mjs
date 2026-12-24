// A T20 final, ball by ball. Deterministic: the same seed gives the same match.
//
// Bengaluru Blasters bat first. Mumbai Monsoons chase and win off the last
// ball, so the closing overs are as tense as a real final.

const TEAMS = {
  BLR: {
    code: 'BLR', name: 'Bengaluru Blasters', color: '#c62828',
    players: ['A. Rao', 'K. Menon', 'S. Hegde', 'R. Shetty', 'V. Gowda', 'P. Nair', 'D. Kulkarni', 'M. Joshi', 'T. Bhat', 'N. Iyer', 'H. Reddy'],
  },
  MUM: {
    code: 'MUM', name: 'Mumbai Monsoons', color: '#1565c0',
    players: ['R. Desai', 'A. Patil', 'S. Khan', 'Y. Mehta', 'K. Shah', 'J. Fernandes', 'O. Naik', 'P. Gupta', 'L. Sawant', 'B. Pillai', 'Z. Ansari'],
  },
};

function rng(seed) {
  let s = seed >>> 0;
  return () => {
    s = (s + 0x6d2b79f5) >>> 0;
    let t = s;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

// Probabilities for one legal ball, by phase of the innings.
function outcome(r, over) {
  const death = over >= 15;
  const x = r();
  if (x < (death ? 0.055 : 0.04)) return { runs: 0, wicket: true };
  const runs = [0, 1, 2, 3, 4, 6];
  const weights = death ? [0.26, 0.33, 0.1, 0.01, 0.16, 0.14] : [0.38, 0.35, 0.08, 0.01, 0.12, 0.06];
  let y = r(), acc = 0;
  for (let i = 0; i < runs.length; i++) {
    acc += weights[i];
    if (y < acc) return { runs: runs[i], wicket: false };
  }
  return { runs: 1, wicket: false };
}

const WICKETS = ['caught at long-on', 'bowled', 'caught behind', 'lbw', 'run out', 'caught at deep midwicket'];

function describe(b, batter, bowler) {
  if (b.wicket) return `${bowler} to ${batter}, OUT! ${b.wicketKind}. A big moment in the final.`;
  switch (b.runs) {
    case 6: return `${bowler} to ${batter}, SIX! Launched over the rope, the crowd is on its feet.`;
    case 4: return `${bowler} to ${batter}, FOUR! Driven hard, races away to the boundary.`;
    case 3: return `${bowler} to ${batter}, three runs, superb running between the wickets.`;
    case 2: return `${bowler} to ${batter}, two runs, pushed into the gap and they come back for the second.`;
    case 1: return `${bowler} to ${batter}, single, worked off the pads to square leg.`;
    default: return `${bowler} to ${batter}, no run, good length and beaten outside off.`;
  }
}

/** Chance that the chasing team wins, from runs needed, balls left and wickets in hand. */
export function chaseWinProbability(need, ballsLeft, wicketsLeft) {
  if (need <= 0) return 1;
  if (ballsLeft <= 0 || wicketsLeft <= 0) return 0;
  const perBall = 1.15 + 0.06 * Math.min(wicketsLeft, 8);
  const expected = ballsLeft * perBall * Math.min(1, 0.45 + wicketsLeft / 10);
  const scale = 4 + Math.sqrt(ballsLeft) * 1.8;
  return 1 / (1 + Math.exp(-(expected - need) / scale));
}

function playInnings(r, battingCode, bowlingCode, innings, plan) {
  const batting = TEAMS[battingCode].players;
  const bowling = TEAMS[bowlingCode].players.slice(6, 11);
  const balls = [];
  let runs = 0, wickets = 0, striker = 0, nonStriker = 1, next = 2;
  for (let over = 0; over < 20; over++) {
    const bowler = bowling[over % bowling.length];
    for (let ball = 1; ball <= 6; ball++) {
      const scripted = plan?.(over, ball, runs, wickets);
      const b = scripted ?? outcome(r, over);
      if (b.wicket && wickets >= 9) { b.wicket = false; b.runs = 1; }
      const batter = batting[striker];
      const entry = { innings, over, ball, batter, bowler, runs: b.runs, wicket: !!b.wicket };
      if (b.wicket) {
        entry.wicketKind = b.wicketKind ?? WICKETS[Math.floor(r() * WICKETS.length)];
        wickets++;
        striker = next++;
      } else {
        runs += b.runs;
        if (b.runs % 2 === 1) [striker, nonStriker] = [nonStriker, striker];
      }
      entry.text = describe(entry, batter, bowler);
      // Ball-tracking data, as a broadcaster's data feed sends it.
      entry.speedKph = Math.round(118 + r() * 30);
      entry.pitch = { line: ['off', 'middle', 'leg', 'wide off'][Math.floor(r() * 4)], length: ['full', 'good', 'short', 'yorker'][Math.floor(r() * 4)] };
      entry.wagon = entry.runs > 0 ? { angle: Math.round(r() * 360), distance: entry.runs >= 4 ? 75 : Math.round(15 + r() * 45) } : null;
      entry.total = { runs, wickets };
      balls.push(entry);
    }
    [striker, nonStriker] = [nonStriker, striker];
  }
  return { balls, runs, wickets };
}

/** Builds the whole match. Finds a seed whose chase can end on a last-ball six. */
export function buildMatch(seed = 2026) {
  for (let s = seed; ; s++) {
    const r = rng(s);
    const first = playInnings(r, 'BLR', 'MUM', 1);
    const target = first.runs + 1;
    // The last over is scripted: 2, 4, 1, run out, 1, SIX = 14 runs.
    const lastOver = [{ runs: 2 }, { runs: 4 }, { runs: 1 }, { runs: 0, wicket: true, wicketKind: 'run out going for the second' }, { runs: 1 }, { runs: 6 }];
    const beforeLast = target - 14;
    let check = rng(s + 1);
    const trial = playInnings(check, 'MUM', 'BLR', 2, (over) => (over >= 18 ? { runs: 0 } : null));
    const after18 = trial.balls.filter((b) => b.over <= 17).at(-1).total;
    const over19Runs = beforeLast - after18.runs;
    if (first.runs < 170 || first.runs > 200 || after18.wickets > 6 || over19Runs < 8 || over19Runs > 18) continue;
    // Spread the 19th over's runs across its six balls.
    const split = [0, 0, 0, 0, 0, 0];
    let left = over19Runs;
    for (const [i, v] of [[1, 4], [3, 6], [5, 4], [0, 1], [2, 2], [4, 1]]) {
      const take = Math.min(v, left); split[i] += take; left -= take;
    }
    split[1] += left;
    check = rng(s + 1);
    const second = playInnings(check, 'MUM', 'BLR', 2, (over, ball) => {
      if (over === 18) return { runs: split[ball - 1] };
      if (over === 19) return { ...lastOver[ball - 1] };
      return null;
    });
    const balls = [...first.balls, ...second.balls].map((b, i) => ({ seq: i + 1, ...b }));
    // Win probability for the chase, after every ball of the second innings.
    for (const b of balls) {
      if (b.innings === 1) { b.winProbability = null; continue; }
      const bowled = b.over * 6 + b.ball;
      b.winProbability = Math.round(chaseWinProbability(target - b.total.runs, 120 - bowled, 10 - b.total.wickets) * 1000) / 10;
    }
    return {
      id: 'final-2026',
      title: 'Premier T20 Final',
      venue: 'Arabian Sea Stadium, Mumbai',
      teams: { batFirst: TEAMS.BLR, chase: TEAMS.MUM },
      target,
      seed: s,
      balls,
    };
  }
}

export function phaseOf(over) {
  if (over < 6) return 'powerplay';
  if (over < 15) return 'middle';
  if (over < 19) return 'death';
  return 'final_over';
}

/** Batting and bowling cards for one innings, from the balls bowled so far. */
export function scorecard(match, innings, balls) {
  const team = innings === 1 ? match.teams.batFirst : match.teams.chase;
  const other = innings === 1 ? match.teams.chase : match.teams.batFirst;
  const mine = balls.filter((b) => b.innings === innings);
  const batting = new Map(), bowling = new Map();
  for (const b of mine) {
    const bat = batting.get(b.batter) ?? { name: b.batter, runs: 0, balls: 0, fours: 0, sixes: 0, out: null };
    bat.balls++; bat.runs += b.wicket ? 0 : b.runs;
    if (b.runs === 4) bat.fours++;
    if (b.runs === 6) bat.sixes++;
    if (b.wicket) bat.out = b.wicketKind;
    batting.set(b.batter, bat);
    const bowl = bowling.get(b.bowler) ?? { name: b.bowler, balls: 0, runs: 0, wickets: 0 };
    bowl.balls++; bowl.runs += b.wicket ? 0 : b.runs; bowl.wickets += b.wicket && !b.wicketKind.startsWith('run out') ? 1 : 0;
    bowling.set(b.bowler, bowl);
  }
  const last = mine.at(-1);
  return {
    innings,
    team: team.code,
    against: other.code,
    total: last?.total ?? { runs: 0, wickets: 0 },
    overs: last ? `${last.ball === 6 ? last.over + 1 : last.over}.${last.ball === 6 ? 0 : last.ball}` : '0.0',
    batting: [...batting.values()],
    bowling: [...bowling.values()].map((b) => ({ ...b, overs: `${Math.floor(b.balls / 6)}.${b.balls % 6}`, economy: Math.round((b.runs / Math.max(1, b.balls)) * 60) / 10 })),
  };
}

export { TEAMS };
