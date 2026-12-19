import { Link } from 'expo-router';
import { useCallback, useEffect, useState } from 'react';
import { Pressable, RefreshControl, ScrollView, StyleSheet, Text, View } from 'react-native';
import { api } from '../../api/client';
import type { Catalog } from '../../api/types';
import { colors, teamColors } from '../../components/theme';
import { trackError } from '../../telemetry/measure';

export default function HomeScreen() {
  const [catalog, setCatalog] = useState<Catalog | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [refreshing, setRefreshing] = useState(false);

  const load = useCallback(async () => {
    try {
      setCatalog(await api.catalog());
      setError(null);
    } catch (e) {
      setError("Couldn't load matches. Pull to try again.");
      trackError(e, { step: 'catalog' });
    }
  }, []);

  useEffect(() => {
    load();
    const timer = setInterval(load, 15000);
    return () => clearInterval(timer);
  }, [load]);

  const live = catalog?.live[0];
  return (
    <ScrollView
      contentContainerStyle={styles.page}
      refreshControl={<RefreshControl refreshing={refreshing} tintColor={colors.text} onRefresh={async () => { setRefreshing(true); await load(); setRefreshing(false); }} />}
    >
      {error && <Text style={styles.error}>{error}</Text>}
      {live && (
        <View style={styles.hero}>
          <View style={styles.heroTop}>
            <View style={styles.livePill}><Text style={styles.livePillText}>LIVE</Text></View>
            <Text style={styles.heroTitle}>{live.title}</Text>
          </View>
          <Text style={styles.venue}>{live.venue}</Text>
          <View style={styles.teams}>
            {live.teams.map((t) => (
              <View key={t.code} style={styles.team}>
                <View style={[styles.badge, { backgroundColor: t.color }]}><Text style={styles.badgeText}>{t.code}</Text></View>
                <Text style={styles.teamName}>{t.name}</Text>
              </View>
            ))}
          </View>
          <Text style={styles.score}>
            {live.score.batting} {live.score.total.runs}/{live.score.total.wickets} ({live.score.overs})
          </Text>
          <Text style={styles.need}>
            {live.score.result ?? `Need ${live.score.need} off ${live.score.ballsLeft} balls · target ${live.score.target}`}
          </Text>
          <Link href={`/watch/${live.id}`} asChild>
            <Pressable style={styles.watch}>
              <Text style={styles.watchText}>Watch live</Text>
            </Pressable>
          </Link>
        </View>
      )}
      <Text style={styles.section}>Coming up</Text>
      {catalog?.upcoming.map((m) => (
        <View key={m.id} style={styles.row}>
          <View style={styles.rowTeams}>
            {m.teams.map((code) => (
              <View key={code} style={[styles.small, { backgroundColor: teamColors[code] ?? colors.cardHigh }]}><Text style={styles.smallText}>{code}</Text></View>
            ))}
          </View>
          <View style={styles.rowBody}>
            <Text style={styles.rowTitle}>{m.title}</Text>
            <Text style={styles.rowMeta}>{new Date(m.startsAt).toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' })}</Text>
          </View>
        </View>
      ))}
      {!catalog && !error && <Text style={styles.rowMeta}>Loading…</Text>}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  page: { padding: 16, gap: 12 },
  error: { color: colors.live },
  hero: { backgroundColor: colors.card, borderRadius: 18, padding: 18, gap: 8, borderWidth: 1, borderColor: colors.border },
  heroTop: { flexDirection: 'row', alignItems: 'center', gap: 8 },
  livePill: { backgroundColor: colors.live, borderRadius: 4, paddingHorizontal: 6, paddingVertical: 2 },
  livePillText: { color: 'white', fontWeight: '800', fontSize: 11 },
  heroTitle: { color: colors.text, fontWeight: '800', fontSize: 18 },
  venue: { color: colors.muted },
  teams: { flexDirection: 'row', justifyContent: 'space-between', marginVertical: 8 },
  team: { alignItems: 'center', gap: 6, flex: 1 },
  badge: { width: 56, height: 56, borderRadius: 28, alignItems: 'center', justifyContent: 'center' },
  badgeText: { color: 'white', fontWeight: '900' },
  teamName: { color: colors.text, textAlign: 'center' },
  score: { color: colors.accent, fontWeight: '900', fontSize: 24, textAlign: 'center' },
  need: { color: colors.text, textAlign: 'center' },
  watch: { backgroundColor: colors.accent, borderRadius: 12, paddingVertical: 12, alignItems: 'center', marginTop: 8 },
  watchText: { color: '#1a1300', fontWeight: '800', fontSize: 16 },
  section: { color: colors.text, fontWeight: '800', fontSize: 18, marginTop: 8 },
  row: { flexDirection: 'row', alignItems: 'center', gap: 12, backgroundColor: colors.card, borderRadius: 14, padding: 12 },
  rowTeams: { flexDirection: 'row', gap: 4 },
  small: { width: 36, height: 36, borderRadius: 18, alignItems: 'center', justifyContent: 'center' },
  smallText: { color: 'white', fontWeight: '800', fontSize: 11 },
  rowBody: { flex: 1 },
  rowTitle: { color: colors.text, fontWeight: '700' },
  rowMeta: { color: colors.muted, fontSize: 13 },
});
