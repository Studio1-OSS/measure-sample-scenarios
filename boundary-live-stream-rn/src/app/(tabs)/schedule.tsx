import { useEffect, useState } from 'react';
import { SectionList, StyleSheet, Text, View } from 'react-native';
import { api } from '../../api/client';
import type { Catalog } from '../../api/types';
import { colors, teamColors } from '../../components/theme';
import { trackError } from '../../telemetry/measure';

export default function ScheduleScreen() {
  const [catalog, setCatalog] = useState<Catalog | null>(null);

  useEffect(() => {
    api.catalog().then(setCatalog).catch((e) => trackError(e, { step: 'schedule' }));
  }, []);

  const sections = [
    { title: 'Live now', data: (catalog?.live ?? []).map((m) => ({ id: m.id, title: m.title, teams: m.teams.map((t) => t.code), when: 'Live' })) },
    { title: 'Next season', data: (catalog?.upcoming ?? []).map((m) => ({ id: m.id, title: m.title, teams: m.teams, when: new Date(m.startsAt).toLocaleDateString(undefined, { weekday: 'short', day: 'numeric', month: 'short' }) })) },
  ];

  return (
    <SectionList
      contentContainerStyle={styles.page}
      sections={sections}
      keyExtractor={(m) => m.id}
      renderSectionHeader={({ section }) => <Text style={styles.header}>{section.title}</Text>}
      renderItem={({ item }) => (
        <View style={styles.row}>
          <Text style={styles.when}>{item.when}</Text>
          <View style={styles.body}>
            <Text style={styles.title}>{item.title}</Text>
            <Text style={styles.teams}>
              {item.teams.map((code, i) => (
                <Text key={code} style={{ color: teamColors[code] ?? colors.text }}>{i > 0 ? '  vs  ' : ''}{code}</Text>
              ))}
            </Text>
          </View>
        </View>
      )}
    />
  );
}

const styles = StyleSheet.create({
  page: { padding: 16, gap: 8 },
  header: { color: colors.muted, fontWeight: '800', marginTop: 12, marginBottom: 4, textTransform: 'uppercase', fontSize: 12 },
  row: { flexDirection: 'row', gap: 12, backgroundColor: colors.card, borderRadius: 14, padding: 14, marginBottom: 8, alignItems: 'center' },
  when: { color: colors.accent, width: 90, fontWeight: '700' },
  body: { flex: 1, gap: 2 },
  title: { color: colors.text, fontWeight: '700' },
  teams: { fontWeight: '800' },
});
