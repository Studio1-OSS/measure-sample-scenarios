import type { Ball, Scorecard, ScoreDelta } from '../api/types';

/** Batting and bowling cards for one innings, built from the balls we have. */
export function scorecardFrom(balls: Ball[], innings: 1 | 2, team: string, against: string): Scorecard {
  const mine = balls.filter((b) => b.innings === innings);
  const batting = new Map<string, Scorecard['batting'][number]>();
  const bowling = new Map<string, { name: string; balls: number; runs: number; wickets: number }>();
  for (const b of mine) {
    const bat = batting.get(b.batter) ?? { name: b.batter, runs: 0, balls: 0, fours: 0, sixes: 0, out: null };
    bat.balls++;
    if (!b.wicket) bat.runs += b.runs;
    if (b.runs === 4) bat.fours++;
    if (b.runs === 6) bat.sixes++;
    if (b.wicket) bat.out = b.wicketKind ?? 'out';
    batting.set(b.batter, bat);
    const bowl = bowling.get(b.bowler) ?? { name: b.bowler, balls: 0, runs: 0, wickets: 0 };
    bowl.balls++;
    if (!b.wicket) bowl.runs += b.runs;
    if (b.wicket && !(b.wicketKind ?? '').startsWith('run out')) bowl.wickets++;
    bowling.set(b.bowler, bowl);
  }
  const last = mine[mine.length - 1];
  return {
    innings,
    team,
    against,
    total: last?.total ?? { runs: 0, wickets: 0 },
    overs: last ? (last.ball === 6 ? `${last.over + 1}.0` : `${last.over}.${last.ball}`) : '0.0',
    batting: [...batting.values()],
    bowling: [...bowling.values()].map((b) => ({
      name: b.name,
      overs: `${Math.floor(b.balls / 6)}.${b.balls % 6}`,
      runs: b.runs,
      wickets: b.wickets,
      economy: Math.round((b.runs / Math.max(1, b.balls)) * 60) / 10,
    })),
  };
}

/**
 * True when `delta` can't be added to the balls we have: some are missing in
 * between, because the server sends at most the last few overs, or the match
 * started over and is behind us.
 */
export function needsFullLoad(have: Ball[], delta: ScoreDelta): boolean {
  const lastSeq = have.length ? have[have.length - 1].seq : 0;
  if (delta.score.seq < lastSeq) return true;
  return delta.balls.length > 0 && delta.balls[0].seq > lastSeq + 1;
}

/** Appends new balls, ignoring any we already have. */
export function mergeBalls(have: Ball[], incoming: Ball[]): Ball[] {
  const lastSeq = have.length ? have[have.length - 1].seq : 0;
  const fresh = incoming.filter((b) => b.seq > lastSeq);
  return fresh.length ? [...have, ...fresh] : have;
}
