import { JsStallMonitor } from '../telemetry/jsStallMonitor';
import { PlaybackMonitor, type Tracer } from '../telemetry/playbackMonitor';
import { StreamHealth } from '../telemetry/streamHealth';

/** Records spans in memory, with a clock the test controls. */
function fakeTracer() {
  let time = 0;
  const spans: { name: string; attrs: Record<string, unknown>; status?: number; ended: boolean; start: number; end?: number }[] = [];
  const errors: unknown[] = [];
  const tracer: Tracer = {
    now: () => time,
    trackError: (e) => errors.push(e),
    startSpan: (name, attrs = {}, startedAt) => {
      const rec: (typeof spans)[number] = { name, attrs: { ...attrs }, ended: false, start: startedAt ?? time };
      spans.push(rec);
      const span: any = {
        setStatus: (s: number) => ((rec.status = s), span),
        setAttribute: (k: string, v: unknown) => ((rec.attrs[k] = v), span),
        end: () => ((rec.ended = true), (rec.end = time), span),
        hasEnded: () => rec.ended,
      };
      return span;
    },
  };
  return { tracer, spans, errors, advance: (ms: number) => (time += ms) };
}

describe('PlaybackMonitor', () => {
  it('times startup to the first frame', () => {
    const t = fakeTracer();
    const m = new PlaybackMonitor(t.tracer, () => ({}), () => {});
    m.opened('final');
    t.advance(1800);
    m.statusChanged('loading');
    m.firstFrame();
    expect(t.spans).toHaveLength(1);
    expect(t.spans[0]).toMatchObject({ name: 'playback.startup', ended: true, end: 1800, status: 1 });
  });

  it('does not count the initial load as a rebuffer', () => {
    const t = fakeTracer();
    const m = new PlaybackMonitor(t.tracer, () => ({}), () => {});
    m.opened('final');
    m.statusChanged('loading');
    m.statusChanged('readyToPlay');
    expect(t.spans.map((s) => s.name)).toEqual(['playback.startup']);
  });

  it('records each stall after playback started, with the match context', () => {
    const t = fakeTracer();
    const stalls: number[] = [];
    const m = new PlaybackMonitor(t.tracer, () => ({ match_phase: 'final_over', over: 19 }), (ms) => stalls.push(ms));
    m.opened('final');
    m.statusChanged('readyToPlay');
    t.advance(5000);
    m.statusChanged('loading');
    m.statusChanged('loading'); // repeated status doesn't open a second span
    t.advance(2400);
    m.statusChanged('readyToPlay');
    const rebuffers = t.spans.filter((s) => s.name === 'playback.rebuffer');
    expect(rebuffers).toHaveLength(1);
    expect(rebuffers[0]).toMatchObject({ ended: true, status: 1, attrs: { match_phase: 'final_over', over: 19, recovered: true } });
    expect(stalls).toEqual([2400]);
  });

  it('closes an open stall as abandoned when the viewer leaves', () => {
    const t = fakeTracer();
    const stalls: number[] = [];
    const m = new PlaybackMonitor(t.tracer, () => ({}), (ms) => stalls.push(ms));
    m.opened('final');
    m.firstFrame();
    m.statusChanged('loading');
    t.advance(7000);
    m.closed();
    const rebuffer = t.spans.find((s) => s.name === 'playback.rebuffer')!;
    expect(rebuffer).toMatchObject({ ended: true, status: 2, attrs: { recovered: false, abandoned: true } });
    expect(stalls).toEqual([7000]);
  });

  it('reports player errors', () => {
    const t = fakeTracer();
    const m = new PlaybackMonitor(t.tracer, () => ({}), () => {});
    m.opened('final');
    m.statusChanged('error', { message: 'segment 404' });
    expect(String(t.errors[0])).toContain('segment 404');
  });
});

describe('JsStallMonitor', () => {
  it('reports a tick that ran late by at least the threshold', () => {
    jest.useFakeTimers();
    let time = 0;
    const stalls: [number, number][] = [];
    const m = new JsStallMonitor((lag, at) => stalls.push([lag, at]), () => time, 100, 250);
    m.start();
    time = 100; // on time
    jest.advanceTimersByTime(100);
    time = 200 + 400; // the next tick runs 400 ms late
    jest.advanceTimersByTime(100);
    m.stop();
    jest.useRealTimers();
    expect(stalls).toEqual([[400, 200]]);
  });
});

describe('StreamHealth', () => {
  it('summarises each window and the whole watch session', () => {
    jest.useFakeTimers();
    let time = 0;
    const events: [string, Record<string, unknown>][] = [];
    const h = new StreamHealth((name, attrs) => events.push([name, attrs]), () => time, 30_000);
    h.start();
    h.scoreRequestStarted();
    h.scoreRequestStarted();
    h.scoreResponse(80 * 1024, 2900);
    h.scoreRequestFinished();
    h.rebuffered(1500);
    h.jsStalled(420);
    h.jsStalled(310);
    jest.advanceTimersByTime(30_000);
    h.rebuffered(500);
    time = 45_000;
    h.stop();
    jest.useRealTimers();

    expect(events[0]).toEqual(['stream_health', {
      rebuffer_count: 1, rebuffer_ms: 1500, js_stall_count: 2, js_stall_max_ms: 420,
      score_requests: 2, score_kb: 80, score_max_ms: 2900, score_max_in_flight: 2,
    }]);
    expect(events[1][1]).toMatchObject({ rebuffer_count: 1, rebuffer_ms: 500, score_max_in_flight: 1 });
    expect(events[2]).toEqual(['watch_ended', { watch_seconds: 45, rebuffer_count: 2, rebuffer_ms: 2000, js_stall_count: 2 }]);
  });
});
