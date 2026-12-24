import type { Ball } from '../api/types';
import { projectFinalScore } from '../live/projection';

function ball(seq: number, innings: 1 | 2, over: number, b: number, runs: number, total: number, wickets = 0): Ball {
  return {
    seq, innings, over, ball: b, batter: 'x', bowler: 'y', runs, wicket: false, text: '',
    total: { runs: total, wickets }, winProbability: null, speedKph: 130,
    pitch: { line: 'off', length: 'good' }, wagon: null,
  };
}

describe('projectFinalScore', () => {
  const firstInnings = [ball(120, 1, 19, 6, 1, 180, 5)];

  it('stops each simulation once the target is reached', () => {
    // 179/2 after 19.5: one ball left, needing 2. Nobody can score past 185.
    const chase = Array.from({ length: 30 }, (_, i) => ball(200 + i, 2, 19, 5, 1, 179, 2));
    const { projected, chance } = projectFinalScore([...firstInnings, ...chase], 500);
    expect(projected).toBeGreaterThanOrEqual(179);
    expect(projected).toBeLessThanOrEqual(185);
    expect(chance).toBeGreaterThan(0);
  });

  it('is 0% when no balls are left and the target was missed', () => {
    const chase = [ball(240, 2, 19, 6, 0, 170, 6)];
    expect(projectFinalScore([...firstInnings, ...chase], 200)).toEqual({ projected: 170, chance: 0 });
  });
});
