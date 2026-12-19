import { useEventListener } from 'expo';
import { Stack, useLocalSearchParams } from 'expo-router';
import { useVideoPlayer, VideoView } from 'expo-video';
import { useEffect, useMemo, useState } from 'react';
import { ActivityIndicator, Pressable, StyleSheet, Text, View } from 'react-native';
import { API_BASE, CLIENT_ID } from '../../api/config';
import { Commentary } from '../../components/Commentary';
import { ScoreBug } from '../../components/ScoreBug';
import { ScorecardView } from '../../components/ScorecardView';
import { colors } from '../../components/theme';
import { WinChart } from '../../components/WinChart';
import { projectFinalScore } from '../../live/projection';
import { scorecardFrom } from '../../live/derive';
import { useLiveScore } from '../../live/useLiveScore';
import { reportProblem } from '../../telemetry/measure';
import { updateMatchContext, WatchSession } from '../../telemetry/watchSession';

type Tab = 'commentary' | 'scorecard' | 'win';

export default function WatchScreen() {
  const { id = 'final-2026' } = useLocalSearchParams<{ id: string }>();
  const [session] = useState(() => new WatchSession(id));
  useEffect(() => {
    session.start();
    return () => session.stop();
  }, [session]);

  // `client` lets the demo server share one bandwidth budget between this
  // stream and the app's API calls, as a real phone's connection would.
  const player = useVideoPlayer(`${API_BASE}/hls/${id}/index.m3u8?client=${CLIENT_ID}`, (p) => {
    p.play();
  });
  useEventListener(player, 'statusChange', ({ status, error }) => session.playback.statusChanged(status, error));

  const { info, score, balls, error } = useLiveScore(id, session.span);
  const [tab, setTab] = useState<Tab>('commentary');

  useEffect(() => {
    if (score) updateMatchContext({ match_phase: score.phase, over: parseInt(score.overs, 10) });
  }, [score]);

  // Each of these is recomputed only when a new ball arrives, not on every
  // render, and the scorecards only while their tab is open.
  const finished = score?.result != null;
  const projection = useMemo(() => (balls.length && !finished ? projectFinalScore(balls) : null), [balls, finished]);
  const newestFirst = useMemo(() => [...balls].reverse(), [balls]);
  const [batFirst, chase] = info?.teams ?? [];
  const scorecards = useMemo(
    () => (tab === 'scorecard' && batFirst && chase ? [scorecardFrom(balls, 1, batFirst.code, chase.code), scorecardFrom(balls, 2, chase.code, batFirst.code)] : []),
    [tab, balls, batFirst, chase],
  );
  const winHistory = useMemo(
    () => (tab === 'win' ? balls.filter((b) => b.innings === 2).map((b) => ({ seq: b.seq, value: b.winProbability })) : []),
    [tab, balls],
  );

  return (
    <View style={styles.screen}>
      <Stack.Screen
        options={{
          title: info?.title ?? 'Live',
          headerRight: () => (
            <Pressable onPress={() => reportProblem('watch', { match_id: id })} hitSlop={12} style={styles.helpButton}>
              <Text style={styles.help}>Help</Text>
            </Pressable>
          ),
        }}
      />
      <View style={styles.video}>
        <VideoView
          player={player}
          style={StyleSheet.absoluteFill}
          contentFit="contain"
          nativeControls={false}
          onFirstFrameRender={() => session.playback.firstFrame()}
        />
        {score && <ScoreBug score={score} projection={projection} />}
      </View>

      <View style={styles.tabs}>
        {(['commentary', 'scorecard', 'win'] as Tab[]).map((t) => (
          <Pressable key={t} onPress={() => setTab(t)} style={[styles.tab, tab === t && styles.tabActive]}>
            <Text style={[styles.tabText, tab === t && styles.tabTextActive]}>
              {t === 'commentary' ? 'Commentary' : t === 'scorecard' ? 'Scorecard' : 'Win chance'}
            </Text>
          </Pressable>
        ))}
      </View>

      {error && <Text style={styles.error}>{error}</Text>}
      {!score ? (
        <ActivityIndicator style={styles.loading} color={colors.text} />
      ) : tab === 'commentary' ? (
        <Commentary balls={newestFirst} />
      ) : tab === 'scorecard' ? (
        <ScorecardView cards={scorecards} />
      ) : (
        <WinChart history={winHistory} team={score.batting} />
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.bg },
  video: { width: '100%', aspectRatio: 16 / 9, backgroundColor: 'black' },
  tabs: { flexDirection: 'row', borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: colors.border },
  tab: { flex: 1, paddingVertical: 12, alignItems: 'center', borderBottomWidth: 2, borderBottomColor: 'transparent' },
  tabActive: { borderBottomColor: colors.accent },
  tabText: { color: colors.muted, fontWeight: '700' },
  tabTextActive: { color: colors.text },
  error: { color: colors.live, paddingHorizontal: 16, paddingTop: 8 },
  loading: { marginTop: 40 },
  help: { color: colors.accent, fontWeight: '700' },
  helpButton: { paddingHorizontal: 12 },
});
