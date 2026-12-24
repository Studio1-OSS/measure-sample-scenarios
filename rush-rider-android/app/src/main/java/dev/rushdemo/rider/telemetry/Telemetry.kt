package dev.rushdemo.rider.telemetry

import sh.measure.android.Measure
import sh.measure.android.attributes.AttributeValue
import sh.measure.android.attributes.BooleanAttr
import sh.measure.android.attributes.DoubleAttr
import sh.measure.android.attributes.IntAttr
import sh.measure.android.attributes.LongAttr
import sh.measure.android.attributes.StringAttr
import sh.measure.android.tracing.Span
import sh.measure.android.tracing.SpanStatus

/**
 * Small helpers around the Measure SDK, so spans and events take plain
 * Kotlin values. Measure adds the app version, device, OS and the current
 * network type and generation to every event by itself.
 */
object Telemetry {
    fun span(name: String, parent: Span? = null, attributes: Map<String, Any> = emptyMap()): Span {
        val span = Measure.startSpan(name)
        parent?.let { span.setParent(it) }
        span.setAttributes(attributes.toMeasure())
        return span
    }

    fun event(name: String, attributes: Map<String, Any> = emptyMap()) {
        Measure.trackEvent(name, attributes.toMeasure())
    }

    fun error(throwable: Throwable, attributes: Map<String, Any> = emptyMap()) {
        Measure.trackError(throwable, attributes.toMeasure())
    }

    /** The W3C traceparent for requests made inside `span`. */
    fun traceHeaders(span: Span): Map<String, String> =
        mapOf(Measure.getTraceParentHeaderKey() to Measure.getTraceParentHeaderValue(span))

    fun Span.ok(attributes: Map<String, Any> = emptyMap()) {
        setAttributes(attributes.toMeasure())
        setStatus(SpanStatus.Ok)
        end()
    }

    fun Span.failed(attributes: Map<String, Any> = emptyMap()) {
        setAttributes(attributes.toMeasure())
        setStatus(SpanStatus.Error)
        end()
    }

    /** Ended early, and neither succeeded nor failed. */
    fun Span.stopped() {
        setAttributes(mapOf("stopped" to true).toMeasure())
        end()
    }

    fun Map<String, Any>.toMeasure(): Map<String, AttributeValue> = mapValues { (_, v) ->
        when (v) {
            is String -> StringAttr(v)
            is Int -> IntAttr(v)
            is Long -> LongAttr(v)
            is Boolean -> BooleanAttr(v)
            is Double -> DoubleAttr(v)
            is Float -> DoubleAttr(v.toDouble())
            else -> StringAttr(v.toString())
        }
    }
}

/** What kind of failure an exception is, for attributes. */
fun errorCategory(t: Throwable): String = when {
    t is java.net.SocketTimeoutException -> "timeout"
    t is java.io.InterruptedIOException && t.message?.contains("timeout") == true -> "timeout"
    t is java.net.UnknownHostException -> "no_network"
    t is java.net.ConnectException -> "connect_failed"
    t is dev.rushdemo.rider.data.ApiException -> "http_${t.code}"
    t.message?.contains("reset", ignoreCase = true) == true -> "connection_reset"
    t.message?.contains("unexpected end of stream", ignoreCase = true) == true -> "connection_reset"
    t is java.io.IOException -> "connection_failed"
    else -> "other"
}
