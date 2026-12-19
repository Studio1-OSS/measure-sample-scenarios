import Constants from 'expo-constants';
import * as Updates from 'expo-updates';
import { useState } from 'react';
import { Pressable, ScrollView, StyleSheet, Switch, Text, View } from 'react-native';
import { API_BASE, CLIENT_ID } from '../../api/config';
import { colors } from '../../components/theme';
import { reportProblem } from '../../telemetry/measure';

export default function AccountScreen() {
  const [notify, setNotify] = useState(true);
  const [dataSaver, setDataSaver] = useState(false);

  return (
    <ScrollView contentContainerStyle={styles.page}>
      <View style={styles.card}>
        <Text style={styles.name}>Guest viewer</Text>
        <Text style={styles.muted}>Free plan · live matches in 480p</Text>
      </View>

      <Text style={styles.section}>Settings</Text>
      <View style={styles.card}>
        <Row label="Wicket and result alerts"><Switch value={notify} onValueChange={setNotify} /></Row>
        <Row label="Data saver (audio-quality video)"><Switch value={dataSaver} onValueChange={setDataSaver} /></Row>
      </View>

      <Text style={styles.section}>Help</Text>
      <Pressable style={styles.card} onPress={() => reportProblem('account')}>
        <Text style={styles.link}>Report a problem</Text>
        <Text style={styles.muted}>You can also shake your phone while watching. The report includes this session's timeline.</Text>
      </Pressable>

      <Text style={styles.section}>About</Text>
      <View style={styles.card}>
        <Row label="Version"><Text style={styles.value}>{Constants.expoConfig?.version ?? '?'}</Text></Row>
        <Row label="Update"><Text style={styles.value}>{Updates.isEmbeddedLaunch !== false ? 'Built in' : Updates.updateId?.slice(0, 8) ?? '?'}</Text></Row>
        <Row label="Server"><Text style={styles.value}>{API_BASE}</Text></Row>
        <Row label="Demo client"><Text style={styles.value}>{CLIENT_ID}</Text></Row>
      </View>
    </ScrollView>
  );
}

function Row({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <View style={styles.row}>
      <Text style={styles.label}>{label}</Text>
      {children}
    </View>
  );
}

const styles = StyleSheet.create({
  page: { padding: 16, gap: 8 },
  card: { backgroundColor: colors.card, borderRadius: 14, padding: 14, gap: 6 },
  name: { color: colors.text, fontSize: 18, fontWeight: '800' },
  muted: { color: colors.muted },
  section: { color: colors.muted, fontWeight: '800', marginTop: 12, textTransform: 'uppercase', fontSize: 12 },
  row: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', paddingVertical: 4, gap: 12 },
  label: { color: colors.text, flexShrink: 1 },
  value: { color: colors.muted, flexShrink: 1, textAlign: 'right' },
  link: { color: colors.accent, fontWeight: '700' },
});
