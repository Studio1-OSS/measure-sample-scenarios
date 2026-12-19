package dev.rushdemo.rider.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Card
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import dev.rushdemo.rider.data.CompletedDelivery
import dev.rushdemo.rider.data.Rider
import dev.rushdemo.rider.data.formatRupees

@Composable
fun EarningsScreen(deliveries: List<CompletedDelivery>) {
    LazyColumn(Modifier.fillMaxSize().padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        item {
            val total = deliveries.sumOf { it.payout }
            Text("Today: ${formatRupees(total)} from ${deliveries.size} deliveries",
                style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, modifier = Modifier.padding(vertical = 12.dp))
        }
        items(deliveries, key = { it.id }) { d ->
            Card {
                Row(Modifier.fillMaxWidth().padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(d.restaurant, fontWeight = FontWeight.SemiBold)
                        Text("Order ${d.id.removePrefix("ord_")} · ${d.deliveredAt.substring(11, 16)} UTC",
                            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    Column(horizontalAlignment = Alignment.End) {
                        Text(formatRupees(d.payout), fontWeight = FontWeight.Bold)
                        Text(if (d.proof == "uploaded") "Proof sent" else "Proof pending",
                            style = MaterialTheme.typography.bodySmall, color = if (d.proof == "uploaded") Mint else Amber)
                    }
                }
            }
        }
    }
}

@Composable
fun ProfileScreen(
    rider: Rider?,
    version: String,
    server: String,
    debug: Boolean,
    weakSignal: Boolean,
    onWeakSignal: (Boolean) -> Unit,
    onReportProblem: () -> Unit,
) {
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Card {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(rider?.name ?: "", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                Text("${rider?.vehicle ?: ""} · ${rider?.zone ?: ""}", color = MaterialTheme.colorScheme.onSurfaceVariant)
                Text("Rider ID ${rider?.id ?: ""} · rating ${rider?.rating ?: "-"}", color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        Card {
            Column(Modifier.padding(16.dp)) {
                TextButton(onClick = onReportProblem) { Text("Report a problem") }
                Text("You can also shake your phone. Reports include what the app was doing, with your details hidden.",
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        if (debug) {
            Card {
                Column(Modifier.padding(16.dp)) {
                    Text("Demo", fontWeight = FontWeight.Bold)
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text("Weak signal at drop-offs")
                            Text("The demo server slows photo uploads to 320 kbps and drops them after 15 to 35 s.",
                                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        Spacer(Modifier.padding(4.dp))
                        Switch(checked = weakSignal, onCheckedChange = onWeakSignal)
                    }
                }
            }
        }
        Card {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text("Version $version")
                HorizontalDivider()
                Text("Server $server", style = MaterialTheme.typography.bodySmall)
            }
        }
    }
}
