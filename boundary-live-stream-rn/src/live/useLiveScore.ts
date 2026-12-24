import { useEffect, useState } from 'react';
import { AppState } from 'react-native';
import { api } from '../api/client';
import { SpanStatus, startSpan, trackError, type Span } from '../telemetry/measure';
import { LiveScoreFeed, type LiveScore } from './liveScoreFeed';

const nothingYet: LiveScore = { info: null, score: null, balls: [], error: null };

/**
 * Keeps the score and commentary up to date while the Watch screen is open.
 *
 * It loads the whole match once, for the commentary so far. After that it
 * asks only for new balls, one request at a time, as often as the server
 * suggests, and not at all while the app is in the background.
 */
export function useLiveScore(id: string, session?: Span): LiveScore {
  const [state, setState] = useState(nothingYet);

  useEffect(() => {
    let cancelled = false;
    const load = startSpan('match.load', { match_id: id });
    const feed = new LiveScoreFeed({
      loadMatch: () => api.live(id, session),
      loadDelta: (since) => api.score(id, since, session),
      onChange: (next) => {
        if (!cancelled) setState(next);
      },
      onError: (e, step, failures) => {
        if (cancelled) return;
        // One report when it starts failing, then one every fifth failure.
        if (failures === 1 || failures % 5 === 0) trackError(e, { match_id: id, step, failures });
      },
      onFirstLoad: (ok) => {
        if (!load.hasEnded()) load.setStatus(ok ? SpanStatus.Ok : SpanStatus.Error).end();
      },
    });
    feed.resume();

    const appState = AppState.addEventListener('change', (next) => {
      if (next === 'active') feed.resume();
      else feed.pause();
    });

    return () => {
      cancelled = true;
      feed.pause();
      appState.remove();
      if (!load.hasEnded()) load.end();
    };
  }, [id, session]);

  return state;
}
