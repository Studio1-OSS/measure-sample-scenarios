import { useEffect, useState } from 'react';
import { AppState } from 'react-native';
import { api } from '../api/client';
import type { Ball, MatchInfo, ScoreSummary } from '../api/types';
import { SpanStatus, startSpan, trackError, type Span } from '../telemetry/measure';
import { mergeBalls } from './derive';
import { ScorePoller } from './scorePoller';

/**
 * Keeps the score and commentary up to date while the Watch screen is open.
 *
 * It loads the whole match once, for the commentary so far. After that it
 * asks only for new balls, one request at a time, as often as the server
 * suggests, and not at all while the app is in the background.
 */
export function useLiveScore(id: string, session?: Span) {
  const [info, setInfo] = useState<MatchInfo | null>(null);
  const [score, setScore] = useState<ScoreSummary | null>(null);
  const [balls, setBalls] = useState<Ball[]>([]);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    const load = startSpan('match.load', { match_id: id });
    const poller = new ScorePoller(
      (since) => api.score(id, since, session),
      (delta) => {
        // Same ball, same phase: keep the old object so nothing re-renders.
        setScore((prev) => (prev && prev.seq === delta.score.seq && prev.phase === delta.score.phase ? prev : delta.score));
        if (delta.balls.length > 0) setBalls((prev) => mergeBalls(prev, delta.balls));
        setError(null);
      },
      (e, failures) => {
        setError('Live score unavailable. Retrying…');
        // One report when it starts failing, then one every fifth failure.
        if (failures === 1 || failures % 5 === 0) trackError(e, { match_id: id, step: 'score_poll', failures });
      },
    );

    api
      .live(id, session)
      .then((full) => {
        if (cancelled) return;
        setInfo(full);
        setScore(full.score);
        setBalls([...full.commentary].reverse());
        load.setStatus(SpanStatus.Ok).end();
        poller.start(full.score.seq);
      })
      .catch((e) => {
        if (cancelled) return;
        load.setStatus(SpanStatus.Error).end();
        trackError(e, { match_id: id, step: 'match_load' });
        poller.start(0);
      });

    const appState = AppState.addEventListener('change', (state) => {
      if (state === 'active') poller.start(poller.lastSeq);
      else poller.stop();
    });

    return () => {
      cancelled = true;
      poller.stop();
      appState.remove();
      if (!load.hasEnded()) load.end();
    };
  }, [id, session]);

  return { info, score, balls, error };
}
