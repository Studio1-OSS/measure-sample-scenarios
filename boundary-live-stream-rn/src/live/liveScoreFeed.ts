import type { Ball, LiveMatch, MatchInfo, ScoreDelta, ScoreSummary } from '../api/types';
import { mergeBalls, needsFullLoad } from './derive';
import { ScorePoller } from './scorePoller';

export type LiveScore = {
  info: MatchInfo | null;
  score: ScoreSummary | null;
  /** Every ball so far, oldest first. */
  balls: Ball[];
  error: string | null;
};

type Step = 'match_load' | 'score_poll';

type Options = {
  loadMatch: () => Promise<LiveMatch>;
  loadDelta: (since: number) => Promise<ScoreDelta>;
  onChange: (state: LiveScore) => void;
  onError: (error: unknown, step: Step, failures: number) => void;
  /** The match is on screen for the first time, or the first try failed. */
  onFirstLoad: (ok: boolean) => void;
};

/**
 * Keeps one match's score and commentary up to date.
 *
 * It loads the whole match once, then asks only for new balls. It loads the
 * whole match again only when new balls can't be added to the ones it has:
 * after a long time in the background, or when the match started over.
 */
export class LiveScoreFeed {
  private state: LiveScore = { info: null, score: null, balls: [], error: null };
  private poller: ScorePoller;
  private active = false;
  private loading = false;
  private needsLoad = true;
  private loadFailures = 0;
  private retry: ReturnType<typeof setTimeout> | null = null;

  constructor(private readonly options: Options) {
    this.poller = new ScorePoller(
      options.loadDelta,
      (delta) => this.apply(delta),
      (error, failures) => {
        this.set({ error: 'Live score unavailable. Retrying…' });
        options.onError(error, 'score_poll', failures);
      },
    );
  }

  /** Starts, or carries on after `pause`. */
  resume() {
    if (this.active) return;
    this.active = true;
    if (this.needsLoad) void this.load();
    else this.poller.resume();
  }

  /** Stops asking, for example while the app is in the background. */
  pause() {
    this.active = false;
    this.poller.stop();
    if (this.retry) clearTimeout(this.retry);
    this.retry = null;
  }

  private async load() {
    if (this.loading) return; // it carries on by itself when it finishes
    this.loading = true;
    try {
      const { commentary, ...full } = await this.options.loadMatch();
      this.loading = false;
      const first = this.state.info === null;
      this.needsLoad = false;
      this.loadFailures = 0;
      this.set({ info: full, score: full.score, balls: [...commentary].reverse(), error: null });
      if (first) this.options.onFirstLoad(true);
      // While paused this only remembers the position.
      this.poller.start(full.score.seq);
      if (!this.active) this.poller.stop();
    } catch (error) {
      this.loading = false;
      this.loadFailures++;
      if (this.loadFailures === 1 && this.state.info === null) this.options.onFirstLoad(false);
      this.set({ error: 'Live score unavailable. Retrying…' });
      this.options.onError(error, 'match_load', this.loadFailures);
      if (!this.active) return;
      const wait = Math.min(30_000, 2000 * 2 ** (this.loadFailures - 1));
      this.retry = setTimeout(() => void this.load(), wait);
    }
  }

  private apply(delta: ScoreDelta) {
    if (needsFullLoad(this.state.balls, delta)) {
      this.poller.stop();
      this.needsLoad = true;
      void this.load();
      return;
    }
    const { score, balls } = this.state;
    this.set({
      // Same ball, same phase: keep the old object so nothing re-renders.
      score: score && score.seq === delta.score.seq && score.phase === delta.score.phase ? score : delta.score,
      balls: mergeBalls(balls, delta.balls),
      error: null,
    });
  }

  private set(change: Partial<LiveScore>) {
    const next = { ...this.state, ...change };
    const same = (Object.keys(next) as (keyof LiveScore)[]).every((key) => next[key] === this.state[key]);
    if (same) return;
    this.state = next;
    this.options.onChange(next);
  }
}
