package dev.rushdemo.rider.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Place
import androidx.compose.material.icons.filled.Restaurant
import androidx.compose.material.icons.outlined.Circle
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import dev.rushdemo.rider.data.Order
import dev.rushdemo.rider.data.Step
import dev.rushdemo.rider.data.formatRupees

@Composable
fun ShiftScreen(
    state: RiderUi,
    onToggleOnline: (Boolean) -> Unit,
    onAccept: () -> Unit,
    onAdvance: () -> Unit,
    onProof: () -> Unit,
) {
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        StatusCard(state, onToggleOnline)
        val order = state.order
        when {
            !state.online -> Hint("Go online to start getting orders near ${state.rider?.zone ?: "you"}.")
            order == null -> Searching(state.rider?.zone)
            order.status == "offered" -> OfferCard(order, onAccept)
            else -> OrderCard(order, state.step, onAdvance, onProof)
        }
    }
}

@Composable
private fun StatusCard(state: RiderUi, onToggleOnline: (Boolean) -> Unit) {
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.secondary)) {
        Column(Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(10.dp).padding(0.dp)) {
                    Surface(color = if (state.online) Mint else Color.Gray)
                }
                Spacer(Modifier.width(8.dp))
                Text(if (state.online) "Online" else "Offline", color = Color.White, fontWeight = FontWeight.Bold)
                Spacer(Modifier.weight(1f))
                Text(state.rider?.vehicle ?: "", color = Color.White.copy(alpha = 0.7f), style = MaterialTheme.typography.bodySmall)
            }
            Row(horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                Stat("Today", formatRupees(state.rider?.today?.earnings ?: 0))
                Stat("Deliveries", "${state.rider?.today?.deliveries ?: 0}")
                Stat("Rating", "${state.rider?.rating ?: "-"}")
            }
            Button(
                onClick = { onToggleOnline(!state.online) },
                enabled = !state.busy,
                modifier = Modifier.fillMaxWidth(),
                colors = ButtonDefaults.buttonColors(containerColor = if (state.online) Color.White else MaterialTheme.colorScheme.primary,
                    contentColor = if (state.online) MaterialTheme.colorScheme.secondary else Color.White),
            ) { Text(if (state.online) "Go offline" else "Go online", fontWeight = FontWeight.Bold) }
        }
    }
}

@Composable
private fun Surface(color: Color) {
    androidx.compose.material3.Surface(shape = CircleShape, color = color, modifier = Modifier.fillMaxSize()) {}
}

@Composable
private fun Stat(label: String, value: String) {
    Column {
        Text(value, color = Color.White, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
        Text(label, color = Color.White.copy(alpha = 0.7f), style = MaterialTheme.typography.bodySmall)
    }
}

@Composable
private fun Hint(text: String) {
    Text(text, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(8.dp))
}

@Composable
private fun Searching(zone: String?) {
    Card {
        Row(Modifier.padding(18.dp), verticalAlignment = Alignment.CenterVertically) {
            CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.dp)
            Spacer(Modifier.width(14.dp))
            Text("Looking for orders near ${zone ?: "you"}…")
        }
    }
}

@Composable
private fun OfferCard(order: Order, onAccept: () -> Unit) {
    Card {
        Column(Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("New order", style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
            Text(formatRupees(order.payout), style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)
            Text("${order.distanceKm} km · ${order.items} items", color = MaterialTheme.colorScheme.onSurfaceVariant)
            PlaceRow(Icons.Filled.Restaurant, order.restaurant.name, order.restaurant.address)
            PlaceRow(Icons.Filled.Place, order.drop.customer, order.drop.address)
            Button(onClick = onAccept, modifier = Modifier.fillMaxWidth()) { Text("Accept order", fontWeight = FontWeight.Bold) }
        }
    }
}

@Composable
private fun OrderCard(order: Order, step: Step, onAdvance: () -> Unit, onProof: () -> Unit) {
    Card {
        Column(Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row {
                Text("Order ${order.id.removePrefix("ord_")}", fontWeight = FontWeight.Bold)
                Spacer(Modifier.weight(1f))
                Text(formatRupees(order.payout), fontWeight = FontWeight.Bold)
            }
            Timeline(step)
            HorizontalDivider()
            if (step.ordinal < Step.PickedUp.ordinal) {
                PlaceRow(Icons.Filled.Restaurant, order.restaurant.name, order.restaurant.address)
            } else {
                PlaceRow(Icons.Filled.Place, order.drop.customer, order.drop.address)
                Text(order.drop.floor, style = MaterialTheme.typography.bodySmall, color = Amber)
            }
            when (step) {
                Step.AtCustomer -> Button(onClick = onProof, modifier = Modifier.fillMaxWidth()) {
                    Text("Take proof photo", fontWeight = FontWeight.Bold)
                }
                else -> step.action?.let { action ->
                    Button(onClick = onAdvance, modifier = Modifier.fillMaxWidth()) { Text(action, fontWeight = FontWeight.Bold) }
                }
            }
        }
    }
}

@Composable
private fun Timeline(step: Step) {
    val labels = listOf("Accepted", "At restaurant", "Picked up", "At customer")
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        labels.forEachIndexed { i, label ->
            val done = i <= step.ordinal
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(if (done) Icons.Filled.CheckCircle else Icons.Outlined.Circle, null,
                    tint = if (done) Mint else MaterialTheme.colorScheme.outline, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(10.dp))
                Text(label, color = if (done) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
private fun PlaceRow(icon: ImageVector, title: String, subtitle: String) {
    Row(verticalAlignment = Alignment.Top) {
        Icon(icon, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(10.dp))
        Column {
            Text(title, fontWeight = FontWeight.SemiBold)
            Text(subtitle, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
fun SecondaryButton(text: String, onClick: () -> Unit, enabled: Boolean = true) {
    OutlinedButton(onClick = onClick, enabled = enabled, modifier = Modifier.fillMaxWidth().height(48.dp)) { Text(text) }
}
