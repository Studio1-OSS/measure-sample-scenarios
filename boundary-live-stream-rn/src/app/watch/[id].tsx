import { useEventListener } from 'expo';
import { Stack, useLocalSearchParams } from 'expo-router';
import { useVideoPlayer, VideoView } from 'expo-video';
import { useEffect, useState } from 'react';
import { ActivityIndicator, Pressable, StyleSheet, Text, View } from 'react-native';
import { API_BASE, CLIENT_ID } from '../../api/config';
import { Commentary } from '../../components/Commentary';
import { ScoreBug } from '../../components/ScoreBug';
import { ScorecardView } from '../../components/ScorecardView';
import { colors } from '../../components/theme';
import { WinChart } from '../../components/WinChart';
import { projectFinalScore } from '../../live/projection';
import { useLiveMatch } from '../../live/useLiveMatch';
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

  const { match, error } = useLiveMatch(id, session.span);
  const [tab, setTab] = useState<Tab>('commentary');

  useEffect(() => {
    if (match) updateMatchContext({ match_phase: match.score.phase, over: parseInt(match.score.overs, 10) });
  }, [match]);

  const balls = match ? [...match.commentary].reverse() : [];
  const projection = match && !match.score.result ? projectFinalScore(balls) : null;

  return (
    <View style={styles.screen}>
      <Stack.Screen
        options={{
          title: match?.title ?? 'Live',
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
        {match && <ScoreBug score={match.score} projection={projection} />}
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
      {!match ? (
        <ActivityIndicator style={styles.loading} color={colors.text} />
      ) : tab === 'commentary' ? (
        <Commentary balls={match.commentary} />
      ) : tab === 'scorecard' ? (
        <ScorecardView cards={match.scorecards} />
      ) : (
        <WinChart history={match.winProbabilityHistory} team={match.score.batting} />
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
