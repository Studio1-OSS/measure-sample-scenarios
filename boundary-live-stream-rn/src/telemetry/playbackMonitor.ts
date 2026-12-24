import type { VideoPlayerStatus } from 'expo-video';
import { SpanStatus, type Attributes, type Span } from './measure';

export type Tracer = {
  startSpan(name: string, attributes?: Attributes, startedAtMs?: number): Span;
  trackError(error: unknown, attributes?: Attributes): void;
  now(): number;
};

/**
 * Turns the player's status changes into spans:
 *
 * - `playback.startup`: from opening the match to the first video frame.
 * - `playback.rebuffer`: each time playback stops to wait for data, until it
 *   resumes.
 *
 * This is the app's view of playback, built from the status events the player
 * hands to the app. Measure doesn't instrument the video player SDK itself.
 */
export class PlaybackMonitor {
  private startup: Span | null = null;
  private rebuffer: Span | null = null;
  private rebufferStartedAt = 0;
  private hasPlayed = false;

  constructor(
    private readonly tracer: Tracer,
    private readonly context: () => Attributes,
    private readonly onRebuffered: (ms: number) => void,
  ) {}

  opened(matchId: string) {
    this.hasPlayed = false;
    this.startup = this.tracer.startSpan('playback.startup', { match_id: matchId });
  }

  firstFrame() {
    if (this.startup && !this.startup.hasEnded()) {
      this.startup.setStatus(SpanStatus.Ok).end();
    }
    this.hasPlayed = true;
  }

  statusChanged(status: VideoPlayerStatus, error?: { message: string }) {
    if (status === 'loading' && this.hasPlayed && !this.rebuffer) {
      this.rebufferStartedAt = this.tracer.now();
      this.rebuffer = this.tracer.startSpan('playback.rebuffer', this.context());
    } else if (status === 'readyToPlay') {
      if (!this.hasPlayed) this.firstFrame();
      this.endRebuffer(true);
    } else if (status === 'error') {
      this.endRebuffer(false);
      this.tracer.trackError(new Error(`player error: ${error?.message ?? 'unknown'}`), this.context());
    }
  }

  closed() {
    if (this.startup && !this.startup.hasEnded()) {
      this.startup.setAttribute('abandoned', true).setStatus(SpanStatus.Error).end();
    }
    this.endRebuffer(false, true);
  }

  private endRebuffer(recovered: boolean, abandoned = false) {
    if (!this.rebuffer) return;
    const ms = this.tracer.now() - this.rebufferStartedAt;
    this.rebuffer.setAttribute('recovered', recovered);
    if (abandoned) this.rebuffer.setAttribute('abandoned', true);
    this.rebuffer.setStatus(recovered ? SpanStatus.Ok : SpanStatus.Error).end();
    this.rebuffer = null;
    this.onRebuffered(ms);
  }
}
