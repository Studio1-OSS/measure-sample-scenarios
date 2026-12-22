import type { Ball } from '../api/types';

/**
 * Projects the chasing team's final score by simulating the rest of the
 * innings many times, ball by ball.
 *
 * It's accurate enough for a TV graphic, and it isn't cheap: `runs` times the
 * balls left, with several random draws each.
 */
export function projectFinalScore(balls: Ball[], runs = 4000): { projected: number; chance: number } {
  const chase = balls.filter((b) => b.innings === 2);
  const firstInnings = balls.filter((b) => b.innings === 1).at(-1);
  const last = chase.at(-1);
  if (!last || !firstInnings) return { projected: 0, chance: 0 };
  const target = firstInnings.total.runs + 1;
  const bowled = last.over * 6 + last.ball;
  // How this batting side has scored so far, per legal ball.
  const recent = chase.slice(-30);
  const dotRate = recent.filter((b) => !b.wicket && b.runs === 0).length / recent.length;
  const boundaryRate = recent.filter((b) => b.runs >= 4).length / recent.length;
  const wicketRate = Math.max(0.03, recent.filter((b) => b.wicket).length / recent.length);

  let total = 0;
  let wins = 0;
  for (let i = 0; i < runs; i++) {
    let score = last.total.runs;
    let wickets = last.total.wickets;
    for (let ball = bowled; ball < 120 && wickets < 10 && score < target; ball++) {
      const x = Math.random();
      if (x < wicketRate) wickets++;
      else if (x < wicketRate + dotRate) continue;
      else if (x < wicketRate + dotRate + boundaryRate) score += Math.random() < 0.55 ? 4 : 6;
      else score += Math.random() < 0.8 ? 1 : 2;
    }
    total += score;
    if (score >= target) wins++;
  }
  return { projected: Math.round(total / runs), chance: Math.round((wins / runs) * 100) };
}
