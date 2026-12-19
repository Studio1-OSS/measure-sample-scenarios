package dev.rushdemo.rider.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

val RushRed = Color(0xFFE23744)
val Mint = Color(0xFF1E9E6A)
val Amber = Color(0xFFD9822B)

@Composable
fun RiderTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = lightColorScheme(
            primary = RushRed,
            secondary = Color(0xFF2E3A59),
            background = Color(0xFFF6F7FB),
            surface = Color.White,
            surfaceVariant = Color(0xFFF0F1F6),
        ),
        content = content,
    )
}
