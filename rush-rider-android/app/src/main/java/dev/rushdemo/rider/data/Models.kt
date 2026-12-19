package dev.rushdemo.rider.data

import kotlinx.serialization.Serializable

@Serializable
data class Today(val deliveries: Int, val earnings: Int)

@Serializable
data class Rider(
    val id: String,
    val name: String,
    val phone: String,
    val vehicle: String,
    val zone: String,
    val rating: Double,
    val online: Boolean,
    val onlineSince: String? = null,
    val today: Today,
)

@Serializable
data class Place(val name: String, val address: String, val lat: Double, val lng: Double)

@Serializable
data class Drop(val customer: String, val address: String, val lat: Double, val lng: Double, val floor: String)

@Serializable
data class Order(
    val id: String,
    val status: String,
    val restaurant: Place,
    val drop: Drop,
    val items: Int,
    val distanceKm: Double,
    /** Paise. */
    val payout: Int,
    /** none, pending or uploaded. */
    val proof: String,
)

@Serializable
data class CompletedDelivery(val id: String, val restaurant: String, val payout: Int, val deliveredAt: String, val proof: String)

@Serializable
data class Earnings(val deliveries: List<CompletedDelivery>)

@Serializable
data class LocationFix(val lat: Double, val lng: Double, val accuracy: Float, val t: Long)

@Serializable
data class LocationBatch(val points: List<LocationFix>)

/** The steps of an order, in order. */
enum class Step(val wire: String, val action: String?) {
    Accepted("accepted", "Arrived at restaurant"),
    AtRestaurant("at_restaurant", "Picked up the order"),
    PickedUp("picked_up", "Arrived at customer"),
    AtCustomer("at_customer", null), // proof of delivery, then delivered
    Delivered("delivered", null);

    val next: Step? get() = entries.getOrNull(ordinal + 1)

    companion object {
        fun of(wire: String): Step = entries.firstOrNull { it.wire == wire } ?: Accepted
    }
}

/** ₹1,234 with Indian grouping, from paise. */
fun formatRupees(paise: Int): String {
    val rupees = (paise / 100).toString()
    if (rupees.length <= 3) return "₹$rupees"
    val last3 = rupees.takeLast(3)
    val rest = rupees.dropLast(3).reversed().chunked(2).joinToString(",").reversed()
    return "₹$rest,$last3"
}
