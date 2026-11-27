package com.lagradost.cloudstream3

import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.roundToLong

/**
 * Rating abstraction ported from the CloudStream Android app.
 * Internally stores the rating scaled to [MAX] (1 000 000 000) so any
 * rating scale (5/10/100) can be represented losslessly.
 */
@Serializable(with = ScoreSerializer::class)
class Score private constructor(
    val data: Int,
) {
    companion object {
        const val MAX = 1_000_000_000

        fun fromInternal(data: Int?): Score? = data?.let { Score(it.coerceIn(0, MAX)) }

        fun from(value: Double, max: Double): Score? {
            if (value < 0 || max <= 0 || value > max * 1.01) return null
            return Score(((value / max) * MAX).roundToInt().coerceIn(0, MAX))
        }

        fun from10(value: Double): Score? = from(value, 10.0)
        fun from10(value: Int): Score? = from10(value.toDouble())
        fun from5(value: Double): Score? = from(value, 5.0)
        fun from100(value: Double): Score? = from(value, 100.0)
        fun from100(value: Int): Score? = from100(value.toDouble())

        fun from(value: String?): Score? {
            if (value.isNullOrBlank()) return null
            val cleaned = value.trim().removeSuffix("%").removeSuffix("/10").removeSuffix("/5")
            return when {
                value.contains("/10") -> cleaned.toDoubleOrNull()?.let { from10(it) }
                value.contains("/5") -> cleaned.toDoubleOrNull()?.let { from5(it) }
                value.endsWith("%") -> cleaned.toDoubleOrNull()?.let { from100(it) }
                else -> {
                    // Heuristic: >= 100 implies percent, > 5 implies 10-scale.
                    val asDouble = cleaned.toDoubleOrNull() ?: return null
                    when {
                        asDouble > 100.0 -> null
                        asDouble > 10.0 -> from100(asDouble)
                        asDouble > 5.0 -> from10(asDouble)
                        else -> null
                    }
                }
            }
        }
    }

    fun toInt(max: Int): Int = ((data.toDouble() / MAX) * max).roundToInt().coerceIn(0, max)

    fun toFloat(max: Double): Double = (data.toDouble() / MAX) * max

    fun to10String(decimals: Int = 1): String {
        val value = toFloat(10.0)
        val factor = 10.0.pow(decimals)
        val rounded = (value * factor).roundToLong() / factor
        return rounded.toString()
    }

    override fun toString(): String = to10String(1)

    override fun equals(other: Any?): Boolean = other is Score && other.data == data

    override fun hashCode(): Int = data
}

object ScoreSerializer : KSerializer<Score> {
    override val descriptor = PrimitiveSerialDescriptor("Score", PrimitiveKind.INT)

    override fun deserialize(decoder: Decoder): Score {
        return Score.fromInternal(decoder.decodeInt()) ?: Score.fromInternal(0)!!
    }

    override fun serialize(encoder: Encoder, value: Score) {
        encoder.encodeInt(value.data)
    }
}
