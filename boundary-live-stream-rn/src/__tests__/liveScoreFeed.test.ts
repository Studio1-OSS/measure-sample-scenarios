import type { Ball, LiveMatch, ScoreDelta } from '../api/types';
import { needsFullLoad } from '../live/derive';
import { LiveScoreFeed, type LiveScore } from '../live/liveScoreFeed';
import { projectFinalScore } from '../live/projection';

const ball = (seq: number, innings: 1 | 2 = 2): Ball => ({
  seq, innings, over: 16, ball: 1, batter: 'x', bowler: 'y', runs: 1, wicket: false, text: '',
  total: { runs: seq, wickets: 0 }, winProbability: 40, speedKph: 130, pitch: { line: 'off', length: 'good' }, wagon: null,
});
const balls = (from: number, to: number) => Array.from({ length: to - from + 1 }, (_, i) => ball(from + i));
const score = (seq: number) => ({ seq, phase: 'death' }) as LiveMatch['score'];
const full = (seq: number) => ({ id: 'm', teams: [], score: score(seq), commentary: balls(1, seq).reverse() }) as unknown as LiveMatch;
const delta = (from: number, to: number): ScoreDelta => ({ score: score(to), balls: balls(from, to), pollAfterMs: 2000 });
const none = (seq: number): ScoreDelta => ({ score: score(seq), balls: [], pollAfterMs: 2000 });

/** Answers requests from a script, in order. */
function scripted(loads: (LiveMatch | Error)[], deltas: (ScoreDelta | Error)[]) {
  const log: string[] = [];
  const errors: string[] = [];
  const firstLoad: boolean[] = [];
  let state: LiveScore = { info: null, score: null, balls: [], error: null };
  const answer = async <T,>(queue: (T | Error)[]): Promise<T> => {
    const next = queue.shift();
    if (next === undefined) throw new Error('nothing scripted');
    if (next instanceof Error) throw next;
    return next;
  };
  const feed = new LiveScoreFeed({
    loadMatch: () => (log.push('live'), answer(loads)),
    loadDelta: (since) => (log.push(`score?since=${since}`), answer(deltas)),
    onChange: (next) => (state = next),
    onError: (_e, step) => errors.push(step),
    onFirstLoad: (ok) => firstLoad.push(ok),
  });
  return { feed, log, errors, firstLoad, seqs: () => state.balls.map((b) => b.seq), state: () => state };
}

describe('LiveScoreFeed', () => {
  beforeEach(() => jest.useFakeTimers());
  afterEach(() => jest.useRealTimers());

  it('loads the match once, then only new balls', async () => {
    const t = scripted([full(3)], [delta(4, 5), none(5)]);
    t.feed.resume();
    await jest.advanceTimersByTimeAsync(2100);
    expect(t.log).toEqual(['live', 'score?since=3', 'score?since=5']);
    expect(t.seqs()).toEqual([1, 2, 3, 4, 5]);
    expect(t.firstLoad).toEqual([true]);
    t.feed.pause();
  });

  it('tries the whole match again when the first load fails', async () => {
    const t = scripted([new Error('503'), full(3)], [none(3)]);
    t.feed.resume();
    await jest.advanceTimersByTimeAsync(0);
    expect(t.state().error).toMatch('Retrying');
    await jest.advanceTimersByTimeAsync(2010);
    expect(t.log).toEqual(['live', 'live', 'score?since=3']);
    expect(t.seqs()).toEqual([1, 2, 3]);
    expect(t.state().error).toBeNull();
    expect(t.firstLoad[0]).toBe(false);
    t.feed.pause();
  });

  it('loads the whole match again when balls are missing in between', async () => {
    const t = scripted([full(3), full(60)], [delta(25, 60), none(60)]);
    t.feed.resume();
    await jest.advanceTimersByTimeAsync(10);
    expect(t.log).toEqual(['live', 'score?since=3', 'live', 'score?since=60']);
    expect(t.seqs()).toHaveLength(60);
    t.feed.pause();
  });

  it('follows the match when it starts over', async () => {
    const t = scripted([full(9), full(2)], [none(2), none(2)]);
    t.feed.resume();
    await jest.advanceTimersByTimeAsync(10);
    expect(t.seqs()).toEqual([1, 2]);
    expect(t.log.at(-1)).toBe('score?since=2');
    t.feed.pause();
  });

  it('asks for nothing while paused, and carries on from the last ball', async () => {
    const t = scripted([full(3)], [none(3), delta(4, 4)]);
    t.feed.resume();
    await jest.advanceTimersByTimeAsync(10);
    t.feed.pause();
    await jest.advanceTimersByTimeAsync(60_000);
    expect(t.log).toHaveLength(2);
    t.feed.resume();
    await jest.advanceTimersByTimeAsync(10);
    expect(t.log.slice(2)).toEqual(['score?since=3']);
    expect(t.seqs()).toEqual([1, 2, 3, 4]);
    t.feed.pause();
  });

  it('coming to the front during the first load does not start a second request', async () => {
    const t = scripted([full(3)], [none(3)]);
    t.feed.resume();
    t.feed.pause();
    t.feed.resume();
    await jest.advanceTimersByTimeAsync(10);
    expect(t.log).toEqual(['live', 'score?since=3']);
    t.feed.pause();
  });
});

describe('needsFullLoad', () => {
  it('is false for the next balls, or none', () => {
    expect(needsFullLoad(balls(1, 3), delta(4, 5))).toBe(false);
    expect(needsFullLoad(balls(1, 3), none(3))).toBe(false);
  });
});

describe('projectFinalScore', () => {
  it('has no projection without the first innings', () => {
    expect(projectFinalScore([ball(200), ball(201)])).toEqual({ projected: 0, chance: 0 });
  });
});
