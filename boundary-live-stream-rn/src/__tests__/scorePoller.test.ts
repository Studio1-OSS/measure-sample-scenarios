import type { Ball, ScoreDelta } from '../api/types';
import { mergeBalls, scorecardFrom } from '../live/derive';
import { ScorePoller } from '../live/scorePoller';

const ball = (seq: number, over = 18, b = 1, runs = 1, extra: Partial<Ball> = {}): Ball => ({
  seq, innings: 2, over, ball: b, batter: 'R. Desai', bowler: 'T. Bhat', runs, wicket: false, text: '',
  total: { runs: seq, wickets: 0 }, winProbability: 40, speedKph: 130, pitch: { line: 'off', length: 'good' }, wagon: null, ...extra,
});

const delta = (balls: Ball[], pollAfterMs = 3000): ScoreDelta => ({
  score: { seq: balls.at(-1)?.seq ?? 0 } as ScoreDelta['score'],
  balls,
  pollAfterMs,
});

/** Timers the test fires by hand, recording each requested delay. */
function manualTimers() {
  const pending: { fn: () => void; ms: number }[] = [];
  return {
    pending,
    timers: {
      set: (fn: () => void, ms: number) => { pending.push({ fn, ms }); return pending.length as any; },
      clear: () => {},
    },
    async fireNext() {
      const next = pending.shift();
      next?.fn();
      await new Promise((r) => setTimeout(r, 0));
      return next?.ms;
    },
  };
}

describe('ScorePoller', () => {
  it('asks only for balls after the last one it has, and waits as long as the server says', async () => {
    const asked: number[] = [];
    const responses = [delta([ball(201), ball(202)], 3000), delta([], 2000)];
    const t = manualTimers();
    const poller = new ScorePoller(async (since) => { asked.push(since); return responses.shift()!; }, () => {}, () => {}, t.timers);
    poller.start(200);
    expect(await t.fireNext()).toBe(0);
    expect(await t.fireNext()).toBe(3000);
    expect(asked).toEqual([200, 202]);
    expect(t.pending[0].ms).toBe(2000);
    poller.stop();
  });

  it('never has two requests in flight, however slow the server is', async () => {
    let inFlight = 0, maxInFlight = 0;
    const t = manualTimers();
    const poller = new ScorePoller(async () => {
      inFlight++; maxInFlight = Math.max(maxInFlight, inFlight);
      await new Promise((r) => setTimeout(r, 20));
      inFlight--;
      return delta([], 1000);
    }, () => {}, () => {}, t.timers);
    poller.start(0);
    t.pending.shift()!.fn();
    // While that request is out, nothing else is scheduled.
    expect(t.pending).toHaveLength(0);
    await new Promise((r) => setTimeout(r, 40));
    expect(t.pending).toHaveLength(1);
    expect(maxInFlight).toBe(1);
    poller.stop();
  });

  it('does not start a second request when stopped and resumed during one', async () => {
    let inFlight = 0, maxInFlight = 0, requests = 0;
    const t = manualTimers();
    const poller = new ScorePoller(async () => {
      requests++; inFlight++; maxInFlight = Math.max(maxInFlight, inFlight);
      await new Promise((r) => setTimeout(r, 20));
      inFlight--;
      return delta([], 1000);
    }, () => {}, () => {}, t.timers);
    poller.start(0);
    t.pending.shift()!.fn();
    poller.stop();
    poller.resume();
    expect(t.pending).toHaveLength(0);
    await new Promise((r) => setTimeout(r, 40));
    expect({ requests, maxInFlight, scheduled: t.pending.length }).toEqual({ requests: 1, maxInFlight: 1, scheduled: 1 });
    poller.stop();
  });

  it('backs off after failures and resets on success', async () => {
    const results: (Error | ScoreDelta)[] = [new Error('503'), new Error('503'), new Error('503'), delta([], 2000)];
    const errors: number[] = [];
    const t = manualTimers();
    const poller = new ScorePoller(async () => {
      const r = results.shift()!;
      if (r instanceof Error) throw r;
      return r;
    }, () => {}, (_e, n) => errors.push(n), t.timers);
    poller.start(0);
    const waits = [];
    for (let i = 0; i < 4; i++) { await t.fireNext(); waits.push(t.pending[0]?.ms); }
    expect(errors).toEqual([1, 2, 3]);
    expect(waits).toEqual([2000, 4000, 8000, 2000]);
    poller.stop();
  });

  it('never polls faster than once a second', async () => {
    const t = manualTimers();
    const poller = new ScorePoller(async () => delta([], 50), () => {}, () => {}, t.timers);
    poller.start(0);
    await t.fireNext();
    expect(t.pending[0].ms).toBe(1000);
    poller.stop();
  });
});

describe('derive', () => {
  it('appends only balls it does not have', () => {
    const have = [ball(1), ball(2)];
    expect(mergeBalls(have, [ball(2), ball(3)]).map((b) => b.seq)).toEqual([1, 2, 3]);
    expect(mergeBalls(have, [ball(1)])).toBe(have);
  });

  it('builds a scorecard from balls', () => {
    const card = scorecardFrom(
      [ball(1, 18, 1, 4), ball(2, 18, 2, 6), ball(3, 18, 3, 0, { wicket: true, wicketKind: 'bowled', total: { runs: 10, wickets: 1 } })],
      2, 'MUM', 'BLR',
    );
    expect(card.overs).toBe('18.3');
    expect(card.total).toEqual({ runs: 10, wickets: 1 });
    expect(card.batting[0]).toMatchObject({ name: 'R. Desai', runs: 10, balls: 3, fours: 1, sixes: 1, out: 'bowled' });
    expect(card.bowling[0]).toMatchObject({ name: 'T. Bhat', overs: '0.3', runs: 10, wickets: 1 });
  });
});
