import { FlatList, StyleSheet, Text } from 'react-native';
import type { Ball } from '../api/types';
import { BallRow } from './BallRow';
import { colors } from './theme';

/**
 * Ball-by-ball commentary, newest first, both innings. A virtualized list:
 * only the rows near the screen are rendered, and rows that didn't change
 * aren't rendered again.
 */
export function Commentary({ balls }: { balls: Ball[] }) {
  return (
    <FlatList
      data={balls}
      keyExtractor={(ball) => String(ball.seq)}
      renderItem={({ item }) => <BallRow ball={item} />}
      initialNumToRender={10}
      maxToRenderPerBatch={10}
      windowSize={5}
      contentContainerStyle={styles.list}
      ListFooterComponent={<Text style={styles.end}>Start of the match</Text>}
    />
  );
}

const styles = StyleSheet.create({
  list: { paddingHorizontal: 16, paddingBottom: 40 },
  end: { color: colors.muted, textAlign: 'center', paddingVertical: 16 },
});
